//! SPEECH DETECTOR: Silero VAD v4 (ONNX, 16 kHz, windows of 512 samples = 32 ms, LSTM state h/c [2,1,64])
//! computed by ONNX Runtime, and cut into SENTENCES by a PURE state machine (`Split`, tested without a model).
//! Settings taken from nekora-voix (proven on 31/10/2026): threshold 0.5, minimum speech 0.25 s, window 512.
//! 🔑 End of sentence = `SILENCE_END_S` (0.8 s) of silence: in DICTATION a hesitation must not cut the sentence
//! (Nekora cuts at 0.1 s then glues back up to 0.2 s to answer fast; here the text is typed, a cut in the middle
//! of a sentence would put a full stop there). Speech exit: probability < threshold - 0.15 (Silero's hysteresis).
//! Borders: `BEFORE` (320 ms) kept before the detected start, `AFTER` (256 ms) of the final silence.
//! ⚠️ DO NOT reduce them: measured on 28/11/2026 on 12 FLEURS sentences, with 64 ms before / 64 ms after / end at 0.5 s,
//! Silero detects speech late and ate the first word (« En mille neuf cent… » became « deux cent… »):
//! error rate 17.6 % against 9.7 % for the same audio recognised in one block.

use std::ffi::CStr;
use std::sync::Arc;

use super::ort::{Input, Runtime, Session};

pub const WINDOW: usize = 512;
pub const THRESHOLD: f32 = 0.5;
pub const THRESHOLD_OUTPUT: f32 = THRESHOLD - 0.15;
pub const SPEECH_MIN_S: f32 = 0.25;
pub const SILENCE_END_S: f32 = 0.8;
/// Beyond this, the sentence is cut and typed even without silence (nobody speaks 20 s without breathing; bounds the memory).
pub const SPEECH_MAX_S: f32 = 20.0;
const BEFORE: usize = 10;
const AFTER: usize = 8;
const WINDOWS_BY_S: f32 = 16_000.0 / WINDOW as f32;

#[derive(Debug, PartialEq)]
pub enum Decoupage {
    /// Speech starts (for the pill and the silence timer).
    Start,
    /// A finished sentence: its audio (16 kHz).
    Phrase(Vec<f32>),
    /// Speech too short (noise, click): forgotten.
    Forgotten,
}

/// PURE state machine: receives each window and its speech probability.
#[derive(Default)]
pub struct Split {
    en_speech: bool,
    before: crate::capped::Capped<Vec<f32>, BEFORE>,
    phrase: Vec<f32>,
    windows_speech: usize,
    silence: usize,
}

impl Split {
    pub fn push(&mut self, window: &[f32], prob: f32) -> Option<Decoupage> {
        if !self.en_speech {
            if prob >= THRESHOLD {
                self.en_speech = true;
                self.phrase.clear();
                for f in self.before.drain() {
                    self.phrase.extend_from_slice(&f);
                }
                self.phrase.extend_from_slice(window);
                self.windows_speech = 1;
                self.silence = 0;
                return Some(Decoupage::Start);
            }
            self.before.push_back(window.to_vec());
            return None;
        }
        self.phrase.extend_from_slice(window);
        if prob < THRESHOLD_OUTPUT {
            self.silence += 1;
        } else {
            self.silence = 0;
            self.windows_speech += 1;
        }
        let finished_silence = self.silence as f32 >= SILENCE_END_S * WINDOWS_BY_S;
        let too_long = self.phrase.len() as f32 >= SPEECH_MAX_S * 16_000.0;
        if finished_silence || too_long {
            return Some(self.close());
        }
        None
    }

    /// End of listening: the sentence in progress (if any) is returned.
    pub fn finish(&mut self) -> Option<Decoupage> {
        self.en_speech.then(|| self.close())
    }

    fn close(&mut self) -> Decoupage {
        self.en_speech = false;
        self.before.clear();
        // We keep at most `AFTER` windows of the final silence (the model does not need the rest).
        let keep = self.silence.saturating_sub(AFTER) * WINDOW;
        let n = self.phrase.len().saturating_sub(keep);
        let audio: Vec<f32> = self.phrase.drain(..).take(n).collect();
        if (self.windows_speech as f32) < SPEECH_MIN_S * WINDOWS_BY_S {
            return Decoupage::Forgotten;
        }
        Decoupage::Phrase(audio)
    }

    #[cfg(test)]
    pub fn en_speech(&self) -> bool {
        self.en_speech
    }
}

/// Silero v4 loaded (LSTM state kept between windows).
pub struct Silero {
    session: Session,
    h: Vec<f32>,
    c: Vec<f32>,
}

const X: &CStr = c"x";
const H: &CStr = c"h";
const C: &CStr = c"c";
const PROB: &CStr = c"prob";
const NH: &CStr = c"new_h";
const NC: &CStr = c"new_c";

impl Silero {
    pub fn load(rt: &Arc<Runtime>, path: &std::path::Path) -> Result<Silero, String> {
        // ONE thread: 32 ms of audio compute in a fraction of a millisecond; more threads would cost more than they give.
        Ok(Silero { session: Session::load(rt, path, 1)?, h: vec![0.0; 128], c: vec![0.0; 128] })
    }

    /// Speech probability of a window of 512 samples.
    pub fn prob(&mut self, window: &[f32]) -> Result<f32, String> {
        let r = self.session.execute(
            &[
                (X, Input::F32(window, &[1, WINDOW as i64])),
                (H, Input::F32(&self.h, &[2, 1, 64])),
                (C, Input::F32(&self.c, &[2, 1, 64])),
            ],
            &[PROB, NH, NC],
        )?;
        let mut it = r.into_iter();
        let p = it.next().ok_or("silero: output missing")?.f32()?.1;
        self.h = it.next().ok_or("silero: state missing")?.f32()?.1;
        self.c = it.next().ok_or("silero: state missing")?.f32()?.1;
        p.first().copied().ok_or_else(|| "silero: empty probability".to_string())
    }

    /// New listening: state reset to zero.
    pub fn restore(&mut self) {
        self.h.iter_mut().for_each(|v| *v = 0.0);
        self.c.iter_mut().for_each(|v| *v = 0.0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn passer(d: &mut Split, probs: &[f32]) -> Vec<Decoupage> {
        probs.iter().filter_map(|&p| d.push(&[p; WINDOW], p)).collect()
    }

    #[test]
    fn a_sentence_then_ending_silence() {
        let mut d = Split::default();
        let mut probs = vec![0.0; 12];
        probs.extend(vec![0.9; 20]); // 0,64 s de parole
        probs.extend(vec![0.0; 25]); // 0,8 s de silence ⇒ fin
        let ev = passer(&mut d, &probs);
        assert_eq!(ev.len(), 2, "{ev:?}");
        assert_eq!(ev[0], Decoupage::Start);
        match &ev[1] {
            // 10 border windows before (out of 12 of silence) + 20 of speech + 8 of silence kept.
            Decoupage::Phrase(a) => assert_eq!(a.len(), (10 + 20 + 8) * WINDOW),
            other => panic!("{other:?}"),
        }
        assert!(!d.en_speech());
    }

    #[test]
    fn short_hesitation_does_not_cut_the_sentence() {
        let mut d = Split::default();
        let mut probs = vec![0.9; 10];
        probs.extend(vec![0.0; 10]); // 0.32 s: hesitation
        probs.extend(vec![0.9; 10]);
        let ev = passer(&mut d, &probs);
        assert_eq!(ev, vec![Decoupage::Start], "no end during the hesitation");
        assert!(matches!(d.finish(), Some(Decoupage::Phrase(_))));
    }

    #[test]
    fn too_short_click_is_forgotten_and_hysteresis_holds() {
        let mut d = Split::default();
        let mut probs = vec![0.9; 3]; // 96 ms < 0,25 s
        probs.extend(vec![0.0; 25]); // 0,8 s de silence ⇒ fin
        assert_eq!(passer(&mut d, &probs), vec![Decoupage::Start, Decoupage::Forgotten]);
        // Between the exit threshold and the entry threshold: speech CONTINUES (no silence counted).
        let mut d = Split::default();
        let mut probs = vec![0.9; 10];
        probs.extend(vec![0.4; 40]);
        assert_eq!(passer(&mut d, &probs), vec![Decoupage::Start]);
    }

    #[test]
    fn endless_speech_is_cut_at_twenty_seconds() {
        let mut d = Split::default();
        let ev = passer(&mut d, &vec![0.9; 700]); // 22,4 s
        assert_eq!(ev.iter().filter(|e| matches!(e, Decoupage::Phrase(_))).count(), 1);
        if let Some(Decoupage::Phrase(a)) = ev.iter().find(|e| matches!(e, Decoupage::Phrase(_))) {
            assert!(a.len() as f32 <= SPEECH_MAX_S * 16_000.0 + WINDOW as f32);
        }
    }
}
