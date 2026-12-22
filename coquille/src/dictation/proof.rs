//! REAL PROOFS (ignored by default: 670 MB model, microphone, screen) — started by hand, one by one:
//! - `cargo test vraie_dictee -- --ignored --nocapture` with `COQUILLE_DICTATION_MODELS` (installed folder: like
//!   `~/.local/share/coquille/modeles`) and `COQUILLE_DICTATION_WAV` (list of 16 kHz .wav separated by `:`), optional
//!   `COQUILLE_DICTATION_OUTPUT` (file « name<TAB>text » for the error rate computation), `COQUILLE_DICTATION_CHOICE`
//!   (code of `model::Choice`, default `canary-fr`): text, time, RAM (PSS) during, after release.
//! - `cargo test real_installation`: `COQUILLE_DICTATION_CHOICE` chooses the installed model.
//! - `cargo test rendu_pastille -- --ignored` with `APERCU`: SOFTWARE rendering of the pill in PPM.
//! - `cargo test vrai_micro -- --ignored --nocapture` (PipeWire + WirePlumber alive): 3 s of microphone captured by the
//!   core `pw::Capture` then transcribed.

use crate::bus::names::SMAPS_ROLLUP;
use std::time::Instant;

use super::thread::Engine;

/// Model tried: `COQUILLE_DICTATION_CHOICE` (code of `model::Choice`, e.g. `parakeet`), otherwise Canary French: the FLEURS phrases are French.
fn choice() -> super::model::Choice {
    std::env::var("COQUILLE_DICTEE_CHOIX").ok().and_then(|c| super::model::Choice::from_code(&c)).unwrap_or(super::model::Choice::Canary("fr"))
}

fn rollup_kib(key: &str) -> u64 {
    std::fs::read_to_string(SMAPS_ROLLUP)
        .ok()
        .and_then(|s| s.lines().find(|l| l.starts_with(key)).and_then(|l| l.split_whitespace().nth(1)?.parse().ok()))
        .unwrap_or(0)
}

fn pss_kib() -> u64 {
    rollup_kib("Pss:")
}

/// ANONYMOUS PSS (heap, stacks): the memory the kernel can NOT take back without swap. The rest of the PSS during
/// dictation = pages of the mapped model (clean file, taken back by the kernel on demand).
fn pss_anon_kib() -> u64 {
    rollup_kib("Pss_Anon:")
}

/// glibc heap (`mallinfo2`): « used » = blocks still ALIVE (leak or kept state), « free » = blocks given back to
/// malloc but not to the system, « mmap » = big mapped blocks. Separates a leak from a fragmented heap after release.
fn heap() -> String {
    // SAFETY: glibc function without precondition.
    let m = unsafe { libc::mallinfo2() };
    format!("heap: used {} KiB, free {} KiB (of which returnable {} KiB), mmap {} KiB, arenas {} KiB", m.uordblks / 1024, m.fordblks / 1024, m.keepcost / 1024, m.hblkhd / 1024, m.arena / 1024)
}

/// The 4 heaviest memory areas (PSS) of the process: says what remains after release.
fn plus_big_zones() -> String {
    let s = std::fs::read_to_string("/proc/self/smaps").unwrap_or_default();
    let (mut zones, mut name) = (Vec::new(), String::new());
    for l in s.lines() {
        if let Some(kib) = l.strip_prefix("Pss:") {
            zones.push((kib.split_whitespace().next().and_then(|v| v.parse::<u64>().ok()).unwrap_or(0), name.clone()));
        } else if l.split_whitespace().next().is_some_and(|m| m.contains('-') && !m.ends_with(':')) {
            // Header of an area: « start-end perms offset dev inode [path] ».
            name = l.split_whitespace().nth(5).unwrap_or("[anonyme]").to_string();
        }
    }
    zones.sort_by(|a, b| b.0.cmp(&a.0));
    zones.iter().take(4).map(|(k, n)| format!("{n} {} Mio", k / 1024)).collect::<Vec<_>>().join(", ")
}

/// 16-bit PCM mono 16 kHz WAV ⇒ samples -1..1 (minimal reader of the trials).
fn read_wav(path: &str) -> Vec<f32> {
    let b = std::fs::read(path).expect("wav lisible");
    let mut i = 12;
    while i + 8 <= b.len() {
        let n = u32::from_le_bytes(b[i + 4..i + 8].try_into().unwrap()) as usize;
        if &b[i..i + 4] == b"data" {
            return b[i + 8..(i + 8 + n).min(b.len())].chunks_exact(2).map(|c| i16::from_le_bytes([c[0], c[1]]) as f32 / 32768.0).collect();
        }
        i += 8 + n + (n & 1);
    }
    panic!("{path}: no data block");
}

#[test]
#[ignore]
fn real_dictation() {
    let folder = std::path::PathBuf::from(std::env::var("COQUILLE_DICTEE_MODELES").expect("COQUILLE_DICTEE_MODELES"));
    let wavs = std::env::var("COQUILLE_DICTEE_WAV").expect("COQUILLE_DICTEE_WAV");
    let pss0 = pss_kib();
    let anon0 = pss_anon_kib();
    println!("before loading: {}", heap());
    // Like the piece: loaded and used in a thread that ENDS, given back to the main thread which releases it. ⚠️ Do not
    // load in the test's thread: ONNX Runtime sets thread-variable destructors, and glibc does not unload
    // a library as long as a thread that used it lives (measured on 28/11: libonnxruntime stayed in memory).
    let d2 = folder.clone();
    let m = std::thread::spawn(move || dictate(&d2, &wavs, pss0)).join().expect("dictation thread");
    let t = Instant::now();
    drop(m);
    println!("release: {} ms, PSS after {} MiB of which anonymous {} MiB (before loading {} MiB)", t.elapsed().as_millis(), pss_kib() / 1024, pss_anon_kib() / 1024, pss0 / 1024);
    println!("heaviest remaining areas: {}", plus_big_zones());
    println!("after release: {}", heap());
    // GUARD: release gives back ALL the anonymous heap (measured 28/11: +0 MiB with `set_heap_threshold`, +34 without).
    let rest = pss_anon_kib().saturating_sub(anon0) / 1024;
    assert!(rest <= 8, "{rest} MiB anonymous left after release (glibc heap threshold not set?)");
    let t = Instant::now();
    let m = std::thread::spawn(move || Engine::load(&folder, choice()).expect("reloaded")).join().unwrap();
    println!("reload (files in the system cache): {} ms", t.elapsed().as_millis());
    drop(m);
    // 2nd cycle: one leak per cycle (shell on for months) would show here.
    println!("after 2 load/release cycles: PSS {} MiB of which anonymous {} MiB", pss_kib() / 1024, pss_anon_kib() / 1024);
    let rest = pss_anon_kib().saturating_sub(anon0) / 1024;
    assert!(rest <= 8, "{rest} MiB anonymous left after 2 cycles (glibc heap threshold not set?)");
}

fn dictate(folder: &std::path::Path, wavs: &str, pss0: u64) -> Engine {
    let t = Instant::now();
    let mut m = Engine::load(folder, choice()).expect("model loaded");
    println!("cold load: {} ms, PSS {} -> {} MiB", t.elapsed().as_millis(), pss0 / 1024, pss_kib() / 1024);
    let mut output = String::new();
    let (mut audio_ms, mut computation_ms, mut pss_max, mut anon_max) = (0u128, 0u128, 0u64, 0u64);
    for w in wavs.split(':').filter(|w| !w.is_empty()) {
        let sound = read_wav(w);
        let t = Instant::now();
        // `COQUILLE_DICTATION_WITHOUT_VAD=1`: all the audio in one block (compares mel + decoding to a reference without cutting).
        let phrases = if std::env::var_os("COQUILLE_DICTEE_SANS_VAD").is_some() {
            vec![m.transcribe_integer(&sound).expect("transcription")]
        } else {
            m.transcribe(&sound).expect("transcription")
        };
        let ms = t.elapsed().as_millis();
        audio_ms += sound.len() as u128 / 16;
        computation_ms += ms;
        pss_max = pss_max.max(pss_kib());
        anon_max = anon_max.max(pss_anon_kib());
        let text = phrases.join(" ");
        let name = std::path::Path::new(w).file_name().unwrap().to_string_lossy().into_owned();
        println!("{name}: {} ms of audio in {ms} ms: « {text} »", sound.len() / 16);
        output.push_str(&format!("{name}\t{text}\n"));
    }
    println!("TOTAL: {audio_ms} ms of audio in {computation_ms} ms; max PSS during dictation {} MiB (max anonymous {} MiB)", pss_max / 1024, anon_max / 1024);
    // TRUE peak of the process (VmHWM: highest RSS ever reached, loading included), read by the kernel.
    let hwm = std::fs::read_to_string("/proc/self/status").ok().and_then(|s| s.lines().find(|l| l.starts_with("VmHWM:")).and_then(|l| l.split_whitespace().nth(1)?.parse::<u64>().ok()));
    println!("process RSS peak (VmHWM): {} MiB", hwm.unwrap_or(0) / 1024);
    if let Ok(f) = std::env::var("COQUILLE_DICTEE_SORTIE") {
        std::fs::write(f, output).unwrap();
    }
    m
}

/// REAL installation by the same programs and the same sequence of steps as the piece (`COQUILLE_DICTATION_MODELS` =
/// empty folder): download, checksums, extraction, placement, mark.
#[test]
#[ignore]
fn real_installation() {
    use super::model::{self, Step};
    let d = std::path::PathBuf::from(std::env::var("COQUILLE_DICTEE_MODELES").expect("COQUILLE_DICTEE_MODELES"));
    std::fs::create_dir_all(&d).unwrap();
    let m = choice().model();
    model::prepare(&d, m).unwrap();
    let mut e = Some(Step::first(&d));
    let t = Instant::now();
    while let Some(x) = e {
        let argv = x.argv(&d, m);
        let s = std::process::Command::new(&argv[0]).args(&argv[1..]).status().expect("program started");
        assert!(s.success(), "{x:?} : {}", model::failure(x, &d, s.code()));
        model::after(x, &d, m).unwrap();
        println!("{x:?} done at {} ms", t.elapsed().as_millis());
        e = x.next();
    }
    assert!(model::installed(&d, m));
}

#[test]
#[ignore]
fn real_micro() {
    let folder = std::path::PathBuf::from(std::env::var("COQUILLE_DICTEE_MODELES").expect("COQUILLE_DICTEE_MODELES"));
    let (mut c, fd) = crate::pw::BusConnection::open().expect("PipeWire");
    let mut cap = crate::pw::Capture::open(&c, c"coquille-dictee-essai", 16_000, 16_000 * 30).expect("capture");
    let mut sound = Vec::new();
    let t = Instant::now();
    use std::os::fd::AsRawFd;
    while t.elapsed().as_secs_f32() < 6.0 {
        let mut p = libc::pollfd { fd: fd.as_raw_fd(), events: libc::POLLIN, revents: 0 };
        unsafe { libc::poll(&mut p, 1, 200) };
        c.iterate();
        if let Some(e) = c.error().or_else(|| cap.error()) {
            panic!("{e}");
        }
        sound.extend(cap.take());
    }
    println!("microphone: {} samples received in 6 s ({} dropped)", sound.len(), cap.perdus());
    drop(cap);
    drop(c);
    assert!(sound.len() > 16_000 * 4, "at least 4 s of audio");
    let mut m = Engine::load(&folder, choice()).expect("model");
    println!("heard on the microphone: « {} »", m.transcribe(&sound).unwrap().join(" "));
}

#[test]
#[ignore]
fn render_badge() {
    use slint::platform::software_renderer::{MinimalSoftwareWindow, RepaintBufferType};
    use slint::platform::{Platform, WindowAdapter};
    use std::cell::RefCell;
    use std::rc::Rc;
    thread_local! {
        static F: RefCell<Option<Rc<MinimalSoftwareWindow>>> = const { RefCell::new(None) };
    }
    struct P;
    impl Platform for P {
        fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
            let f = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
            F.with(|d| *d.borrow_mut() = Some(f.clone()));
            Ok(f)
        }
    }
    slint::platform::set_platform(Box::new(P)).expect("only render test of the process (run it by name)");
    let dir = crate::preview_memory::folder();
    let p = super::Badge::new().unwrap();
    let f = F.with(|d| d.borrow_mut().take()).unwrap();
    p.set_micro(super::GLYPH_MICRO.into());
    let h = super::HEIGHT;
    for (name, listening, level, state) in [
        // Same English sources as `PieceDictation::listen` (`tr!`); the two long French ones below test the widening.
        ("ecoute", true, 0.7f32, "Speak…"),
        ("chargement", false, 0.0, "Loading…"),
        ("telechargement", false, 0.0, "Téléchargement du modèle (154 Mo)…"),
        ("erreur", false, 0.0, "Téléchargement du modèle impossible (réseau ?)"),
    ] {
        p.set_listening(listening);
        p.set_level(level);
        p.set_state(state.into());
        // Same computation as `PieceDictation::show`: the pill widens for a long message.
        let l = super::width_badge(p.get_width_wanted());
        p.set_box_width(l as f32);
        f.window().set_size(slint::PhysicalSize::new(l, h));
        f.request_redraw();
        let mut t = vec![slint::Rgb8Pixel::new(0, 0, 0); (l * h) as usize];
        f.draw_if_needed(|r| {
            r.render(&mut t, l as usize);
        });
        let mut v: Vec<(u8, u8, u8)> = t.iter().map(|p| (p.r, p.g, p.b)).collect();
        v.sort_unstable();
        v.dedup();
        assert!(v.len() > 10, "{name}: image not plain ({} colours)", v.len());
        if let Some(d) = &dir {
            let mut o = format!("P6\n{l} {h}\n255\n").into_bytes();
            for px in &t {
                o.extend_from_slice(&[px.r, px.g, px.b]);
            }
            std::fs::write(std::path::Path::new(d).join(format!("piece-dictee-{name}.ppm")), o).unwrap();
        }
    }
}
