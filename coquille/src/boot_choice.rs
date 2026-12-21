//! CORE — WHICH SYSTEM STARTS (Windows or Linux), read from the UEFI firmware (09/12/2026, operator: « choose without
//! the F11 menu, in the package by default, optional »). ONE reader, shared by the launcher (power mode « Restart into
//! Windows ») and Settings > Power (« System started by default »).
//! - 🛑 The FIRMWARE chooses (macOS « startup disk » pattern), never GRUB: GRUB here enforces GPG signatures, so a
//!   Windows chainload would need a `.sig` written on the Windows ESP, which Windows Update rewrites (and GRUB 2.12 +
//!   shim 15.8 chainload regressed upstream). Writing is `demarrage.sh` (root, pkexec, polkit fr.coquille.demarrage):
//!   `efibootmgr --bootnext` (one boot) or `--bootorder` (default). THIS module only READS.
//! - 🛑 An entry is Windows by its LOADER PATH `\EFI\Microsoft\Boot\bootmgfw.efi` (case and slash direction aside),
//!   never by its description (a firmware names it as it likes; never a list of brands). Same rule in demarrage.sh.
//! - Read from `/sys/firmware/efi/efivars` (files readable by every user, no process, no daemon): `BootOrder` and each
//!   `Boot####`. No efivars (BIOS boot, VM without UEFI vars) = no Windows = nothing shown, never an error.
//! - Layout (UEFI spec 2.10 § 3.1.3 EFI_LOAD_OPTION, § 10.3 device path): each efivars file starts with 4 bytes of
//!   variable attributes; then u32 attributes, u16 length of the device path list, the description in UTF-16LE ending
//!   with NUL, then the device path nodes (u8 type, u8 subtype, u16 length); type 4 subtype 4 = file path (UTF-16LE).

use std::path::Path;

/// efivars folder (sysfs, kernel documentation « efivarfs »).
pub const EFIVARS: &str = "/sys/firmware/efi/efivars";
/// GUID of the UEFI global variables (EFI_GLOBAL_VARIABLE).
const GLOBAL: &str = "8be4df61-93ca-11d2-aa0d-00e098032b8c";
/// Root door that writes the choice (pkexec + polkit action fr.coquille.demarrage). Arguments: `windows`, `defaut
/// windows|linux`. Taken from `share::power::RESTART_WINDOWS` (the launcher's « Restart into Windows »): ONE path.
pub const SCRIPT: [&str; 2] = [crate::share::power::RESTART_WINDOWS[0], crate::share::power::RESTART_WINDOWS[1]];

/// What the firmware says.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Boot {
    /// A Windows boot entry exists.
    pub windows: bool,
    /// The FIRST entry of BootOrder is Windows (Windows starts when nothing is chosen).
    pub default_windows: bool,
}

/// `BootOrder` content (with its 4 attribute bytes) ⇒ entry numbers, in order.
pub fn order(var: &[u8]) -> Vec<u16> {
    var.get(4..).unwrap_or_default().chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]])).collect()
}

/// `Boot####` content (with its 4 attribute bytes) ⇒ the file path of its loader, `None` if malformed or absent.
pub fn loader(var: &[u8]) -> Option<String> {
    let v = var.get(4..)?;
    let list_len = u16::from_le_bytes([*v.get(4)?, *v.get(5)?]) as usize;
    // Description: UTF-16LE units up to the NUL unit.
    let mut i = 6;
    loop {
        let u = u16::from_le_bytes([*v.get(i)?, *v.get(i + 1)?]);
        i += 2;
        if u == 0 {
            break;
        }
    }
    let list = v.get(i..i.checked_add(list_len)?)?;
    let mut at = 0;
    let mut found = None;
    while at + 4 <= list.len() {
        let (kind, sub) = (list[at], list[at + 1]);
        let len = u16::from_le_bytes([list[at + 2], list[at + 3]]) as usize;
        if len < 4 || at + len > list.len() {
            return None;
        }
        if kind == 0x7f && sub == 0xff {
            break;
        }
        if kind == 4 && sub == 4 {
            let units: Vec<u16> = list[at + 4..at + len].chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]])).take_while(|&u| u != 0).collect();
            found = Some(String::from_utf16_lossy(&units));
        }
        at += len;
    }
    found
}

/// Loader path of Windows Boot Manager (case and slash direction aside).
pub fn is_windows(loader: &str) -> bool {
    loader.to_ascii_lowercase().replace('/', "\\").ends_with("\\efi\\microsoft\\boot\\bootmgfw.efi")
}

/// Pure decision: entries (number, loader) + BootOrder ⇒ `Boot`.
pub fn decide(order: &[u16], entries: &[(u16, String)]) -> Boot {
    let windows_of = |n: u16| entries.iter().any(|(m, l)| *m == n && is_windows(l));
    Boot { windows: entries.iter().any(|(_, l)| is_windows(l)), default_windows: order.first().is_some_and(|&n| windows_of(n)) }
}

/// `Boot0003-<guid>` ⇒ 3; anything else ⇒ None.
fn number(name: &str) -> Option<u16> {
    let rest = name.strip_prefix("Boot")?.strip_suffix(GLOBAL)?.strip_suffix('-')?;
    (rest.len() == 4 && rest.bytes().all(|b| b.is_ascii_hexdigit())).then(|| u16::from_str_radix(rest, 16).ok()).flatten()
}

/// Reads the firmware under `root` (`EFIVARS` in use; a folder of files in tests). Unreadable = `Boot::default()`.
pub fn read_in(root: &Path) -> Boot {
    let Ok(dir) = std::fs::read_dir(root) else { return Boot::default() };
    let mut entries = Vec::new();
    for e in dir.flatten() {
        let name = e.file_name();
        if let Some(n) = name.to_str().and_then(number) {
            if let Some(l) = std::fs::read(e.path()).ok().as_deref().and_then(loader) {
                entries.push((n, l));
            }
        }
    }
    let order = std::fs::read(root.join(format!("BootOrder-{GLOBAL}"))).map(|v| order(&v)).unwrap_or_default();
    decide(&order, &entries)
}

/// Reads the firmware of this computer.
pub fn read() -> Boot {
    read_in(Path::new(EFIVARS))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn utf16(s: &str) -> Vec<u8> {
        s.encode_utf16().chain([0]).flat_map(|u| u.to_le_bytes()).collect()
    }

    /// An efivars `Boot####` file built from the UEFI layout: HD node (4/1, 42 bytes) then file path then end.
    fn entry(description: &str, path: &str) -> Vec<u8> {
        let mut list = vec![4, 1, 42, 0];
        list.extend([0u8; 38]);
        let p = utf16(path);
        list.extend([4, 4]);
        list.extend(((p.len() + 4) as u16).to_le_bytes());
        list.extend(p);
        list.extend([0x7f, 0xff, 4, 0]);
        let mut v = vec![7, 0, 0, 0, 1, 0, 0, 0];
        v.extend((list.len() as u16).to_le_bytes());
        v.extend(utf16(description));
        v.extend(list);
        v
    }

    #[test]
    fn loader_read_from_the_uefi_layout() {
        assert_eq!(loader(&entry("Windows Boot Manager", "\\EFI\\Microsoft\\Boot\\bootmgfw.efi")).as_deref(), Some("\\EFI\\Microsoft\\Boot\\bootmgfw.efi"));
        assert_eq!(loader(&entry("", "\\EFI\\BOOT\\BOOTX64.EFI")).as_deref(), Some("\\EFI\\BOOT\\BOOTX64.EFI"));
        let e = entry("UEFI OS", "\\EFI\\BOOT\\BOOTX64.EFI");
        assert_eq!(loader(&e[..e.len() - 6]), None, "cut file: refused, never a guess");
        assert_eq!(loader(&[7, 0, 0, 0]), None);
        assert_eq!(order(&[7, 0, 0, 0, 3, 0, 0x10, 0]), vec![3, 0x10]);
    }

    #[test]
    fn windows_by_its_loader_never_by_its_name() {
        assert!(is_windows("\\EFI\\Microsoft\\Boot\\bootmgfw.efi"));
        assert!(is_windows("/efi/microsoft/boot/BOOTMGFW.EFI"));
        assert!(!is_windows("\\EFI\\BOOT\\BOOTX64.EFI"), "the removable loader of a Windows ESP is NOT Windows Boot Manager");
        assert!(!is_windows("\\EFI\\Microsoft\\Boot\\bootmgr.efi"));
        let named = decide(&[1], &[(1, "\\EFI\\BOOT\\BOOTX64.EFI".into())]);
        assert!(!named.windows, "an entry named Windows but loading BOOTX64 is not Windows");
    }

    #[test]
    fn default_is_the_head_of_boot_order() {
        let entries = vec![(0, "\\EFI\\Microsoft\\Boot\\bootmgfw.efi".to_string()), (3, "\\EFI\\BOOT\\BOOTX64.EFI".to_string())];
        assert_eq!(decide(&[0, 3], &entries), Boot { windows: true, default_windows: true });
        assert_eq!(decide(&[3, 0], &entries), Boot { windows: true, default_windows: false });
        assert_eq!(decide(&[], &entries), Boot { windows: true, default_windows: false });
        assert_eq!(decide(&[3], &entries[1..]), Boot::default());
    }

    #[test]
    fn efivars_folder_read_and_absent_folder_is_no_windows() {
        let d = std::env::temp_dir().join(format!("coquille-efivars-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        std::fs::write(d.join(format!("Boot0000-{GLOBAL}")), entry("Windows Boot Manager", "\\EFI\\Microsoft\\Boot\\bootmgfw.efi")).unwrap();
        std::fs::write(d.join(format!("Boot0003-{GLOBAL}")), entry("Linux", "\\EFI\\BOOT\\BOOTX64.EFI")).unwrap();
        std::fs::write(d.join(format!("Boot0004-{}", "00000000-0000-0000-0000-000000000000")), entry("x", "\\EFI\\Microsoft\\Boot\\bootmgfw.efi")).unwrap();
        std::fs::write(d.join(format!("BootOrder-{GLOBAL}")), [7, 0, 0, 0, 3, 0, 0, 0]).unwrap();
        assert_eq!(read_in(&d), Boot { windows: true, default_windows: false });
        std::fs::write(d.join(format!("BootOrder-{GLOBAL}")), [7, 0, 0, 0, 0, 0, 3, 0]).unwrap();
        assert_eq!(read_in(&d), Boot { windows: true, default_windows: true });
        std::fs::remove_dir_all(&d).unwrap();
        assert_eq!(read_in(&d), Boot::default(), "no efivars (BIOS, VM) = nothing shown");
        assert_eq!(number(&format!("Boot000A-{GLOBAL}")), Some(10));
        assert_eq!(number(&format!("BootOrder-{GLOBAL}")), None);
        assert_eq!(number(&format!("Boot0001-{}", "00000000-0000-0000-0000-000000000000")), None, "other vendor GUID");
    }
}
