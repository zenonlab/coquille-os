//! The two NAMES every layer of the core speaks: which piece (`NamePiece`), which surface (`IdSurface`). A leaf crate
//! (22/12/2026): the bus carries them in its events, the bridge and the contract of the pieces use them, so none of
//! those layers needs the one above it. 🛑 Names only: no behaviour, no dependency.

/// Name of each piece. 🛑 CLOSED and stable list: it is also the public name of `fr.coquille.Coquille.Ouvrir`
/// (Hyprland shortcuts). Adding a piece = a variant here + a line in `pieces.rs`, nothing else.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum NamePiece {
    Bar,
    Dock,
    Launcher,
    Notifications,
    Osd,
    Settings,
    ModeGame,
    Disks,
    Capture,
    Dashboard,
    Dictation,
    Corners,
    Preview,
    Password,
    /// Login screen: SEPARATE program (`coquille accueil`, greeter account), NEVER in `ALL` nor in the
    /// desktop's registry (the desktop has exactly the 14 pieces of `ALL`, tests `registry_full` and route 01).
    Home,
}

impl NamePiece {
    pub const ALL: [NamePiece; 14] = [
        NamePiece::Bar,
        NamePiece::Dock,
        NamePiece::Launcher,
        NamePiece::Notifications,
        NamePiece::Osd,
        NamePiece::Settings,
        NamePiece::ModeGame,
        NamePiece::Disks,
        NamePiece::Capture,
        NamePiece::Dashboard,
        NamePiece::Dictation,
        NamePiece::Corners,
        NamePiece::Preview,
        NamePiece::Password,
    ];

    pub fn text(self) -> &'static str {
        match self {
            NamePiece::Bar => "barre",
            NamePiece::Dock => "dock",
            NamePiece::Launcher => "lanceur",
            NamePiece::Notifications => "notifications",
            NamePiece::Osd => "osd",
            NamePiece::Settings => "reglages",
            NamePiece::ModeGame => "mode-jeu",
            NamePiece::Disks => "disques",
            NamePiece::Capture => "capture",
            NamePiece::Dashboard => "tableau",
            NamePiece::Dictation => "dictee",
            NamePiece::Corners => "coins",
            NamePiece::Preview => "apercu",
            NamePiece::Password => "motdepasse",
            NamePiece::Home => "accueil",
        }
    }

    pub fn from_text(t: &str) -> Option<NamePiece> {
        NamePiece::ALL.into_iter().find(|n| n.text() == t)
    }
}

/// Handle of a surface (returned by `Context::create_surface`): (slot, generation), so an identifier kept after its
/// surface was destroyed never designates the next one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IdSurface {
    slot: usize,
    generation: u32,
}

impl IdSurface {
    /// 🛑 The bridge ALONE makes one, from its own slots (guard `pieces::a_surface_id_comes_from_the_bridge`).
    pub fn new(slot: usize, generation: u32) -> Self {
        IdSurface { slot, generation }
    }
    pub fn slot(self) -> usize {
        self.slot
    }
    pub fn generation(self) -> u32 {
        self.generation
    }
    #[cfg(any(test, feature = "essais"))]
    pub fn for_test(slot: usize) -> Self {
        IdSurface::new(slot, 0)
    }
}
