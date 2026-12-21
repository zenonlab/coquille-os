//! Settings > Accounts > Fingerprint (OS gap 14/21): reader and enrolled fingers read on ENTRY through fprintd's
//! D-Bus API (asynchronous `call`, `Wait::FpDevice` then `Wait::FpFingers`), enrolment by `fprintd-enroll` (fprintd
//! asks the password through polkit, the coquille's agent shows it). PURE decisions in `fingerprint.rs`.
//! 🛑 Nothing at rest: fprintd is D-Bus activated and quits on its own; nothing is watched here.
//! 🛑 After an enrolment the fingers are READ AGAIN from fprintd (the truth), whatever the exit code said.

use coquille_foundation::{failure, n_, tr};

use super::{PieceSettings, Wait, fingerprint as fp};
use crate::bus::Value;
use crate::piece::Context;

#[derive(Default)]
pub struct Fingerprint {
    pub state: fp::State,
    /// `fprintd-enroll` in progress (its pid): one at a time.
    enrolling: Option<u32>,
    pub message: String,
}

impl PieceSettings {
    pub(super) fn fp_enter(&mut self, ctx: &mut Context) {
        if self.fp.enrolling.is_none() {
            self.fp.message.clear();
        }
        self.fp_read(ctx);
    }

    /// Reader first (`GetDefaultDevice`), its fingers on the reply (`fp_device`).
    fn fp_read(&mut self, ctx: &mut Context) {
        self.fp.state = fp::State::Unknown;
        self.call(ctx, fp::FPRINT, fp::PATH_MANAGER, fp::IFACE_MANAGER, "GetDefaultDevice", vec![], Wait::FpDevice);
    }

    /// Reply of `GetDefaultDevice`: the reader's object path.
    pub(super) fn fp_device(&mut self, path: Option<&str>, ctx: &mut Context) {
        match path {
            Some(p) => {
                let p = p.to_string();
                self.call(ctx, fp::FPRINT, &p, fp::IFACE_DEVICE, "ListEnrolledFingers", vec![Value::Str(super::login())], Wait::FpFingers);
            }
            None => {
                self.fp.state = fp::State::Failed;
                self.display();
            }
        }
    }

    pub(super) fn fp_fingers(&mut self, fingers: Vec<String>) {
        eprintln!("coquille: settings: fingerprint: {} finger(s) enrolled", fingers.len());
        self.fp.state = fp::State::Reader(fingers);
        self.display();
    }

    /// An error of fprintd: no reader, no finger yet, service absent are STATES, said in a sentence.
    pub(super) fn fp_error(&mut self, name: &str) {
        eprintln!("coquille: settings: fingerprint: {name}");
        self.fp.state = fp::state_of_error(name);
        self.display();
    }

    /// « Add a fingerprint »: the next finger not enrolled, for the session's user.
    pub(super) fn fp_enroll(&mut self, ctx: &mut Context) {
        if self.fp.enrolling.is_some() {
            return;
        }
        let fp::State::Reader(f) = &self.fp.state else { return };
        let Some(finger) = fp::next_finger(f) else { return };
        let argv = fp::argv_enroll(finger);
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match ctx.launch(&a) {
            Ok(pid) => {
                eprintln!("coquille: settings: fingerprint: enrolling {finger}");
                self.fp.enrolling = Some(pid);
                self.fp.message = tr!("Touch the reader again and again, lifting your finger each time, until it is saved.").into();
            }
            Err(e) => self.fp.message = failure("settings", n_!("The fingerprint enrolment could not be started."), &e).into(),
        }
        self.display();
    }

    /// `false` = not one of ours.
    pub(super) fn fp_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        if self.fp.enrolling != Some(pid) {
            return false;
        }
        self.fp.enrolling = None;
        eprintln!("coquille: settings: fingerprint: fprintd-enroll ended (code {code:?})");
        self.fp.message = fp::phrase_enroll(code).into();
        self.fp_read(ctx);
        true
    }

    pub(super) fn fp_display(&self) {
        let Some(u) = &self.ui else { return };
        u.set_acct_fp_text(fp::text(&self.fp.state).into());
        u.set_acct_fp_can(fp::can_enroll(&self.fp.state));
        u.set_acct_fp_busy(self.fp.enrolling.is_some());
        u.set_acct_fp_message(self.fp.message.as_str().into());
    }
}
