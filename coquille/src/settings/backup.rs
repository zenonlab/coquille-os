//! Settings > Backup (function 8, 30/11/2026): PURE decisions, tested. I/O in `backup_piece.rs`.
//! Tool = snbk from the snapper package (man read on 30/11): one config `/etc/snapper/backup-configs/coquille-<config>.json`
//! per backed-up snapper config, btrfs send/receive to `<disk>/sauvegardes/<config>`, hourly timer
//! `snapper-backup.timer`. ROOT writes = `coquille/sauvegarde.sh` through pkexec (action fr.coquille.sauvegarde).
//! Reads WITHOUT root (measured in the VM on 30/11: `snbk list` requires root, EPERM): names of the snapper configs
//! (folder /etc/snapper/configs), backup configs (readable JSON files), state of the service (`systemctl show`).
//! Known, not done: restore from the disk (snbk restore + rollback), sending to another machine (ssh-push).

use coquille_foundation::{tr, trf};
use super::space::Disk;

pub const SCRIPT: &str = "/usr/lib/coquille/sauvegarde.sh";
pub const CONFIGS_SNAPPER: &str = "/etc/snapper/configs";
pub const CONFIGS_BACKUP: &str = "/etc/snapper/backup-configs";
pub const STATE: &[&str] =
    &["systemctl", "show", "snapper-backup.service", "--timestamp=unix", "-p", "ActiveState", "-p", "Result", "-p", "ExecMainExitTimestamp"];

/// Same rule as the script (which checks it again): `[a-z0-9_-]+`.
pub fn name_valid(c: &str) -> bool {
    !c.is_empty() && c.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}
pub fn activate(config: &str, montage: &str) -> Vec<String> {
    ["pkexec", SCRIPT, "activer", config, montage].iter().map(|s| s.to_string()).collect()
}
pub fn disable(config: &str) -> Vec<String> {
    ["pkexec", SCRIPT, "desactiver", config].iter().map(|s| s.to_string()).collect()
}
pub fn now() -> Vec<String> {
    ["pkexec", SCRIPT, "maintenant"].iter().map(|s| s.to_string()).collect()
}

/// Name shown for a snapper config.
pub fn name_config(c: &str) -> String {
    match c {
        "root" => tr!("System").into(),
        "home" => "Dossiers personnels".into(),
        _ => c.into(),
    }
}

/// Disks to back up to: btrfs, mounted by the user, never the system's own (same source as `/`).
pub fn disks_possibles(d: &[Disk]) -> Vec<&Disk> {
    let system = d.iter().find(|x| x.montage == "/").map(|x| x.source.as_str());
    d.iter()
        .filter(|x| x.fstype == "btrfs" && Some(x.source.as_str()) != system)
        .filter(|x| ["/run/media/", "/media/", "/mnt/"].iter().any(|p| x.montage.starts_with(p)))
        .collect()
}

/// Backup config read (`coquille-<config>.json`) ⇒ (config, target folder). The other files (set by
/// hand) are ignored: the shell touches only its own.
pub fn read_config_backup(name_file: &str, text: &str) -> Option<(String, String)> {
    let c = name_file.strip_prefix("coquille-")?.strip_suffix(".json")?;
    let j = crate::json::Json::read(text).ok()?;
    let config = j.field("config")?.text()?;
    (config == c && name_valid(c)).then(|| (c.to_string(), j.field("target-path").and_then(|t| t.text()).unwrap_or("").to_string()))
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct StateService {
    pub active: String,
    pub result: String,
    pub end: Option<i64>,
}

/// Output of `systemctl show -p …`: `Key=value` per line (values NOT translated).
pub fn read_state(output: &str) -> StateService {
    let v = |k: &str| output.lines().find_map(|l| l.strip_prefix(k)?.strip_prefix('=')).unwrap_or("").trim().to_string();
    StateService { active: v("ActiveState"), result: v("Result"), end: v("ExecMainExitTimestamp").strip_prefix('@').and_then(|s| s.parse().ok()) }
}

impl StateService {
    pub fn in_progress(&self) -> bool {
        matches!(self.active.as_str(), "activating" | "active" | "deactivating")
    }
    /// Sentence shown; `moment` = date in words (core `hour::moment`).
    pub fn phrase(&self, moment: impl Fn(i64) -> String) -> String {
        if self.in_progress() {
            return tr!("Backup in progress…").into();
        }
        match (self.end, self.result.as_str()) {
            (None, _) => tr!("No backup made yet.").into(),
            (Some(t), "success") => trf!("Last backup succeeded: {}.", moment(t)),
            (Some(t), _) => trf!("The last backup failed ({}). Is the disk plugged in?", moment(t)),
        }
    }
}

/// Sentence for a refusal of the script (codes of sauvegarde.sh).
pub fn refusal(code: Option<i32>) -> &'static str {
    match code {
        Some(0) => "",
        Some(3) => tr!("Not enough room on this disk for a first full backup."),
        Some(4) => tr!("This disk cannot take the backup (it must be formatted in btrfs, and external)."),
        Some(126 | 127) => tr!("Cancelled: nothing was changed."),
        _ => tr!("The backup setting failed."),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(source: &str, fstype: &str, montage: &str) -> Disk {
        Disk { source: source.into(), fstype: fstype.into(), montage: montage.into(), size: 1, busy: 0, free: 1 }
    }

    #[test]
    fn only_external_btrfs_disks() {
        let v = [d("/dev/vda2", "btrfs", "/"), d("/dev/sdb1", "btrfs", "/run/media/arch/SAUVE"), d("/dev/sdc1", "vfat", "/run/media/arch/CLE"), d("/dev/vda2", "btrfs", "/mnt/x"), d("/dev/sdd", "btrfs", "/srv")];
        let p = disks_possibles(&v);
        assert_eq!(p.iter().map(|x| x.montage.as_str()).collect::<Vec<_>>(), ["/run/media/arch/SAUVE"]);
    }

    #[test]
    fn configs_and_commands() {
        let j = "{\n  \"config\": \"root\",\n  \"target-mode\": \"local\",\n  \"automatic\": true,\n  \"source-path\": \"/\",\n  \"target-path\": \"/run/media/arch/SAUVE/sauvegardes/root\"\n}\n";
        assert_eq!(read_config_backup("coquille-root.json", j), Some(("root".into(), "/run/media/arch/SAUVE/sauvegardes/root".into())));
        assert_eq!(read_config_backup("autre.json", j), None, "not ours");
        assert_eq!(read_config_backup("coquille-home.json", j), None, "name and config differ");
        assert!(name_valid("root") && name_valid("essai_2"));
        assert!(!name_valid("a b") && !name_valid("") && !name_valid("../x"));
        assert_eq!(activate("root", "/m"), ["pkexec", SCRIPT, "activer", "root", "/m"]);
        assert_eq!(disable("root")[2], "desactiver");
        assert_eq!(name_config("root"), "System");
        assert_eq!(crate::programs::allowed(activate("a", "b")[0].as_str()), Ok(()));
        assert_eq!(crate::programs::allowed(STATE[0]), Ok(()));
    }

    #[test]
    fn service_state_said_translated() {
        let e = read_state("ActiveState=inactive\nResult=success\nExecMainExitTimestamp=@1795998516\n");
        assert_eq!(e, StateService { active: "inactive".into(), result: "success".into(), end: Some(1795998516) });
        assert_eq!(e.phrase(|_| "hier".into()), "Last backup succeeded: hier.");
        assert_eq!(read_state("ActiveState=inactive\nResult=success\nExecMainExitTimestamp=\n").phrase(|_| String::new()), "No backup made yet.");
        assert!(read_state("ActiveState=activating\n").in_progress());
        assert!(read_state("ActiveState=failed\nResult=exit-code\nExecMainExitTimestamp=@1\n").phrase(|_| "x".into()).contains("failed"));
        assert_eq!(refusal(Some(3)).contains("room"), true);
    }
}
