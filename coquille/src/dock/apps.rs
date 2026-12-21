//! Dock index: window class or pinned entry => application. 🔑 It lives in the CORE (`coquille_foundation::apps::Index`,
//! shared with the launcher's window mode since 29/11/2026): ⚠️ NEVER put an index or a reader of its own back here.

pub use coquille_foundation::apps::Index;
