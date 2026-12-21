//! Default RECOGNITION: Canary-180M-flash (NVIDIA, OFFICIAL int8 of sherpa-onnx, 4 languages: fr, en, de, es) —
//! FastConformer encoder + 6-layer Transformer decoder, decoded in Rust (greedy search), computed by ONNX
//! Runtime. Copied from sherpa-onnx's `OfflineRecognizerCanaryImpl::DecodeStream`
//! (`offline-recognizer-canary-impl.h`, read on 28/11/2026):
//! - prompt of 9 tokens given ONE BY ONE to the decoder (position = rank): start of context, start of transcript,
//!   undefined emotion, source language, target language (= source: transcribe, never translate), punctuation, no
//!   inverse normalisation, no timestamps, no speakers;
//! - then argmax token after token up to `<|endoftext|>`, at most `frames × 8 / 100 × 30 + 1` tokens;
//! - first token: if it is the end while the audio has signal (bands > 1 in absolute value), the best OTHER
//!   token (otherwise a whole sentence disappears: sherpa-onnx issue 3919).
//! Bands: the SAME as Parakeet (`mel.rs`, 128 bands, « per_feature »: the encoder's metadata), but in
//! [frames][bands] (input `x` [1, T, 128]).
//! ⚠️ Input/output names = those of THIS export (fingerprint pinned in `model.rs`); changing the model = reading
//! them again (metadata and inputs of the encoder and the decoder) and copying them here.
//! Complexity of a sentence: encoder O(T) + decoder O(tokens × (tokens + T)) (attention over the whole past), bounded
//! by the cut into sentences of 20 s at most (`vad::SPEECH_MAX_S`).

use std::ffi::CStr;
use std::path::Path;
use std::sync::Arc;

use super::asr::{BANDS, Base, text_of_tokens};
use super::ort::{Input, Runtime, Session};

const DIM: usize = 1024;
const LAYERS: usize = 6;
const SUB_SAMPLING: usize = 8;
/// Above this absolute maximum of the normalised bands, the audio « has signal » (sherpa-onnx).
const THRESHOLD_SIGNAL: f32 = 1.0;

/// Languages of THIS model (token `<|xx|>` present in `tokens.txt`).
#[cfg(test)]
pub const LANGUAGES: [&str; 4] = ["fr", "en", "de", "es"];

/// Ids of the special tokens, read in `tokens.txt` by their NAME (never a number written here).
#[derive(Debug, PartialEq)]
pub struct Special {
    pub prompt: [usize; 9],
    pub end: usize,
}

/// PURE: transcription prompt in `langue` and end token. Token absent ⇒ named refusal.
pub fn special(tokens: &[String], language: &str) -> Result<Special, String> {
    let id = |n: &str| tokens.iter().position(|j| j == n).ok_or_else(|| format!("Canary tokens.txt: {n} missing"));
    let language = id(&format!("<|{language}|>"))?;
    Ok(Special {
        prompt: [
            id("<|startofcontext|>")?,
            id("<|startoftranscript|>")?,
            id("<|emo:undefined|>")?,
            language,
            language,
            id("<|pnc|>")?,
            id("<|noitn|>")?,
            id("<|notimestamp|>")?,
            id("<|nodiarize|>")?,
        ],
        end: id("<|endoftext|>")?,
    })
}

/// PURE: [bands][frames] (output of `Mel`) ⇒ [frames][bands] (input of Canary's encoder).
pub fn transpose(feat: &[f32], bands: usize, frames: usize) -> Vec<f32> {
    let mut v = vec![0.0f32; feat.len()];
    for b in 0..bands {
        for t in 0..frames {
            v[t * bands + b] = feat[b * frames + t];
        }
    }
    v
}

fn argmax(l: &[f32], except: Option<usize>) -> usize {
    l.iter().enumerate().filter(|(i, _)| Some(*i) != except).max_by(|a, b| a.1.total_cmp(b.1)).map_or(0, |(i, _)| i)
}

/// Greedy search, PURE: `step(token, position)` returns the decoder's logits after this token. Returns the emitted
/// tokens (without the end). `frames_enc` = the encoder's frames (after subsampling).
pub fn greedy(sp: &Special, frames_enc: usize, signal: bool, mut step: impl FnMut(usize, usize) -> Result<Vec<f32>, String>) -> Result<Vec<usize>, String> {
    let mut l = Vec::new();
    for (i, &j) in sp.prompt.iter().enumerate() {
        l = step(j, i)?;
    }
    let mut first = argmax(&l, None);
    if first == sp.end && signal {
        first = argmax(&l, Some(sp.end));
    }
    let max = (frames_enc * SUB_SAMPLING) as f64 / 100.0 * 30.0;
    let max = max as usize + 1;
    let mut emitted = vec![first];
    for i in 1..=max {
        let last = *emitted.last().unwrap_or(&sp.end);
        if last == sp.end {
            break;
        }
        l = step(last, sp.prompt.len() + i - 1)?;
        emitted.push(argmax(&l, None));
    }
    if emitted.last() == Some(&sp.end) {
        emitted.pop();
    }
    Ok(emitted)
}

pub struct Canary {
    pub(super) base: Base,
    decoder: Session,
    special: Special,
}

impl Canary {
    pub fn load(rt: &Arc<Runtime>, folder: &Path, language: &str, children: i32) -> Result<Canary, String> {
        let base = Base::load(rt, folder, children)?;
        let special = special(&base.tokens, language)?;
        Ok(Canary { decoder: Session::load_optimized(rt, &folder.join("decoder.int8.onnx"), children)?, base, special })
    }

    /// Text of a sentence whose mel is already computed (`Recognizer::recognize`, once for both models).
    pub fn text_of_mel(&self, feat: Vec<f32>, frames: usize) -> Result<String, String> {
        let signal = feat.iter().any(|v| v.abs() > THRESHOLD_SIGNAL);
        let x = transpose(&feat, BANDS, frames);
        drop(feat);
        const X: &CStr = c"x";
        const XL: &CStr = c"x_len";
        let r = self.base.encoder.execute(
            &[(X, Input::F32(&x, &[1, frames as i64, BANDS as i64])), (XL, Input::I64(&[frames as i64], &[1]))],
            &[c"enc_states", c"enc_mask"],
        )?;
        drop(x);
        let mut it = r.into_iter();
        let (shape, states) = it.next().ok_or("encoder: output missing")?.f32()?;
        let mask = it.next().ok_or("encoder: mask missing")?.bool()?;
        if shape.len() != 3 || shape[2] as usize != DIM || mask.len() != shape[1] as usize {
            return Err(format!("Canary encoder: unexpected shape {shape:?}"));
        }
        let t_enc = shape[1] as usize;
        const NAMES_MEM: [&CStr; LAYERS] =
            [c"decoder_mems_list_0", c"decoder_mems_list_1", c"decoder_mems_list_2", c"decoder_mems_list_3", c"decoder_mems_list_4", c"decoder_mems_list_5"];
        const EXITED: [&CStr; LAYERS + 1] = [
            c"logits",
            c"next_decoder_mem_list_0",
            c"next_decoder_mem_list_1",
            c"next_decoder_mem_list_2",
            c"next_decoder_mem_list_3",
            c"next_decoder_mem_list_4",
            c"next_decoder_mem_list_5",
        ];
        // Decoder memory: per layer, [1, tokens already seen, 1024] (empty at the start).
        let mut mems: Vec<Vec<f32>> = vec![Vec::new(); LAYERS];
        let ids = greedy(&self.special, t_enc, signal, |token, position| {
            let seen = (mems[0].len() / DIM) as i64;
            let ids = [token as i32, position as i32];
            let shape_mem = [1, seen, DIM as i64];
            let shape_states = [1, t_enc as i64, DIM as i64];
            let shape_mask = [1, t_enc as i64];
            let mut inputs: Vec<(&CStr, Input<'_>)> = Vec::with_capacity(LAYERS + 3);
            inputs.push((c"decoder_input_ids", Input::I32(&ids, &[1, 2])));
            for (n, m) in NAMES_MEM.iter().zip(&mems) {
                inputs.push((n, Input::F32(m, &shape_mem)));
            }
            inputs.push((c"enc_states", Input::F32(&states, &shape_states)));
            inputs.push((c"enc_mask", Input::Bool(&mask, &shape_mask)));
            let r = self.decoder.execute(&inputs, &EXITED)?;
            drop(inputs);
            let mut it = r.into_iter();
            let logits = it.next().ok_or("decoder: logits missing")?.f32()?.1;
            for m in mems.iter_mut() {
                *m = it.next().ok_or("decoder: memory missing")?.f32()?.1;
            }
            Ok(logits)
        })?;
        Ok(text_of_tokens(&self.base.tokens, &ids))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tokens() -> Vec<String> {
        let mut v: Vec<String> = ["<unk>", "<|endoftext|>", "<|startoftranscript|>", "<|pnc|>", "<|startofcontext|>", "<|noitn|>", "<|notimestamp|>", "<|nodiarize|>", "<|emo:undefined|>", "<|fr|>", "<|en|>"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        v.extend(["\u{2581}Bon", "jour", "."].iter().map(|s| s.to_string()));
        v
    }

    #[test]
    fn prompt_read_by_name_and_target_language_equals_source() {
        let sp = special(&tokens(), "fr").unwrap();
        assert_eq!(sp.prompt, [4, 2, 8, 9, 9, 3, 5, 6, 7]);
        assert_eq!(sp.end, 1);
        assert!(special(&tokens(), "de").is_err(), "language absent from the vocabulary: named refusal");
    }

    #[test]
    fn transposition_bands_frames() {
        // 2 bandes × 3 trames : [b0t0 b0t1 b0t2 b1t0 b1t1 b1t2] ⇒ [t0b0 t0b1 t1b0 t1b1 t2b0 t2b1].
        assert_eq!(transpose(&[1.0, 2.0, 3.0, 4.0, 5.0, 6.0], 2, 3), [1.0, 4.0, 2.0, 5.0, 3.0, 6.0]);
    }

    fn logits(winner: usize, second: usize) -> Vec<f32> {
        let mut l = vec![0.0; 14];
        l[winner] = 5.0;
        l[second] = 4.0;
        l
    }

    #[test]
    fn greedy_prompt_positions_end_and_first_token_forced() {
        let sp = special(&tokens(), "fr").unwrap();
        let mut seen = Vec::new();
        // After the prompt: « Bon » then « jour » then « . » then the end.
        let suite = [11, 12, 13, 1];
        let ids = greedy(&sp, 100, true, |j, p| {
            seen.push((j, p));
            Ok(if p < 8 { logits(0, 2) } else { logits(suite[p - 8], 0) })
        })
        .unwrap();
        assert_eq!(ids, [11, 12, 13]);
        assert_eq!(seen[..9].iter().map(|v| v.1).collect::<Vec<_>>(), (0..9).collect::<Vec<_>>(), "prompt given token by token, position = rank");
        assert_eq!(seen[9], (11, 9), "the emitted token is given back at the next position");
        // End from the first token: with signal ⇒ the best other; without signal ⇒ empty sentence.
        assert_eq!(greedy(&sp, 100, true, |_, p| Ok(if p < 9 { logits(1, 11) } else { logits(1, 0) })).unwrap(), [11]);
        assert_eq!(greedy(&sp, 100, false, |_, _| Ok(logits(1, 11))).unwrap(), Vec::<usize>::new());
        // Never an end: the first + at most frames × 8 / 100 × 30 + 1 tokens (10 frames ⇒ 1 + 25).
        assert_eq!(greedy(&sp, 10, true, |_, _| Ok(logits(12, 0))).unwrap().len(), 26);
    }
}
