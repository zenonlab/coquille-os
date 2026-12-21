//! Recent files of the launcher (the Spotlight way): `~/.local/share/recently-used.xbel`, the STANDARD registry
//! (freedesktop « Desktop Bookmark » specification, written by GTK: Thunar, Loupe, Papers, mpv through GIO...).
//! The shell only READS this registry, never writes it: its applications keep it, capped by GTK.
//! PURE reading (`parse`, tested) + bounded reading of the file (`charger`).
//! 🛑 Only the `file://` whose file STILL EXISTS are offered (an erased recent file does not open).

use std::path::{Path, PathBuf};

/// Recent files kept after sorting (only a few are shown per query).
pub const CAP: usize = 200;
/// Size read at most (a GTK registry rarely exceeds 1 MiB).
const CAP_READING: u64 = 4 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Recent {
    pub path: PathBuf,
    /// File name (what is searched and what is shown).
    pub name: String,
    /// Parent folder, `~` for the home folder.
    pub folder: String,
}

/// Value of an attribute `key="..."` in a tag (basic XML entities decoded).
fn attribute(tag: &str, key: &str) -> Option<String> {
    let motif = format!(" {key}=\"");
    let start = tag.find(&motif)? + motif.len();
    let end = tag[start..].find('"')? + start;
    Some(tag[start..end].replace("&quot;", "\"").replace("&apos;", "'").replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&"))
}

/// `%C3%A9` ⇒ `é` (URI to path). Invalid encoding ⇒ `None`.
fn decoder(uri: &str) -> Option<String> {
    let o = uri.as_bytes();
    let mut r = Vec::with_capacity(o.len());
    let mut i = 0;
    while i < o.len() {
        if o[i] == b'%' {
            let h = std::str::from_utf8(o.get(i + 1..i + 3)?).ok()?;
            r.push(u8::from_str_radix(h, 16).ok()?);
            i += 3;
        } else {
            r.push(o[i]);
            i += 1;
        }
    }
    String::from_utf8(r).ok()
}

/// Registry ⇒ `file://` recent files, from the most recently modified to the oldest (ISO 8601 date: the text's order is
/// the time's order), without duplicates, capped. `exists` decides whether the file is still there (injected: PURE).
pub fn parse(xbel: &str, custom: Option<&Path>, exists: &dyn Fn(&Path) -> bool) -> Vec<Recent> {
    let mut v: Vec<(String, PathBuf)> = Vec::new();
    for chunk in xbel.split("<bookmark ").skip(1) {
        let tag = &chunk[..chunk.find('>').unwrap_or(chunk.len())];
        let tag = format!(" {tag}");
        let (Some(href), Some(date)) = (attribute(&tag, "href"), attribute(&tag, "modified").or_else(|| attribute(&tag, "added"))) else { continue };
        let Some(path) = href.strip_prefix("file://").and_then(decoder).map(PathBuf::from) else { continue };
        if path.is_absolute() && !v.iter().any(|(_, c)| *c == path) {
            v.push((date, path));
        }
    }
    v.sort_by(|a, b| b.0.cmp(&a.0));
    v.into_iter().filter(|(_, c)| exists(c)).take(CAP).filter_map(|(_, path)| file(path, custom)).collect()
}

/// File as the launcher shows it (name + folder, `~` for the home folder). SINGLE SOURCE: recent files AND
/// file search (`search.rs`).
pub fn file(path: PathBuf, custom: Option<&Path>) -> Option<Recent> {
    let name = path.file_name()?.to_string_lossy().into_owned();
    let parent = path.parent()?;
    let folder = match custom.and_then(|m| parent.strip_prefix(m).ok()) {
        Some(r) if r.as_os_str().is_empty() => "~".to_string(),
        Some(r) => format!("~/{}", r.display()),
        None => parent.display().to_string(),
    };
    Some(Recent { path, name, folder })
}

/// Reads the user's registry (`XDG_DATA_HOME`, otherwise `~/.local/share`). Absent ⇒ no recent file (normal).
pub fn load() -> Vec<Recent> {
    let custom = std::env::var_os("HOME").map(PathBuf::from);
    let Some(f) = crate::xdg::data().map(|d| d.join("recently-used.xbel")) else { return Vec::new() };
    let mut t = String::new();
    match std::fs::File::open(&f) {
        Ok(file) => {
            use std::io::Read;
            if let Err(e) = file.take(CAP_READING).read_to_string(&mut t) {
                eprintln!("coquille: launcher: {} unreadable: {e}", f.display());
                return Vec::new();
            }
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Vec::new(),
        Err(e) => {
            eprintln!("coquille: launcher: {} unreadable: {e}", f.display());
            return Vec::new();
        }
    }
    parse(&t, custom.as_deref(), &|p: &Path| p.exists())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Extract of the form written by GTK 4 (attributes on one line, entities, encoded URI).
    const XBEL: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0" xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks">
  <bookmark href="file:///home/arch/Documents/devis%20%C3%A9t%C3%A9.pdf" added="2026-11-20T10:00:00.000000Z" modified="2026-11-29T09:00:00.000000Z" visited="2026-11-29T09:00:00.000000Z">
    <info><metadata owner="http://freedesktop.org"><mime:mime-type type="application/pdf"/></metadata></info>
  </bookmark>
  <bookmark href="file:///home/arch/photo.png" added="2026-11-28T10:00:00Z" modified="2026-11-28T10:00:00Z">
  </bookmark>
  <bookmark href="https://exemple.fr/page" added="2026-11-29T11:00:00Z" modified="2026-11-29T11:00:00Z"></bookmark>
  <bookmark href="file:///home/arch/efface.txt" added="2026-11-29T12:00:00Z" modified="2026-11-29T12:00:00Z"></bookmark>
  <bookmark href="file:///tmp/a&amp;b.txt" added="2026-11-27T10:00:00Z" modified="2026-11-27T10:00:00Z"></bookmark>
</xbel>"#;

    #[test]
    fn gtk_registry_recent_items() {
        let exists = |p: &Path| !p.ends_with("efface.txt");
        let r = parse(XBEL, Some(Path::new("/home/arch")), &exists);
        let names: Vec<&str> = r.iter().map(|r| r.name.as_str()).collect();
        assert_eq!(names, ["devis été.pdf", "photo.png", "a&b.txt"], "most recent first, web and erased ones left out, URI decoded");
        assert_eq!((r[0].folder.as_str(), r[1].folder.as_str(), r[2].folder.as_str()), ("~/Documents", "~", "/tmp"));
        assert!(parse("<xbel><bookmark href=\"file:///x%ZZ\" modified=\"1\"></bookmark></xbel>", None, &|_: &Path| true).is_empty(), "wrong encoding left out");
    }
}
