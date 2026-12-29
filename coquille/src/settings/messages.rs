//! What Settings sends to ITSELF: the D-Bus replies it waits for (`Wait`) and the gestures of its window (`Action`).
//! 🛑 A variant added to `Action` needs a key or a typed exception (`keys.rs`, test `every_action_has_a_key_or_a_typed_exception`).

use super::*;
use crate::bus::hypr::shortcuts::Held;

/// A radio of the system (see `Wait::Radio`): which property is switched, and where it is read again.
#[derive(Clone, Debug)]
pub(super) enum Radio {
    Wifi,
    /// Adapter path.
    Bluetooth(String),
}

impl Radio {
    pub(super) fn label(&self) -> &'static str {
        match self {
            Radio::Wifi => "Wi-Fi",
            Radio::Bluetooth(_) => "Bluetooth",
        }
    }
}

/// Why a D-Bus reply is awaited.
#[derive(Clone, Debug)]
pub(super) enum Wait {
    NmMain,
    NmDevices,
    NmDevice(String),
    /// Path kept for the error message (`{:?}`), not for the reply (the device is already retained).
    NmWithoutThread(#[allow(dead_code)] String),
    NmPoint(String),
    NmConnections,
    NmConnection(String),
    BzObjects,
    BzRecording,
    /// The shell asked to be the DEFAULT agent: its success is journaled (route 19 waits for it, 20/12/2026).
    BzDefault,
    /// Action of which only the ERROR matters (said in the status line), with its label.
    Action(&'static str),
    /// Pairing started by the user: succeeded ⇒ connection.
    BzPairing(String),
    /// Date and language (date.rs): properties of timedate1, of locale1, list of the time zones.
    TdProps,
    LcProps,
    TdTimezones,
    /// Change asked (time zone, automatic time, language): succeeded ⇒ read again; error ⇒ said (label).
    Date(&'static str),
    /// Power (alimentation.rs): is the profiles daemon ALREADY running (never woken to display);
    /// its properties; the battery (UPower); a changed profile (succeeded ⇒ read again, error ⇒ said).
    PpdPresent,
    PpdProps,
    Battery,
    /// Battery health (power.rs): the REAL devices of UPower (`EnumerateDevices`), then each one's properties
    /// (`Type`, `PowerSupply`, `Capacity`).
    BatteryDevices,
    BatteryHealth,
    /// Ethernet (ethernet.rs): the devices of NetworkManager, each one's properties (ethernet kept), its cable
    /// (`Device.Wired`), its IPv4 address (`IP4Config`); the path is the device's.
    EthernetDevices,
    EthernetDevice(String),
    EthernetWired(String),
    EthernetBluetooth(String),
    EthernetIp(String),
    /// Computer name (computer_name.rs): hostname1's properties; a change asked (succeeded ⇒ read again, error ⇒
    /// said with its label).
    HostProps,
    Host(&'static str),
    /// `OnBattery` of the UPower daemon (battery usage per application).
    OnBattery,
    Power(&'static str),
    /// Radio switched (Wi-Fi `WirelessEnabled`, Bluetooth `Powered`): succeeded ⇒ the property READ AGAIN (both
    /// services announce it AFTER their reply, route 73 of 06/12; a radio already switched answers here, else its
    /// key waits for the announcement: keys_piece.rs); error ⇒ said (label). 🛑 NEVER a plain `set_prop` for a radio.
    Radio(Radio),
    /// The adapter's properties read again after `Radio::Bluetooth` (path kept: several adapters may exist).
    BzAdapter(String),
    /// Private network (reseau_prive_piece.rs): active connections of NetworkManager, then each of them (uuid, state).
    VpnActives,
    VpnActive(String),
    /// OpenVPN (gap 10/21): imported connection found again by its uuid; its settings read again (`true` = with
    /// the form's username, otherwise made private after the import); rewritten (`true` = then activated).
    OvpnImported,
    OvpnSettings(String, bool),
    OvpnWritten(String, bool),
    /// Connection sharing (partage_connexion_piece.rs): its password (`GetSecrets`), its connection rewritten
    /// (`Update`, succeeded ⇒ activated).
    ShareSecrets,
    ShareWritten(String),
    /// Fingerprint (gap 14/21, fingerprint_piece.rs): fprintd's reader, then its enrolled fingers.
    FpDevice,
    FpFingers,
}

/// Messages of the Slint callbacks (Evenement::Interne).
pub(super) enum Action {
    Section(i32),
    Close,
    Volume(i32, i32, f32),
    Mute(i32, i32),
    Default(i32, i32),
    BtTurnOn(bool),
    BtRunSearch,
    BtEndSearch,
    BtAct(String),
    BtAnswer(i32),
    WifiTurnOn(bool),
    WifiRefresh,
    WifiChoose(String),
    WifiValidate,
    ShareToggle,
    ProxyToggle(proxy::Mode),
    WifiCancel,
    /// « Forget » of a known network: the saved connection's path (`Settings.Connection.Delete`).
    WifiForget(String),
    ScreenMode(String, i32),
    ScreenScale(String, i32),
    ScreenApply(String),
    /// (screen, k, ±1): k = 2 rotation, 3 use, 4 FreeSync, 5 colours, 6 position, 7 HDR (ui.slint `screen-option`).
    ScreenOption(String, i32, i32),
    /// Preview box dropped: move in pixels of the PREVIEW (converted by the factor of `view::cases_screens`).
    ScreenMoved(String, f32, f32),
    ScreenIdentifier,
    /// End of the 3 s of « Identify »: the numbers are destroyed (nothing at rest).
    ScreenIdentifierEnd,
    ScreenMain(String),
    /// Brightness slider of a screen, position 0..1 (set at once, no trial: a dim screen stays readable).
    ScreenBrightness(String, f32),
    /// Brightness arrows of a screen, step in percent (±10).
    ScreenBrightnessStep(String, i32),
    ScreenKeep,
    ScreenRevert,
    /// One second of the trial elapsed (timer of the piece); at 0 = automatic return.
    ScreenSecond,
    BackgroundChoose(String),
    BackgroundNext,
    DictationChoose(String),
    /// Line (`cards::GLOBAL` or `.desktop` id), direction of the button ‹ (-1) or › (+1).
    GpuChoice(String, i32),
    /// ‹ (-1) or › (+1) of the DESKTOP's card (kept for the next session, `cards::KEY_DESKTOP`).
    GpuDesktop(i32),
    /// « Sign out now » after a desktop card change (`bus::hypr::ARGV_QUIT`, the launcher's own door).
    GpuSignOut,
    PhoneActivate(bool),
    /// Device, action (closed list of `phone::method`).
    PhoneAct(String, String),
    PhoneSend(String),
    /// Pairing request sent again while the phone has not answered (`phone::RESEND_EVERY`).
    PhoneResend,
    /// Slider (0 speed, 1 repetition, 2 delay, 3 scroll speed) and position 0..1.
    InputCursor(i32, f32),
    /// Switch (0 natural mouse, 1 natural touchpad, 2 tap to click, 3 focus follows the mouse).
    InputToggle(i32),
    /// Window look slider (0 corners, 1 gap between windows, 2 gap at the edges, 3 border) and position 0..1.
    LookCursor(i32, f32),
    InputLayout(String),
    InputSearch(String),
    InputLogin,
    DateNtp(bool),
    DateSearch(String),
    DateTimezone(String),
    DateLanguageNeighbor(i32),
    DateLanguageApply,
    /// Regional format (OS gap: LC_TIME and LC_NUMERIC through locale1): neighbouring format, apply.
    DateFormatNeighbor(i32),
    DateFormatApply,
    PowerProfile(String),
    PowerDelay(i32, i32),
    /// Settings > Power « System started by default »: an arrow switches Windows ⇔ Linux.
    PowerBoot,
    UpdateRunSearch,
    UpdateInstaller,
    /// Back to a snapshot (gap 5/21): switch, « Go back » on line i, Cancel, second of the count,
    /// « Restart now ».
    UpdateBackToggle,
    UpdateRevert(i32),
    UpdateBackCancel,
    UpdateBackSecond,
    UpdateRestart,
    /// Update pause (gap 16/21): length in days (one of `updates::PAUSES`), 0 = resume.
    UpdatePause(i32),
    /// Automatic update (gap 17/21): switch.
    UpdateAutoToggle,
    /// Custom shortcuts (gap 6/21): switch, « Change » and « Default » on line i, captured key (text, XKB code), captured
    /// mouse button, search and choice of the application a new one opens.
    KeysToggle,
    KeysModifier(i32),
    KeysDefault(i32),
    KeysKey(String, u32, Held),
    KeysMouse(i32, Held),
    KeysFind(String),
    KeysAdd(String),
    LogRunSearch(String),
    LogPackage(String, bool),
    LogDefault(i32, i32),
    /// « Startup apps »: the task manager opened on its Startup section (its single list of autostart apps).
    LogStartup,
    /// Settings > Games: Steam and the drivers installed, Steam opened, card of the games (± 1).
    GamesInstall,
    /// Place of the program in `games::PROGRAMS`.
    GamesOpen(i32),
    GamesCard(i32),
    EspClean(i32),
    EspAuto,
    BackgroundSlide,
    BackgroundSlideNeighbor(i32),
    BackgroundModeLight,
    /// Fonts (gap 13/21): (0 interface, 1 terminal; steps, -1 / +1 from the window, a whole jump from a key).
    FontNeighbor(i32, i32),
    SaveRefresh,
    SaveDiskNeighbor(i32),
    SaveToggle(String),
    SaveNow,
    ConfRemove(i32),
    ConfCamera,
    /// Privacy: « Clear history » of the Clipboard card (`cliphist wipe`).
    ConfWipeClipboard,
    PnConnect(i32),
    PnAlways(i32),
    PnImport(i32),
    PnIdValidate,
    PnIdCancel,
    IkAdd,
    PnFirewall,
    RdToggle,
    TorToggle,
    ImpFind,
    ImpAct(PrinterAction, i32),
    AcctChangePwd,
    AcctAdd,
    AcctNameChange,
    AcctAct(AccountAction, i32),
    /// New computer name typed in Accounts (checked by `computer_name::check`, then hostname1).
    ComputerName(String),
    /// « Add a fingerprint » (gap 14/21): fprintd-enroll for the next finger.
    AcctFingerprint,
    /// Automatic login on / off (gap 15/21, users_piece.rs).
    AcctAutologin(bool),
    AccNeighbor(i32, i32),
    AccToggle(i32),
    /// Colour filter (gap 18/21): index of `access::FILTERS` to set (0 = none).
    AccFilter(i32),
    /// (key of the application, switch 0 allow / 1 banners / 2 priority).
    NotifToggle(String, i32),
    /// Night light: (0 start, 1 end, 2 warmth; steps, ±1 from the window, a whole jump from a key).
    VeiNeighbor(i32, i32),
    VeiToggle,
    /// System sounds (login, alert, USB stick): core switch, off by default.
    SoundsToggle,
    /// « Dock always shown » (Settings > Wallpaper): toggles `Switch::DockAlwaysShown`, then the dock reads it again.
    DockAlwaysToggle,
    /// Battery usage per application (OS gap 2/21): timer tick, switch.
    BaTick,
    BaToggle,
    /// Scheduled do not disturb (Notifications section): switch, and (0 start, 1 end; steps, ±1 from the window, a
    /// whole jump from a key) of its hours.
    DndToggle,
    DndNeighbor(i32, i32),
    /// Hot corners (Wallpaper section): (corner = position in `hot_corners::Angle::ALL`; steps around the gestures,
    /// -1 / +1 from the window, a whole jump from a key).
    CornerNeighbor(i32, i32),
}

/// Who waits for the typed password.
pub(super) enum TargetPwd {
    /// New network chosen in the list.
    Network { path: String, ssid: Vec<u8>, security: wifi::Security },
    /// `GetSecrets` of NetworkManager (deferred reply).
    Agent { call: Message, ssid: String },
}
