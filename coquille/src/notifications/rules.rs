//! Notifications ADJUSTABLE PER APPLICATION (function 16, 01/12/2026; PURE, tested). The best of both: Windows 11
//! (allow, banners, priority that passes « Do not disturb ») + macOS (banner style or centre only).
//! Three switches per application:
//! - `allowed`: false ⇒ notification DROPPED (neither card nor history);
//! - `banners`: false ⇒ filed in the centre only, no card;
//! - `priority`: passes « Do not disturb » (like an exception of `ne-pas-deranger.txt`, always read).
//! File `$XDG_CONFIG_HOME/coquille/notifications-applis.txt`: one line `key<TAB>nom<TAB>abp` (bits 0/1), written
//! by the notifications piece ALONE (owner), on an application's first notification and on each setting.
//! 🛑 Declared space: `MAX_APPS` lines; beyond, the oldest WITHOUT a changed setting is forgotten (an adjusted
//! application is never lost silently; all adjusted ⇒ the new one is not noted, default setting).

pub const FILE: &str = "notifications-applis.txt";
pub const MAX_APPS: usize = 200;
/// Prefix of the `Ouvrir notifications` argument that changes a rule: `regle:<abp>:<key>` (bus contract).
pub use crate::bus::CHANGE_RULE_NOTIFICATIONS as CHANGE;

/// Public announcement (contract `bus::Announcement::AppsNotifications`), sorted by name.
pub fn announcement(apps: &[App]) -> crate::bus::Announcement {
    let mut v: Vec<(String, String, [bool; 3])> = apps.iter().map(|a| (a.key.clone(), a.name.clone(), [a.rule.allowed, a.rule.banners, a.rule.priority])).collect();
    v.sort_by_key(|(_, name, _)| name.to_lowercase());
    crate::bus::Announcement::AppsNotifications(v)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rule {
    pub allowed: bool,
    pub banners: bool,
    pub priority: bool,
}

impl Default for Rule {
    fn default() -> Self {
        Rule { allowed: true, banners: true, priority: false }
    }
}

impl Rule {
    pub fn code(self) -> String {
        [self.allowed, self.banners, self.priority].iter().map(|b| if *b { '1' } else { '0' }).collect()
    }

    pub fn from_code(c: &str) -> Option<Rule> {
        let b: Vec<bool> = c.chars().map(|x| x == '1').collect();
        (c.len() == 3 && c.chars().all(|x| x == '0' || x == '1')).then(|| Rule { allowed: b[0], banners: b[1], priority: b[2] })
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct App {
    pub key: String,
    pub name: String,
    pub rule: Rule,
}

pub fn read(text: &str) -> Vec<App> {
    let mut v: Vec<App> = Vec::new();
    for l in text.lines() {
        let c: Vec<&str> = l.split('\t').collect();
        if c.len() != 3 || c[0].is_empty() || v.iter().any(|a| a.key == c[0]) {
            continue;
        }
        if let Some(rule) = Rule::from_code(c[2]) {
            v.push(App { key: c[0].into(), name: c[1].into(), rule });
        }
        if v.len() == MAX_APPS {
            break;
        }
    }
    v
}

pub fn write(apps: &[App]) -> String {
    apps.iter().map(|a| format!("{}\t{}\t{}\n", clean(&a.key), clean(&a.name), a.rule.code())).collect()
}

fn clean(s: &str) -> String {
    s.chars().map(|c| if c == '\t' || c == '\n' || c == '\r' { ' ' } else { c }).collect()
}

pub fn rule(apps: &[App], key: &str) -> Rule {
    apps.iter().find(|a| a.key == key).map(|a| a.rule).unwrap_or_default()
}

/// Notes an application seen (first notification). True = the list changed (to write and to announce).
pub fn note(apps: &mut Vec<App>, key: &str, name: &str) -> bool {
    if key.is_empty() || apps.iter().any(|a| a.key == key) {
        return false;
    }
    if apps.len() >= MAX_APPS {
        let Some(i) = apps.iter().position(|a| a.rule == Rule::default()) else { return false };
        apps.remove(i);
    }
    apps.push(App { key: key.into(), name: if name.is_empty() { key.into() } else { name.into() }, rule: Rule::default() });
    true
}

/// Argument `regle:<abp>:<key>` ⇒ rule changed. True = changed.
pub fn change(apps: &mut [App], argument: &str) -> bool {
    let Some((code, key)) = argument.strip_prefix(CHANGE).and_then(|r| r.split_once(':')) else { return false };
    let (Some(r), Some(a)) = (Rule::from_code(code), apps.iter_mut().find(|a| a.key == key)) else { return false };
    let change = a.rule != r;
    a.rule = r;
    change
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip_and_change() {
        let mut v = Vec::new();
        assert!(note(&mut v, "firefox", "Firefox"));
        assert!(!note(&mut v, "firefox", "Firefox"), "already noted");
        assert!(note(&mut v, "thunar", ""));
        assert_eq!(v[1].name, "thunar", "absent name ⇒ the key");
        assert!(!change(&mut v, "regle:110:firefox"), "default rule asked again ⇒ nothing");
        assert!(change(&mut v, "regle:100:firefox"));
        assert!(!change(&mut v, "regle:100:firefox"), "same rule ⇒ nothing");
        assert!(!change(&mut v, "regle:12:firefox") && !change(&mut v, "regle:000:inconnue"));
        assert_eq!(rule(&v, "firefox"), Rule { allowed: true, banners: false, priority: false });
        assert!(change(&mut v, "regle:011:firefox"));
        assert_eq!(read(&write(&v)), v);
        assert_eq!(rule(&v, "jamais-vue"), Rule::default());
        assert_eq!(read("a\tA\t1x1\nb\tB\t101\nb\tB2\t000\n"), vec![App { key: "b".into(), name: "B".into(), rule: Rule { allowed: true, banners: false, priority: true } }]);
    }

    #[test]
    fn ceiling_never_loses_a_configured_app() {
        let mut v: Vec<App> = (0..MAX_APPS).map(|i| App { key: format!("a{i}"), name: String::new(), rule: Rule::default() }).collect();
        v[0].rule.allowed = false;
        assert!(note(&mut v, "neuve", "Neuve"));
        assert_eq!(v.len(), MAX_APPS);
        assert!(v.iter().any(|a| a.key == "a0"), "the adjusted one stays");
        assert!(!v.iter().any(|a| a.key == "a1"), "the oldest unadjusted one leaves");
        v.iter_mut().for_each(|a| a.rule.priority = true);
        assert!(!note(&mut v, "encore", ""), "all adjusted ⇒ not noted");
    }
}
