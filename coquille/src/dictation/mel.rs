//! PURE: frequency bands (log-mel) of a NeMo model, copied from NeMo's `FilterbankFeatures`
//! (`nemo/collections/asr/parts/preprocessing/features.py`, read on 28/11/2026) with the exported model's settings
//! (`AudioToMelSpectrogramPreprocessor` by default):
//! pre-emphasis 0.97 (first sample kept); 512-point DFT, NON periodic Hann window of 400
//! samples centred in the 512, hop of 160; signal padded with 256 zeros on each side (`center=True`,
//! `pad_mode="constant"`); power |X|²; librosa mel bank (« slaney » scale and normalisation, 0 to 8,000 Hz);
//! log(x + 2^-24); normalisation PER BAND over the valid frames (mean, n-1 corrected standard deviation, + 1e-5).
//! Valid frames = ⌊samples / 160⌋ (`get_seq_len`). No dither (`dither` only in training).
//! ⚠️ DO NOT « simplify » any of these settings: the model learnt THESE numbers; a gap breaks nothing visible
//! but degrades recognition silently (end-to-end test: error rate measured, the piece's doc).
//! Complexity: O(frames × (512 log 512 + bands × 257)), linear in duration.

pub const RATE: usize = 16_000;
const N_FFT: usize = 512;
const WINDOW: usize = 400;
const STEP: usize = 160;
const PREEMPHASIS: f32 = 0.97;
const GUARD_LOG: f32 = 5.960_464_5e-8; // 2^-24
const CONSTANT: f32 = 1e-5;

/// Reusable calculator (window, mel bank and DFT tables computed ONCE per loaded model).
pub struct Mel {
    bands: usize,
    window: Vec<f32>,
    /// Sparse mel bank: for each band, (first frequency index, weights).
    bench: Vec<(usize, Vec<f32>)>,
    cos: Vec<f32>,
    sin: Vec<f32>,
}

fn hz_to_mel(f: f64) -> f64 {
    // librosa « slaney » scale (htk=False): linear under 1 kHz, logarithmic above.
    let (f_sp, min_log_hz) = (200.0 / 3.0, 1000.0);
    let min_log_mel = min_log_hz / f_sp;
    let logstep = (6.4f64).ln() / 27.0;
    if f >= min_log_hz { min_log_mel + (f / min_log_hz).ln() / logstep } else { f / f_sp }
}

fn mel_to_hz(m: f64) -> f64 {
    let (f_sp, min_log_hz) = (200.0 / 3.0, 1000.0);
    let min_log_mel = min_log_hz / f_sp;
    let logstep = (6.4f64).ln() / 27.0;
    if m >= min_log_mel { min_log_hz * (logstep * (m - min_log_mel)).exp() } else { f_sp * m }
}

/// Banc mel de `librosa.filters.mel(sr=16000, n_fft=512, n_mels, fmin=0, fmax=8000, htk=False, norm="slaney")`,
/// en matrice pleine [bandes][257].
pub fn bench_librosa(bands: usize) -> Vec<Vec<f32>> {
    let n_freq = N_FFT / 2 + 1;
    let freqs: Vec<f64> = (0..n_freq).map(|k| k as f64 * RATE as f64 / N_FFT as f64).collect();
    let (m0, m1) = (hz_to_mel(0.0), hz_to_mel(RATE as f64 / 2.0));
    let points: Vec<f64> = (0..bands + 2).map(|i| mel_to_hz(m0 + (m1 - m0) * i as f64 / (bands + 1) as f64)).collect();
    (0..bands)
        .map(|i| {
            let (bottom, center, top) = (points[i], points[i + 1], points[i + 2]);
            let norm = 2.0 / (top - bottom);
            freqs
                .iter()
                .map(|&f| {
                    let mounted = (f - bottom) / (center - bottom);
                    let descend = (top - f) / (top - center);
                    (mounted.min(descend).max(0.0) * norm) as f32
                })
                .collect()
        })
        .collect()
}

impl Mel {
    pub fn new(bands: usize) -> Mel {
        // NON periodic Hann (`torch.hann_window(400, periodic=False)`), centred in the 512 points by torch.stft.
        let offset = (N_FFT - WINDOW) / 2;
        let mut window = vec![0.0f32; N_FFT];
        for n in 0..WINDOW {
            window[offset + n] = (0.5 - 0.5 * (2.0 * std::f64::consts::PI * n as f64 / (WINDOW - 1) as f64).cos()) as f32;
        }
        let bench = bench_librosa(bands)
            .into_iter()
            .map(|line| {
                let start = line.iter().position(|&w| w > 0.0).unwrap_or(0);
                let end = line.iter().rposition(|&w| w > 0.0).map_or(start, |p| p + 1);
                (start, line[start..end].to_vec())
            })
            .collect();
        let cos = (0..N_FFT / 2).map(|k| (2.0 * std::f64::consts::PI * k as f64 / N_FFT as f64).cos() as f32).collect();
        let sin = (0..N_FFT / 2).map(|k| (-2.0 * std::f64::consts::PI * k as f64 / N_FFT as f64).sin() as f32).collect();
        Mel { bands, window, bench, cos, sin }
    }

    /// Complex DFT in place (radix 2, iterative), N = 512.
    fn tfd(&self, re: &mut [f32], im: &mut [f32]) {
        let n = N_FFT;
        let mut j = 0;
        for i in 1..n {
            let mut bit = n >> 1;
            while j & bit != 0 {
                j ^= bit;
                bit >>= 1;
            }
            j |= bit;
            if i < j {
                re.swap(i, j);
                im.swap(i, j);
            }
        }
        let mut length = 2;
        while length <= n {
            let jump = n / length;
            for start in (0..n).step_by(length) {
                for k in 0..length / 2 {
                    let (c, s) = (self.cos[k * jump], self.sin[k * jump]);
                    let (a, b) = (start + k, start + k + length / 2);
                    let tr = re[b] * c - im[b] * s;
                    let ti = re[b] * s + im[b] * c;
                    re[b] = re[a] - tr;
                    im[b] = im[a] - ti;
                    re[a] += tr;
                    im[a] += ti;
                }
            }
            length <<= 1;
        }
    }

    /// Normalised log-mel bands of `son` (16 kHz, -1..1), returned as [bands][frames] (order of the NeMo encoder:
    /// `audio_signal` [1, bands, frames]) with the number of frames. Less than one hop of audio ⇒ 0 frames.
    pub fn compute(&self, sound: &[f32]) -> (Vec<f32>, usize) {
        let frames = sound.len() / STEP;
        if frames == 0 {
            return (Vec::new(), 0);
        }
        // Pre-emphasis then a border of N_FFT/2 zeros on each side.
        let margin = N_FFT / 2;
        let mut x = vec![0.0f32; sound.len() + 2 * margin];
        for (i, &s) in sound.iter().enumerate() {
            x[margin + i] = if i == 0 { s } else { s - PREEMPHASIS * sound[i - 1] };
        }
        let mut output = vec![0.0f32; self.bands * frames];
        let (mut re, mut im, mut power) = (vec![0.0f32; N_FFT], vec![0.0f32; N_FFT], vec![0.0f32; N_FFT / 2 + 1]);
        for t in 0..frames {
            let start = t * STEP;
            for k in 0..N_FFT {
                re[k] = x[start + k] * self.window[k];
                im[k] = 0.0;
            }
            self.tfd(&mut re, &mut im);
            for k in 0..=N_FFT / 2 {
                power[k] = re[k] * re[k] + im[k] * im[k];
            }
            for (b, (d, weight)) in self.bench.iter().enumerate() {
                let e: f32 = weight.iter().zip(&power[*d..]).map(|(w, p)| w * p).sum();
                output[b * frames + t] = (e + GUARD_LOG).ln();
            }
        }
        // Normalisation per band (NeMo `normalize_batch`, « per_feature »).
        for b in 0..self.bands {
            let line = &mut output[b * frames..(b + 1) * frames];
            let average = line.iter().map(|&v| v as f64).sum::<f64>() / frames as f64;
            let var = if frames > 1 { line.iter().map(|&v| (v as f64 - average).powi(2)).sum::<f64>() / (frames - 1) as f64 } else { 0.0 };
            let gap = var.sqrt() as f32 + CONSTANT;
            for v in line.iter_mut() {
                *v = (*v - average as f32) / gap;
            }
        }
        (output, frames)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slaney_scale_round_trip_and_known_points() {
        // Valeurs de librosa.hz_to_mel (htk=False) : 1000 Hz = 15 mel ; 8000 Hz ≈ 45,245 mel.
        assert!((hz_to_mel(1000.0) - 15.0).abs() < 1e-9);
        assert!((hz_to_mel(8000.0) - 45.245_640_471_924_965).abs() < 1e-9);
        for f in [0.0, 300.0, 999.0, 1000.0, 4321.0, 8000.0] {
            assert!((mel_to_hz(hz_to_mel(f)) - f).abs() < 1e-6);
        }
    }

    #[test]
    fn mel_bank_slaney_normalized_triangles() {
        let b = bench_librosa(128);
        assert_eq!((b.len(), b[0].len()), (128, 257));
        // « slaney » normalisation: the area of each triangle (in Hz) is 1 ⇒ sum of the weights × 31.25 Hz ≈ 1, the better
        // as the triangle covers more cells (high bands: ≥ 8 cells of 31.25 Hz).
        for line in &b[100..] {
            let area: f32 = line.iter().sum::<f32>() * 31.25;
            assert!((area - 1.0).abs() < 0.05, "aire {area}");
        }
        assert!(b.iter().all(|l| l.iter().all(|&w| w >= 0.0)));
    }

    #[test]
    fn sine_dft_lands_on_its_bin() {
        let m = Mel::new(80);
        let (mut re, mut im) = (vec![0.0f32; N_FFT], vec![0.0f32; N_FFT]);
        for (n, r) in re.iter_mut().enumerate() {
            *r = (2.0 * std::f32::consts::PI * 32.0 * n as f32 / N_FFT as f32).cos();
        }
        m.tfd(&mut re, &mut im);
        let p: Vec<f32> = (0..=N_FFT / 2).map(|k| re[k] * re[k] + im[k] * im[k]).collect();
        let max = p.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).unwrap().0;
        assert_eq!(max, 32);
        assert!((p[32].sqrt() - 256.0).abs() < 1e-2);
    }

    #[test]
    fn frames_normalized_per_band() {
        let m = Mel::new(128);
        let sound: Vec<f32> = (0..16_000).map(|i| (i as f32 * 0.05).sin() * 0.3 + ((i * 7919 % 101) as f32 / 101.0 - 0.5) * 0.01).collect();
        let (f, t) = m.compute(&sound);
        assert_eq!(t, 100, "⌊16000 / 160⌋");
        for b in [0usize, 64, 127] {
            let l = &f[b * t..(b + 1) * t];
            let avg: f32 = l.iter().sum::<f32>() / t as f32;
            assert!(avg.abs() < 1e-3, "moyenne {avg}");
        }
        assert_eq!(m.compute(&sound[..159]).1, 0);
    }
}
