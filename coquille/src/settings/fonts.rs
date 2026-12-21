//! Settings > Wallpaper > Fonts (OS gap 13/21, PURE, tested): installed families, interface font, terminal font.
//! Sources read on 07/12/2026: fc-list(1) of fontconfig (`--format`, pattern `:spacing=mono`), GSettings schema
//! `org.gnome.desktop.interface` key `font-name` (Pango description « Family Size »), foot.ini(5) (`font=` of the main
//! section, `Family:size=N`, comma = fallback list).
//! 🛑 Each choice is KEPT where its reader lives, never in a coquille file beside it (one source, nothing to drift):
//!    interface = dconf (`gsettings set`, read by GTK 3 and GTK 4 live), terminal = `~/.config/foot/foot.ini` (`font=`
//!    line rewritten, every other line kept byte for byte; foot reads it at the next terminal).
//! 🛑 Nothing at rest: the families are read on ENTERING the section (3 short processes), never watched.
//! Known, not done: the coquille's own text (token `font` of theme/tokens.txt, compiled) and Qt apps (qt6ct.conf).

/// GSettings schema of the interface font (glib2's `gsettings`).
pub const SCHEMA: &str = "org.gnome.desktop.interface";
/// Shipped choices: gtk-settings.ini (`gtk-font-name=Inter 11`) and foot.ini (`font=JetBrainsMono Nerd Font:size=11`).
pub const DEFAULT_INTERFACE: &str = "Inter";
pub const DEFAULT_TERMINAL: &str = "JetBrainsMono Nerd Font";
/// Size kept with the interface family (the shipped one); the text size is Accessibility's.
pub const SIZE_INTERFACE: u32 = 11;
/// Size written when foot.ini has no `font=` line yet (the shipped one).
pub const SIZE_TERMINAL: u32 = 11;
/// foot's file under $XDG_CONFIG_HOME (foot.ini(5)).
pub const FOOT_INI: &str = "foot/foot.ini";

/// Which font a line of the page sets: index 0 interface, 1 terminal (`Action::FontNeighbor`, key `Key::Font`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Which {
    Interface,
    Terminal,
}

impl Which {
    pub fn from_index(i: i32) -> Option<Which> {
        match i {
            0 => Some(Which::Interface),
            1 => Some(Which::Terminal),
            _ => None,
        }
    }
}

/// `fc-list` of the families (first name of each font, one per line); `mono` = monospaced only (terminal).
pub fn argv_families(mono: bool) -> Vec<String> {
    let mut v: Vec<String> = ["fc-list", "--format", "%{family[0]}\\n"].map(String::from).to_vec();
    if mono {
        v.push(":spacing=mono".into());
    }
    v
}

/// `gsettings get` of the interface font.
pub fn argv_interface_read() -> Vec<String> {
    ["gsettings", "get", SCHEMA, "font-name"].map(String::from).to_vec()
}

/// `gsettings set` of the interface font: family + the kept size.
pub fn argv_interface_set(family: &str) -> Vec<String> {
    let name = format!("{family} {SIZE_INTERFACE}");
    ["gsettings", "set", SCHEMA, "font-name", name.as_str()].map(String::from).to_vec()
}

/// A family written into foot.ini and passed to gsettings: no separator of either syntax (`:` options, `,` list,
/// `\` escape), no control character, 128 characters at most. 🛑 A refused name is LEFT OUT of the list, never
/// escaped: an escape written wrong would break the user's terminal at its next start.
pub fn family_valid(f: &str) -> bool {
    !f.is_empty() && f.chars().count() <= 128 && !f.chars().any(|c| c.is_control() || matches!(c, ':' | ',' | '\\' | '"'))
}

/// Output of `fc-list --format '%{family[0]}\n'`: families sorted without case (then exact), duplicates removed
/// (one line per FONT FILE: a family has several). O(N log N).
pub fn families(output: &str) -> Vec<String> {
    let mut v: Vec<(String, String)> = output.lines().map(str::trim).filter(|l| family_valid(l)).map(|l| (l.to_lowercase(), l.to_string())).collect();
    v.sort_unstable();
    v.dedup_by(|a, b| a.1 == b.1);
    v.into_iter().map(|(_, f)| f).collect()
}

/// Output of `gsettings get … font-name` (`'Inter 11'`): the family, without the trailing size. `None` = unreadable.
pub fn read_interface(output: &str) -> Option<String> {
    let t = output.trim().trim_matches('\'').trim();
    let family = match t.rsplit_once(' ') {
        Some((f, size)) if size.parse::<f32>().is_ok() => f.trim(),
        _ => t,
    };
    family_valid(family).then(|| family.to_string())
}

/// The `font=` line of foot.ini's MAIN section (before the first `[section]`), as `(index, value)`.
fn foot_line(text: &str) -> Option<(usize, &str)> {
    text.lines().take_while(|l| !l.trim_start().starts_with('[')).enumerate().find_map(|(i, l)| {
        let (k, v) = l.split_once('=')?;
        (k.trim() == "font").then_some((i, v.trim()))
    })
}

/// Terminal family written in foot.ini (first of the list, options removed). `None` = no `font=` line.
pub fn foot_font(text: &str) -> Option<String> {
    let (_, v) = foot_line(text)?;
    let first = v.split(',').next()?.split(':').next()?.trim();
    (!first.is_empty()).then(|| first.to_string())
}

/// foot.ini with its terminal family replaced: options (`:size=11`) and fallbacks (`,Noto Color Emoji`) kept, every
/// other line unchanged; no `font=` line ⇒ one added at the top (main section) with the shipped size.
pub fn foot_with_font(text: &str, family: &str) -> String {
    let mut lines: Vec<String> = text.lines().map(String::from).collect();
    match foot_line(text) {
        Some((i, v)) => {
            let first = v.split(',').next().unwrap_or_default();
            let options = first.find(':').map_or("", |p| &first[p..]);
            let fallbacks = &v[first.len()..];
            lines[i] = format!("font={family}{options}{fallbacks}");
        }
        None => lines.insert(0, format!("font={family}:size={SIZE_TERMINAL}")),
    }
    let mut t = lines.join("\n");
    t.push('\n');
    t
}

/// Position after a step `direction` from the chosen family: a family absent from the list counts as « before the
/// first » (› gives the first). `None` = empty list.
pub fn neighbor(list: &[String], chosen: &str, direction: i32) -> Option<usize> {
    if list.is_empty() {
        return None;
    }
    let from = list.iter().position(|f| f == chosen).map_or(-1, |p| p as i64);
    Some((from + i64::from(direction)).clamp(0, list.len() as i64 - 1) as usize)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn families_sorted_unique_and_refused_names_left_out() {
        let out = "Noto Sans\ninter\nInter\nNoto Sans\n\nBad:Name\nDejaVu Sans Mono\nA,B\n";
        assert_eq!(families(out), ["DejaVu Sans Mono", "Inter", "inter", "Noto Sans"]);
        assert!(families("").is_empty());
        assert!(family_valid("JetBrainsMono Nerd Font") && !family_valid("a\\b") && !family_valid("") && !family_valid(&"x".repeat(129)));
    }

    #[test]
    fn commands_read_and_set() {
        assert_eq!(argv_families(false), ["fc-list", "--format", "%{family[0]}\\n"]);
        assert_eq!(argv_families(true).last().map(String::as_str), Some(":spacing=mono"));
        assert_eq!(argv_interface_set("Noto Sans")[4], "Noto Sans 11");
        assert_eq!(read_interface("'Inter 11'\n").as_deref(), Some("Inter"));
        assert_eq!(read_interface("'Noto Sans Bold 10.5'").as_deref(), Some("Noto Sans Bold"));
        assert_eq!(read_interface("'Cantarell'").as_deref(), Some("Cantarell"));
        assert_eq!(read_interface(""), None);
    }

    #[test]
    fn foot_line_replaced_others_kept() {
        let shipped = "# Terminal\nfont=JetBrainsMono Nerd Font:size=11\npad=12x12\n\n[colors-dark]\nfont=not-main\n";
        assert_eq!(foot_font(shipped).as_deref(), Some("JetBrainsMono Nerd Font"));
        let t = foot_with_font(shipped, "Fira Code");
        assert_eq!(t, "# Terminal\nfont=Fira Code:size=11\npad=12x12\n\n[colors-dark]\nfont=not-main\n");
        assert_eq!(foot_font(&t).as_deref(), Some("Fira Code"));
        // Fallback list and spaces around `=` kept; no line ⇒ added at the top with the shipped size.
        assert_eq!(foot_with_font("font = A:size=9,Noto Color Emoji\n", "B"), "font=B:size=9,Noto Color Emoji\n");
        assert_eq!(foot_with_font("[main]\n", "B"), "font=B:size=11\n[main]\n");
        assert_eq!(foot_with_font("", "B"), "font=B:size=11\n");
        assert_eq!(foot_font("[colors-dark]\nfont=x\n"), None);
    }

    #[test]
    fn neighbors_bounded_and_unknown_choice_before_the_first() {
        let l: Vec<String> = ["A", "B", "C"].map(String::from).to_vec();
        assert_eq!(neighbor(&l, "B", 1), Some(2));
        assert_eq!(neighbor(&l, "C", 1), Some(2));
        assert_eq!(neighbor(&l, "A", -1), Some(0));
        assert_eq!(neighbor(&l, "Z", 1), Some(0));
        assert_eq!(neighbor(&l, "Z", 3), Some(2));
        assert_eq!(neighbor(&[], "A", 1), None);
        assert_eq!((Which::from_index(0), Which::from_index(1), Which::from_index(2)), (Some(Which::Interface), Some(Which::Terminal), None));
    }
}
