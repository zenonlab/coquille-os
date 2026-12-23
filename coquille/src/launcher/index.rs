//! File index of the launcher (I/O; decisions and commands in `search.rs`): built when the launcher opens, queried at
//! each keystroke, and queried AGAIN when a build ends.
//! 🛑 The end of a build MUST search the typed text again (23/12/2026, route 66 red on a fresh disk): text typed while the
//! very first index was being built was never searched, without a word, until the next keystroke.

use super::*;

/// Index of the file names of the home folder (`search.rs`): `~/.cache/coquille/fichiers.db`.
fn index_files() -> Option<std::path::PathBuf> {
    crate::xdg::cache().map(|c| c.join("coquille").join("fichiers.db"))
}

impl PieceLauncher {
    /// File index absent or older than `search::AGE_MAX`: rebuilt IN THE BACKGROUND at idle CPU and disk priority
    /// (updatedb is in `programs::BACKGROUND`: a full walk of a big home costs seconds of CPU; separate process that
    /// ends on its own). Never at rest: only when the launcher opens, one build at a time. Its output (empty) is
    /// watched for its CLOSING only: the kernel says when the build is over.
    pub(super) fn indexer(&mut self, ctx: &mut Context) {
        if self.index_build.is_some() {
            return;
        }
        let (Some(index), Some(custom)) = (index_files(), std::env::var_os("HOME")) else { return };
        let age = std::fs::metadata(&index).and_then(|m| m.modified()).ok().and_then(|t| t.elapsed().ok());
        if !search::index_stale(age) {
            return;
        }
        if let Some(d) = index.parent()
            && let Err(e) = std::fs::create_dir_all(d)
        {
            return eprintln!("coquille: launcher: {}: {e}", d.display());
        }
        let a = search::build(&custom.to_string_lossy(), &index.to_string_lossy());
        let v: Vec<&str> = a.iter().map(String::as_str).collect();
        self.token += 1;
        match crate::output::Output::launch(ctx, &v, self.token, sources::CAP_READING) {
            Ok(o) => {
                eprintln!("coquille: launcher: file index being built (age {age:?})");
                self.index_build = Some(o);
            }
            Err(e) => eprintln!("coquille: launcher: file index: {e}"),
        }
    }

    /// Build over (output closed): the text typed meanwhile is searched in the new index.
    pub(super) fn index_readable(&mut self, ctx: &mut Context) {
        if !self.index_build.as_mut().is_some_and(crate::output::Output::read) {
            return;
        }
        let Some(o) = self.index_build.take() else { return };
        let said = o.close(ctx);
        eprintln!("coquille: launcher: file index ready {}", said.trim());
        if self.state.as_ref().is_some_and(|e| search::again(self.d.found.len(), e.chosen)) {
            self.find_files(ctx);
        }
    }

    /// Typed query (applications): files searched in the index (answer through the loop, never waited for).
    pub(super) fn find_files(&mut self, ctx: &mut Context) {
        let Some(e) = self.state.as_ref().filter(|e| e.mode == Mode::Applications && !e.request.starts_with('/')) else { return };
        let Some(index) = index_files() else { return };
        if !index.exists() {
            return eprintln!("coquille: launcher: the search waits for the file index");
        }
        match search::find(&index.to_string_lossy(), &e.request) {
            Some(a) => {
                let v: Vec<&str> = a.iter().map(String::as_str).collect();
                if let Err(err) = self.read(ctx, &v, Goal::Files) {
                    eprintln!("coquille: launcher: file search: {err}");
                }
            }
            None => {
                self.d.found.clear();
                self.refilter();
            }
        }
    }
}
