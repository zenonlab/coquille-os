//! OUR `tr` crate: the ONE interface Slint asks a translator for (i-slint-core 1.19.1, feature `tr`,
//! `SlintContext::set_external_translator`), put in place of crates.io's `tr` by `[patch.crates-io]` (root Cargo.toml).
//!
//! 🛑 WHY NOT crates.io's `tr` (05/12/2026, operator: "a feature never adds a library; if the library can do it, you can
//! do it too"): Slint only calls the trait below; the real crate brings a macro and gettext plumbing we never use.
//! Slint's other door (bundled translations) drags ~10 host crates (rspolib, snafu, icu) and copies the catalogue into
//! every interface crate. Here Slint reads the ONE catalogue of src/i18n.rs, through `bridge::Translator`.
//! ⚠️ The signature MUST stay byte-for-byte the one of tr 0.1.11 (`src/lib.rs`, `pub trait Translator`): a Slint
//! upgrade that calls more of `tr` fails the BUILD (never a silent English interface). Re-read it at each Slint upgrade.
#![no_std]
extern crate alloc;

use alloc::borrow::Cow;

/// A translator Slint calls for each `@tr` text (`context` = the `@tr("ctx" => …)` context, unused here).
pub trait Translator: Send + Sync {
    fn translate<'a>(&'a self, string: &'a str, context: Option<&'a str>) -> Cow<'a, str>;
    fn ntranslate<'a>(&'a self, n: u64, singular: &'a str, plural: &'a str, context: Option<&'a str>) -> Cow<'a, str>;
}
