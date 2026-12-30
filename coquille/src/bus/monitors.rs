//! CORE — Hyprland's DIALECT: ONLY reader of `j/monitors` (with `bus::hypr`, guard 77). PURE functions, tested.
//! 🛑 A piece receives TYPED `Moniteur`s through `Context::screens_hypr`, never the JSON (02/12/2026: the reading of
//! settings/displays, capture, dock, corners, game mode, dashboard is merged here). New field = added HERE.

use crate::json::Json;

/// A Hyprland screen (`j/monitors`).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Monitor {
    pub id: i64,
    pub name: String,
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub focused: bool,
    /// Visible workspace (`activeWorkspace.id`) and open special workspace (`specialWorkspace.id`, 0 otherwise).
    pub desktop: i64,
    pub special: i64,
    /// Scale × 120 (Hyprland's `scale`, 1.5 ⇒ 180; integer: exact comparisons). Logical size = mode × 120 ÷ this.
    pub scale_120: u32,
    /// Scale as Hyprland gives it (Settings > Displays returns it identically on « Revert »).
    pub scale: f64,
    pub description: String,
    /// Refresh rate of the current mode (`refreshRate`, 60 if absent).
    pub frequency: f64,
    /// Offered modes, form « 2560x1440@143.91Hz ».
    pub modes: Vec<String>,
    /// Off (`disabled`, only in the « off included » reading).
    pub off: bool,
    /// Raw `transform` (0 landscape, 1 portrait, 2 landscape flipped, 3 portrait flipped).
    pub rotation: i64,
    /// Mirrored screen, by its NAME: `mirrorOf` is a NUMBER (`id`, measured on 02/12, Hyprland 0.57.2), translated here,
    /// the only form `hl.monitor({ mirror = ... })` understands. Unknown number ⇒ no mirror.
    pub copy_of: Option<String>,
    /// Variable refresh rate (`vrr`).
    pub vrr: bool,
    /// 10-bit format (`currentFormat` contains « 2101010 »).
    pub ten_bits: bool,
}

impl Monitor {
    /// Size in the desktop's own pixels, those of the windows and of the mouse: mode ÷ scale, turned with the screen. PURE.
    pub fn logical(&self) -> (i32, i32) {
        let scale = if self.scale_120 == 0 { 120 } else { self.scale_120 };
        let of = |v: u32| ((v as u64 * 120 + scale as u64 / 2) / scale as u64) as i32;
        let (w, h) = (of(self.width), of(self.height));
        if self.rotation % 2 == 1 { (h, w) } else { (w, h) }
    }
}

/// `j/monitors` ⇒ screens. ⚠️ `width`/`height` = pixels of the MODE; the scale is ignored (scale = 1, declared).
pub fn read_monitors(json: &str) -> Result<Vec<Monitor>, String> {
    let j = Json::read(json)?;
    let Json::List(l) = j else { return Err("displays: list expected".into()) };
    let name_of = |id: &str| -> Option<String> {
        l.iter()
            .find(|e| e.field("id").and_then(Json::number).is_some_and(|n| n.to_string() == id))
            .and_then(|e| e.field("name").and_then(Json::text))
            .map(String::from)
    };
    Ok(l.iter()
        .filter_map(|e| {
            let n = |k: &str| e.field(k).and_then(Json::number);
            let ws = |k: &str| e.field(k).and_then(|w| w.field("id")).and_then(Json::number).unwrap_or(0.0) as i64;
            Some(Monitor {
                // Absent (never seen with Hyprland): -1, no client attaches to it.
                id: n("id").map_or(-1, |i| i as i64),
                name: e.field("name")?.text()?.to_string(),
                x: n("x").unwrap_or(0.0) as i32,
                y: n("y").unwrap_or(0.0) as i32,
                width: n("width")? as u32,
                height: n("height")? as u32,
                focused: e.field("focused").and_then(Json::boolean).unwrap_or(false),
                desktop: ws("activeWorkspace"),
                special: ws("specialWorkspace"),
                scale_120: n("scale").filter(|s| *s > 0.0).map_or(120, |s| (s * 120.0).round() as u32),
                scale: n("scale").unwrap_or(1.0),
                description: e.field("description").and_then(Json::text).unwrap_or("").to_string(),
                frequency: n("refreshRate").unwrap_or(60.0),
                modes: e.field("availableModes").map_or(vec![], |m| m.list().iter().filter_map(|x| x.text().map(String::from)).collect()),
                off: e.field("disabled").and_then(Json::boolean).unwrap_or(false),
                rotation: n("transform").unwrap_or(0.0) as i64,
                copy_of: e.field("mirrorOf").and_then(Json::text).filter(|m| !m.is_empty() && *m != "none").and_then(name_of),
                vrr: e.field("vrr").and_then(Json::boolean).unwrap_or(false),
                ten_bits: e.field("currentFormat").and_then(Json::text).is_some_and(|f| f.contains("2101010")),
            })
        })
        .collect())
}

/// The focused screen (otherwise the first).
pub fn monitor_active(v: &[Monitor]) -> Option<&Monitor> {
    v.iter().find(|m| m.focused).or_else(|| v.first())
}

#[cfg(any(test, feature = "essais"))]
pub mod tests {
    // Used by the tests below only (under `essais`, only the MONITEURS data is exported).
    #[cfg(test)]
    use super::*;

    /// Two screens as Hyprland 0.57 describes them (the second is focused and has a special workspace open).
    pub const MONITORS: &str = r#"[{"id":0,"name":"DP-1","x":0,"y":0,"width":2560,"height":1440,"focused":false,
        "activeWorkspace":{"id":1,"name":"1"},"specialWorkspace":{"id":0,"name":""}},
        {"id":1,"name":"HDMI-A-1","x":2560,"y":0,"width":1920,"height":1080,"focused":true,
        "activeWorkspace":{"id":5,"name":"5"},"specialWorkspace":{"id":-98,"name":"special:terminal"}}]"#;

    #[test]
    fn monitor_focused() {
        let v = read_monitors(MONITORS).unwrap();
        let m = monitor_active(&v).unwrap();
        assert_eq!((m.name.as_str(), m.x, m.width, m.desktop, m.special), ("HDMI-A-1", 2560, 1920, 5, -98));
        assert!(read_monitors("{}").is_err());
        assert_eq!(monitor_active(&v[..1]).map(|m| m.name.as_str()), Some("DP-1"), "no focus: the first");
        assert_eq!(monitor_active(&[]), None);
        assert_eq!(v[0].scale_120, 120, "scale missing: 1");
        let v = read_monitors(&MONITORS.replacen("\"focused\":false", "\"focused\":false,\"scale\":1.5", 1)).unwrap();
        assert_eq!(v[0].scale_120, 180);
    }
}
