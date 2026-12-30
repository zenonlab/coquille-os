//! STATE of the notifications: active notifications, WAITING QUEUE, grouping by application, BOUNDED history,
//! « do not disturb » (manual, fullscreen, exceptions, summary of what was missed). PURE functions (no bus, no
//! screen, the time is passed as an argument): everything that decides is here and tested.
//!
//! 🛑 DECLARED SPACE (machine on for years): `MAX_ACTIVES` live notifications (beyond, the oldest
//! non-critical one is closed), `MAX_HISTORY` entries (eviction of the oldest), history images ≤
//! `MAX_BYTES_IMAGE_HISTORY`, `MAX_APPS_MISSED` applications in the summary. None of these caps is removed.
//! 🛑 COMPLEXITY: all loops run over these bounded collections (≤ 100); grouping in O(N) by
//! table, never a pairwise comparison.

use coquille_foundation::trn;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::time::{Duration, Instant};

use super::request::{Request, Icon, Urgency};

/// Groups (applications) shown at the same time; the others wait (their timer only starts when shown).
pub const MAX_GROUPS_VISIBLE: usize = 3;
/// Cards shown in an EXPANDED group (the most recent); collapsed = the most recent alone.
pub const MAX_CARDS_GROUP_OPEN: usize = 4;
/// Live notifications (shown + waiting).
pub const MAX_ACTIVES: usize = 32;
/// Entries of the history (Super+Shift+N).
pub const MAX_HISTORY: usize = 100;
/// Image kept in the history only if small (128 × 128 × 4): 100 × 64 KiB = 6.4 MiB at worst.
pub const MAX_BYTES_IMAGE_HISTORY: usize = 128 * 128 * 4;
pub const MAX_APPS_MISSED: usize = 32;
pub const MAX_EXCEPTIONS: usize = 64;

/// Closing reason (signal `NotificationClosed`, values of the specification).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Reason {
    Expired = 1,
    Rejected = 2,
    Closed = 3,
    Undefined = 4,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Notif {
    pub id: u32,
    pub d: Request,
    /// « 14:32 », computed by the caller on reception.
    pub hour: String,
    /// Arrival (or replacement) order: larger = more recent.
    pub order: u64,
    /// Moment of the first appearance on screen (`None` = in the waiting queue, timer not started yet).
    pub shown: Option<Instant>,
}

impl Notif {
    pub fn deadline(&self) -> Option<Instant> {
        let ms = self.d.delay.duration_ms()?;
        Some(self.shown? + Duration::from_millis(ms as u64))
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct InputHistory {
    pub id: u32,
    pub key: String,
    pub app: String,
    pub title: String,
    pub body: String,
    pub hour: String,
    pub icon: Icon,
    pub urgency: Urgency,
    /// Arrived during « do not disturb »: never shown as a card.
    pub missed: bool,
}

/// Result of `receive`.
#[derive(Debug, PartialEq, Eq)]
pub struct Receive {
    pub id: u32,
    /// False = put directly into the history (do not disturb): closed at once (reason 4).
    pub shown: bool,
    /// Notifications closed to hold `MAX_ACTIVES` (signal `NotificationClosed` reason 4 to emit).
    pub evicted: Vec<u32>,
    /// 1st notification of this application: list of applications changed (file to write, announced to Settings).
    pub new_app: bool,
}

/// Summary of what was missed, given on LEAVING « do not disturb ».
#[derive(Debug, PartialEq, Eq)]
pub struct Summary {
    pub total: u32,
    /// (application, count), the most missed first.
    pub by_app: Vec<(String, u32)>,
}

impl Summary {
    pub fn title(&self) -> String {
        trn!("{} notification during “Do not disturb”", "{} notifications during “Do not disturb”", self.total)
    }
    pub fn body(&self) -> String {
        self.by_app.iter().map(|(a, n)| if *n > 1 { format!("{a} ×{n}") } else { a.clone() }).collect::<Vec<_>>().join(" · ")
    }
}

/// A group (one application) as shown.
#[derive(Debug)]
pub struct Group<'a> {
    pub key: String,
    pub app: String,
    /// The most recent first.
    pub notifs: Vec<&'a Notif>,
    pub open: bool,
}

/// Grouping key: `desktop-entry` if given (stable), otherwise the application name; case-insensitive.
pub fn key_group(d: &Request) -> String {
    d.input_desktop.as_deref().unwrap_or(&d.app).to_lowercase()
}

/// « Do not disturb » exceptions file: one application per line, `#` = comment, bounded.
pub fn read_exceptions(text: &str) -> Vec<String> {
    text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .map(|l| super::request::bound(l, super::request::MAX_APP).to_lowercase())
        .take(MAX_EXCEPTIONS)
        .collect()
}

#[derive(Default)]
pub struct State {
    actives: Vec<Notif>,
    history: crate::capped::Capped<InputHistory, MAX_HISTORY>,
    /// Expanded card groups (collapsed by default from 2 cards: room on screen is counted).
    open: HashSet<String>,
    /// Collapsed history groups (by default everything is expanded).
    collapsed_history: HashSet<String>,
    exceptions: Vec<String>,
    /// Per-application settings (`rules.rs`), owned by this piece.
    pub apps: Vec<super::rules::App>,
    pub manual: bool,
    pub full_screen: bool,
    missed: BTreeMap<String, u32>,
    next_id: u32,
    order: u64,
}

impl State {
    pub fn new(exceptions: Vec<String>) -> Self {
        State { exceptions, next_id: 1, ..Default::default() }
    }

    pub fn do_not_disturb(&self) -> bool {
        self.manual || self.full_screen
    }

    fn is_exception(&self, d: &Request) -> bool {
        let app = d.app.to_lowercase();
        let input = d.input_desktop.as_deref().map(str::to_lowercase);
        self.exceptions.iter().any(|e| *e == app || input.as_deref() == Some(e.as_str()))
    }

    fn new_id(&mut self) -> u32 {
        let id = self.next_id;
        // 0 is reserved by the specification (« no replacement »): we skip it when wrapping back to zero.
        self.next_id = self.next_id.wrapping_add(1).max(1);
        id
    }

    /// Receives a `Notify` request. Replacement in place if `replaces` names a LIVE notification (same id,
    /// timer restarted if it was shown); otherwise a new id (specification).
    pub fn receive(&mut self, d: Request, hour: String, now: Instant) -> Receive {
        self.order += 1;
        let order = self.order;
        if d.replaces != 0
            && let Some(n) = self.actives.iter_mut().find(|n| n.id == d.replaces)
        {
            n.shown = n.shown.map(|_| now);
            n.d = d;
            n.hour = hour;
            n.order = order;
            return Receive { id: n.id, shown: true, evicted: Vec::new(), new_app: false };
        }
        let id = self.new_id();
        let key = key_group(&d);
        let new_app = super::rules::note(&mut self.apps, &key, &d.app);
        let rule = super::rules::rule(&self.apps, &key);
        // Application muted by the user: DROPPED (neither card nor history), id returned anyway (specification).
        if !rule.allowed {
            return Receive { id, shown: false, evicted: Vec::new(), new_app };
        }
        if self.do_not_disturb() && d.urgency != Urgency::Critical && !self.is_exception(&d) && !rule.priority {
            let app = if d.app.is_empty() { "Notification".to_string() } else { d.app.clone() };
            if let Some(n) = self.missed.get_mut(&app) {
                *n = n.saturating_add(1);
            } else if self.missed.len() < MAX_APPS_MISSED {
                self.missed.insert(app, 1);
            }
            let n = Notif { id, d, hour, order, shown: None };
            self.tidy(n, true);
            return Receive { id, shown: false, evicted: Vec::new(), new_app };
        }
        // Banners off: centre only (history), never a card.
        if !rule.banners {
            self.tidy(Notif { id, d, hour, order, shown: None }, false);
            return Receive { id, shown: false, evicted: Vec::new(), new_app };
        }
        self.actives.push(Notif { id, d, hour, order, shown: None });
        let mut evicted = Vec::new();
        while self.actives.len() > MAX_ACTIVES {
            // The oldest non-critical one; all critical ⇒ simply the oldest (the cap ALWAYS holds).
            let i = self
                .actives
                .iter()
                .enumerate()
                .filter(|(_, n)| n.d.urgency != Urgency::Critical)
                .min_by_key(|(_, n)| n.order)
                .or_else(|| self.actives.iter().enumerate().min_by_key(|(_, n)| n.order))
                .map(|(i, _)| i)
                .unwrap_or(0);
            let n = self.actives.remove(i);
            evicted.push(n.id);
            self.tidy(n, false);
        }
        Receive { id, shown: true, evicted, new_app }
    }

    /// Puts into the history (except `transient`), cap held by evicting the oldest.
    fn tidy(&mut self, n: Notif, missed: bool) {
        if n.d.transient {
            return;
        }
        let icon = match n.d.icon {
            Icon::Pixels(ref p) if p.bytes.len() > MAX_BYTES_IMAGE_HISTORY => Icon::None,
            ref i => i.clone(),
        };
        self.history.push_front(InputHistory {
            id: n.id,
            key: key_group(&n.d),
            app: n.d.app.clone(),
            title: n.d.title,
            body: n.d.body,
            hour: n.hour,
            icon,
            urgency: n.d.urgency,
            missed,
        });
    }

    /// Closes a live notification. `Closed` (the application removes it, CloseNotification) ⇒ out of the history;
    /// the other reasons ⇒ history. `false` = unknown.
    pub fn close(&mut self, id: u32, reason: Reason) -> bool {
        let Some(i) = self.actives.iter().position(|n| n.id == id) else { return false };
        let n = self.actives.remove(i);
        if reason != Reason::Closed {
            self.tidy(n, false);
        }
        true
    }

    pub fn active(&self, id: u32) -> Option<&Notif> {
        self.actives.iter().find(|n| n.id == id)
    }

    /// Closes all expired notifications (shown for longer than their timeout). Returns their ids.
    pub fn expire(&mut self, now: Instant) -> Vec<u32> {
        let expired: Vec<u32> = self.actives.iter().filter(|n| n.deadline().is_some_and(|e| e <= now)).map(|n| n.id).collect();
        for id in &expired {
            self.close(*id, Reason::Expired);
        }
        expired
    }

    /// Next deadline (the piece's timer is set on it); `None` = nothing must expire.
    pub fn next_deadline(&self) -> Option<Instant> {
        self.actives.iter().filter_map(Notif::deadline).min()
    }

    /// Groups by application: key ⇒ indices of the notifications. O(N) by table.
    fn by_group(&self) -> HashMap<String, Vec<usize>> {
        let mut g: HashMap<String, Vec<usize>> = HashMap::new();
        for (i, n) in self.actives.iter().enumerate() {
            g.entry(key_group(&n.d)).or_default().push(i);
        }
        g
    }

    /// The groups on screen, the most recently active on top. QUEUE rule: a group already shown stays;
    /// the free places go to the waiting groups, critical first then first arrived.
    pub fn groups_visible(&self) -> Vec<Group<'_>> {
        let groups = self.by_group();
        let mut affiches: Vec<(&String, &Vec<usize>)> = groups.iter().filter(|(_, v)| v.iter().any(|&i| self.actives[i].shown.is_some())).collect();
        let mut wait: Vec<(&String, &Vec<usize>)> = groups.iter().filter(|(_, v)| v.iter().all(|&i| self.actives[i].shown.is_none())).collect();
        wait.sort_by_key(|(_, v)| {
            let critical = v.iter().any(|&i| self.actives[i].d.urgency == Urgency::Critical);
            (!critical, v.iter().map(|&i| self.actives[i].order).min().unwrap_or(0))
        });
        let free = MAX_GROUPS_VISIBLE.saturating_sub(affiches.len());
        affiches.extend(wait.into_iter().take(free));
        let mut output: Vec<Group<'_>> = affiches
            .into_iter()
            .map(|(key, v)| {
                let mut notifs: Vec<&Notif> = v.iter().map(|&i| &self.actives[i]).collect();
                notifs.sort_by_key(|n| std::cmp::Reverse(n.order));
                Group { key: key.clone(), app: notifs[0].d.app.clone(), open: self.open.contains(key.as_str()), notifs }
            })
            .collect();
        output.sort_by_key(|g| std::cmp::Reverse(g.notifs[0].order));
        output
    }

    /// Live notifications that are not on screen (waiting queue).
    pub fn en_wait(&self) -> usize {
        let visible_items: usize = self.groups_visible().iter().map(|g| g.notifs.len()).sum();
        self.actives.len() - visible_items
    }

    /// Starts the timer of the notifications of the visible groups (to call after each change).
    pub fn display(&mut self, now: Instant) {
        let ids: Vec<u32> = self.groups_visible().iter().flat_map(|g| g.notifs.iter().map(|n| n.id)).collect();
        for n in self.actives.iter_mut().filter(|n| ids.contains(&n.id) && n.shown.is_none()) {
            n.shown = Some(now);
        }
    }

    pub fn toggle_group(&mut self, key: &str) {
        if !self.open.remove(key) {
            self.open.insert(key.to_string());
        }
    }

    pub fn toggle_group_history(&mut self, key: &str) {
        if !self.collapsed_history.remove(key) {
            self.collapsed_history.insert(key.to_string());
        }
    }

    /// Changes « do not disturb » (`None` = unchanged). Going from on to off with something missed ⇒ `Some(Summary)`.
    pub fn set_do_not_disturb(&mut self, manual: Option<bool>, full_screen: Option<bool>) -> Option<Summary> {
        let before = self.do_not_disturb();
        if let Some(m) = manual {
            self.manual = m;
        }
        if let Some(p) = full_screen {
            self.full_screen = p;
        }
        if !before || self.do_not_disturb() || self.missed.is_empty() {
            return None;
        }
        let mut by_app: Vec<(String, u32)> = std::mem::take(&mut self.missed).into_iter().collect();
        by_app.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
        Some(Summary { total: by_app.iter().map(|(_, n)| *n).fold(0u32, u32::saturating_add), by_app })
    }

    /// History, the most recent first.
    pub fn history(&self) -> impl Iterator<Item = &InputHistory> {
        self.history.iter()
    }

    /// History grouped by application (order: the most recent application first; in a group, the most recent
    /// first) with the collapsed state. O(N) by table.
    pub fn groups_history(&self) -> Vec<(String, bool, Vec<&InputHistory>)> {
        let mut order: Vec<String> = Vec::new();
        let mut g: HashMap<&str, Vec<&InputHistory>> = HashMap::new();
        for e in &self.history {
            let v = g.entry(e.key.as_str()).or_default();
            if v.is_empty() {
                order.push(e.key.clone());
            }
            v.push(e);
        }
        order
            .into_iter()
            .map(|c| {
                let v = g.remove(c.as_str()).unwrap_or_default();
                let collapsed = self.collapsed_history.contains(&c);
                (c, collapsed, v)
            })
            .collect()
    }

    pub fn erase_history(&mut self) {
        self.history.clear();
        self.collapsed_history.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::request::{Delay, Request, Icon, Pixels, Urgency};

    fn d(app: &str, title: &str) -> Request {
        Request {
            app: app.into(),
            replaces: 0,
            icon: Icon::None,
            title: title.into(),
            body: String::new(),
            actions: vec![],
            urgency: Urgency::Normal,
            delay: Delay::Default,
            transient: false,
            input_desktop: None,
        }
    }

    fn received(e: &mut State, request: Request, t: Instant) -> u32 {
        let r = e.receive(request, "12:00".into(), t);
        e.display(t);
        r.id
    }

    /// One more than the screen shows.
    fn four_apps(e: &mut State, t: Instant) {
        for a in ["A", "B", "C", "D"] {
            received(e, d(a, "x"), t);
        }
    }

    fn apps_visible(e: &State) -> Vec<String> {
        e.groups_visible().iter().map(|g| g.app.clone()).collect()
    }

    #[test]
    fn queue_beyond_three_groups_and_timer_at_first_show() {
        let t0 = Instant::now();
        let mut e = State::new(vec![]);
        four_apps(&mut e, t0);
        let vis = apps_visible(&e);
        assert_eq!(vis, vec!["C", "B", "A"], "D waits, the most recent on top");
        assert_eq!(e.en_wait(), 1);
        let id_d = e.actives.iter().find(|n| n.d.app == "D").unwrap().id;
        assert!(e.active(id_d).unwrap().shown.is_none(), "timer not started while waiting");
        // A, B, C expire at t0 + 5 s; D takes the freed place and its timer starts at THAT moment.
        let t5 = t0 + Duration::from_millis(5_000);
        assert_eq!(e.next_deadline(), Some(t5));
        assert_eq!(e.expire(t5).len(), 3);
        e.display(t5);
        assert_eq!(e.active(id_d).unwrap().shown, Some(t5));
        assert_eq!(e.next_deadline(), Some(t5 + Duration::from_millis(5_000)));
        assert_eq!(e.history().count(), 3);
    }

    #[test]
    fn per_app_rules_muted_center_only_priority() {
        let t = Instant::now();
        let mut e = State::new(vec![]);
        let r = e.receive(d("Coupee", "x"), "12:00".into(), t);
        assert!(r.new_app && r.shown, "1st notification: application noted, card shown");
        assert!(!e.receive(d("Coupee", "y"), "12:00".into(), t).new_app);
        e.apps.iter_mut().find(|a| a.key == "coupee").unwrap().rule.allowed = false;
        let before = e.history().count();
        assert!(!e.receive(d("Coupee", "z"), "12:00".into(), t).shown);
        assert_eq!(e.history().count(), before, "muted: neither card nor history");
        received(&mut e, d("Centre", "a"), t);
        e.apps.iter_mut().find(|a| a.key == "centre").unwrap().rule.banners = false;
        let before = e.history().count();
        assert!(!e.receive(d("Centre", "b"), "12:00".into(), t).shown, "banners off: no card");
        assert_eq!(e.history().count(), before + 1, "but put into the centre");
        received(&mut e, d("Urgent", "a"), t);
        e.apps.iter_mut().find(|a| a.key == "urgent").unwrap().rule.priority = true;
        e.manual = true;
        assert!(e.receive(d("Urgent", "b"), "12:00".into(), t).shown, "priority: goes through Do not disturb");
        assert!(!e.receive(d("Autre", "b"), "12:00".into(), t).shown, "the others stay held");
    }

    #[test]
    fn critical_jumps_the_queue_and_never_expires() {
        let t = Instant::now();
        let mut e = State::new(vec![]);
        four_apps(&mut e, t);
        let mut c = d("Batterie", "5 %");
        c.urgency = Urgency::Critical;
        c.delay = Delay::Never;
        let id_c = received(&mut e, c, t);
        let id_a = e.actives.iter().find(|n| n.d.app == "A").unwrap().id;
        e.close(id_a, Reason::Rejected);
        e.display(t);
        let vis = apps_visible(&e);
        assert!(vis.contains(&"Batterie".to_string()) && !vis.contains(&"D".to_string()), "{vis:?}");
        assert!(e.expire(t + Duration::from_secs(3600)).iter().all(|&i| i != id_c));
        assert!(e.active(id_c).is_some());
    }

    #[test]
    fn per_app_grouping_collapsed_then_expanded() {
        let t = Instant::now();
        let mut e = State::new(vec![]);
        received(&mut e, d("Discord", "un"), t);
        received(&mut e, d("Firefox", "f"), t);
        received(&mut e, d("discord", "deux"), t);
        let mut with_input = d("Vesktop", "trois");
        with_input.input_desktop = Some("Discord".into());
        received(&mut e, with_input, t);
        let g = e.groups_visible();
        assert_eq!(g.len(), 2);
        assert_eq!(g[0].key, "discord");
        assert_eq!(g[0].notifs.iter().map(|n| n.d.title.as_str()).collect::<Vec<_>>(), vec!["trois", "deux", "un"]);
        assert!(!g[0].open);
        e.toggle_group("discord");
        assert!(e.groups_visible()[0].open);
        e.toggle_group("discord");
        assert!(!e.groups_visible()[0].open);
    }

    #[test]
    fn replacement_keeps_id_and_restarts_timer() {
        let t0 = Instant::now();
        let mut e = State::new(vec![]);
        let id = received(&mut e, d("Lecteur", "Titre 1"), t0);
        let mut r = d("Lecteur", "Titre 2");
        r.replaces = id;
        let t2 = t0 + Duration::from_secs(2);
        let rec = e.receive(r, "12:01".into(), t2);
        assert_eq!(rec.id, id);
        assert_eq!(e.active(id).unwrap().d.title, "Titre 2");
        assert_eq!(e.next_deadline(), Some(t2 + Duration::from_secs(5)));
        let mut unknown = d("Lecteur", "x");
        unknown.replaces = 999;
        assert_ne!(e.receive(unknown, String::new(), t2).id, 999, "remplacement d'un id mort = nouvel id");
    }

    #[test]
    fn active_bounds_and_history() {
        let t = Instant::now();
        let mut e = State::new(vec![]);
        let mut evicted = 0;
        for i in 0..(MAX_ACTIVES + 5) {
            evicted += e.receive(d(&format!("app{i}"), "x"), String::new(), t).evicted.len();
        }
        assert_eq!(e.actives.len(), MAX_ACTIVES);
        assert_eq!(evicted, 5);
        for i in 0..(MAX_HISTORY * 2) {
            let id = e.receive(d("h", &i.to_string()), String::new(), t).id;
            e.close(id, Reason::Rejected);
        }
        assert_eq!(e.history().count(), MAX_HISTORY);
        assert_eq!(e.history().next().unwrap().title, (MAX_HISTORY * 2 - 1).to_string(), "most recent first");
        // Closed by the application or transient: out of the history.
        let n = e.history().count();
        let id = e.receive(d("h", "removed"), String::new(), t).id;
        assert!(e.close(id, Reason::Closed));
        let mut tr = d("h", "ephemeral");
        tr.transient = true;
        let id = e.receive(tr, String::new(), t).id;
        e.close(id, Reason::Expired);
        assert_eq!(e.history().count(), n);
        assert!(!e.close(424242, Reason::Rejected));
    }

    #[test]
    fn big_image_outside_history() {
        let t = Instant::now();
        let mut e = State::new(vec![]);
        let mut g = d("Img", "x");
        g.icon = Icon::Pixels(Pixels { width: 256, height: 256, step: 1024, alpha: true, bytes: std::rc::Rc::new(vec![0; 256 * 1024]) });
        let id = e.receive(g, String::new(), t).id;
        e.close(id, Reason::Rejected);
        assert_eq!(e.history().next().unwrap().icon, Icon::None);
    }

    #[test]
    fn do_not_disturb_stores_exceptions_critical_and_summary_on_exit() {
        let t = Instant::now();
        let mut e = State::new(read_exceptions("# comment\nRéveil\n\n"));
        assert_eq!(e.set_do_not_disturb(Some(true), None), None);
        for _ in 0..2 {
            assert!(!e.receive(d("Discord", "x"), String::new(), t).shown);
        }
        assert!(!e.receive(d("Firefox", "x"), String::new(), t).shown);
        assert!(e.receive(d("réveil", "debout"), String::new(), t).shown, "exception, case ignored");
        let mut c = d("Batterie", "5 %");
        c.urgency = Urgency::Critical;
        assert!(e.receive(c, String::new(), t).shown, "critique passe toujours");
        assert!(e.history().filter(|h| h.missed).count() == 3);
        // Fullscreen during the manual mode: leaving the manual mode does not summarise yet (still on).
        e.set_do_not_disturb(None, Some(true));
        assert_eq!(e.set_do_not_disturb(Some(false), None), None);
        let r = e.set_do_not_disturb(None, Some(false)).unwrap();
        assert_eq!(r.total, 3);
        assert_eq!(r.by_app, vec![("Discord".into(), 2), ("Firefox".into(), 1)]);
        assert_eq!(r.title(), "3 notifications during “Do not disturb”");
        assert_eq!(r.body(), "Discord ×2 · Firefox");
        // Already summarised: a new exit without anything missed returns nothing.
        e.set_do_not_disturb(Some(true), None);
        assert_eq!(e.set_do_not_disturb(Some(false), None), None);
    }

    #[test]
    fn history_grouped_by_app_and_collapsible() {
        let t = Instant::now();
        let mut e = State::new(vec![]);
        for (a, x) in [("Discord", "1"), ("Firefox", "2"), ("Discord", "3")] {
            let id = e.receive(d(a, x), String::new(), t).id;
            e.close(id, Reason::Rejected);
        }
        let g = e.groups_history();
        assert_eq!(g.iter().map(|(c, _, v)| (c.as_str(), v.len())).collect::<Vec<_>>(), vec![("discord", 2), ("firefox", 1)]);
        assert!(!g[0].1);
        e.toggle_group_history("discord");
        assert!(e.groups_history()[0].1);
        e.erase_history();
        assert!(e.groups_history().is_empty());
    }

    #[test]
    fn exceptions_bounded() {
        let big: String = (0..500).map(|i| format!("app{i}\n")).collect();
        assert_eq!(read_exceptions(&big).len(), MAX_EXCEPTIONS);
    }

    #[test]
    fn id_zero_never_assigned() {
        let mut e = State::new(vec![]);
        e.next_id = u32::MAX;
        assert_eq!(e.new_id(), u32::MAX);
        assert_eq!(e.new_id(), 1);
    }
}
