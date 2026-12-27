//! Application opened by a shortcut the user created (Settings > Mouse and keyboard > Shortcuts): hyprland.lua sends
//! `Ouvrir lanceur appli:<id>`, the launcher stays closed.
use super::apps;
use crate::piece::prelude::*;

/// Start of the argument (`appli:foot.desktop`).
pub(super) const ARGUMENT_APP: &str = "appli:";

pub(super) fn start_app(id: &str, ctx: &mut Context) {
    let Some(a) = apps::load().into_iter().find(|a| a.id == id) else {
        return eprintln!("coquille: launcher: application « {id} » not found (shortcut)");
    };
    let command = apps::command(&a);
    let argv: Vec<&str> = command.iter().map(String::as_str).collect();
    match ctx.launch_app(&argv, &a.id) {
        Ok(_) => eprintln!("coquille: launcher: {id} opened by its shortcut"),
        Err(e) => eprintln!("coquille: launcher: {e}"),
    }
}

#[cfg(test)]
mod tests {
    /// hyprland.lua builds the argument itself: both sides say the same word.
    #[test]
    fn hyprland_sends_the_argument_the_launcher_reads() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
        assert!(lua.contains(&format!("\"{}\"", super::ARGUMENT_APP)), "hyprland.lua no longer sends {}", super::ARGUMENT_APP);
    }
}
