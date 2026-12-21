//! Settings > Accounts: accounts read on ENTRY (`/etc/passwd`, `/etc/group`), actions through the root scripts
//! (`password.sh` auth_self, `accounts.sh` auth_admin) started by pkexec. PURE decisions in `users.rs`.
//! 🛑 Password: the script's standard input = file in MEMORY (`memfd_create`, MFD_CLOEXEC), never on disk,
//!    never as an argument; fields emptied on sending and on closing. Nothing at rest.

use coquille_foundation::{n_, tr, trf};
use super::{AccountAction, LineCount, PieceSettings, users as u};
use crate::piece::Context;

#[derive(Default)]
pub struct Users {
    accounts: Vec<u::Count>,
    me: String,
    /// Action in progress: (pid, label); one at a time.
    // (pid, ENGLISH label): translated on screen, English in the journal.
    in_progress: Option<(u32, &'static str)>,
    pub message: String,
    /// Automatic login of THIS account (greetd), read on entry; off by default (nothing written by the package).
    pub autologin: bool,
}

impl PieceSettings {
    pub(super) fn acct_enter(&mut self) {
        self.acct.accounts = crate::accounts::humans_of_system();
        self.acct.me = super::login();
        self.acct.message.clear();
        let config = std::fs::read_to_string(u::AUTOLOGIN_CONFIG).ok();
        self.acct.autologin = u::autologin_on(config.as_deref(), std::path::Path::new(u::AUTOLOGIN_DROPIN).exists(), &self.acct.me);
    }

    /// A root script in flight (a setting asked by key waits for its end).
    pub(super) fn acct_busy(&self) -> bool {
        self.acct.in_progress.is_some()
    }

    /// Automatic login switch (gap 15/21): the root script writes or removes greetd's files; read again at its end.
    pub(super) fn acct_autologin(&mut self, on: bool, ctx: &mut Context) {
        if let Some(why) = u::autologin_skip(on, self.acct.autologin, self.acct.in_progress.is_some()) {
            eprintln!("coquille: settings: accounts: automatic login {} not started ({why})", if on { "on" } else { "off" });
            return;
        }
        let mut argv: Vec<String> = u::ACCOUNTS.map(String::from).to_vec();
        argv.extend(["connexion-auto".into(), self.acct.me.clone(), if on { "1" } else { "0" }.into()]);
        self.acct_launch(n_!("Changing the automatic login"), argv, None, ctx);
        self.display();
    }

    pub(super) fn acct_empty(&mut self) {
        self.acct.accounts = Vec::new();
        self.acct.message.clear();
        self.models.acct_accounts.set_vec(Vec::new());
        if let Some(ui) = &self.ui {
            ui.set_acct_pwd("".into());
            ui.set_acct_pwd_2("".into());
            ui.set_acct_new_pwd("".into());
        }
    }

    /// Starts a root script with `secret` (if any) on its standard input.
    fn acct_launch(&mut self, label: &'static str, argv: Vec<String>, secret: Option<&str>, ctx: &mut Context) {
        if self.acct.in_progress.is_some() {
            return;
        }
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        let r = match secret {
            // Secret + newline (the script reads ONE line), through the core's in-memory file.
            Some(s) => ctx.launch_text(&a, &format!("{s}\n")),
            None => ctx.launch(&a),
        };
        match r {
            Ok(pid) => {
                self.acct.in_progress = Some((pid, label));
                self.acct.message = format!("{}…", crate::i18n::translate(label));
            }
            Err(e) => {
                eprintln!("coquille: settings: accounts: {e}");
                self.acct.message = tr!("The change cannot be started.").into();
            }
        }
    }

    pub(super) fn acct_change_pwd(&mut self, ctx: &mut Context) {
        let Some(ui) = &self.ui else { return };
        let (m1, m2) = (ui.get_acct_pwd().to_string(), ui.get_acct_pwd_2().to_string());
        if let Some(r) = u::refusal_pwd(&m1, &m2) {
            self.acct.message = r.into();
            return self.display();
        }
        ui.set_acct_pwd("".into());
        ui.set_acct_pwd_2("".into());
        self.acct_launch(n_!("Changing the password"), u::PASSWORD.map(String::from).to_vec(), Some(&m1), ctx);
        self.display();
    }

    pub(super) fn acct_add(&mut self, ctx: &mut Context) {
        let Some(ui) = &self.ui else { return };
        let name = ui.get_acct_new_name().trim().to_string();
        // Field left empty: the name suggested from the full name (without waiting for Enter).
        let login = match ui.get_acct_new_login().trim() {
            "" => u::login_proposed(&name),
            l => l.to_string(),
        };
        let pwd = ui.get_acct_new_pwd().to_string();
        let admin = ui.get_acct_new_admin();
        let refusal = if !u::name_valid(&name) {
            Some(tr!("Invalid full name."))
        } else if !u::login_valid(&login) {
            Some(tr!("Account name: lowercase letters, digits, “-” or “_”, no accent."))
        } else {
            u::refusal_pwd(&pwd, &pwd)
        };
        if let Some(r) = refusal {
            self.acct.message = r.into();
            return self.display();
        }
        ui.set_acct_new_pwd("".into());
        let mut argv: Vec<String> = u::ACCOUNTS.map(String::from).to_vec();
        argv.extend(["ajouter".into(), login, name, if admin { "1" } else { "0" }.into()]);
        self.acct_launch(n_!("Adding the account"), argv, Some(&pwd), ctx);
        self.display();
    }

    pub(super) fn acct_name_change(&mut self) {
        if let Some(ui) = &self.ui {
            ui.set_acct_new_login(u::login_proposed(&ui.get_acct_new_name()).into());
        }
    }

    /// Button `quoi` on account `i`.
    pub(super) fn acct_act(&mut self, what: AccountAction, i: i32, ctx: &mut Context) {
        let Some(c) = usize::try_from(i).ok().and_then(|i| self.acct.accounts.get(i)).cloned() else { return };
        let mut argv: Vec<String> = u::ACCOUNTS.map(String::from).to_vec();
        let label = match what {
            AccountAction::Delete => {
                argv.extend(["supprimer".into(), c.login]);
                n_!("Removing the account")
            }
            AccountAction::ToggleAdmin => {
                argv.extend(["admin".into(), c.login, if c.admin { "0" } else { "1" }.into()]);
                n_!("Changing the role")
            }
        };
        self.acct_launch(label, argv, None, ctx);
        self.display();
    }

    /// `false` = not one of ours.
    pub(super) fn acct_finished(&mut self, pid: u32, code: Option<i32>) -> bool {
        let Some((p, l)) = self.acct.in_progress else { return false };
        if p != pid {
            return false;
        }
        self.acct.in_progress = None;
        eprintln!("coquille: settings: accounts: {l} (code {code:?})");
        self.acct.message = trf!("{}: {}", crate::i18n::translate(l), u::phrase_code(code).to_lowercase());
        if code == Some(0) {
            let message = std::mem::take(&mut self.acct.message);
            self.acct_enter();
            self.acct.message = message;
            if let Some(ui) = &self.ui {
                ui.set_acct_new_name("".into());
                ui.set_acct_new_login("".into());
                ui.set_acct_new_admin(false);
            }
        }
        self.display();
        true
    }

    pub(super) fn acct_display(&self) {
        let e = &self.acct;
        let me_admin = e.accounts.iter().any(|c| c.login == e.me && c.admin);
        let lines: Vec<LineCount> = e
            .accounts
            .iter()
            .map(|c| LineCount {
                login: c.login.as_str().into(),
                name: c.name.as_str().into(),
                admin: c.admin,
                me: c.login == e.me,
            })
            .collect();
        super::replace(&self.models.acct_accounts, lines);
        if let Some(ui) = &self.ui {
            ui.set_acct_message(e.message.as_str().into());
            ui.set_acct_busy(e.in_progress.is_some());
            ui.set_acct_me_admin(me_admin);
            ui.set_acct_autologin(e.autologin);
        }
    }
}
