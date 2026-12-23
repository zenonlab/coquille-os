//! Pure decisions of the dictation and of the live captions: typing, silence, sessions, text shown.
use super::*;

/// Next gesture of the typing (ONE process at a time: wtype OR hyprctl eval).
/// 🛑 Esc is REMOVED while wtype types, then set again. Reason measured on 29/11 (busctl monitor): wtype sets its
/// own virtual keyboard whose 1st key has evdev code 1; Hyprland translates the shortcuts through the layout of the
/// main keyboard (wiki « Keyboard layouts »: 1st layout, unless `resolve_binds_by_sym`), so code 1 = Escape:
/// the 1st typed letter TRIGGERED `dictee arret` (dictation cut after the 1st sentence, 1st letter eaten: « nsuite »).
/// ⚠️ DO NOT set `resolve_binds_by_sym` instead: global, it changes ALL shortcuts to AZERTY.
/// Declared cost: a real Esc during the milliseconds of typing is lost.
#[derive(Debug, PartialEq, Clone, Copy)]
pub(super) enum Typing {
    Nothing,
    Set,
    Remove,
    TypeText,
}

/// PURE: `busy` = a typing process runs (its order is guaranteed by its end); `set` = Esc set.
pub(super) fn typing_next(busy: bool, file_empty: bool, set: bool, listening: bool) -> Typing {
    if busy {
        Typing::Nothing
    } else if set && (!file_empty || !listening) {
        Typing::Remove
    } else if !file_empty {
        Typing::TypeText
    } else if listening && !set {
        Typing::Set
    } else {
        Typing::Nothing
    }
}
/// `Ouvrir` argument that STOPS (Esc); any other argument TOGGLES (Super+H).
pub const STOP: &str = "arret";

pub fn spec() -> SpecSurface {
    let mut s = SpecSurface::new("coquille-dictee", SurfaceLayer::Superposition, Anchor::BOTTOM, WIDTH, HEIGHT);
    s.margins = [0, 0, MARGIN_BOTTOM, 0];
    s
}

/// Caption bar geometry: SAME values as ui.slint (`Captions`).
pub const CAPTION_WIDTH: u32 = 720;
pub const CAPTION_HEIGHT: u32 = 72;
/// Characters kept on the bar (two lines of 18 px text in 720 px): the oldest WORDS leave first.
pub const CAPTION_MAX: usize = 140;
/// Name of the caption bar (layer namespace, AT-SPI window name read by route 87).
pub const CAPTIONS_NAME: &str = "coquille-sous-titres";

/// Caption bar: bottom centre, at the pill's place (never both at once: one session at a time), OPAQUE, never
/// the keyboard (the user keeps typing in their window).
pub fn captions_spec() -> SpecSurface {
    let mut s = SpecSurface::new(CAPTIONS_NAME, SurfaceLayer::Superposition, Anchor::BOTTOM, CAPTION_WIDTH, CAPTION_HEIGHT);
    s.margins = [0, 0, MARGIN_BOTTOM, 0];
    s
}

/// What the running (or last) session of the engine serves.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Use {
    /// Super+H: microphone, sentences TYPED into the active window.
    Dictation,
    /// Live captions: sound output, sentences SHOWN on the caption bar.
    Captions,
}

/// Decision on a captions switch gesture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum CaptionsStep {
    Start,
    Stop,
    Nothing,
}

/// PURE: switch read `wanted`, engine `idle`, `captioning` = a captions session listens. A DICTATION in progress is
/// never cut by the switch: the captions start after it (`after_session`).
pub(super) fn captions_step(wanted: bool, idle: bool, captioning: bool) -> CaptionsStep {
    if wanted && idle {
        CaptionsStep::Start
    } else if !wanted && captioning {
        CaptionsStep::Stop
    } else {
        CaptionsStep::Nothing
    }
}

/// What the silence timer does (10 s without speech, or the end of an error display).
#[derive(Debug, PartialEq)]
pub(super) enum OnSilence {
    /// Dictation listening: stop it.
    Stop,
    /// Nothing running: the error display ends, pill and bar leave.
    HideAll,
    /// Captions restarted after an error: the error pill leaves, the caption bar stays.
    DropPill,
    Nothing,
}

/// PURE (tested: `silence_decides_each_case`; mutation of 10/12 was BLIND on the captions branch).
pub(super) fn on_silence(listening: bool, idle: bool, dictating: bool) -> OnSilence {
    if listening && dictating {
        OnSilence::Stop
    } else if idle {
        OnSilence::HideAll
    } else if listening {
        OnSilence::DropPill
    } else {
        OnSilence::Nothing
    }
}

/// PURE: the silence decision read from the piece's OWN state (11/12/2026: the inline `state == Listening`
/// mutated to `!=` was seen by no route; a test now holds the wiring, not only `on_silence`).
pub(super) fn silence_action(state: &State, using: &Use) -> OnSilence {
    on_silence(*state == State::Listening, *state == State::Idle, *using == Use::Dictation)
}

/// PURE: what starts when a session ended. `restart` = Super+H pressed meanwhile (dictation first, always);
/// `captions` = switch on AND no failure of the captions since the last switch gesture (never a restart loop).
pub(super) fn after_session(restart: bool, captions: bool) -> Option<Use> {
    if restart {
        Some(Use::Dictation)
    } else if captions {
        Some(Use::Captions)
    } else {
        None
    }
}

/// PURE: text of the bar once sentence `new` is recognised: the words of `previous` then of `new`, the OLDEST words
/// dropped until it fits `max` characters (a single longer word keeps its end). O(words) of the two texts, both
/// bounded (`previous` ≤ `max`).
pub fn caption_text(previous: &str, new: &str, max: usize) -> String {
    let words: Vec<&str> = previous.split_whitespace().chain(new.split_whitespace()).collect();
    let mut kept: Vec<&str> = Vec::new();
    let mut length = 0;
    for w in words.iter().rev() {
        let l = w.chars().count() + usize::from(!kept.is_empty());
        if length + l > max {
            break;
        }
        length += l;
        kept.push(w);
    }
    if kept.is_empty() {
        let Some(w) = words.last() else { return String::new() };
        let n = w.chars().count();
        return w.chars().skip(n.saturating_sub(max)).collect();
    }
    kept.reverse();
    kept.join(" ")
}

/// PURE: text of the bar before the first sentence (model loading, then listening).
pub fn captions_waiting(ready: bool) -> &'static str {
    if ready { tr!("Live captions: waiting for sound…") } else { tr!("Live captions: loading…") }
}

/// PURE: sentence shown when the sound cannot be captured (`pipewire` = the connection itself failed).
pub(super) fn phrase_unreachable(using: Use, pipewire: bool) -> &'static str {
    match (using, pipewire) {
        (Use::Dictation, true) => tr!("Microphone unreachable (PipeWire)"),
        (Use::Dictation, false) => tr!("Microphone unreachable"),
        (Use::Captions, true) => tr!("Sound output unreachable (PipeWire)"),
        (Use::Captions, false) => tr!("Sound output unreachable"),
    }
}

/// PURE: shown level (0..1) of a piece of audio: RMS in dBFS brought from [-50, -10] to [0, 1] (nekora-voix).
pub fn level_affiche(sound: &[f32]) -> f32 {
    if sound.is_empty() {
        return 0.0;
    }
    let rms = (sound.iter().map(|x| x * x).sum::<f32>() / sound.len() as f32).sqrt();
    let db = 20.0 * rms.max(1e-9).log10();
    ((db + 50.0) / 40.0).clamp(0.0, 1.0)
}
