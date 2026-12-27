//! Dictation MODELS and the user's CHOICE. Downloaded from THEIR source (official releases of
//! sherpa-onnx, k2-fsa) ONLY when they are chosen, pinned SHA-256 checksum verified BEFORE use, stored in
//! `~/.local/share/coquille/modeles` (or `$XDG_DATA_HOME/coquille/modeles`).
//! 🔑 By default Canary-180M int8 (fr, en, de, es); optionally Parakeet TDT v3 int8 (25 European languages).
//! Measured on 28/11/2026 (37 FLEURS fr sentences, one by one, release, 1 thread): Canary 11.6 % errors, peak 255-320
//! MiB (of which ~30 anonymous), cold load 0.86 s; Parakeet 10.9 %, peak 690-820 MiB (~30 anonymous), 1.07 s.
//! Pareto law (doc `hyprland-performance.md`): 0.7 error point is not worth ~2.7 times the memory by default.
//! 🔑 Installation = a sequence of SYSTEM PROGRAMS started by the piece (`curl`, `sha256sum -c`, `tar`), each end
//! arriving through `Event::ProcessFinished`: nothing blocks the loop, no thread, no library.
//! 🛑 DECLARED SPACE: FIXED size per installed model (`size_installed_mb`: the ONNX + its optimised `.ort`, only one
//! per ONNX Runtime version, `ort::old_optimized`), no growth; at most BOTH models (chosen one
//! day) + Silero = 1,765 MB (measured on 28/11: Canary 401 MiB, Parakeet 1,280 MiB, `du -sm`). The archive is deleted after extraction, `.partiel/` emptied before each attempt.
//! The choice fits on ONE line (`$XDG_CONFIG_HOME/coquille/dictee`).
//! Checksums: Parakeet measured at the download of 28/11/2026 (GitHub publishes none for this release);
//! Canary measured at the download of 28/11/2026 (153,692,328 bytes); Silero = the published one (unchanged).

use coquille_foundation::{tr, trf};
use std::path::{Path, PathBuf};

pub const SILERO: &str = "silero_vad.onnx";
/// Mark set IN a model's folder after verification and extraction (interrupted installation: absent).
const BRAND: &str = ".installe-v1";

pub struct File {
    pub url: &'static str,
    pub sha256: &'static str,
    pub name: &'static str,
    pub size_mb: u32,
}

pub struct Model {
    pub folder: &'static str,
    root_archive: &'static str,
    pub files: &'static [&'static str],
    pub archive: File,
    /// ONNX + optimised model (`.ort`) saved at the first load: measured on 28/11/2026.
    pub size_installed_mb: u32,
}

pub const CANARY: Model = Model {
    folder: "canary-180m-flash-int8",
    root_archive: "sherpa-onnx-nemo-canary-180m-flash-en-es-de-fr-int8",
    files: &["encoder.int8.onnx", "decoder.int8.onnx", "tokens.txt"],
    archive: File {
        url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-canary-180m-flash-en-es-de-fr-int8.tar.bz2",
        sha256: "7a38ed8b13f014ad632b09ff8d22e0c6f1359dd046af9235d281dfae841b9ab9",
        name: "canary.tar.bz2",
        size_mb: 154,
    },
    size_installed_mb: 420,
};

pub const PARAKEET: Model = Model {
    folder: "parakeet-tdt-0.6b-v3-int8",
    root_archive: "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8",
    files: &["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"],
    archive: File {
        url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2",
        sha256: "1495e91b59d7fc53ddca91f3431758ec99f8fa253fdb0e1e851be0f72b14b0f9",
        name: "parakeet.tar.bz2",
        size_mb: 465,
    },
    size_installed_mb: 1340,
};

pub const FILE_SILERO: File = File {
    url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx",
    sha256: "9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6",
    name: SILERO,
    size_mb: 1,
};

/// The user's CHOICE (Settings, Sound section: « Dictation language »). 🛑 CLOSED list; `code` is the text written
/// in the choice file AND the argument of `Ouvrir dictee modele:<code>`: NEVER rename a code (a saved
/// choice would become unreadable ⇒ back to the default).
/// Language part of a session code (`fr_FR.UTF-8` ⇒ `fr`; empty ⇒ `en`, the OS's base language).
pub fn language_of(code: &str) -> &str {
    code.split(['_', '-', '.', '@']).next().filter(|l| !l.is_empty()).unwrap_or("en")
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Choice {
    /// Canary in one of its 4 languages (`canary::LANGUAGES`).
    Canary(&'static str),
    /// Parakeet: language detected by itself, 25 European languages.
    Parakeet,
}

impl Choice {
    /// Choice of a user who never chose, from the session's language code (`i18n::current_code`, "" = English):
    /// Canary when it speaks the language (lightest, Pareto law), Parakeet otherwise (25 languages, detected).
    /// ⚠️ NEVER a language written here: the OS speaks the session's language (05/12/2026).
    pub fn default(code: &str) -> Choice {
        let language = language_of(code);
        Choice::ALL.into_iter().find(|c| matches!(c, Choice::Canary(l) if *l == language)).unwrap_or(Choice::Parakeet)
    }
    /// Language of the voice commands (`commands::for_language`): the chosen Canary's, else the session's
    /// (Parakeet detects the spoken language itself and never says which).
    pub fn commands_language(self, session: &str) -> &str {
        match self {
            Choice::Canary(l) => l,
            Choice::Parakeet => language_of(session),
        }
    }
    pub const ALL: [Choice; 5] = [Choice::Canary("fr"), Choice::Canary("en"), Choice::Canary("de"), Choice::Canary("es"), Choice::Parakeet];

    pub fn code(self) -> &'static str {
        match self {
            Choice::Canary("en") => "canary-en",
            Choice::Canary("de") => "canary-de",
            Choice::Canary("es") => "canary-es",
            Choice::Canary(_) => "canary-fr",
            Choice::Parakeet => "parakeet",
        }
    }

    pub fn from_code(c: &str) -> Option<Choice> {
        Choice::ALL.into_iter().find(|x| x.code() == c.trim())
    }

    pub fn model(self) -> &'static Model {
        match self {
            Choice::Canary(_) => &CANARY,
            Choice::Parakeet => &PARAKEET,
        }
    }

    /// Row of the Settings list: download size said as long as the model is not installed (it happens
    /// only at first use), « installed » afterwards.
    pub fn label(self, installed: bool) -> String {
        let (language, model) = match self {
            Choice::Canary("en") => (tr!("English"), "Canary"),
            Choice::Canary("de") => (tr!("German"), "Canary"),
            Choice::Canary("es") => (tr!("Spanish"), "Canary"),
            Choice::Canary(_) => (tr!("French"), "Canary"),
            Choice::Parakeet => (tr!("25 European languages, detected automatically"), "Parakeet"),
        };
        if installed {
            trf!("{} — {}, installed", language, model)
        } else {
            trf!("{} — {}, {} MB to download", language, model, self.model().archive.size_mb)
        }
    }
}

/// Models folder (`$XDG_DATA_HOME` or `~/.local/share`, then `coquille/modeles`). Without HOME ⇒ named refusal.
pub fn folder() -> Result<PathBuf, String> {
    Ok(crate::xdg::data().ok_or("dictation: HOME unknown")?.join("coquille").join("modeles"))
}

/// Choice file (`$XDG_CONFIG_HOME` or `~/.config`, then `coquille/dictee`).
pub fn file_choice() -> Result<PathBuf, String> {
    Ok(crate::xdg::config().ok_or("dictation: HOME unknown")?.join("coquille").join("dictee"))
}

/// Saved choice; absent or unreadable ⇒ `default` (never an error: dictation always works).
pub fn read_choice(f: &Path, default: Choice) -> Choice {
    std::fs::read_to_string(f).ok().and_then(|s| Choice::from_code(&s)).unwrap_or(default)
}

pub fn write_choice(f: &Path, c: Choice) -> Result<(), String> {
    if let Some(p) = f.parent() {
        std::fs::create_dir_all(p).map_err(|e| format!("dictation: {}: {e}", p.display()))?;
    }
    std::fs::write(f, format!("{}\n", c.code())).map_err(|e| format!("dictation: {}: {e}", f.display()))
}

/// Installed = Silero present + the model's mark set AFTER verification and extraction + its files.
pub fn installed(d: &Path, m: &Model) -> bool {
    let md = d.join(m.folder);
    d.join(SILERO).is_file() && md.join(BRAND).is_file() && m.files.iter().all(|f| md.join(f).is_file())
}

/// Installation steps, in order.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Step {
    DownloadSilero,
    CheckSilero,
    DownloadArchive,
    CheckArchive,
    Extract,
}

impl Step {
    /// First step: Silero only if it is missing (the 2nd model chosen does not download it again).
    pub fn first(d: &Path) -> Step {
        if d.join(SILERO).is_file() { Step::DownloadArchive } else { Step::DownloadSilero }
    }

    pub fn next(self) -> Option<Step> {
        match self {
            Step::DownloadSilero => Some(Step::CheckSilero),
            Step::CheckSilero => Some(Step::DownloadArchive),
            Step::DownloadArchive => Some(Step::CheckArchive),
            Step::CheckArchive => Some(Step::Extract),
            Step::Extract => None,
        }
    }

    /// Sentence said to the user during the step.
    pub fn phrase(self, m: &Model) -> String {
        match self {
            Step::DownloadSilero | Step::CheckSilero => tr!("Preparing dictation…").into(),
            Step::DownloadArchive => trf!("Downloading the model ({} MB)…", m.archive.size_mb),
            Step::CheckArchive => tr!("Checking the model…").into(),
            Step::Extract => trf!("Installing the model ({} MB)…", m.size_installed_mb),
        }
    }

    /// Program to start (argv[0] = system program) for this step, in `d`.
    pub fn argv(self, d: &Path, m: &Model) -> Vec<String> {
        let p = d.join(".partiel");
        let s = |x: &Path| x.to_string_lossy().into_owned();
        // `--connect-timeout`: REMOTE server, no local authority knows if it will answer (motive « distant »).
        let curl = |f: &File| vec!["curl".into(), "-sSfL".into(), "--retry".into(), "2".into(), "--connect-timeout".into(), "20".into(), "-o".into(), s(&p.join(f.name)), f.url.into()];
        match self {
            Step::DownloadSilero => curl(&FILE_SILERO),
            Step::DownloadArchive => curl(&m.archive),
            Step::CheckSilero => vec!["sha256sum".into(), "-c".into(), "--status".into(), s(&p.join("silero.sha256"))],
            Step::CheckArchive => vec!["sha256sum".into(), "-c".into(), "--status".into(), s(&p.join("archive.sha256"))],
            Step::Extract => {
                let mut v = vec!["tar".into(), "-xjf".into(), s(&p.join(m.archive.name)), "-C".into(), s(&p), "--no-same-owner".into()];
                v.extend(m.files.iter().map(|f| format!("{}/{f}", m.root_archive)));
                v
            }
        }
    }
}

/// Before the first step: `.partiel/` emptied and recreated, checksum files written (`sha256sum -c` format).
pub fn prepare(d: &Path, m: &Model) -> Result<(), String> {
    let p = d.join(".partiel");
    let _ = std::fs::remove_dir_all(&p);
    std::fs::create_dir_all(&p).map_err(|e| format!("dictation: {}: {e}", p.display()))?;
    let write = |n: &str, f: &File| {
        std::fs::write(p.join(n), format!("{}  {}\n", f.sha256, p.join(f.name).display())).map_err(|e| format!("dictation: {e}"))
    };
    write("silero.sha256", &FILE_SILERO)?;
    write("archive.sha256", &m.archive)
}

/// After a successful step: store (Silero verified ⇒ in place; archive extracted ⇒ folder in place, archive
/// deleted, mark set).
pub fn after(step: Step, d: &Path, m: &Model) -> Result<(), String> {
    let p = d.join(".partiel");
    let err = |e: std::io::Error| format!("dictation: installation: {e}");
    match step {
        Step::CheckSilero => std::fs::rename(p.join(FILE_SILERO.name), d.join(SILERO)).map_err(err),
        Step::Extract => {
            let target = d.join(m.folder);
            let _ = std::fs::remove_dir_all(&target);
            std::fs::rename(p.join(m.root_archive), &target).map_err(err)?;
            std::fs::remove_dir_all(&p).map_err(err)?;
            std::fs::write(target.join(BRAND), format!("{}\n", m.archive.sha256)).map_err(err)
        }
        _ => Ok(()),
    }
}

/// A step failed: the sentence said (the detail goes to the journal); `.partiel/` is deleted (no leftover).
pub fn failure(step: Step, d: &Path, code: Option<i32>) -> String {
    let _ = std::fs::remove_dir_all(d.join(".partiel"));
    match step {
        Step::DownloadSilero | Step::DownloadArchive => tr!("The model could not be downloaded (network?)").into(),
        Step::CheckSilero | Step::CheckArchive => tr!("Downloaded model refused: different checksum").into(),
        Step::Extract => trf!("The model could not be installed (tar, code {})", format!("{code:?}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Each installation program passes the `programs::allowed` door (otherwise dictation would break in use).
    #[test]
    fn steps_allowed() {
        for m in [&CANARY, &PARAKEET] {
            let mut e = Some(Step::DownloadSilero);
            while let Some(x) = e {
                let a = x.argv(Path::new("/tmp/m"), m);
                assert_eq!(crate::programs::allowed(&a[0]), Ok(()), "{a:?}");
                e = x.next();
            }
        }
    }

    #[test]
    fn commands_language_of_the_model_else_the_session() {
        assert_eq!(Choice::Canary("de").commands_language("fr_FR.UTF-8"), "de", "Canary transcribes ITS language");
        assert_eq!(Choice::Parakeet.commands_language("es_ES.UTF-8"), "es");
        assert_eq!(Choice::Parakeet.commands_language(""), "en");
    }

    #[test]
    fn choice_codes_stable_default_session_language() {
        for (code, expected) in [("fr", Choice::Canary("fr")), ("", Choice::Canary("en")), ("de_AT", Choice::Canary("de")), ("es", Choice::Canary("es")), ("it", Choice::Parakeet), ("pt_BR.UTF-8", Choice::Parakeet)] {
            assert_eq!(Choice::default(code), expected, "session {code:?}");
        }
        assert_eq!(Choice::default("fr").model().folder, CANARY.folder, "default = the lightest (Pareto law)");
        let codes: Vec<&str> = Choice::ALL.iter().map(|c| c.code()).collect();
        assert_eq!(codes, ["canary-fr", "canary-en", "canary-de", "canary-es", "parakeet"], "codes WRITTEN at the user's: never renamed");
        for c in Choice::ALL {
            assert_eq!(Choice::from_code(c.code()), Some(c));
            assert!(c.label(false).contains(" MB to download"), "{}", c.label(false));
            assert!(c.label(true).ends_with(", installed"), "installed: no download size any more");
            if let Choice::Canary(l) = c {
                assert!(super::super::canary::LANGUAGES.contains(&l), "language {l} missing from Canary");
            }
        }
        assert_eq!(Choice::from_code("parakeet\n"), Some(Choice::Parakeet));
        assert_eq!(Choice::from_code("klingon"), None);
    }

    #[test]
    fn saved_choice_reread_and_unreadable_means_default() {
        let f = std::env::temp_dir().join(format!("coquille-dictee-choix-{}", std::process::id())).join("dictee");
        assert_eq!(read_choice(&f, Choice::Canary("de")), Choice::Canary("de"), "absent ⇒ default");
        write_choice(&f, Choice::Parakeet).unwrap();
        assert_eq!(read_choice(&f, Choice::Canary("de")), Choice::Parakeet);
        std::fs::write(&f, "n'importe quoi").unwrap();
        assert_eq!(read_choice(&f, Choice::Canary("es")), Choice::Canary("es"));
        let _ = std::fs::remove_dir_all(f.parent().unwrap());
    }

    #[test]
    fn steps_in_order_and_safe_argv() {
        let d = Path::new("/tmp/m-inexistant");
        let mut e = Some(Step::first(d));
        let mut views = Vec::new();
        while let Some(x) = e {
            views.push(x);
            e = x.next();
        }
        assert_eq!(views.len(), 5, "Silero absent ⇒ downloaded first");
        for m in [&CANARY, &PARAKEET] {
            let a = Step::DownloadArchive.argv(d, m);
            assert_eq!(a[0], "curl");
            assert!(a[1].contains('f'), "curl MUST fail on an HTTP error (-f)");
            assert_eq!(a.last().unwrap(), m.archive.url);
            assert!(m.archive.url.starts_with("https://github.com/k2-fsa/sherpa-onnx/releases/download/"), "source officielle seulement");
            assert_eq!(Step::CheckArchive.argv(d, m)[..3], ["sha256sum", "-c", "--status"]);
            let t = Step::Extract.argv(d, m);
            assert_eq!(t.iter().filter(|x| x.starts_with(m.root_archive)).count(), m.files.len(), "only the useful files");
            assert!(m.archive.sha256.len() == 64 && m.archive.sha256.bytes().all(|b| b.is_ascii_hexdigit()));
        }
        assert_ne!(CANARY.folder, PARAKEET.folder);
    }

    #[test]
    fn prepare_writes_sha256sum_format_digests_and_files_them_after() {
        let d = std::env::temp_dir().join(format!("coquille-dictee-essai-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        prepare(&d, &CANARY).unwrap();
        let s = std::fs::read_to_string(d.join(".partiel/archive.sha256")).unwrap();
        assert!(s.starts_with(&format!("{}  ", CANARY.archive.sha256)) && s.ends_with("canary.tar.bz2\n"), "{s}");
        assert!(!installed(&d, &CANARY));
        // Simulated installation: files laid as tar would lay them.
        std::fs::write(d.join(".partiel").join(SILERO), b"x").unwrap();
        after(Step::CheckSilero, &d, &CANARY).unwrap();
        let r = d.join(".partiel").join(CANARY.root_archive);
        std::fs::create_dir_all(&r).unwrap();
        for f in CANARY.files {
            std::fs::write(r.join(f), b"x").unwrap();
        }
        after(Step::Extract, &d, &CANARY).unwrap();
        assert!(installed(&d, &CANARY));
        assert!(!installed(&d, &PARAKEET), "the other model is NOT installed (downloaded only if it is chosen)");
        assert_eq!(Step::first(&d), Step::DownloadArchive, "Silero already there: not downloaded again");
        assert!(!d.join(".partiel").exists(), "no leftover after installation");
        assert_eq!(failure(Step::CheckArchive, &d, Some(1)), "Downloaded model refused: different checksum");
        let _ = std::fs::remove_dir_all(&d);
    }
}
