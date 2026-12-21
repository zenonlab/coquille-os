//! RECOGNITION: `Recognizer` (the chosen model: Canary by default, `canary.rs`; Parakeet as an option, here).
//! Parakeet TDT 0.6B v3 (NVIDIA, int8, sherpa-onnx ONNX export) — encoder, predictor
//! (LSTM 2 layers × 640), joiner — decoded in Rust (TDT greedy search), computed by ONNX Runtime.
//! Copied from sherpa-onnx's `DecodeOneTDT` (`offline-transducer-greedy-search-nemo-decoder.cc`, read on 28/11/2026):
//! predictor primed by the BLANK token (= last, `vocab_size`), argmax of the tokens AND the durations (durations 0..4 =
//! index), at most 5 tokens per frame, a blank of duration 0 advances by one frame.
//! ⚠️ Input/output names = those of THIS export (SHA-256 fingerprint pinned in `model.rs`): another file
//! may name them differently; changing the model = reading its names again (`inspecter.py`) and copying them here.

use std::ffi::CStr;
use std::path::Path;
use std::sync::Arc;

use super::mel::Mel;
use super::ort::{Input, Runtime, Session};

/// Mel bands, the same for Parakeet and Canary (a single constant).
pub const BANDS: usize = 128;
const DIM_ENC: usize = 1024;
const DIM_PRED: usize = 640;
const TOKENS_BY_FRAME: usize = 5;

/// Vocabulary tokens (`tokens.txt`: « token identifier » per line). The blank is the last.
pub fn read_tokens(text: &str) -> Result<Vec<String>, String> {
    let mut v: Vec<(usize, String)> = Vec::new();
    for l in text.lines().filter(|l| !l.trim().is_empty()) {
        let (j, id) = l.rsplit_once(' ').ok_or_else(|| format!("tokens.txt: unreadable line '{l}'"))?;
        let id: usize = id.trim().parse().map_err(|_| format!("tokens.txt: unreadable identifier '{l}'"))?;
        v.push((id, j.to_string()));
    }
    v.sort_by_key(|(id, _)| *id);
    if v.iter().enumerate().any(|(i, (id, _))| i != *id) {
        return Err("tokens.txt: identifiers not contiguous".into());
    }
    Ok(v.into_iter().map(|(_, j)| j).collect())
}

/// SentencePiece tokens ⇒ text (« ▁ » = space; special tokens `<...>` removed).
pub fn text_of_tokens(tokens: &[String], ids: &[usize]) -> String {
    let mut s = String::new();
    for &i in ids {
        if let Some(j) = tokens.get(i) {
            if j.starts_with('<') && j.ends_with('>') {
                continue;
            }
            s.push_str(&j.replace('\u{2581}', " "));
        }
    }
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// TDT greedy search, PURE: `join(t, état)` returns the logits (tokens + durations) of frame `t` with the predictor's
/// current output; `predict(token)` advances the predictor. Returns the emitted tokens.
pub fn greedy_tdt(
    frames: usize,
    vocab: usize,
    mut join: impl FnMut(usize) -> Result<Vec<f32>, String>,
    mut predict: impl FnMut(usize) -> Result<(), String>,
) -> Result<Vec<usize>, String> {
    let blank = vocab - 1;
    let mut emitted = Vec::new();
    let (mut t, mut inside_frame) = (0usize, 0usize);
    while t < frames {
        let l = join(t)?;
        if l.len() <= vocab {
            return Err(format!("joiner: {} logits for {} tokens", l.len(), vocab));
        }
        let arg = |s: &[f32]| s.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).map_or(0, |(i, _)| i);
        let y = arg(&l[..vocab]);
        let mut jump = arg(&l[vocab..]);
        if y != blank {
            emitted.push(y);
            predict(y)?;
            inside_frame += 1;
        }
        if jump > 0 {
            inside_frame = 0;
        }
        if inside_frame >= TOKENS_BY_FRAME {
            inside_frame = 0;
            jump = 1;
        }
        if y == blank && jump == 0 {
            inside_frame = 0;
            jump = 1;
        }
        t += jump;
    }
    Ok(emitted)
}

/// The chosen model (`model::Choice`), behind ONE method: the compute thread does not know which one runs.
pub enum Recognizer {
    Canary(super::canary::Canary),
    Parakeet(Parakeet),
}

impl Recognizer {
    /// `modeles` = models folder (`model::folder()`).
    pub fn load(rt: &Arc<Runtime>, models: &Path, choice: super::model::Choice, children: i32) -> Result<Recognizer, String> {
        let d = models.join(choice.model().folder);
        Ok(match choice {
            super::model::Choice::Canary(language) => Recognizer::Canary(super::canary::Canary::load(rt, &d, language, children)?),
            super::model::Choice::Parakeet => Recognizer::Parakeet(Parakeet::load(rt, &d, children)?),
        })
    }

    /// Text of a sentence (16 kHz, -1..1). Sentence too short ⇒ empty text. The mel is computed HERE, ONCE for both
    /// models (guard 90: each model copied it before 03/12/2026).
    pub fn recognize(&self, sound: &[f32]) -> Result<String, String> {
        let base = match self {
            Recognizer::Canary(c) => &c.base,
            Recognizer::Parakeet(p) => &p.base,
        };
        let Some((feat, frames)) = base.mel(sound) else { return Ok(String::new()) };
        match self {
            Recognizer::Canary(c) => c.text_of_mel(feat, frames),
            Recognizer::Parakeet(p) => p.text_of_mel(feat, frames),
        }
    }
}

/// What Parakeet and Canary load and compute THE SAME: tokens, encoder, mel. SINGLE SOURCE (guard 90: the
/// loading and the start of `recognize` were copied before 03/12/2026); each model keeps its decoding.
pub struct Base {
    pub tokens: Vec<String>,
    pub encoder: Session,
    mel: Mel,
}

impl Base {
    pub fn load(rt: &Arc<Runtime>, folder: &Path, children: i32) -> Result<Base, String> {
        let tokens = read_tokens(&std::fs::read_to_string(folder.join("tokens.txt")).map_err(|e| format!("tokens.txt: {e}"))?)?;
        Ok(Base { tokens, encoder: Session::load_optimized(rt, &folder.join("encoder.int8.onnx"), children)?, mel: Mel::new(BANDS) })
    }

    /// Mel of a sentence (16 kHz, -1..1); too short ⇒ `None` (empty text).
    pub fn mel(&self, sound: &[f32]) -> Option<(Vec<f32>, usize)> {
        let (feat, frames) = self.mel.compute(sound);
        (frames > 0).then_some((feat, frames))
    }
}

pub struct Parakeet {
    base: Base,
    predictor: Session,
    joiner: Session,
}

impl Parakeet {
    pub fn load(rt: &Arc<Runtime>, folder: &Path, children: i32) -> Result<Parakeet, String> {
        Ok(Parakeet {
            base: Base::load(rt, folder, children)?,
            // Predictor and joiner: small computations repeated per token, one thread is enough (avoids the threads' wake-up cost).
            predictor: Session::load_optimized(rt, &folder.join("decoder.int8.onnx"), 1)?,
            joiner: Session::load_optimized(rt, &folder.join("joiner.int8.onnx"), 1)?,
        })
    }

    /// Text of a sentence whose mel is already computed (`Recognizer::recognize`, once for both models).
    pub fn text_of_mel(&self, feat: Vec<f32>, frames: usize) -> Result<String, String> {
        const E1: &CStr = c"audio_signal";
        const E2: &CStr = c"length";
        let r = self.base.encoder.execute(
            &[(E1, Input::F32(&feat, &[1, BANDS as i64, frames as i64])), (E2, Input::I64(&[frames as i64], &[1]))],
            &[c"outputs", c"encoded_lengths"],
        )?;
        let mut it = r.into_iter();
        let (shape, enc) = it.next().ok_or("encoder: output missing")?.f32()?;
        let length = it.next().and_then(|t| t.first_integer()).unwrap_or(0).max(0) as usize;
        // [1, 1024, T] : canaux d'abord.
        if shape.len() != 3 || shape[1] as usize != DIM_ENC {
            return Err(format!("encoder: unexpected shape {shape:?}"));
        }
        let t_total = shape[2] as usize;
        let t_useful = length.min(t_total);
        let vocab = self.base.tokens.len();
        let mut state_h = vec![0.0f32; 2 * DIM_PRED];
        let mut state_c = vec![0.0f32; 2 * DIM_PRED];
        let mut output_pred = Vec::new();
        let predict = |y: usize, h: &mut Vec<f32>, c: &mut Vec<f32>, output: &mut Vec<f32>| -> Result<(), String> {
            let r = self.predictor.execute(
                &[
                    (c"targets", Input::I32(&[y as i32], &[1, 1])),
                    (c"target_length", Input::I32(&[1], &[1])),
                    (c"states.1", Input::F32(h, &[2, 1, DIM_PRED as i64])),
                    (c"onnx::Slice_3", Input::F32(c, &[2, 1, DIM_PRED as i64])),
                ],
                &[c"outputs", c"states", c"162"],
            )?;
            let mut it = r.into_iter();
            *output = it.next().ok_or("predictor: output missing")?.f32()?.1;
            *h = it.next().ok_or("predictor: state missing")?.f32()?.1;
            *c = it.next().ok_or("predictor: state missing")?.f32()?.1;
            Ok(())
        };
        predict(vocab - 1, &mut state_h, &mut state_c, &mut output_pred)?;
        let pred = std::cell::RefCell::new((state_h, state_c, output_pred));
        let mut frame = vec![0.0f32; DIM_ENC];
        let ids = greedy_tdt(
            t_useful,
            vocab,
            |t| {
                for (c, v) in frame.iter_mut().enumerate() {
                    *v = enc[c * t_total + t];
                }
                let p = pred.borrow();
                let r = self.joiner.execute(
                    &[
                        (c"encoder_outputs", Input::F32(&frame, &[1, DIM_ENC as i64, 1])),
                        (c"decoder_outputs", Input::F32(&p.2, &[1, DIM_PRED as i64, 1])),
                    ],
                    &[c"outputs"],
                )?;
                Ok(r.into_iter().next().ok_or("joiner: output missing")?.f32()?.1)
            },
            |y| {
                let mut p = pred.borrow_mut();
                let (h, c, s) = &mut *p;
                predict(y, h, c, s)
            },
        )?;
        Ok(text_of_tokens(&self.base.tokens, &ids))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tokens_read_and_text_rejoined() {
        let j = read_tokens("<unk> 0\n\u{2581}Bon 1\njour 2\n, 3\n\u{2581}à 4\n<blk> 5\n").unwrap();
        assert_eq!(j.len(), 6);
        assert_eq!(text_of_tokens(&j, &[1, 2, 3, 4, 0]), "Bonjour, à");
        assert!(read_tokens("a 0\nb 2\n").is_err());
        assert!(read_tokens("sans_identifiant\n").is_err());
    }

    /// Fabricated logits: vocab 4 (blank = 3), durations 0..4.
    fn logits(token: usize, duration: usize) -> Vec<f32> {
        let mut l = vec![0.0; 4 + 5];
        l[token] = 5.0;
        l[4 + duration] = 5.0;
        l
    }

    #[test]
    fn greedy_tdt_skips_by_duration_and_bounds_tokens_per_frame() {
        // t0: token 1 duration 2 ⇒ t2; t2: blank duration 0 ⇒ advances by one frame (t3); t3: token 2 duration 1 ⇒ end.
        let script = |t: usize| match t {
            0 => logits(1, 2),
            2 => logits(3, 0),
            3 => logits(2, 1),
            _ => logits(3, 1),
        };
        let mut predicted = Vec::new();
        let ids = greedy_tdt(4, 4, |t| Ok(script(t)), |y| {
            predicted.push(y);
            Ok(())
        })
        .unwrap();
        assert_eq!(ids, vec![1, 2]);
        assert_eq!(predicted, vec![1, 2]);
        // Repeated token of duration 0: at most 5 per frame, then the frame advances (never an infinite loop).
        let ids = greedy_tdt(2, 4, |_| Ok(logits(1, 0)), |_| Ok(())).unwrap();
        assert_eq!(ids.len(), 10);
        assert!(greedy_tdt(1, 4, |_| Ok(vec![0.0; 4]), |_| Ok(())).is_err(), "logits without durations refused");
    }
}
