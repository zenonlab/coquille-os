//! The machine's HARDWARE, seen by the KERNEL (sysfs, /proc) and named by the official hwdata databases (`pci.ids`,
//! `usb.ids`): SINGLE brick of the core (crate `coquille-hardware`, 29/11/2026). Served to the device manager
//! (Settings > Devices), to the graphics cards (`bus::gpu`) and to the dashboard.
//! 🛑 The ONLY reader of `pci.ids` / `usb.ids` in the shell (before: two copies, `bus::gpu` and `dashboard::system`):
//!    tests/statique/10-coquille-uniques.sh refuse ces noms ailleurs.
//! 🛑 Zero polling: `list` reads ONCE when asked; changes arrive through `Listening` (kernel
//!    messages, netlink socket `NETLINK_KOBJECT_UEVENT`, open ONLY as long as the page is visible).
//! Every path starts from `root` (« / » for real, a fake tree in the tests): the logic is tested without a machine.
use coquille_i18n::{tr, trf, trn};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::{Path, PathBuf};

// ------------------------------------------------------------------ bases de noms (hwdata)

/// An entry of `pci.ids` or `usb.ids`: vendor, then device if it is known.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Input {
    pub vendor: String,
    pub device: Option<String>,
}

/// Reads a database in hwdata format (`vvvv  Vendor`, then `\tdddd  Device`, `\t\t` sub-lines ignored). PURE.
/// `vendor` and `device` in hexadecimal, without `0x`, case-insensitive.
pub fn input(base: &str, vendor: &str, device: &str) -> Option<Input> {
    let mut found: Option<Input> = None;
    for l in base.lines() {
        if l.starts_with('#') || l.is_empty() {
            continue;
        }
        if !l.starts_with('\t') {
            if found.is_some() {
                break; // next vendor: the device does not exist
            }
            if l.get(..4).is_some_and(|v| v.eq_ignore_ascii_case(vendor)) && l.as_bytes().get(4) == Some(&b' ') {
                found = Some(Input { vendor: l[4..].trim().to_string(), device: None });
            }
        } else if let Some(t) = found.as_mut() {
            if !l.starts_with("\t\t") && l.get(1..5).is_some_and(|d| d.eq_ignore_ascii_case(device)) {
                t.device = Some(l[5..].trim().to_string());
                break;
            }
        }
    }
    found
}

/// Full technical name (« Navi 31 [Radeon RX 7900 XT/7900 XTX] »), otherwise the vendor alone.
pub fn name_full(e: &Input) -> String {
    e.device.clone().unwrap_or_else(|| e.vendor.clone())
}

/// COMMERCIAL name: what is between brackets (« Radeon RX 7900 XT/7900 XTX »), otherwise « Vendor Device » (vendor
/// shortened before `[` or `,`). `None` if the device is unknown.
pub fn name_commercial(e: &Input) -> Option<String> {
    let name = e.device.as_deref()?;
    if let (Some(d), Some(f)) = (name.find('['), name.rfind(']')) {
        if d < f {
            return Some(name[d + 1..f].trim().to_string());
        }
    }
    Some(format!("{} {name}", vendor_short(e)).trim().to_string())
}

/// Vendor shortened before `[` or `,` (« Advanced Micro Devices, Inc. [AMD/ATI] » ⇒ « Advanced Micro Devices »).
pub fn vendor_short(e: &Input) -> &str {
    e.vendor.split(['[', ',']).next().unwrap_or("").trim()
}

/// The two databases of the official `hwdata` package (empty if absent: names fall back on the identifiers).
pub fn bases(root: &Path) -> (String, String) {
    let read = |n: &str| ["usr/share/hwdata", "usr/share/misc"].iter().find_map(|d| std::fs::read_to_string(root.join(d).join(n)).ok()).unwrap_or_default();
    (read("pci.ids"), read("usb.ids"))
}

// ------------------------------------------------------------------ devices

/// The manager's categories, in display order (Windows' order).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Category {
    Processors,
    CardsGraphics,
    Screens,
    Audio,
    Network,
    Bluetooth,
    Disks,
    ControllersStorage,
    Keyboards,
    Mouse,
    Touchpads,
    Gamepads,
    Cameras,
    Batterys,
    Usb,
    System,
    Others,
}

impl Category {
    pub fn name(self) -> &'static str {
        match self {
            Category::Processors => tr!("Processors"),
            Category::CardsGraphics => tr!("Graphics cards"),
            Category::Screens => tr!("Displays"),
            Category::Audio => tr!("Sound"),
            Category::Network => tr!("Network"),
            Category::Bluetooth => "Bluetooth",
            Category::Disks => tr!("Disk drives"),
            Category::ControllersStorage => tr!("Storage controllers"),
            Category::Keyboards => tr!("Keyboards"),
            Category::Mouse => tr!("Mice"),
            Category::Touchpads => tr!("Touchpads"),
            Category::Gamepads => tr!("Game controllers"),
            Category::Cameras => tr!("Cameras"),
            Category::Batterys => tr!("Batteries"),
            Category::Usb => tr!("USB controllers and hubs"),
            Category::System => tr!("System devices"),
            Category::Others => tr!("Other devices"),
        }
    }
}

/// State seen by the kernel. `WithoutDriver` = the device is there but no driver handles it (Windows'
/// « yellow triangle »); `WithoutObject` = the notion of driver does not apply (screen, battery).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum State {
    Works,
    WithoutDriver,
    WithoutObject,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Peripheral {
    pub category: Category,
    pub name: String,
    pub driver: Option<String>,
    pub state: State,
    /// Where the kernel sees it (PCI address, USB port, disk name, display output): unique, serves as key.
    pub address: String,
}

fn read(p: &Path) -> Option<String> {
    std::fs::read_to_string(p).ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty())
}

/// Name of the bound driver (`driver` → `.../drivers/<name>`).
fn driver(dev: &Path) -> Option<String> {
    std::fs::read_link(dev.join("driver")).ok()?.file_name().map(|f| f.to_string_lossy().into_owned())
}

fn inputs(folder: &Path) -> Vec<(String, PathBuf)> {
    let mut v: Vec<(String, PathBuf)> = std::fs::read_dir(folder)
        .map(|d| d.flatten().map(|e| (e.file_name().to_string_lossy().into_owned(), e.path())).collect())
        .unwrap_or_default();
    v.sort();
    v
}

fn with_driver(category: Category, name: String, driver: Option<String>, address: String) -> Peripheral {
    let state = if driver.is_some() { State::Works } else { State::WithoutDriver };
    Peripheral { category, name, driver, state, address }
}

/// Category of a PCI class (`0xCCSSPP`). PURE.
pub fn category_pci(class: u32) -> Category {
    match (class >> 16, (class >> 8) & 0xff) {
        (0x01, _) => Category::ControllersStorage,
        (0x02, _) => Category::Network,
        (0x03, _) => Category::CardsGraphics,
        (0x04, _) => Category::Audio,
        (0x0c, 0x03) => Category::Usb,
        (0x0d, 0x11) => Category::Bluetooth,
        (0x0d, _) => Category::Network,
        (0x05 | 0x06 | 0x08 | 0x11 | 0x13, _) | (0x0c, 0x05) => Category::System,
        _ => Category::Others,
    }
}

fn pci(root: &Path, ids: &str, v: &mut Vec<Peripheral>) {
    for (address, dev) in inputs(&root.join("sys/bus/pci/devices")) {
        let hex = |f: &str| read(&dev.join(f)).map(|s| s.trim_start_matches("0x").to_string()).unwrap_or_default();
        let (ve, ap) = (hex("vendor"), hex("device"));
        let class = u32::from_str_radix(&hex("class"), 16).unwrap_or(0);
        let name = input(ids, &ve, &ap).map(|e| name_commercial(&e).unwrap_or_else(|| trf!("{} (device {})", vendor_short(&e), ap))).unwrap_or_else(|| trf!("PCI device {}:{}", ve, ap));
        let c = category_pci(class);
        let p = driver(&dev);
        // 🛑 A SYSTEM device without a driver is not a failure: the host bridge (0x0600) never has one under Linux
        // (seen on 29/11 in the VM: false alarm « 1 without driver »). The alert stays for useful and unknown hardware.
        if c == Category::System && p.is_none() {
            v.push(Peripheral { category: c, name, driver: None, state: State::WithoutObject, address });
        } else {
            v.push(with_driver(c, name, p, address));
        }
    }
}

/// Category of a USB device from the classes of its interfaces (`bInterfaceClass`). `None` = shown elsewhere
/// (HID: through `input`; Bluetooth: through `bluetooth/hci*`). PURE.
pub fn category_usb(class: &[u8]) -> Option<Category> {
    if !class.is_empty() && class.iter().all(|c| *c == 0x03) || class.contains(&0xe0) {
        return None;
    }
    Some(match class.first() {
        Some(0x01) => Category::Audio,
        Some(0x0e) => Category::Cameras,
        Some(0x02 | 0x0a) => Category::Network,
        Some(0x08 | 0x09) | None => Category::Usb,
        _ => Category::Others,
    })
}

fn usb(root: &Path, ids: &str, v: &mut Vec<Peripheral>) {
    let all = inputs(&root.join("sys/bus/usb/devices"));
    for (port, dev) in &all {
        // Devices only: `1-2`, `3-1.4` (never an interface `1-2:1.0`, never a root hub `usb1`).
        if port.contains(':') || !port.contains('-') {
            continue;
        }
        let interfaces: Vec<&PathBuf> = all.iter().filter(|(n, _)| n.starts_with(&format!("{port}:"))).map(|(_, p)| p).collect();
        let class: Vec<u8> = interfaces.iter().filter_map(|i| read(&i.join("bInterfaceClass")).and_then(|c| u8::from_str_radix(&c, 16).ok())).collect();
        let Some(category) = category_usb(&class) else { continue };
        let mut driver: Vec<String> = interfaces.iter().filter_map(|i| driver(i)).collect();
        driver.dedup();
        let (ve, ap) = (read(&dev.join("idVendor")).unwrap_or_default(), read(&dev.join("idProduct")).unwrap_or_default());
        let name = match (read(&dev.join("manufacturer")), read(&dev.join("product"))) {
            (_, Some(p)) if p.len() > 3 => p,
            _ => input(ids, &ve, &ap).map(|e| name_full(&e)).unwrap_or_else(|| trf!("USB device {}:{}", ve, ap)),
        };
        v.push(with_driver(category, name, (!driver.is_empty()).then(|| driver.join(", ")), format!("USB {port}")));
    }
}

/// Bit `n` of a kernel capability mask (`capabilities/key`: hexadecimal words, the HIGHEST first). PURE.
pub fn bit(mask: &str, n: usize) -> bool {
    let words: Vec<&str> = mask.split_whitespace().collect();
    let (i, b) = (n / 64, n % 64);
    words.len() > i && u64::from_str_radix(words[words.len() - 1 - i], 16).is_ok_and(|m| m >> b & 1 == 1)
}

/// Category of an input device from its capabilities (codes of linux/input-event-codes.h). PURE.
pub fn category_input(ev: &str, key: &str, abs: &str) -> Category {
    const EV_KEY: usize = 1;
    const EV_REL: usize = 2;
    const EV_ABS: usize = 3;
    const KEY_A: usize = 30;
    const KEY_Z: usize = 44;
    const BTN_LEFT: usize = 0x110;
    const BTN_JOYSTICK: usize = 0x120;
    const BTN_GAMEPAD: usize = 0x130;
    const BTN_TOOL_FINGER: usize = 0x145;
    const ABS_X: usize = 0;
    if bit(ev, EV_ABS) && bit(abs, ABS_X) && bit(key, BTN_TOOL_FINGER) {
        Category::Touchpads
    } else if bit(ev, EV_REL) && bit(key, BTN_LEFT) {
        Category::Mouse
    } else if bit(key, BTN_GAMEPAD) || bit(key, BTN_JOYSTICK) {
        Category::Gamepads
    } else if bit(ev, EV_KEY) && bit(key, KEY_A) && bit(key, KEY_Z) {
        Category::Keyboards
    } else {
        Category::System
    }
}

/// A device judged by its physical `parent`: without one (purely software), no driver is missing.
fn of_parent(category: Category, name: String, parent: &Path, address: String) -> Peripheral {
    let driver = driver(parent);
    let state = if driver.is_some() || !parent.exists() { State::Works } else { State::WithoutDriver };
    Peripheral { category, name, driver, state, address }
}

fn input_keyboard_mouse(root: &Path, v: &mut Vec<Peripheral>) {
    for (n, dev) in inputs(&root.join("sys/class/input")) {
        if !n.starts_with("input") {
            continue; // event*, mouse* = nodes of the same device
        }
        let caps = |f: &str| read(&dev.join("capabilities").join(f)).unwrap_or_default();
        let category = category_input(&caps("ev"), &caps("key"), &caps("abs"));
        let name = read(&dev.join("name")).unwrap_or_else(|| n.clone());
        // Purely software device (ydotool's virtual mouse, uinput): no physical parent, so no driver.
        let parent = dev.join("device");
        v.push(of_parent(category, name, &parent, n));
    }
}

fn bluetooth(root: &Path, v: &mut Vec<Peripheral>) {
    for (n, dev) in inputs(&root.join("sys/class/bluetooth")) {
        if n.contains(':') {
            continue; // connections (hci0:11), not adapters
        }
        let parent = dev.join("device");
        // USB product name (the interface points to its device, one level up).
        let name = read(&parent.join("../product")).map(|p| format!("{p} ({n})")).unwrap_or_else(|| trf!("Bluetooth adapter {}", n));
        v.push(of_parent(Category::Bluetooth, name, &parent, n));
    }
}

/// Readable size of a disk (`size` in 512-byte sectors, ALWAYS 512 for this file), through the ONE size brick. PURE.
pub fn size_disk(sectors: u64) -> String {
    coquille_sizes::capacity(sectors.saturating_mul(512))
}

fn disks(root: &Path, v: &mut Vec<Peripheral>) {
    for (n, dev) in inputs(&root.join("sys/block")) {
        if ["loop", "ram", "zram", "dm-", "md", "sr", "fd"].iter().any(|p| n.starts_with(p)) {
            continue;
        }
        let size = read(&dev.join("size")).and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
        if size == 0 {
            continue; // empty drive
        }
        let model = read(&dev.join("device/model")).unwrap_or_else(|| trf!("Disk {}", n));
        let removable = read(&dev.join("removable")).as_deref() == Some("1");
        let name = if removable { trf!("{} ({}, removable)", model, size_disk(size)) } else { trf!("{} ({})", model, size_disk(size)) };
        let p = driver(&dev.join("device"));
        v.push(with_driver(Category::Disks, name, p, n));
    }
}

/// Name of a screen in its EDID (descriptor 0xFC, « monitor name »). PURE.
pub fn name_edid(edid: &[u8]) -> Option<String> {
    if edid.len() < 128 || edid[..8] != [0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0] {
        return None;
    }
    (0..4).map(|i| &edid[54 + 18 * i..72 + 18 * i]).find(|d| d[..3] == [0, 0, 0] && d[3] == 0xfc).map(|d| {
        d[5..].iter().take_while(|b| **b != b'\n').map(|b| *b as char).collect::<String>().trim().to_string()
    }).filter(|s| !s.is_empty())
}

fn screens(root: &Path, v: &mut Vec<Peripheral>) {
    for (n, dev) in inputs(&root.join("sys/class/drm")) {
        let Some((_, output)) = n.split_once('-') else { continue };
        if read(&dev.join("status")).as_deref() != Some("connected") {
            continue;
        }
        let name = std::fs::read(dev.join("edid")).ok().and_then(|e| name_edid(&e)).unwrap_or_else(|| trf!("Display on {}", output));
        v.push(Peripheral { category: Category::Screens, name, driver: None, state: State::WithoutObject, address: output.to_string() });
    }
}

fn batterys(root: &Path, v: &mut Vec<Peripheral>) {
    for (n, dev) in inputs(&root.join("sys/class/power_supply")) {
        if read(&dev.join("type")).as_deref() != Some("Battery") {
            continue;
        }
        let name = [read(&dev.join("manufacturer")), read(&dev.join("model_name"))].into_iter().flatten().collect::<Vec<_>>().join(" ");
        let name = if name.is_empty() { trf!("Battery {}", n) } else { name };
        v.push(Peripheral { category: Category::Batterys, name, driver: None, state: State::WithoutObject, address: n });
    }
}

fn processors(root: &Path, v: &mut Vec<Peripheral>) {
    let Some(info) = read(&root.join("proc/cpuinfo")) else { return };
    let children = info.lines().filter(|l| l.starts_with("processor")).count();
    let Some(model) = info.lines().find_map(|l| l.strip_prefix("model name").and_then(|r| r.split_once(':')).map(|(_, m)| m.trim().to_string())) else { return };
    // Frequency driver (amd-pstate-epp, intel_pstate, acpi-cpufreq): absent in a VM, without being a failure.
    let p = read(&root.join("sys/devices/system/cpu/cpu0/cpufreq/scaling_driver"));
    v.push(Peripheral { category: Category::Processors, name: trf!("{} ({})", model, trn!("{} thread", "{} threads", children as u64)), driver: p, state: State::Works, address: String::new() });
}

/// All the hardware, sorted by category then by name. Reads sysfs once, keeps nothing.
pub fn list(root: &Path) -> Vec<Peripheral> {
    let (pci_ids, usb_ids) = bases(root);
    let mut v = Vec::new();
    processors(root, &mut v);
    pci(root, &pci_ids, &mut v);
    usb(root, &usb_ids, &mut v);
    input_keyboard_mouse(root, &mut v);
    bluetooth(root, &mut v);
    disks(root, &mut v);
    screens(root, &mut v);
    batterys(root, &mut v);
    v.sort_by(|a, b| (a.category, a.name.to_lowercase()).cmp(&(b.category, b.name.to_lowercase())));
    v
}

// ------------------------------------------------------------------ changes (kernel messages)

/// Listening to kernel messages (« add », « remove » of a device). Open on entering the page, closed on
/// leaving it (nothing at rest). `ouvrir` also returns a COPY of the descriptor, to give to the loop (`watch_fd`).
pub struct Listening(OwnedFd);

impl Listening {
    pub fn open() -> Result<(Listening, OwnedFd), String> {
        // SAFETY: documented libc calls (netlink(7)); descriptors taken over by OwnedFd at once.
        unsafe {
            let fd = libc::socket(libc::AF_NETLINK, libc::SOCK_DGRAM | libc::SOCK_CLOEXEC | libc::SOCK_NONBLOCK, libc::NETLINK_KOBJECT_UEVENT);
            if fd < 0 {
                return Err(format!("hardware watch impossible: {}", std::io::Error::last_os_error()));
            }
            let fd = OwnedFd::from_raw_fd(fd);
            let mut a: libc::sockaddr_nl = std::mem::zeroed();
            a.nl_family = libc::AF_NETLINK as libc::sa_family_t;
            a.nl_groups = 1; // group of kernel messages
            if libc::bind(fd.as_raw_fd(), &a as *const _ as *const libc::sockaddr, std::mem::size_of::<libc::sockaddr_nl>() as u32) < 0 {
                return Err(format!("hardware watch impossible: {}", std::io::Error::last_os_error()));
            }
            let copy = fd.try_clone().map_err(|e| format!("hardware watch: {e}"))?;
            Ok((Listening(fd), copy))
        }
    }

    /// Reads EVERYTHING waiting (level-triggered watching); true if a device was added, removed or changed driver.
    pub fn empty(&self) -> bool {
        let mut b = [0u8; 8192];
        let mut change = false;
        loop {
            // SAFETY: local buffer, size given.
            let n = unsafe { libc::recv(self.0.as_raw_fd(), b.as_mut_ptr() as *mut libc::c_void, b.len(), 0) };
            if n <= 0 {
                return change;
            }
            let m = &b[..n as usize];
            change |= [&b"add@"[..], b"remove@", b"bind@", b"unbind@", b"change@"].iter().any(|p| m.starts_with(p));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    const PCI: &str = "# commentaire\n1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t744c  Navi 31 [Radeon RX 7900 XT/7900 XTX]\n\t\t1002 0e3b  sous-système\n1af4  Red Hat, Inc.\n\t1050  Virtio 1.0 GPU\n\t1041  Virtio 1.0 network device\n10de  NVIDIA Corporation\n\t744c  Piège\n";

    #[test]
    fn names_of_bases() {
        let e = input(PCI, "1002", "744C").unwrap();
        assert_eq!(name_full(&e), "Navi 31 [Radeon RX 7900 XT/7900 XTX]");
        assert_eq!(name_commercial(&e).as_deref(), Some("Radeon RX 7900 XT/7900 XTX"));
        assert_eq!(name_commercial(&input(PCI, "1af4", "1050").unwrap()).as_deref(), Some("Red Hat Virtio 1.0 GPU"));
        let f = input(PCI, "1002", "ffff").unwrap();
        assert_eq!((name_full(&f).as_str(), name_commercial(&f)), ("Advanced Micro Devices, Inc. [AMD/ATI]", None), "unknown device: vendor alone");
        assert_eq!(name_full(&input(PCI, "10de", "744c").unwrap()), "Piège", "same device, other vendor");
        assert_eq!(input(PCI, "dead", "0001"), None);
        assert_eq!(input(PCI, "1002", "0e3b").map(|e| e.device), Some(None), "a sub-line is never a device");
    }

    #[test]
    fn categorys_pure() {
        assert_eq!(category_pci(0x030000), Category::CardsGraphics);
        assert_eq!(category_pci(0x040300), Category::Audio);
        assert_eq!(category_pci(0x0c0330), Category::Usb);
        assert_eq!(category_pci(0x060400), Category::System);
        assert_eq!(category_pci(0x0d1100), Category::Bluetooth);
        assert_eq!(category_usb(&[0x03, 0x03]), None, "USB keyboard: shown through input");
        assert_eq!(category_usb(&[0xe0, 0xe0]), None, "USB Bluetooth: shown through hci");
        assert_eq!(category_usb(&[0x08]), Some(Category::Usb));
        assert_eq!(category_usb(&[0x01, 0x01, 0x03]), Some(Category::Audio), "headset with buttons: sound");
        // Real masks (VM, 29/11): AT keyboard, PS/2 mouse, power button.
        let keyboard_key = "402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe";
        assert_eq!(category_input("120013", keyboard_key, "0"), Category::Keyboards);
        assert_eq!(category_input("17", "1f0000 0 0 0 0", "0"), Category::Mouse);
        assert_eq!(category_input("3", "10000000000000 0", "0"), Category::System);
        assert_eq!(category_input("b", "e520 10000 0 0 0 0", "1000003"), Category::Touchpads);
        assert!(bit("1 0", 64) && !bit("1 0", 0) && !bit("", 3), "highest word first");
        assert_eq!(size_disk(1_953_525_168), "1.0 TB");
        assert_eq!(size_disk(41_943_040), "21 GB");
    }

    #[test]
    fn edid_name() {
        let mut e = vec![0u8; 128];
        e[..8].copy_from_slice(&[0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0]);
        e[72..77].copy_from_slice(&[0, 0, 0, 0xfc, 0]);
        e[77..77 + 13].copy_from_slice(b"LG ULTRAGEAR\n");
        assert_eq!(name_edid(&e).as_deref(), Some("LG ULTRAGEAR"));
        assert_eq!(name_edid(&e[..100]), None);
    }

    /// Fake sysfs tree: each source read, driver present or absent (« yellow triangle »), sorted by category.
    #[test]
    fn list_a_fake_tree() {
        let r = std::env::temp_dir().join(format!("coquille-materiel-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&r);
        let write = |p: &str, t: &str| {
            let f = r.join(p);
            std::fs::create_dir_all(f.parent().unwrap()).unwrap();
            std::fs::write(f, t).unwrap();
        };
        let link = |p: &str, target: &str| {
            std::fs::create_dir_all(r.join(p).parent().unwrap()).unwrap();
            symlink(target, r.join(p)).unwrap();
        };
        write("usr/share/hwdata/pci.ids", PCI);
        write("usr/share/hwdata/usb.ids", "");
        write("proc/cpuinfo", "processor\t: 0\nmodel name\t: AMD Ryzen 5 5600X 6-Core Processor\nprocessor\t: 1\nmodel name\t: AMD Ryzen 5 5600X 6-Core Processor\n");
        for (a, d, c) in [("0000:03:00.0", "744c", "0x030000"), ("0000:00:02.0", "1041", "0x020000"), ("0000:00:00.0", "0000", "0x060000")] {
            write(&format!("sys/bus/pci/devices/{a}/vendor"), if d == "744c" { "0x1002" } else { "0x1af4" });
            write(&format!("sys/bus/pci/devices/{a}/device"), &format!("0x{d}"));
            write(&format!("sys/bus/pci/devices/{a}/class"), c);
        }
        link("sys/bus/pci/devices/0000:03:00.0/driver", "../../../bus/pci/drivers/amdgpu");
        write("sys/bus/usb/devices/1-1/product", "Clé USB Kingston");
        write("sys/bus/usb/devices/1-1:1.0/bInterfaceClass", "08");
        link("sys/bus/usb/devices/1-1:1.0/driver", "../../../bus/usb/drivers/usb-storage");
        write("sys/bus/usb/devices/usb1/product", "xHCI Host Controller");
        write("sys/class/input/input3/name", "AT Translated Set 2 keyboard");
        write("sys/class/input/input3/capabilities/ev", "120013");
        write("sys/class/input/input3/capabilities/key", "402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe");
        write("sys/block/vda/size", "41943040");
        write("sys/block/loop0/size", "100");
        write("sys/class/drm/card0-Virtual-1/status", "connected");
        write("sys/class/drm/card0-Virtual-2/status", "disconnected");
        let v = list(&r);
        let vu: Vec<(Category, &str, State)> = v.iter().map(|p| (p.category, p.name.as_str(), p.state)).collect();
        assert_eq!(
            vu,
            [
                (Category::Processors, "AMD Ryzen 5 5600X 6-Core Processor (2 threads)", State::Works),
                (Category::CardsGraphics, "Radeon RX 7900 XT/7900 XTX", State::Works),
                (Category::Screens, "Display on Virtual-1", State::WithoutObject),
                (Category::Network, "Red Hat Virtio 1.0 network device", State::WithoutDriver),
                (Category::Disks, "Disk vda (21 GB)", State::WithoutDriver),
                (Category::Keyboards, "AT Translated Set 2 keyboard", State::Works),
                (Category::Usb, "Clé USB Kingston", State::Works),
                (Category::System, "Red Hat (device 0000)", State::WithoutObject),
            ]
        );
        assert_eq!(v[1].driver.as_deref(), Some("amdgpu"));
        assert_eq!(v[6].address, "USB 1-1");
        let _ = std::fs::remove_dir_all(&r);
    }
}
