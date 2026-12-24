//! Known security flaws of the INSTALLED packages (24/12/2026): what Arch's security team published, compared on this
//! computer by `arch-audit` (official repository). PURE.
//! 🛑 Nothing about this computer leaves it: the program downloads the public list, the same for everyone, and compares it
//! here. Read on entering Settings > Updates only, never at rest, never while updates are paused.

use coquille_foundation::{tr, trf, trn};
use crate::json::Json;

pub const FLAWS: &[&str] = &["arch-audit", "--json"];
/// Packages shown (the most serious first); the sentence always tells how many there are.
pub const FLAWS_SHOWN: usize = 8;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Severity {
    Unknown,
    Low,
    Medium,
    High,
    Critical,
}

/// One installed package with at least one confirmed flaw: its worst severity, and whether every one is corrected by an update.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Flaw {
    pub package: String,
    pub severity: Severity,
    pub fixed: bool,
}

/// What the card says. `Never` = not read yet; `Reading` = the program runs.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub enum Flaws {
    #[default]
    Never,
    Reading,
    Known(Vec<Flaw>),
    Unreadable,
}

/// arch-audit's answer ⇒ one entry per package, the most serious first. An advisory whose status is « Unknown » (reported,
/// never confirmed by Arch) is not a known flaw. Unreadable answer or failed program ⇒ `Unreadable`, never « no flaw ».
pub fn end_flaws(code: Option<i32>, text: &str) -> Flaws {
    let Some(Json::List(all)) = (code == Some(0)).then(|| Json::read(text.trim()).ok()).flatten() else { return Flaws::Unreadable };
    let mut known: Vec<Flaw> = Vec::new();
    for a in &all {
        let (Some(status), Some(packages)) = (a.field("status").and_then(Json::text), a.field("packages")) else { return Flaws::Unreadable };
        if status == "Unknown" {
            continue;
        }
        let severity = match a.field("severity").and_then(Json::text) {
            Some("Critical") => Severity::Critical,
            Some("High") => Severity::High,
            Some("Medium") => Severity::Medium,
            Some("Low") => Severity::Low,
            _ => Severity::Unknown,
        };
        let fixed = a.field("fixed").and_then(Json::text).is_some();
        for package in packages.list().iter().filter_map(Json::text) {
            match known.iter_mut().find(|f| f.package == package) {
                Some(f) => {
                    f.severity = f.severity.max(severity);
                    f.fixed &= fixed;
                }
                None => known.push(Flaw { package: package.to_string(), severity, fixed }),
            }
        }
    }
    known.sort_by(|a, b| b.severity.cmp(&a.severity).then_with(|| a.package.cmp(&b.package)));
    Flaws::Known(known)
}

/// Sentence of the card.
pub fn phrase_flaws(f: &Flaws, paused: bool) -> String {
    match f {
        Flaws::Known(k) if k.is_empty() => tr!("No known security flaw in the installed software.").into(),
        Flaws::Known(k) => {
            let n = k.len();
            let said = trn!("{} installed package has a known security flaw.", "{} installed packages have a known security flaw.", n);
            let fixed = k.iter().filter(|x| x.fixed).count();
            let then = if fixed == 0 {
                tr!("No correction is published yet: it will arrive with the updates.").to_string()
            } else {
                trn!("The update corrects {} of them.", "The update corrects {} of them.", fixed)
            };
            trf!("{} {}", said, then)
        }
        Flaws::Unreadable => tr!("The list of known flaws could not be read. Check the internet connection.").into(),
        Flaws::Reading => tr!("Checking…").into(),
        Flaws::Never if paused => tr!("Not checked while updates are paused.").into(),
        Flaws::Never => String::new(),
    }
}

/// Rows of the card: (package, severity and correction).
pub fn rows_flaws(f: &Flaws) -> Vec<(String, String)> {
    let Flaws::Known(k) = f else { return Vec::new() };
    k.iter()
        .take(FLAWS_SHOWN)
        .map(|x| {
            let severity = match x.severity {
                Severity::Critical => tr!("Critical"),
                Severity::High => tr!("High"),
                Severity::Medium => tr!("Medium"),
                Severity::Low => tr!("Low"),
                Severity::Unknown => tr!("Severity not published"),
            };
            (x.package.clone(), trf!("{}  ·  {}", severity, if x.fixed { tr!("corrected by the update") } else { tr!("no correction yet") }))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const ANSWER: &str = r#"[
      {"name":"AVG-1","packages":["pam"],"status":"Vulnerable","type":"x","severity":"Medium","fixed":null,"issues":["CVE-1"]},
      {"name":"AVG-2","packages":["openssl","lib32-openssl"],"status":"Fixed","type":"x","severity":"High","fixed":"3.1-1","issues":["CVE-2"]},
      {"name":"AVG-3","packages":["pam"],"status":"Fixed","type":"x","severity":"Critical","fixed":"2-1","issues":["CVE-3"]},
      {"name":"AVG-4","packages":["old"],"status":"Unknown","type":"x","severity":"High","fixed":null,"issues":["CVE-4"]}]"#;

    #[test]
    fn known_flaws_are_one_row_per_package_the_worst_first() {
        let flaw = |p: &str, severity, fixed| Flaw { package: p.into(), severity, fixed };
        let got = end_flaws(Some(0), ANSWER);
        assert_eq!(
            got,
            Flaws::Known(vec![flaw("pam", Severity::Critical, false), flaw("lib32-openssl", Severity::High, true), flaw("openssl", Severity::High, true)]),
            "a package with one flaw left open is not corrected, an unconfirmed report is not a flaw"
        );
        assert_eq!(phrase_flaws(&got, false), "3 installed packages have a known security flaw. The update corrects 2 of them.");
        assert_eq!(rows_flaws(&got)[0], ("pam".to_string(), "Critical  ·  no correction yet".to_string()));
        assert_eq!(rows_flaws(&got)[2].1, "High  ·  corrected by the update");
    }

    #[test]
    fn an_unread_list_is_never_said_safe() {
        for (code, text) in [(Some(1), "[]"), (None, "[]"), (Some(0), ""), (Some(0), "{}"), (Some(0), r#"[{"packages":["a"]}]"#), (Some(0), r#"[{"status":"Fixed"}]"#)] {
            assert_eq!(end_flaws(code, text), Flaws::Unreadable, "{code:?} {text}");
        }
        assert!(phrase_flaws(&Flaws::Unreadable, false).contains("could not be read"));
        assert_eq!(end_flaws(Some(0), "[]\n"), Flaws::Known(Vec::new()));
        assert!(phrase_flaws(&Flaws::Known(Vec::new()), true).starts_with("No known security flaw"));
        assert!(phrase_flaws(&Flaws::Never, true).contains("paused"));
        assert_eq!(phrase_flaws(&Flaws::Never, false), "");
        assert_eq!(phrase_flaws(&Flaws::Reading, true), "Checking…");
    }

    #[test]
    fn the_rows_are_bounded_and_every_severity_is_read() {
        let one = |i: usize, s: &str| format!(r#"{{"packages":["p{i:02}"],"status":"Vulnerable","severity":"{s}","fixed":null}}"#);
        let text = format!("[{}]", ["Low", "Medium", "High", "Critical", "Odd"].iter().cycle().take(12).enumerate().map(|(i, s)| one(i, s)).collect::<Vec<_>>().join(","));
        let f = end_flaws(Some(0), &text);
        let rows = rows_flaws(&f);
        assert_eq!(rows.len(), FLAWS_SHOWN);
        assert_eq!(rows.iter().map(|r| r.0.as_str()).collect::<Vec<_>>(), ["p03", "p08", "p02", "p07", "p01", "p06", "p11", "p00"]);
        assert!(rows[6].1.starts_with("Medium") && rows[7].1.starts_with("Low"));
        assert!(phrase_flaws(&f, false).ends_with("it will arrive with the updates."));
        assert!(rows_flaws(&end_flaws(Some(0), &format!("[{}]", one(1, "Odd"))))[0].1.starts_with("Severity not published"));
    }
}
