//! CORE — APPLICATIONS: `.desktop` files (freedesktop « Desktop Entry » specification 1.5). ONE SINGLE reading
//! for the whole shell (merge of 28/11: the dock and the launcher each had their own, which diverged). Readers:
//! `lanceur` (list of applications: `visible` only, sorted) and `dock` (`Index`: window class ⇒ application, ALL).
//! `parse` and `exec_argv` are PURE (tested); `charger` reads the XDG folders.
//! 🛑 NEVER rewrite a 2nd `.desktop` reader in a piece: a rule added here counts for both.
//!
//! Rules of the specification taken over (one line = one behaviour, each tested):
//! - only the `[Desktop Entry]` section counts; `Type=Application` mandatory; `Hidden=true`, `Exec` absent or
//!   malformed ⇒ left out for ALL;
//! - `NoDisplay=true`, `OnlyShowIn` / `NotShowIn` (compared to `XDG_CURRENT_DESKTOP`), `TryExec` absent from the PATH, empty name
//!   ⇒ `visible = false`: absent from the LAUNCHER, but KEPT for the dock (the window of such an application keeps its icon);
//! - `Categories` contains `Settings` (freedesktop MAIN category of the setting tools) ⇒ `setting = true`:
//!   absent from the LAUNCHER (`inside_the_launcher`), the shell's Settings cover them (30/11, capture: « Qt6
//!   Settings », the CUPS web interface, « Thunar Preferences » among the applications); kept for the dock and for
//!   Settings > Applications (uninstallable). Only the shell's entry (`coquille-*`) stays;
//! - localised keys `Name[fr_FR]` > `Name[fr]` > `Name`;
//! - `Exec`: quotes and escapes, codes `%f %F %u %U %i %c %k...` removed, `%%` ⇒ `%`;
//! - `StartupWMClass` read (the dock attaches a window to its application);
//! - identifier = relative path with `/` ⇒ `-`, WITH `.desktop` (key of the launcher's counters: DO NOT change);
//!   `key()` = WITHOUT `.desktop` (key of the dock's pinned items: DO NOT change); the FIRST folder that holds it wins (XDG_DATA_HOME before
//!   XDG_DATA_DIRS: a user's `.desktop` masks the system's, like wofi).
//! - `Terminal=true` ⇒ started in foot (`foot -e terminal-garde.sh lancer ...`). `Actions` ignored (`no_actions=true` in wofi.config).
//! HOUSE rule (beyond the specification, 28/11/2026): `hide_variants` — a TECHNICAL entry or a duplicate
//!   of the same application (same icon, same program or a program that EXTENDS its name: « Foot Server » = `foot
//!   --server`, « Foot Client » = `footclient`, « Bulk Rename » = `thunar --bulk-rename`) is not shown in the
//!   launcher when the MAIN entry (program alone, without option) is visible. General rule, never a list of
//!   names: a future application of the same kind is covered. The dock keeps everything (a window keeps its icon).
//!   Same icon but ANOTHER program (23/12/2026): hidden when it carries the main entry's whole name plus a word and
//!   does nothing more (no `Categories` of its own): « KDE Connect Indicator » goes, « KDE Connect SMS » (messaging) stays.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct App {
    pub id: String,
    pub name: String,
    pub generic: String,
    pub comment: String,
    pub words: Vec<String>,
    pub argv: Vec<String>,
    pub terminal: bool,
    pub icon: String,
    /// `StartupWMClass` (class of the window when it differs from the identifier).
    pub class_wm: Option<String>,
    /// Shown in the launcher (see the rules at the top). False ⇒ known to the dock only.
    pub visible: bool,
    /// Made for THIS desktop (`OnlyShowIn`/`NotShowIn`/`TryExec`), regardless of `NoDisplay`: it is the rule of
    /// XDG autostart (an autostart entry often carries `NoDisplay=true` and starts anyway).
    pub for_ce_desktop: bool,
    /// Opened file types (`MimeType`): candidates of the default applications (Settings > Applications).
    pub types: Vec<String>,
    /// Setting tool (`Categories` contains `Settings`): never in the launcher, except the shell (see the header).
    pub setting: bool,
    /// Every `Categories` entry: a variant that does something of its own has one more (`hide_variants`).
    pub categories: Vec<String>,
}

impl App {
    /// Identifier without `.desktop` (`org.gnome.Magnifier`): key of the dock (pinned items, window classes).
    pub fn key(&self) -> &str {
        self.id.strip_suffix(".desktop").unwrap_or(&self.id)
    }
}

/// Languages tried for the localised keys, from the most precise to the widest (`fr_FR.UTF-8` ⇒ `fr_FR`, `fr`).
/// 🛑 No locale (empty, `C`, `POSIX`) ⇒ NO language: the unlocalised `Name` serves (Desktop Entry spec, « Localized
/// values for keys »), the OS's default language is English. Never a fixed language here (French was forced until 05/12).
pub fn languages(locale: &str) -> Vec<String> {
    let base = locale.split(['.', '@']).next().unwrap_or("");
    let mut v = Vec::new();
    if !base.is_empty() && base != "C" && base != "POSIX" {
        v.push(base.to_string());
        if let Some((l, _)) = base.split_once('_') {
            v.push(l.to_string());
        }
    }
    v
}

/// Escapes of a string-type value (`\s \n \t \r \\`).
fn unescape(v: &str) -> String {
    let mut r = String::with_capacity(v.len());
    let mut it = v.chars();
    while let Some(c) = it.next() {
        if c == '\\' {
            match it.next() {
                Some('s') => r.push(' '),
                Some('n') => r.push('\n'),
                Some('t') => r.push('\t'),
                Some('r') => r.push('\r'),
                Some('\\') => r.push('\\'),
                Some(';') => r.push(';'),
                Some(x) => {
                    r.push('\\');
                    r.push(x);
                }
                None => r.push('\\'),
            }
        } else {
            r.push(c);
        }
    }
    r
}

/// Liste `a;b;c;` (dernier `;` facultatif).
fn list(v: &str) -> Vec<String> {
    v.split(';').map(str::trim).filter(|s| !s.is_empty()).map(String::from).collect()
}

/// `Exec` ⇒ argv: arguments separated by spaces, double quotes with `\" \` \$ \\`; field codes removed.
/// `None` = malformed line (unclosed quote): the application is left out rather than started wrongly.
pub fn exec_argv(exec: &str, name: &str) -> Option<Vec<String>> {
    let mut args: Vec<String> = Vec::new();
    let mut current = String::new();
    let mut inside_word = false;
    let mut it = exec.chars().peekable();
    while let Some(c) = it.next() {
        match c {
            '"' => {
                inside_word = true;
                loop {
                    match it.next()? {
                        '"' => break,
                        '\\' => match it.next()? {
                            x @ ('"' | '`' | '$' | '\\') => current.push(x),
                            x => {
                                current.push('\\');
                                current.push(x);
                            }
                        },
                        x => current.push(x),
                    }
                }
            }
            ' ' | '\t' => {
                if inside_word {
                    args.push(std::mem::take(&mut current));
                    inside_word = false;
                }
            }
            _ => {
                inside_word = true;
                current.push(c);
            }
        }
    }
    if inside_word {
        args.push(current);
    }
    let mut r = Vec::new();
    for a in args {
        // Argument that is only a file/URL code: removed whole (no file is passed at start).
        if matches!(a.as_str(), "%f" | "%F" | "%u" | "%U" | "%i" | "%k" | "%d" | "%D" | "%n" | "%N" | "%v" | "%m") {
            continue;
        }
        let mut s = String::new();
        let mut ch = a.chars();
        while let Some(c) = ch.next() {
            if c == '%' {
                match ch.next() {
                    Some('%') => s.push('%'),
                    Some('c') => s.push_str(name),
                    Some(_) | None => {}
                }
            } else {
                s.push(c);
            }
        }
        if !s.is_empty() {
            r.push(s);
        }
    }
    if r.is_empty() { None } else { Some(r) }
}

/// Analysis context (read once per opening): languages, current desktop, presence of a program (`TryExec`).
pub struct Frame<'a> {
    pub languages: &'a [String],
    pub desktops: &'a [String],
    pub exists: &'a dyn Fn(&str) -> bool,
}

/// Analyses the text of a `.desktop`. `None` = not a startable application; `visible` = to show in the launcher.
pub fn parse(id: &str, text: &str, frame: &Frame) -> Option<App> {
    let mut inside = false;
    // (key, language, value): we choose after complete reading (the order of the lines is free).
    let mut keys: Vec<(String, Option<String>, String)> = Vec::new();
    for l in text.lines() {
        let l = l.trim_end_matches('\r');
        let t = l.trim_start();
        if t.starts_with('#') || t.is_empty() {
            continue;
        }
        if t.starts_with('[') {
            inside = t.trim_end() == "[Desktop Entry]";
            continue;
        }
        if !inside {
            continue;
        }
        let Some((k, v)) = l.split_once('=') else { continue };
        let (k, v) = (k.trim(), v.trim());
        let (key, language) = match k.split_once('[') {
            Some((c, rest)) => (c.to_string(), Some(rest.trim_end_matches(']').to_string())),
            None => (k.to_string(), None),
        };
        keys.push((key, language, v.to_string()));
    }
    let raw = |c: &str| keys.iter().find(|(k, l, _)| k == c && l.is_none()).map(|(_, _, v)| v.as_str());
    let local = |c: &str| -> Option<String> {
        for lg in frame.languages {
            if let Some((_, _, v)) = keys.iter().find(|(k, l, _)| k == c && l.as_deref() == Some(lg.as_str())) {
                return Some(unescape(v));
            }
        }
        raw(c).map(unescape)
    };
    let real = |c: &str| raw(c).is_some_and(|v| v.eq_ignore_ascii_case("true"));
    if raw("Type") != Some("Application") || real("Hidden") {
        return None;
    }
    let desktop = |l: &str| list(l).iter().any(|b| frame.desktops.iter().any(|x| x.eq_ignore_ascii_case(b)));
    let only_ok = raw("OnlyShowIn").is_none_or(desktop);
    let step_ok = !raw("NotShowIn").is_some_and(desktop);
    let trial_ok = raw("TryExec").is_none_or(|t| (frame.exists)(&unescape(t)));
    let name = local("Name").unwrap_or_default();
    let argv = exec_argv(&unescape(raw("Exec")?), &name)?;
    let categories = raw("Categories").map(list).unwrap_or_default();
    Some(App {
        id: id.to_string(),
        generic: local("GenericName").unwrap_or_default(),
        comment: local("Comment").unwrap_or_default(),
        words: local("Keywords").map(|k| list(&k)).unwrap_or_default(),
        terminal: real("Terminal"),
        icon: raw("Icon").map(unescape).unwrap_or_default(),
        class_wm: raw("StartupWMClass").map(unescape).filter(|c| !c.is_empty()),
        visible: !real("NoDisplay") && only_ok && step_ok && trial_ok && !name.is_empty(),
        for_ce_desktop: only_ok && step_ok && trial_ok,
        types: raw("MimeType").map(list).unwrap_or_default(),
        setting: categories.iter().any(|x| x == "Settings"),
        categories,
        argv,
        name,
    })
}

/// Value of a boolean of the `[Desktop Entry]` group (`None` = absent). PURE.
pub fn boolean(text: &str, key: &str) -> Option<bool> {
    let mut inside = false;
    for l in text.lines() {
        let t = l.trim();
        if t.starts_with('[') {
            inside = t == "[Desktop Entry]";
        } else if inside && let Some((k, v)) = t.split_once('=') && k.trim() == key {
            return Some(v.trim().eq_ignore_ascii_case("true"));
        }
    }
    None
}

/// XDG autostart (dashboard › Startup): the same text, `Hidden` and `X-GNOME-Autostart-enabled` removed from `[Desktop Entry]`, then `Hidden=true` added
/// right after the header if `active` is false. The rest is kept byte for byte (translations, actions). PURE.
pub fn toggle_startup(text: &str, active: bool) -> String {
    let mut r = String::with_capacity(text.len() + 16);
    let mut inside = false;
    for l in text.lines() {
        let t = l.trim();
        if t.starts_with('[') {
            inside = t == "[Desktop Entry]";
            r.push_str(l);
            r.push('\n');
            if inside && !active {
                r.push_str("Hidden=true\n");
            }
            continue;
        }
        if inside && let Some((k, _)) = t.split_once('=') && matches!(k.trim(), "Hidden" | "X-GNOME-Autostart-enabled") {
            continue;
        }
        r.push_str(l);
        r.push('\n');
    }
    r
}

/// The only way to run a program in a terminal: it outlives a crash of the desktop (coquille/reprise.sh). Guard 240.
const TERMINAL: [&str; 4] = ["foot", "-e", "/usr/lib/coquille/terminal-garde.sh", "lancer"];

/// Command really started (terminal ⇒ in foot).
pub fn command(a: &App) -> Vec<String> {
    if a.terminal {
        TERMINAL.map(String::from).into_iter().chain(a.argv.iter().cloned()).collect()
    } else {
        a.argv.clone()
    }
}

/// `applications` folders in XDG priority order.
pub fn folders() -> Vec<PathBuf> {
    coquille_xdg::data().into_iter().chain(coquille_xdg::data_system()).map(|d| d.join("applications")).collect()
}

/// Program present in the PATH (or executable absolute path): for `TryExec`.
pub fn inside_the_path(p: &str) -> bool {
    use std::os::unix::fs::PermissionsExt;
    let ok = |c: &Path| c.metadata().is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0);
    if p.contains('/') {
        return ok(Path::new(p));
    }
    std::env::var_os("PATH").is_some_and(|path| std::env::split_paths(&path).any(|d| ok(&d.join(p))))
}

/// 🛑 Bounded depth of the subfolders (`applications/kde4/...`): a looping symbolic link never freezes.
const DEPTH_MAX: usize = 4;
/// Cap of files read per opening (a system has a few hundred).
pub const CAP_FILES: usize = 5000;

fn walk(root: &Path, d: &Path, depth: usize, output: &mut Vec<(String, PathBuf)>) {
    let Ok(reading) = std::fs::read_dir(d) else { return };
    for e in reading.flatten() {
        if output.len() >= CAP_FILES {
            return;
        }
        let p = e.path();
        if p.is_dir() {
            if depth < DEPTH_MAX {
                walk(root, &p, depth + 1, output);
            }
        } else if p.extension().is_some_and(|x| x == "desktop")
            && let Ok(rel) = p.strip_prefix(root)
        {
            output.push((rel.to_string_lossy().replace('/', "-"), p));
        }
    }
}

/// ALL the startable applications (visible or not), in the XDG order of the folders. The launcher filters `visible` and
/// sorts; the dock indexes them all. Cost O(files), capped by `CAP_FILES`, never in a loop.
/// Languages (of the locale) and current desktops (`XDG_CURRENT_DESKTOP`): the context of a `Frame`, SINGLE SOURCE
/// (launcher, dock, the dashboard's autostart).
pub fn languages_and_desktops() -> (Vec<String>, Vec<String>) {
    let locale = ["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|v| std::env::var(v).ok().filter(|s| !s.is_empty())).unwrap_or_default();
    let desktops = coquille_xdg::desktops();
    (languages(&locale), desktops)
}

pub fn load() -> Vec<App> {
    let (languages, desktops) = languages_and_desktops();
    let frame = Frame { languages: &languages, desktops: &desktops, exists: &inside_the_path };
    let mut seen = HashSet::new();
    let mut r = Vec::new();
    for d in folders() {
        let mut files = Vec::new();
        walk(&d, &d, 0, &mut files);
        files.sort();
        for (id, p) in files {
            // The first folder that holds an identifier wins, even if it hides it (Hidden=true masks the system).
            if !seen.insert(id.clone()) {
                continue;
            }
            if let Ok(t) = std::fs::read_to_string(&p)
                && let Some(a) = parse(&id, &t, &frame)
            {
                r.push(a);
            }
        }
    }
    hide_variants(&mut r);
    r
}

/// Shown in the LAUNCHER: visible and not a setting tool of another program (the shell's Settings cover them).
/// 🛑 The launcher MUST go through here, never `a.visible` alone (Settings > Applications keeps `visible`: uninstall).
pub fn inside_the_launcher(a: &App) -> bool {
    a.visible && !(a.setting && !a.id.starts_with("coquille-"))
}

/// Name of the program (without folder) and number of real arguments of a command line.
fn program(a: &App) -> Option<(&str, usize)> {
    let p = a.argv.first()?;
    Some((p.rsplit('/').next().unwrap_or(p), a.argv.len() - 1))
}

/// `name` holds all of `short`, as whole words, plus something (« Indicateur de KDEConnect » holds « KDEConnect »). PURE.
fn words_within(short: &str, name: &str) -> bool {
    name != short && !short.is_empty() && format!(" {name} ").contains(&format!(" {short} "))
}

/// Hides from the LAUNCHER the variants of an application (see the header). PURE on the list; O(N) per icon (hash
/// table), never a pairwise comparison over the whole list.
pub fn hide_variants(apps: &mut [App]) {
    use std::collections::HashMap;
    // Main entry of an icon = visible entry whose command is the program ALONE (`foot`, `thunar %U`).
    let mut mains: HashMap<String, String> = HashMap::new();
    // Shortest name of an icon, with its categories: the entry the others are named after.
    let mut shortest: HashMap<String, (String, Vec<String>)> = HashMap::new();
    for a in apps.iter().filter(|a| a.visible && !a.icon.is_empty()) {
        if let Some((p, 0)) = program(a) {
            mains.entry(a.icon.clone()).or_insert_with(|| p.to_string());
            let s = shortest.entry(a.icon.clone()).or_insert_with(|| (a.name.clone(), a.categories.clone()));
            if a.name.len() < s.0.len() {
                *s = (a.name.clone(), a.categories.clone());
            }
        }
    }
    for a in apps.iter_mut().filter(|a| a.visible) {
        let Some(main) = mains.get(&a.icon) else { continue };
        let Some((p, n)) = program(a) else { continue };
        let same = p == main.as_str() && n > 0;
        let extends = p != main.as_str() && p.starts_with(main.as_str());
        let named_after = shortest
            .get(&a.icon)
            .is_some_and(|(n, c)| words_within(n, &a.name) && a.categories.iter().all(|x| c.contains(x)));
        if same || extends || named_after {
            a.visible = false;
        }
    }
}

/// TRANSIENT window of the shell (launcher, notification centre: class `coquille-*` WITHOUT `.desktop`): never
/// in the dock, neither open nor recent (the Start menu has no button in Windows' taskbar).
/// A shell window that has its `.desktop` (Settings: `coquille-reglages.desktop`, Papirus icon) stays there.
pub fn transient(class: &str, a_one_desktop: bool) -> bool {
    class.starts_with("coquille-") && !a_one_desktop
}

/// Index window class or pinned item => application, over ALL the applications (`visible` or not: an application `NoDisplay=true`
/// keeps its icon on its window). Readers: dock, launcher (windows mode). 🔑 Key = `App::key()` (key of the
/// dock's pinned items, DO NOT change); a class is brought back to it by `StartupWMClass`, then the exact identifier, then
/// its last segment (`loupe`), case-insensitive. Unknown => the class itself.
#[derive(Default)]
pub struct Index {
    pub apps: Vec<App>,
    /// key in lower case ⇒ index in `applis`.
    by_key: HashMap<String, usize>,
}

impl Index {
    /// Builds the index from a list (PURE). Priority: last segment < identifier < StartupWMClass.
    pub fn from(apps: Vec<App>) -> Index {
        let mut by_key = HashMap::new();
        for (i, a) in apps.iter().enumerate() {
            if let Some(last) = a.key().rsplit('.').next() {
                by_key.entry(last.to_lowercase()).or_insert(i);
            }
        }
        for (i, a) in apps.iter().enumerate() {
            by_key.insert(a.key().to_lowercase(), i);
        }
        for (i, a) in apps.iter().enumerate() {
            if let Some(c) = &a.class_wm {
                by_key.insert(c.to_lowercase(), i);
            }
        }
        Index { apps, by_key }
    }

    /// Reads the `.desktop` files through the core (once at start, then on demand when an unknown class appears).
    pub fn load() -> Index {
        Index::from(load())
    }

    pub fn find(&self, name: &str) -> Option<&App> {
        self.by_key.get(&name.to_lowercase()).map(|&i| &self.apps[i])
    }

    /// The user can open it again: installed, and an application of its own. The file chooser of a portal
    /// (`NoDisplay`) or a program uninstalled since is not (30/12/2026: two nameless gears among the dock's recent ones).
    pub fn reopens(&self, name: &str) -> bool {
        self.find(name).is_some_and(|a| a.visible)
    }

    /// Opened again by itself after a crash of the desktop: what the user can reopen, minus the games (heavy, a menu to go
    /// through, maybe the cause) and the terminals (terminal-garde.sh brings them back WITH their work).
    pub fn comes_back(&self, name: &str) -> bool {
        self.keeps_its_place(name) && !self.is_terminal(name) && self.find(name).is_some_and(|a| !a.terminal)
    }

    /// Put back where it was after a crash of the desktop, whoever opens it again: everything but the games.
    pub fn keeps_its_place(&self, name: &str) -> bool {
        self.find(name).is_some_and(|a| a.visible && !a.categories.iter().any(|c| c == "Game"))
    }

    /// The program that shows terminals, not one that runs in it.
    pub fn is_terminal(&self, name: &str) -> bool {
        self.find(name).is_some_and(|a| a.categories.iter().any(|c| c == "TerminalEmulator"))
    }

    /// Key of the first application `f` recognises.
    pub fn key_where(&self, f: impl Fn(&str) -> bool) -> Option<String> {
        self.apps.iter().map(App::key).find(|k| f(k)).map(str::to_string)
    }

    /// Canonical key of a window class or of a pinned item (see the header).
    pub fn key(&self, name: &str) -> String {
        self.find(name).map(|a| a.key().to_string()).unwrap_or_else(|| name.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MAGNIFIER: &str = "[Desktop Entry]\nName=Image Viewer\nName[fr]=Visionneuse d'images\nExec=loupe %U\nIcon=org.gnome.Loupe\nType=Application\n[Desktop Action new-window]\nExec=autre\n";

    fn read(id: &str, t: &str) -> App {
        let l = languages("fr_FR.UTF-8");
        let nothing = |_: &str| false;
        parse(id, t, &Frame { languages: &l, desktops: &[], exists: &nothing }).expect("application")
    }

    #[test]
    fn key_by_class_id_and_segment() {
        let i = Index::from(vec![
            read("org.gnome.Loupe.desktop", MAGNIFIER),
            read("thunar.desktop", "[Desktop Entry]\nType=Application\nName=Thunar\nExec=thunar\n"),
            read("steam.desktop", "[Desktop Entry]\nType=Application\nName=Steam\nExec=steam\nStartupWMClass=Steam\n"),
            // NoDisplay: absent from the launcher, but its window keeps its icon in the dock.
            read("cache.desktop", "[Desktop Entry]\nType=Application\nName=Cachée\nExec=cache\nNoDisplay=true\nIcon=cache\n"),
        ]);
        assert_eq!(i.key("org.gnome.Loupe"), "org.gnome.Loupe");
        assert_eq!(i.key("loupe"), "org.gnome.Loupe");
        assert_eq!(i.key("Thunar"), "thunar");
        assert_eq!(i.key("Steam"), "steam");
        assert_eq!(i.key("inconnue"), "inconnue");
        assert_eq!(i.find("cache").map(|a| a.icon.as_str()), Some("cache"));
        assert_eq!(["loupe", "cache", "inconnue"].map(|n| i.reopens(n)), [true, false, false], "installed and shown, hidden, uninstalled");
        assert_eq!(i.find("loupe").map(|a| a.name.as_str()), Some("Visionneuse d'images"));
        assert_eq!(i.find("loupe").map(|a| a.argv.clone()), Some(vec!["loupe".to_string()]));
    }

    #[test]
    fn after_a_crash_neither_game_nor_terminal_comes_back() {
        let app = |id: &str, more: &str| read(id, &format!("[Desktop Entry]\nType=Application\nName=A\nExec=a\n{more}"));
        let i = Index::from(vec![
            app("web.desktop", "Categories=Network;WebBrowser;\n"),
            app("game.desktop", "Categories=Game;\n"),
            app("term.desktop", "Categories=System;TerminalEmulator;\n"),
            app("htop.desktop", "Terminal=true\n"),
            app("chooser.desktop", "NoDisplay=true\n"),
        ]);
        let back = ["web", "game", "term", "htop", "chooser", "gone"].map(|n| i.comes_back(n));
        assert_eq!(back, [true, false, false, false, false, false]);
    }

    fn frame_test(f: impl FnOnce(&Frame)) {
        let l = languages("fr_FR.UTF-8");
        let b = vec!["Hyprland".to_string()];
        let exists = |p: &str| p == "foot";
        f(&Frame { languages: &l, desktops: &b, exists: &exists });
    }

    const FOOT: &str = "[Desktop Entry]\nType=Application\nName=Foot\nName[fr]=Terminal Foot\nGenericName=Terminal\n\
        GenericName[fr_FR]=Émulateur de terminal\nKeywords=shell;prompt;\nExec=foot %U\nIcon=foot\nTryExec=foot\n\
        [Desktop Action server]\nName=Serveur\nExec=foot --server\n";

    /// REAL entries of foot and Thunar (Arch, 28/11/2026): only the main ones stay in the launcher; another
    /// application that shares a generic icon without extending the name stays visible.
    #[test]
    fn settings_tools_outside_the_launcher() {
        let qt = read("qt6ct.desktop", "[Desktop Entry]\nType=Application\nName=Qt6 Settings\nExec=qt6ct\nCategories=Settings;DesktopSettings;Qt;\n");
        let cups = read("cups.desktop", "[Desktop Entry]\nType=Application\nName=CUPS\nExec=xdg-open http://localhost:631/\nCategories=System;Settings;Printing;HardwareSettings;\n");
        let we = read("coquille-reglages.desktop", "[Desktop Entry]\nType=Application\nName=Réglages\nExec=busctl\nCategories=Settings;\n");
        let mpv = read("mpv.desktop", "[Desktop Entry]\nType=Application\nName=mpv\nExec=mpv\nCategories=AudioVideo;Player;\n");
        // « DesktopSettings » alone is not « Settings »: comparison to the EXACT token, never a substring.
        let sub = read("x.desktop", "[Desktop Entry]\nType=Application\nName=X\nExec=x\nCategories=Utility;HardwareSettings;\n");
        assert!(!inside_the_launcher(&qt) && !inside_the_launcher(&cups), "setting tools of another program hidden");
        assert!(qt.visible && cups.visible, "always visible for Settings > Applications (uninstall)");
        assert!(inside_the_launcher(&we), "the shell's Settings stays");
        assert!(inside_the_launcher(&mpv) && inside_the_launcher(&sub));
    }

    #[test]
    fn variants_of_one_app_hidden() {
        let e = |id: &str, name: &str, exec: &str, icon: &str| {
            let t = format!("[Desktop Entry]\nType=Application\nName={name}\nExec={exec}\nIcon={icon}\n");
            let l = languages("fr_FR.UTF-8");
            let b: Vec<String> = vec![];
            let exists = |_: &str| true;
            parse(id, &t, &Frame { languages: &l, desktops: &b, exists: &exists }).unwrap()
        };
        let mut v = vec![
            e("foot.desktop", "Foot", "foot", "foot"),
            e("footclient.desktop", "Foot Client", "footclient", "foot"),
            e("foot-server.desktop", "Foot Server", "foot --server", "foot"),
            e("thunar.desktop", "Thunar File Manager", "thunar %U", "org.xfce.thunar"),
            e("thunar-bulk-rename.desktop", "Bulk Rename", "thunar --bulk-rename %F", "org.xfce.thunar"),
            e("thunar-settings.desktop", "Thunar Preferences", "thunar-settings", "org.xfce.thunar"),
            e("a.desktop", "Moniteur A", "moniteur-a", "utilities-system-monitor"),
            e("b.desktop", "Outil B", "outil-b --x", "utilities-system-monitor"),
            e("seul.desktop", "Seul", "seul --option", "seul"),
        ];
        hide_variants(&mut v);
        let visible_items: Vec<&str> = v.iter().filter(|a| a.visible).map(|a| a.name.as_str()).collect();
        assert_eq!(visible_items, ["Foot", "Thunar File Manager", "Moniteur A", "Outil B", "Seul"]);
    }

    /// REAL entries of KDE Connect (Arch, 23/12/2026): the tray indicator says nothing more, the messages do.
    #[test]
    fn a_namesake_that_adds_nothing_is_hidden() {
        let e = |name: &str, exec: &str, icon: &str, categories: &str| {
            read(&format!("{exec}.desktop"), &format!("[Desktop Entry]\nType=Application\nName={name}\nExec={exec}\nIcon={icon}\nCategories={categories}\n"))
        };
        let mut v = vec![
            e("Indicateur de KDEConnect", "kdeconnect-indicator", "kdeconnect", "Qt;KDE;Network;"),
            e("KDEConnect", "kdeconnect-app", "kdeconnect", "Qt;KDE;Network"),
            e("SMS par KDEConnect", "kdeconnect-sms", "kdeconnect", "Qt;KDE;Network;InstantMessaging"),
            // The name inside another word, or a generic icon shared by strangers: both stay.
            e("KDEConnecteur", "autre", "kdeconnect", "Network"),
            e("Notes", "notes", "text-editor", "Utility"),
            e("Carnet", "carnet", "text-editor", "Utility"),
        ];
        hide_variants(&mut v);
        let shown: Vec<&str> = v.iter().filter(|a| a.visible).map(|a| a.name.as_str()).collect();
        assert_eq!(shown, ["KDEConnect", "SMS par KDEConnect", "KDEConnecteur", "Notes", "Carnet"]);
    }

    #[test]
    fn language_and_fields() {
        frame_test(|c| {
            let a = parse("foot.desktop", FOOT, c).unwrap();
            assert_eq!(a.name, "Terminal Foot");
            assert_eq!(a.generic, "Émulateur de terminal", "fr_FR before fr before raw");
            assert_eq!(a.words, vec!["shell", "prompt"]);
            assert_eq!(a.argv, vec!["foot"], "%U removed; the Action section does not override Exec");
            assert_eq!(a.icon, "foot");
            assert!(a.visible);
            assert_eq!(a.key(), "foot");
            let s = parse("steam.desktop", "[Desktop Entry]\nType=Application\nName=Steam\nExec=steam\nStartupWMClass=Steam\n", c).unwrap();
            assert_eq!(s.class_wm.as_deref(), Some("Steam"));
        });
    }

    #[test]
    fn discarded() {
        frame_test(|c| {
            // Left out for ALL (dock included).
            for (t, why) in [
                ("[Desktop Entry]\nType=Application\nName=X\nExec=x\nHidden=true\n", "Hidden"),
                ("[Desktop Entry]\nType=Link\nName=X\nURL=x\n", "Type"),
                ("[Desktop Entry]\nType=Application\nName=X\nExec=\"x\n", "unclosed quote"),
                ("[Desktop Entry]\nType=Application\nName=X\n", "without Exec"),
            ] {
                assert!(parse("x.desktop", t, c).is_none(), "{why}");
            }
            // Absent from the launcher, KEPT for the dock (the window of such an application keeps its icon).
            for (t, why) in [
                ("[Desktop Entry]\nType=Application\nName=X\nExec=x\nNoDisplay=true\n", "NoDisplay"),
                ("[Desktop Entry]\nType=Application\nName=X\nExec=x\nOnlyShowIn=KDE;\n", "OnlyShowIn"),
                ("[Desktop Entry]\nType=Application\nName=X\nExec=x\nNotShowIn=GNOME;Hyprland;\n", "NotShowIn"),
                ("[Desktop Entry]\nType=Application\nName=X\nExec=x\nTryExec=absent\n", "TryExec"),
                ("[Desktop Entry]\nType=Application\nExec=x\n", "without name"),
            ] {
                assert!(parse("x.desktop", t, c).is_some_and(|a| !a.visible), "{why}");
            }
            assert!(parse("x.desktop", "[Desktop Entry]\nType=Application\nName=X\nExec=x\nOnlyShowIn=Hyprland;\n", c).is_some_and(|a| a.visible));
        });
    }

    #[test]
    fn exec_quotes_and_codes() {
        assert_eq!(exec_argv(r#"sh -c "echo \"a b\" \$HOME" %F"#, "N").unwrap(), vec!["sh", "-c", r#"echo "a b" $HOME"#]);
        assert_eq!(exec_argv("app --titre=%c 100%%", "Mon appli").unwrap(), vec!["app", "--titre=Mon appli", "100%"]);
        assert_eq!(exec_argv("  ", "N"), None);
    }

    #[test]
    fn terminal_inside_foot() {
        frame_test(|c| {
            let a = parse("htop.desktop", "[Desktop Entry]\nType=Application\nName=htop\nExec=htop\nTerminal=true\n", c).unwrap();
            assert_eq!(command(&a), vec!["foot", "-e", "/usr/lib/coquille/terminal-garde.sh", "lancer", "htop"]);
        });
    }

    #[test]
    fn locale_languages() {
        assert_eq!(languages("fr_FR.UTF-8"), vec!["fr_FR", "fr"]);
        assert_eq!(languages("en_US.UTF-8@euro"), vec!["en_US", "en"]);
        // No locale ⇒ no language: never a fixed one (French was forced until 05/12).
        for without in ["", "C", "C.UTF-8", "POSIX"] {
            assert!(languages(without).is_empty(), "{without:?}: no localised key");
        }
        let (b, exists) = (Vec::new(), |_: &str| true);
        let a = parse("foot.desktop", FOOT, &Frame { languages: &languages("C"), desktops: &b, exists: &exists }).unwrap();
        assert_eq!((a.name.as_str(), a.generic.as_str()), ("Foot", "Terminal"), "no locale: the unlocalised keys");
    }
}
