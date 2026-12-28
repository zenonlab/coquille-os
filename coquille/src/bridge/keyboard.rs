//! Keyboard: xkb keymap (the SYSTEM's C library libxkbcommon, declared by hand) + translation to Slint.
//!
//! 🛑 Why not the `xkbcommon` crate (nor SCTK's `xkbcommon` feature): rule « a feature adds no
//! library » (operator, 21/11/2026). libxkbcommon is already installed (Hyprland depends on it);
//! only 8 of its functions are called, all below.
//! ⚠️ Wayland key code = evdev code; xkb expects evdev + 8 (specification of the wl_keyboard protocol).

use std::ffi::{CString, c_char, c_int, c_void};
use std::os::fd::{AsRawFd, OwnedFd};
use std::sync::atomic::{AtomicU32, Ordering};

use slint::platform::Key;

use coquille_bus::hypr::shortcuts::{KeyName, Names};

#[repr(C)]
struct XkbContext(c_void);
#[repr(C)]
struct XkbKeymap(c_void);
#[repr(C)]
struct XkbState(c_void);

#[link(name = "xkbcommon")]
unsafe extern "C" {
    fn xkb_context_new(flags: c_int) -> *mut XkbContext;
    fn xkb_context_unref(ctx: *mut XkbContext);
    fn xkb_keymap_new_from_string(ctx: *mut XkbContext, s: *const c_char, format: c_int, flags: c_int) -> *mut XkbKeymap;
    fn xkb_keymap_new_from_names(ctx: *mut XkbContext, names: *const RuleNames, flags: c_int) -> *mut XkbKeymap;
    fn xkb_keymap_unref(k: *mut XkbKeymap);
    fn xkb_keymap_key_repeats(k: *mut XkbKeymap, key: u32) -> c_int;
    fn xkb_state_new(k: *mut XkbKeymap) -> *mut XkbState;
    fn xkb_state_unref(s: *mut XkbState);
    fn xkb_state_update_mask(s: *mut XkbState, dep: u32, lat: u32, lock: u32, dl: u32, ll: u32, lkl: u32) -> c_int;
    fn xkb_state_key_get_one_sym(s: *mut XkbState, key: u32) -> u32;
    fn xkb_keysym_get_name(sym: u32, buf: *mut c_char, size: usize) -> c_int;
    fn xkb_keysym_to_utf8(sym: u32, buf: *mut c_char, size: usize) -> c_int;
    fn xkb_state_key_get_utf8(s: *mut XkbState, key: u32, buf: *mut c_char, size: usize) -> c_int;
}

/// Current keymap (received from the compositor) + state of the modifiers.
pub struct PlanKeyboard {
    ctx: *mut XkbContext,
    plan: *mut XkbKeymap,
    state: *mut XkbState,
}

/// `struct xkb_rule_names` (xkbcommon.h); null = the library's default.
#[repr(C)]
struct RuleNames {
    rules: *const c_char,
    model: *const c_char,
    layout: *const c_char,
    variant: *const c_char,
    options: *const c_char,
}

/// Keyboard the system's own data describe; `None` = it does not know this layout.
fn plan_of(layout: &str, variant: &str) -> Option<PlanKeyboard> {
    let (l, v) = (CString::new(layout).ok()?, CString::new(variant).ok()?);
    let none = std::ptr::null();
    let names = RuleNames { rules: none, model: none, layout: l.as_ptr(), variant: v.as_ptr(), options: none };
    // SAFETY: the strings outlive the call; the plan owns the three objects and gives them back on drop.
    unsafe {
        let ctx = xkb_context_new(0);
        if ctx.is_null() {
            return None;
        }
        let plan = xkb_keymap_new_from_names(ctx, &names, 0);
        if plan.is_null() {
            xkb_context_unref(ctx);
            return None;
        }
        Some(PlanKeyboard { ctx, plan, state: xkb_state_new(plan) })
    }
}

/// evdev codes of a keyboard's keys.
const KEYS: std::ops::Range<u32> = 1..248;

/// Does this layout type a Latin « a », without a modifier? `None` = the system does not know the layout.
pub fn types_latin(layout: &str, variant: &str) -> Option<bool> {
    let plan = plan_of(layout, variant)?;
    Some(KEYS.into_iter().any(|evdev| plan.key(evdev).0 == u32::from('a')))
}

/// What each key of this layout types without a modifier, by its XKB code (shortcuts: `code:11` ⇒ « É » in French).
/// Layout unknown to the system ⇒ empty.
pub fn names(layout: &str, variant: &str) -> Names {
    let Some(plan) = plan_of(layout, variant) else { return Names::new() };
    KEYS.filter_map(|evdev| {
        let sym = plan.key(evdev).0;
        let text = |f: unsafe extern "C" fn(u32, *mut c_char, usize) -> c_int| {
            let mut b = [0 as c_char; 64];
            // SAFETY: both functions write at most `b.len()` bytes, final NUL included.
            let n = unsafe { f(sym, b.as_mut_ptr(), b.len()) };
            let bytes: Vec<u8> = b.iter().take(usize::try_from(n).unwrap_or(0)).map(|c| *c as u8).take_while(|c| *c != 0).collect();
            String::from_utf8(bytes).unwrap_or_default()
        };
        let label: String = text(xkb_keysym_to_utf8).chars().filter(|c| !c.is_control()).flat_map(char::to_uppercase).collect();
        (sym != 0).then(|| (evdev + 8, KeyName { name: text(xkb_keysym_get_name), label }))
    })
    .collect()
}

/// XKB code of the last key pressed in our windows: Slint only passes the TEXT of a key on; a shortcut needs its place.
static LAST_KEY: AtomicU32 = AtomicU32::new(0);

pub fn note_key(evdev: u32) {
    LAST_KEY.store(evdev + 8, Ordering::Relaxed);
}

/// To read in the callback of the key itself (same thread, same call).
pub fn last_key() -> u32 {
    LAST_KEY.load(Ordering::Relaxed)
}

/// XKB codes of the keys 1 to 9 of the top row, on every keyboard (evdev 2 to 10, + 8).
const DIGITS: std::ops::RangeInclusive<u32> = 10..=18;

/// Digit a key means where a digit CHOOSES: the digit it types (keypad, Shift in French), otherwise its PLACE in the
/// top row. 🛑 Never the typed text alone: a French keyboard types « ' » on the key marked 4 (paid on 28/12/2026).
/// With Shift the place says nothing: German Shift+7 types « / », which changes the mode of the launcher.
fn digit_of(text: &str, code: u32, shift: bool) -> Option<u8> {
    match text.as_bytes() {
        [c @ b'1'..=b'9'] => Some(c - b'0'),
        _ if !shift && DIGITS.contains(&code) => u8::try_from(code - DIGITS.start() + 1).ok(),
        _ => None,
    }
}

/// `digit-of` of a window: digit of the key being handled, 0 = none. To read in the callback of the key itself.
pub fn digit_key(text: &str, shift: bool) -> i32 {
    digit_of(text, last_key(), shift).map_or(0, i32::from)
}

impl PlanKeyboard {
    /// Reads the keymap sent by `wl_keyboard.keymap` (text format v1, read-only fd, size with the final NUL).
    pub fn from_fd(fd: OwnedFd, size: u32) -> Result<Self, String> {
        let size = size as usize;
        // SAFETY: read-only mapping of an fd given by the compositor, unmapped before leaving.
        let p = unsafe { libc::mmap(std::ptr::null_mut(), size, libc::PROT_READ, libc::MAP_PRIVATE, fd.as_raw_fd(), 0) };
        if p == libc::MAP_FAILED {
            return Err("keymap: mmap refused".into());
        }
        let result = unsafe {
            let ctx = xkb_context_new(0);
            if ctx.is_null() {
                libc::munmap(p, size);
                return Err("xkb_context_new failed".into());
            }
            // Format 1 = XKB_KEYMAP_FORMAT_TEXT_V1; the string is NUL-terminated (guaranteed by the protocol).
            let plan = xkb_keymap_new_from_string(ctx, p as *const c_char, 1, 0);
            if plan.is_null() {
                xkb_context_unref(ctx);
                Err("keymap unreadable".to_string())
            } else {
                let state = xkb_state_new(plan);
                Ok(PlanKeyboard { ctx, plan, state })
            }
        };
        unsafe { libc::munmap(p, size) };
        result
    }

    pub fn modifiers(&mut self, pressed: u32, locked_temp: u32, locked: u32, group: u32) {
        unsafe { xkb_state_update_mask(self.state, pressed, locked_temp, locked, 0, 0, group) };
    }

    /// (xkb symbol, UTF-8 text) of an evdev key.
    pub fn key(&self, evdev: u32) -> (u32, String) {
        let code = evdev + 8;
        let sym = unsafe { xkb_state_key_get_one_sym(self.state, code) };
        let mut buffer = [0 as c_char; 64];
        let n = unsafe { xkb_state_key_get_utf8(self.state, code, buffer.as_mut_ptr(), buffer.len()) };
        let text = if n > 0 && (n as usize) < buffer.len() {
            let bytes: Vec<u8> = buffer[..n as usize].iter().map(|&c| c as u8).collect();
            String::from_utf8(bytes).unwrap_or_default()
        } else {
            String::new()
        };
        (sym, text)
    }

    pub fn se_repeated(&self, evdev: u32) -> bool {
        unsafe { xkb_keymap_key_repeats(self.plan, evdev + 8) != 0 }
    }
}

impl Drop for PlanKeyboard {
    fn drop(&mut self) {
        unsafe {
            xkb_state_unref(self.state);
            xkb_keymap_unref(self.plan);
            xkb_context_unref(self.ctx);
        }
    }
}

/// Text to give Slint for a key: special key (Slint's private code) or typed text.
/// PURE function (tested): xkb symbols taken from xkbcommon-keysyms.h.
pub fn text_slint(sym: u32, text: &str) -> Option<String> {
    let k = match sym {
        0xff08 => Key::Backspace,
        0xff09 => Key::Tab,
        0xfe20 => Key::Backtab,
        0xff0d | 0xff8d => Key::Return,
        0xff1b => Key::Escape,
        0xffff | 0xff9f => Key::Delete,
        0xff50 | 0xff95 => Key::Home,
        0xff57 | 0xff9c => Key::End,
        0xff51 | 0xff96 => Key::LeftArrow,
        0xff52 | 0xff97 => Key::UpArrow,
        0xff53 | 0xff98 => Key::RightArrow,
        0xff54 | 0xff99 => Key::DownArrow,
        0xff55 | 0xff9a => Key::PageUp,
        0xff56 | 0xff9b => Key::PageDown,
        0xff63 => Key::Insert,
        0xffe1 => Key::Shift,
        0xffe2 => Key::ShiftR,
        0xffe3 => Key::Control,
        0xffe4 => Key::ControlR,
        0xffe9 => Key::Alt,
        0xffea | 0xfe03 => Key::AltGr,
        0xffeb => Key::Meta,
        0xffec => Key::MetaR,
        // F1 to F12 (XK_F1 = 0xffbe … XK_F12 = 0xffc9) and Print Screen (XK_Print ⇒ SysReq, Slint's « PrintScreen »):
        // typing a shortcut in Settings > Keyboard (OS gap 6/21).
        0xffbe..=0xffc9 => return Some(char::from_u32(0xF704 + (sym - 0xffbe)).map(String::from).unwrap_or_default()),
        0xff61 => Key::SysReq,
        _ => {
            // Ctrl+letter: xkb gives a control character (U+0003 for Ctrl+C); Slint expects the letter, it tracks
            // Control itself (key received earlier). Printable Latin symbol ⇒ the letter; otherwise the printable text.
            if !text.is_empty() && !text.chars().any(|c| c.is_control()) {
                return Some(text.to_string());
            }
            return if (0x20..=0x7e).contains(&sym) { Some(char::from(sym as u8).to_string()) } else { None };
        }
    };
    Some(char::from(k).to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Asked to the system's own XKB data: a Russian keyboard types no password, the French and BEPO ones do.
    #[test]
    fn a_layout_without_latin_letters_is_told_apart() {
        assert_eq!((types_latin("fr", ""), types_latin("fr", "bepo"), types_latin("us", "dvorak")), (Some(true), Some(true), Some(true)));
        assert_eq!((types_latin("ru", ""), types_latin("gr", "")), (Some(false), Some(false)));
        assert_eq!((types_latin("no-such-layout", ""), types_latin("f\0r", "")), (None, None));
    }

    /// Asked to the system's own XKB data: the keys of an AZERTY keyboard, by their place.
    #[test]
    fn keys_named_by_their_place() {
        let fr = names("fr", "");
        let k = |c: u32| fr.get(&c).map(|k| (k.name.as_str(), k.label.as_str()));
        assert_eq!((k(10), k(11), k(15)), (Some(("ampersand", "&")), Some(("eacute", "É")), Some(("minus", "-"))));
        assert_eq!((k(59), k(24), k(36)), (Some(("semicolon", ";")), Some(("a", "A")), Some(("Return", ""))));
        assert_eq!(names("us", "").get(&11).map(|k| k.label.clone()), Some("2".into()));
        assert!(names("no-such-layout", "").is_empty());
        note_key(3);
        assert_eq!(last_key(), 11);
    }

    /// The nine digit keys choose by their place on a French keyboard, whose top row types « &é"'(-è_ç ».
    #[test]
    fn digits_choose_by_their_place_on_every_layout() {
        for (layout, variant) in [("fr", ""), ("fr", "bepo"), ("us", ""), ("de", ""), ("cz", "")] {
            let plan = plan_of(layout, variant).unwrap();
            let read: Vec<_> = (2..=10).map(|evdev| digit_of(&plan.key(evdev).1, evdev + 8, false)).collect();
            assert_eq!(read, (1..=9).map(Some).collect::<Vec<_>>(), "{layout} {variant}");
        }
        assert_eq!(plan_of("fr", "").unwrap().key(5).1, "'", "the key marked 4 types no digit in French");
        assert_eq!(digit_of("4", 83, false), Some(4), "keypad");
        assert_eq!(digit_of("4", 13, true), Some(4), "Shift in French");
        assert_eq!(digit_of("/", 16, true), None, "German Shift+7 stays a slash");
        assert_eq!((digit_of("à", 19, false), digit_of("0", 19, false), digit_of("=", 9, false)), (None, None, None));
        assert_eq!((digit_of("12", 40, false), digit_of("", 40, false)), (None, None));
    }

    #[test]
    fn special_keys_and_text() {
        assert_eq!(text_slint(0xff0d, "\r"), Some(char::from(Key::Return).to_string()));
        assert_eq!(text_slint(0xff1b, "\u{1b}"), Some(char::from(Key::Escape).to_string()));
        assert_eq!(text_slint(0xffbe, ""), Some(char::from(Key::F1).to_string()));
        assert_eq!(text_slint(0xffc9, ""), Some(char::from(Key::F12).to_string()));
        assert_eq!(text_slint(0xff61, ""), Some(char::from(Key::SysReq).to_string()));
        assert_eq!(text_slint(0x61, "a"), Some("a".into()));
        assert_eq!(text_slint(0xe9, "é"), Some("é".into()));
        // Ctrl+C: xkb gives U+0003, Slint receives « c » (it tracks Control itself).
        assert_eq!(text_slint(0x63, "\u{3}"), Some("c".into()));
        assert_eq!(text_slint(0x0, ""), None);
    }
}
