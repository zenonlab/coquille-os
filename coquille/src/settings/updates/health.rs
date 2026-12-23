//! Health of the computer after an automatic update: what was observed, what is sick (pure).

/// What the root script observed, one `key value` line each on its standard output (pacman's own output goes to
/// the journal): `pre N`, `pacman CODE`, `dk CODE`, `failed-before UNIT`, `failed-after UNIT`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Observed {
    pub pre: Option<u32>,
    pub pacman: Option<i32>,
    pub dk: Option<i32>,
    pub failed_before: Vec<String>,
    pub failed_after: Vec<String>,
}

/// Standard output of maj-auto.sh ⇒ what it observed; unknown lines ignored (pacman's are on stderr). PURE.
pub fn read_observed(t: &str) -> Observed {
    let mut o = Observed::default();
    for l in t.lines() {
        let Some((k, v)) = l.trim().split_once(' ') else { continue };
        let v = v.trim();
        match k {
            "pre" => o.pre = v.parse().ok(),
            "pacman" => o.pacman = v.parse().ok(),
            "dk" => o.dk = v.parse().ok(),
            "failed-before" => o.failed_before.push(v.to_string()),
            "failed-after" => o.failed_after.push(v.to_string()),
            _ => {}
        }
    }
    o
}

/// What the user side checked once the root script returned. `None` = nothing to ask (no graphical session).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Checked {
    /// `/usr/bin/coquille --version` of the NEW binary ended with 0 (its libraries load).
    pub coquille_starts: bool,
    /// coquille.service still active (Type=dbus: its name is on the bus).
    pub coquille_answers: Option<bool>,
    /// Hyprland's socket answers `j/clients`.
    pub hyprland_answers: Option<bool>,
    /// The installed Hyprland binary (with the libraries just updated) still accepts OUR config.
    pub hyprland_config: Option<bool>,
}

/// One reason the system is not healthy after the update.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Sickness {
    /// pacman's code is not 0 (or unreadable: `None`).
    Pacman(Option<i32>),
    /// `pacman -Dk` reports a missing dependency or a conflict (or was not read).
    Dependencies,
    /// Units failed AFTER the update that had not failed before.
    FailedUnits(Vec<String>),
    CoquilleStarts,
    CoquilleAnswers,
    HyprlandAnswers,
    HyprlandConfig,
}

impl Sickness {
    /// Journal word (English, read by the VM routes).
    pub fn word(&self) -> String {
        match self {
            Sickness::Pacman(c) => format!("pacman code {c:?}"),
            Sickness::Dependencies => "pacman -Dk unclean".into(),
            Sickness::FailedUnits(u) => format!("failed units {}", u.join(",")),
            Sickness::CoquilleStarts => "new coquille binary does not start".into(),
            Sickness::CoquilleAnswers => "coquille does not answer".into(),
            Sickness::HyprlandAnswers => "Hyprland does not answer".into(),
            Sickness::HyprlandConfig => "Hyprland refuses the config".into(),
        }
    }
}

/// THE health verdict after pacman: empty = healthy, otherwise every reason. 🛑 A unit that had ALREADY failed before
/// the update is not the update's doing (otherwise one old failure would roll every update back forever); a check that
/// could not be asked (`None`: no session) is not a sickness, `Some(false)` is. PURE.
pub fn health(o: &Observed, c: &Checked) -> Vec<Sickness> {
    let mut s = vec![];
    if o.pacman != Some(0) {
        s.push(Sickness::Pacman(o.pacman));
    }
    if o.dk != Some(0) {
        s.push(Sickness::Dependencies);
    }
    let new: Vec<String> = o.failed_after.iter().filter(|u| !o.failed_before.contains(u)).cloned().collect();
    if !new.is_empty() {
        s.push(Sickness::FailedUnits(new));
    }
    if !c.coquille_starts {
        s.push(Sickness::CoquilleStarts);
    }
    if c.coquille_answers == Some(false) {
        s.push(Sickness::CoquilleAnswers);
    }
    if c.hyprland_answers == Some(false) {
        s.push(Sickness::HyprlandAnswers);
    }
    if c.hyprland_config == Some(false) {
        s.push(Sickness::HyprlandConfig);
    }
    s
}
