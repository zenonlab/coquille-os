//! Settings > Printers and scanners (PURE, tested): CUPS and SANE commands, and reading of their outputs.
//! Doc read on 30/11/2026: Arch wiki « CUPS » (socket activation: cupsd starts when a program asks for it;
//! driverless queue = `lpadmin -p <name> -E -v <uri> -m everywhere`, AirPrint and IPP Everywhere); man
//! cupsd.conf (`IdleExitTimeout`: cupsd stops by itself when idle); package `cups` (lp, lpstat, lpinfo, lpadmin, cancel)
//! and `sane` (scanimage), files of the official packages read.
//! 🛑 Nothing at rest: each command is started on ENTERING the section or on a gesture; cupsd comes through its
//!    socket and leaves by itself. Output of `lpstat -d` read AFTER the last « : » (the sentence is translated, the name not).

//! 🛑 MEASURED on 30/11 (VM, cups 2.4.20): `lpinfo` (dnssd) finds NOTHING in 4 s while `lpstat -e` (network
//!    destinations, cupsEnumDests) lists the printer at once and `lpoptions -p <name>` gives its `device-uri`. `lpstat -e`
//!    mixes ADDED queues and devices only SEEN: the queues come from `lpstat -v` (configured), never from -e.
pub const FILES: [&str; 2] = ["lpstat", "-v"];
pub const DEFAULT: [&str; 2] = ["lpstat", "-d"];
pub const DISCOVERED: [&str; 2] = ["lpstat", "-e"];
/// Print QUEUE: the jobs not printed yet, of every queue (`lpstat -o`, man page lpstat of cups 2.4).
pub const JOBS: [&str; 2] = ["lpstat", "-o"];
/// USB only: the network comes from `DISCOVERED`.
pub const FIND: [&str; 4] = ["lpinfo", "--include-schemes", "usb", "-v"];
pub const SCANNERS: [&str; 2] = ["scanimage", "-L"];
pub const PAGE_TEST: &str = "/usr/share/cups/data/testprint";

/// Device found by `lpinfo -v` (printer) or `scanimage -L` (scanner).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Device {
    pub name: String,
    pub address: String,
}

/// `lpstat -v`: « device for X: uri » (« périphérique pour X : uri » in French) ⇒ X, the word that PRECEDES the address
/// (translated sentence, name and address not). « No destinations added. » ⇒ nothing.
pub fn read_files(t: &str) -> Vec<String> {
    t.lines()
        .filter_map(|l| {
            let words: Vec<&str> = l.split_whitespace().collect();
            let i = words.iter().position(|m| m.contains(":/"))?;
            let before = words[..i].iter().rev().find(|m| **m != ":")?;
            let n = before.trim_end_matches(':');
            name_valid(n).then(|| n.to_string())
        })
        .collect()
}

/// `lpstat -e`: one destination name per line (added queues AND printers seen on the network).
pub fn read_destinations(t: &str) -> Vec<String> {
    t.lines().map(str::trim).filter(|l| name_valid(l)).map(String::from).collect()
}

/// Network printers not added yet: readable `nom` (« _ » ⇒ space), `adresse` = CUPS destination name
/// (its `device-uri` is read by `lpoptions -p` when adding).
pub fn views_non_added(destinations: &[String], files: &[String]) -> Vec<Device> {
    destinations.iter().filter(|d| !files.contains(d)).map(|d| Device { name: d.replace('_', " "), address: d.clone() }).collect()
}

pub fn options(dest: &str) -> Vec<String> {
    ["lpoptions", "-p", dest].map(String::from).to_vec()
}

/// `lpoptions -p X`: options separated by spaces; `device-uri=` contains none (encoded address).
pub fn read_uri(t: &str) -> Option<String> {
    t.split_whitespace().find_map(|o| o.strip_prefix("device-uri=")).filter(|u| u.contains("://")).map(String::from)
}

/// A job waiting in a queue (`lpstat -o`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Job {
    /// CUPS job name « <queue>-<number> » (what `cancel` takes).
    pub id: String,
    pub queue: String,
    pub user: String,
}

/// `lpstat -o`: one line per job « Bureau-12  theo  1024  Mon 07 Dec 2026 10:00:00 » (id, user, size, date: the
/// columns are NOT translated). The queue is the id WITHOUT its last « -<digits> » (a queue name may hold « - »).
/// A line whose first word has no numeric suffix (continuation « queued for … », « Status: … ») is skipped.
pub fn read_jobs(t: &str) -> Vec<Job> {
    t.lines()
        .filter_map(|l| {
            let mut w = l.split_whitespace();
            let id = w.next()?;
            let (queue, n) = id.rsplit_once('-')?;
            if n.is_empty() || !n.bytes().all(|b| b.is_ascii_digit()) || !name_valid(queue) {
                return None;
            }
            Some(Job { id: id.to_string(), queue: queue.to_string(), user: w.next().unwrap_or_default().to_string() })
        })
        .collect()
}

/// Number of jobs waiting in `queue` (exact name: « Salon » never counts the jobs of « Salon-HP »).
pub fn jobs_in(jobs: &[Job], queue: &str) -> usize {
    jobs.iter().filter(|j| j.queue == queue).count()
}

/// `lpstat -d`: name after the last « : » (« system default destination: X », « destination système par défaut : X »).
pub fn read_default(t: &str) -> Option<String> {
    let (_, n) = t.lines().next()?.rsplit_once(':')?;
    let n = n.trim();
    name_valid(n).then(|| n.to_string())
}

use coquille_foundation::tr;
use crate::encoding::decoder_percent as decoder;

/// Readable name of an address: `dnssd://Nom%20Imprimante._ipp._tcp.local/…` ⇒ « Nom Imprimante »;
/// `usb://HP/LaserJet?serial=…` ⇒ « HP LaserJet »; otherwise the host.
pub fn name_readable(uri: &str) -> String {
    let (schema, rest) = uri.split_once("://").unwrap_or(("", uri));
    let rest = rest.split('?').next().unwrap_or(rest);
    match schema {
        "dnssd" => decoder(rest.split("._").next().unwrap_or(rest)),
        "usb" => decoder(rest).replace('/', " ").trim().to_string(),
        _ => rest.split('/').next().unwrap_or(rest).to_string(),
    }
}

/// `lpinfo -v`: lines « <class> <uri> »; only DEVICE addresses (with `://` and a host) are kept.
pub fn read_found(t: &str) -> Vec<Device> {
    let mut v: Vec<Device> = t
        .lines()
        .filter_map(|l| l.split_whitespace().nth(1))
        .filter(|u| u.split_once("://").is_some_and(|(_, r)| !r.is_empty()))
        .map(|u| Device { name: name_readable(u), address: u.to_string() })
        .collect();
    v.dedup_by(|a, b| a.address == b.address);
    v
}

/// `scanimage -L`: « device `test:0' is a Noname frontend-tester virtual device ».
pub fn read_scanners(t: &str) -> Vec<Device> {
    t.lines()
        .filter_map(|l| {
            let (_, r) = l.split_once('`')?;
            let (id, desc) = r.split_once('\'')?;
            let name = desc.trim().strip_prefix("is a ").unwrap_or(desc.trim()).to_string();
            Some(Device { name, address: id.to_string() })
        })
        .collect()
}

/// Queue name: letters, digits, `_`, `-` (lpadmin refuses space, `/`, `#`), 1 to 127.
pub fn name_valid(n: &str) -> bool {
    !n.is_empty() && n.len() <= 127 && n.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// Queue name taken from a readable name (accents and spaces replaced).
pub fn name_of_file(readable: &str) -> String {
    let n: String = readable.chars().map(|c| if c.is_ascii_alphanumeric() || c == '-' { c } else { '_' }).take(64).collect();
    let n = n.trim_matches('_').to_string();
    if n.is_empty() { tr!("Printer").into() } else { n }
}

pub fn add(name: &str, uri: &str) -> Vec<String> {
    ["lpadmin", "-p", name, "-E", "-v", uri, "-m", "everywhere"].map(String::from).to_vec()
}
pub fn remove(name: &str) -> Vec<String> {
    ["lpadmin", "-x", name].map(String::from).to_vec()
}
pub fn default(name: &str) -> Vec<String> {
    ["lpadmin", "-d", name].map(String::from).to_vec()
}
pub fn page_test(name: &str) -> Vec<String> {
    ["lp", "-d", name, PAGE_TEST].map(String::from).to_vec()
}
/// Scan to PNG into `fichier` (path chosen by the piece: Pictures folder, dated name).
pub fn scan(id: &str, file: &str) -> Vec<String> {
    ["scanimage", "-d", id, "--format=png", "-o", file].map(String::from).to_vec()
}

/// Text of the empty scanner list: ONE SINGLE visible state (30/11/2026, capture in the VM: « Searching for
/// scanners… » and « No scanner plugged » shown together, then « no scanner » written twice). During the
/// search, nothing here (the message says we search); afterwards, this text ALONE says there is none.
pub fn text_scanners(in_progress: bool, nb: usize) -> &'static str {
    if in_progress || nb > 0 { "" } else { tr!("No scanner plugged in or on the network.") }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn single_scanner_state() {
        assert_eq!(text_scanners(true, 0), "", "during the search, never « no scanner »");
        assert_eq!(text_scanners(false, 0), "No scanner plugged in or on the network.");
        assert_eq!(text_scanners(false, 2), "");
    }

    #[test]
    fn exited_read() {
        assert_eq!(
            read_files("device for Bureau: ipp://10.0.0.5/ipp/print\npériphérique pour Salon_HP : dnssd://HP._ipps._tcp.local/\n"),
            vec!["Bureau".to_string(), "Salon_HP".into()]
        );
        assert!(read_files("No destinations added.\n").is_empty());
        let d = read_destinations("Bureau\nImprimante_Essai\n");
        assert_eq!(views_non_added(&d, &["Bureau".into()]), vec![Device { name: "Imprimante Essai".into(), address: "Imprimante_Essai".into() }]);
        let o = "copies=1 device-uri=dnssd://Imprimante%20Essai._ipps._tcp.local/?uuid=1b2 printer-make-and-model='Example Printer'";
        assert_eq!(read_uri(o).as_deref(), Some("dnssd://Imprimante%20Essai._ipps._tcp.local/?uuid=1b2"));
        assert_eq!(read_uri("copies=1"), None);
        assert_eq!(read_default("system default destination: Bureau\n").as_deref(), Some("Bureau"));
        assert_eq!(read_default("destination système par défaut : Salon_HP").as_deref(), Some("Salon_HP"));
        assert_eq!(read_default("no system default destination"), None);
        let t = "network ipp\nnetwork dnssd://HP%20LaserJet%20M110._ipp._tcp.local/?uuid=1234\ndirect usb://Brother/HL-L2350DW?serial=E7\nnetwork https\n";
        let v = read_found(t);
        assert_eq!(v.len(), 2);
        assert_eq!(v[0].name, "HP LaserJet M110");
        assert_eq!(v[1].name, "Brother HL-L2350DW");
        let s = read_scanners("device `test:0' is a Noname frontend-tester virtual device\ndevice `airscan:e0:Canon' is a eSCL Canon\n");
        assert_eq!(s, vec![Device { name: "Noname frontend-tester virtual device".into(), address: "test:0".into() }, Device { name: "eSCL Canon".into(), address: "airscan:e0:Canon".into() }]);
    }

    #[test]
    fn queue_read() {
        let t = "Bureau-12               theo           1024   Mon 07 Dec 2026 10:00:00\nSalon-HP-3  root  2048   Mon 07 Dec 2026 10:01:00\n\tqueued for Salon-HP\nNo-number  x\n";
        let j = read_jobs(t);
        assert_eq!(
            j,
            vec![
                Job { id: "Bureau-12".into(), queue: "Bureau".into(), user: "theo".into() },
                Job { id: "Salon-HP-3".into(), queue: "Salon-HP".into(), user: "root".into() },
            ]
        );
        assert_eq!(jobs_in(&j, "Bureau"), 1);
        assert_eq!(jobs_in(&j, "Salon"), 0, "a queue whose name is a prefix of another counts nothing of it");
        assert!(read_jobs("").is_empty());
        assert!(read_jobs("Bureau- theo\n-5 theo\n").is_empty(), "empty number or empty queue: not a job");
    }

    #[test]
    fn names_and_commands() {
        assert!(name_valid("HP_LaserJet-1") && !name_valid("a b") && !name_valid("") && !name_valid("a/b"));
        assert_eq!(name_of_file("HP LaserJet M110"), "HP_LaserJet_M110");
        assert_eq!(name_of_file("Épson"), "pson");
        assert_eq!(name_of_file("???"), "Printer");
        assert_eq!(add("A", "ipp://x/ipp/print").last().map(String::as_str), Some("everywhere"));
        assert_eq!(name_readable("ipp://192.168.1.5/ipp/print"), "192.168.1.5");
        assert_eq!(decoder("a%2"), "a%2");
    }
}
