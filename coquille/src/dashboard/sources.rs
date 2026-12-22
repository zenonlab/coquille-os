//! Dashboard: PURE part of the external sources — video recording (wf-recorder), music (playerctl --follow),
//! clipboard (cliphist list). Tested without starting anything.

/// Video encoding ON THE SCREENS' CARD (RX 9060 XT), NEVER on the 7900 XT (reserved for AI): the render node
/// is DEDUCED from `AQ_DRM_DEVICES` (the card Hyprland runs on: FIRST entry of the list separated by « : »;
/// by-path links contain « : », hence the udev links without « : » that Hyprland's wiki advises).
/// `card_of` resolves the entry (udev link or `/dev/dri/cardN`) into `cardN`; `node_of_card` reads its `renderD*`.
/// 🛑 Nothing certain (variable absent, broken link, node not found) ⇒ None ⇒ PROCESSOR encoding (libx264): we never
/// GUESS a card (guessing = risking the 7900 XT).
pub fn node_render(aq: Option<&str>, card_of: impl Fn(&str) -> Option<String>, node_of_card: impl Fn(&str) -> Option<String>) -> Option<String> {
    let first = aq?.split(':').next()?.trim();
    if !first.starts_with("/dev/dri/") {
        return None;
    }
    let card = card_of(first)?;
    if card.len() <= 4 || !card.starts_with("card") || !card[4..].bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    node_of_card(&card).filter(|r| r.starts_with("renderD")).map(|r| format!("/dev/dri/{r}"))
}

/// I/O: `cardN` name of the designated file (udev link followed to the end).
pub fn card_of(path: &str) -> Option<String> {
    std::fs::canonicalize(path).ok()?.file_name()?.to_str().map(String::from)
}

/// I/O: `renderD*` of card `cardN` (sysfs).
pub fn node_of_card(card: &str) -> Option<String> {
    std::fs::read_dir(format!("{}/{card}/device/drm", crate::bus::gpu::DRM)).ok()?.flatten().filter_map(|e| e.file_name().into_string().ok()).find(|n| n.starts_with("renderD"))
}

/// wf-recorder command line (0.6, manual `wf-recorder(1)`): screen `-o`, file `-f`, sound of the default OUTPUT
/// (`@DEFAULT_MONITOR@` of PulseAudio/pipewire-pulse: what is heard, never the microphone), VAAPI encoder on
/// the node of the screens' card, otherwise libx264 (processor).
pub fn argv_recording(screen: &str, file: &str, render: Option<&str>) -> Vec<String> {
    let mut v: Vec<String> = ["wf-recorder", "-o", screen, "-f", file, "--audio=@DEFAULT_MONITOR@"].map(String::from).to_vec();
    match render {
        Some(r) => v.extend(["-c", "h264_vaapi", "-d", r].map(String::from)),
        None => v.extend(["-c", "libx264"].map(String::from)),
    }
    v
}

/// « 02:13 », « 1:02:13 ».
pub fn chrono(seconds: u64) -> String {
    let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60);
    if h > 0 { format!("{h}:{m:02}:{s:02}") } else { format!("{m:02}:{s:02}") }
}

/// Format asked of `playerctl --follow metadata --format` (one track per line).
pub const FORMAT_MUSIC: &str = "{{status}}\t{{artist}}\t{{title}}";

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Chunk {
    pub reading: bool,
    pub artist: String,
    pub title: String,
}

/// A playerctl line ⇒ track; empty line or stop ⇒ None (nothing playing).
pub fn read_chunk(line: &str) -> Option<Chunk> {
    let mut c = line.trim_end_matches(['\r', '\n']).splitn(3, '\t');
    let status = c.next()?;
    let artist = c.next().unwrap_or("").to_string();
    let title = c.next().unwrap_or("").to_string();
    if status == "Stopped" || status.is_empty() || title.is_empty() {
        return None;
    }
    Some(Chunk { reading: status == "Playing", artist, title })
}

/// Clipboard lines shown.
pub const RECENT: usize = 3;
/// Bytes read at most in `cliphist list` (the first lines are enough; the rest is never kept).
pub const CAP_CLIPHIST: usize = 16 * 1024;

/// `cliphist list` (« id<TAB>preview », the most recent first) ⇒ the most RECENT first previews, one line each.
/// Binary data is written in the user's language by the core (`cliphist::preview`).
pub fn read_recent(text: &str) -> Vec<String> {
    text
        .lines()
        .filter_map(|l| l.split_once('\t').map(|(_, a)| a.trim()))
        .filter(|a| !a.is_empty())
        .map(|a| crate::cliphist::preview(&a.split_whitespace().collect::<Vec<_>>().join(" ")))
        .take(RECENT)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn screen_map_never_guessed() {
        let sys = |c: &str| (c == "card1").then(|| "renderD129".to_string());
        let links = |p: &str| match p {
            "/dev/dri/rx9060" => Some("card1".to_string()),
            "/dev/dri/casse" => None,
            other => other.rsplit('/').next().map(String::from),
        };
        assert_eq!(node_render(Some("/dev/dri/card1:/dev/dri/card0"), links, sys).as_deref(), Some("/dev/dri/renderD129"));
        assert_eq!(node_render(Some("/dev/dri/rx9060:/dev/dri/rx7900"), links, sys).as_deref(), Some("/dev/dri/renderD129"), "lien udev suivi");
        assert_eq!(node_render(Some("/dev/dri/card0:/dev/dri/card1"), links, sys), None, "FIRST card without renderD: processor, never the 2nd");
        assert_eq!(node_render(Some("/dev/dri/casse"), links, sys), None, "broken link: processor");
        assert_eq!(node_render(None, links, sys), None);
        assert_eq!(node_render(Some("/dev/dri/cardX"), links, sys), None);
        assert_eq!(node_render(Some("/dev/dri/card"), links, sys), None);
        assert_eq!(node_render(Some("/tmp/card1"), links, sys), None, "outside /dev/dri: refused");
        assert_eq!(node_render(Some("/dev/dri/by-path/pci-0000:03:00.0-card"), links, sys), None, "by-path cut at « : »: processor");
    }

    #[test]
    fn wf_recorder_line() {
        let v = argv_recording("DP-1", "/h/V.mp4", Some("/dev/dri/renderD129"));
        assert_eq!(v.join(" "), "wf-recorder -o DP-1 -f /h/V.mp4 --audio=@DEFAULT_MONITOR@ -c h264_vaapi -d /dev/dri/renderD129");
        assert!(argv_recording("DP-1", "f", None).ends_with(&["-c".to_string(), "libx264".to_string()]));
    }

    #[test]
    fn chrono_readable() {
        assert_eq!(chrono(133), "02:13");
        assert_eq!(chrono(3733), "1:02:13");
    }

    #[test]
    fn chunk_of_playerctl() {
        assert_eq!(read_chunk("Playing\tDaft Punk\tVeridis Quo\n"), Some(Chunk { reading: true, artist: "Daft Punk".into(), title: "Veridis Quo".into() }));
        assert_eq!(read_chunk("Paused\t\tUn titre").map(|m| m.reading), Some(false));
        assert_eq!(read_chunk("Stopped\ta\tb"), None);
        assert_eq!(read_chunk(""), None);
        assert_eq!(read_chunk("Playing\ta\t"), None, "without a title: nothing to show");
    }

    #[test]
    fn clipboard_recent_items() {
        let t = "12\tbonjour   le\tmonde\n11\t[[ binary data 23 KiB png 800x600 ]]\n10\t \n9\tun\n8\tdeux\n";
        assert_eq!(read_recent(t), vec!["bonjour le monde", "Image PNG 800 × 600 (23 KiB)", "un"]);
        assert!(read_recent("").is_empty());
    }
}
