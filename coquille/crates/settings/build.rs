//! GENERATES the Rust facade of the Settings window (`$OUT_DIR/panel.rs`, included by src/settings/mod.rs) from the
//! group windows `src/settings/<group>/ui.slint`. Each page group is ONE compiled Slint window in ITS crate
//! (`coquille-settings-<group>-ui`): a page edit recompiles that small crate only. Slint 1.19.1 cannot embed a
//! compiled component into another (generator/rust.rs `embed_component`), so the piece holds the 8 windows and the
//! bridge presents the one of the chosen section (`Context::add_view` / `present_view`).
//! The facade keeps the piece's calls unchanged: `ui.set_x(v)` goes to every group that declares `x`, `ui.on_x(f)`
//! is plugged into each of them, `get_x` reads the presented group when it declares `x`, else the first one.
//! 🛑 NO hand-written list anywhere: groups = folders holding a ui.slint, properties = their declarations, view of a
//! section = its `if root.section == N:` line. A group folder without its dependency in crates/settings/Cargo.toml,
//! a section shown by two groups or by none, an unknown type ⇒ the build FAILS with the reason (drift impossible).
//! Zero external crate: plain line reading of the declarations the split wrote (4 spaces, one per line).
use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::path::PathBuf;

struct Decl {
    name: String,
    /// `None` = callback; `Some(type)` = property.
    ty: Option<String>,
    args: Vec<String>,
}

fn main() {
    let manifest = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let settings = manifest.join("../../src/settings");
    let cargo = std::fs::read_to_string(manifest.join("Cargo.toml")).expect("crates/settings/Cargo.toml");
    println!("cargo:rerun-if-changed=Cargo.toml");
    println!("cargo:rerun-if-changed={}", settings.display());
    let mut groups: Vec<String> = std::fs::read_dir(&settings)
        .expect("src/settings")
        .filter_map(|e| e.ok())
        .filter(|e| e.path().join("ui.slint").is_file())
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .collect();
    groups.sort();
    assert!(!groups.is_empty(), "build.rs: no group window src/settings/<group>/ui.slint");
    let mut decls: Vec<Vec<Decl>> = Vec::new();
    let mut types: Vec<Vec<String>> = Vec::new();
    let mut view_of: BTreeMap<u32, usize> = BTreeMap::new();
    for (k, g) in groups.iter().enumerate() {
        let path = settings.join(g).join("ui.slint");
        println!("cargo:rerun-if-changed={}", path.display());
        let dep = format!("coquille-settings-{g}-ui");
        assert!(cargo.contains(&dep), "build.rs: group « {g} » has no `{dep}` dependency in crates/settings/Cargo.toml");
        let text = std::fs::read_to_string(&path).expect("group ui.slint");
        let mut t = Vec::new();
        for l in text.lines().filter(|l| l.starts_with("export { ") && !l.contains("Targets") && !l.contains("Theme")) {
            t.extend(l["export { ".len()..].trim_end_matches(" }").split(", ").map(str::to_string));
        }
        // Other windows of the group (Display: `NumberScreen`, the « Identify » layer surfaces).
        t.extend(text.lines().filter_map(|l| l.strip_prefix("export component ")?.split(' ').next()).filter(|c| *c != "PanelSettings").map(str::to_string));
        let body = text.split("export component PanelSettings inherits Window {").nth(1).unwrap_or_else(|| panic!("build.rs: {g}: no PanelSettings"));
        let mut d = Vec::new();
        for l in body.lines().take_while(|l| !l.starts_with("    scope := KeyScope")) {
            let Some(r) = l.strip_prefix("    ") else { continue };
            let r = r.strip_prefix("pure ").unwrap_or(r);
            if let Some(c) = r.strip_prefix("callback ") {
                let (name, rest) = c.split_once('(').unwrap_or((c.trim_end_matches(';'), ")"));
                assert!(!rest.contains("->"), "build.rs: {g}: callback {name} returns a value (facade: not supported)");
                let args = rest.split(')').next().unwrap_or("").split(", ").filter(|a| !a.is_empty()).map(str::to_string).collect();
                d.push(Decl { name: name.to_string(), ty: None, args });
            } else if let Some(p) = ["in property <", "in-out property <", "out property <"].iter().find_map(|p| r.strip_prefix(p)) {
                let (ty, rest) = p.split_once("> ").expect("property type");
                let name = rest.split([';', ':']).next().unwrap_or("").trim();
                d.push(Decl { name: name.to_string(), ty: Some(ty.to_string()), args: vec![] });
            }
        }
        for l in body.lines() {
            if let Some(n) = l.trim_start().strip_prefix("if root.section == ").and_then(|r| r.split(':').next()).and_then(|n| n.parse::<u32>().ok())
                && let Some(o) = view_of.insert(n, k)
            {
                panic!("build.rs: section {n} shown by « {} » AND « {g} »", groups[o]);
            }
        }
        decls.push(d);
        types.push(t);
    }
    let sections = view_of.len() as u32;
    assert!(view_of.keys().copied().eq(0..sections), "build.rs: sections not numbered 0..{sections} without gap: {:?}", view_of.keys());
    let krate = |g: &str| format!("coquille_settings_{g}_ui");
    let owner_of_type: BTreeMap<&str, usize> = types.iter().enumerate().flat_map(|(k, t)| t.iter().map(move |x| (x.as_str(), k))).collect();
    let rust = |k: usize, ty: &str| -> String {
        let one = |t: &str| match t {
            "int" => "i32".to_string(),
            "bool" => "bool".to_string(),
            "float" | "length" => "f32".to_string(),
            "string" => "slint::SharedString".to_string(),
            other => {
                let o = owner_of_type.get(other).copied().unwrap_or(k);
                assert!(types[o].iter().any(|x| x == other), "build.rs: {}: type {other} not exported by its group", groups[k]);
                format!("{}::{other}", krate(&groups[o]))
            }
        };
        match ty.strip_prefix('[').and_then(|t| t.strip_suffix(']')) {
            Some(t) => format!("slint::ModelRc<{}>", one(t)),
            None => one(ty),
        }
    };
    // name ⇒ (groups declaring it, first declaration)
    let mut names: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    for (k, d) in decls.iter().enumerate() {
        for x in d {
            names.entry(x.name.clone()).or_default().push(k);
        }
    }
    let field = |k: usize| groups[k].clone();
    let mut o = String::new();
    let w = &mut o;
    writeln!(w, "// GENERATED by crates/settings/build.rs from src/settings/<group>/ui.slint: never edit.").unwrap();
    for (k, g) in groups.iter().enumerate() {
        if !types[k].is_empty() {
            writeln!(w, "pub use {}::{{{}}};", krate(g), types[k].join(", ")).unwrap();
        }
    }
    writeln!(w, "/// View (group window) of each section, index = section.").unwrap();
    writeln!(w, "pub const VIEW_OF_SECTION: [usize; {sections}] = {:?};", view_of.values().collect::<Vec<_>>()).unwrap();
    writeln!(w, "/// The Settings window: one compiled window per page group, ONE presented at a time.").unwrap();
    writeln!(w, "pub struct PanelSettings {{\n    current: std::cell::Cell<usize>,").unwrap();
    for (k, g) in groups.iter().enumerate() {
        // The first group OWNS the surface (`Win`: dropping it destroys the window), the others are its views.
        writeln!(w, "    pub {}: {}<{}::PanelSettings>,", field(k), if k == 0 { "Win" } else { "View" }, krate(g)).unwrap();
    }
    writeln!(w, "}}\n\nimpl PanelSettings {{").unwrap();
    writeln!(w, "    /// Creates the window (first group) and adds the other groups as its views, hidden like any window.").unwrap();
    writeln!(w, "    pub fn create(ctx: &mut Context, spec: SpecWindow) -> Result<(IdSurface, Self), String> {{").unwrap();
    writeln!(w, "        let {0} = ctx.create_window(spec, {1}::PanelSettings::new)?;\n        let id = {0}.id();", field(0), krate(&groups[0])).unwrap();
    // add_view numbers the views in creation order: view k = group k (VIEW_OF_SECTION counts on it).
    for (k, g) in groups.iter().enumerate().skip(1) {
        writeln!(w, "        let (_, {}) = ctx.add_view(id, {}::PanelSettings::new)?;", field(k), krate(g)).unwrap();
    }
    writeln!(w, "        Ok((id, Self {{ current: std::cell::Cell::new(0), {} }}))\n    }}", (0..groups.len()).map(field).collect::<Vec<_>>().join(", ")).unwrap();
    writeln!(w, "    /// Tests: the group windows WITHOUT a surface; `take` is called after each creation (its software window).").unwrap();
    writeln!(w, "    #[cfg(test)]").unwrap();
    writeln!(w, "    pub fn new_bare<W>(mut take: impl FnMut() -> W) -> Result<(Self, Vec<W>), slint::PlatformError> {{\n        let mut windows = Vec::new();").unwrap();
    for (k, g) in groups.iter().enumerate() {
        writeln!(w, "        let {} = {}::bare({}::PanelSettings::new()?);\n        windows.push(take());", field(k), if k == 0 { "Win" } else { "View" }, krate(g)).unwrap();
    }
    writeln!(w, "        Ok((Self {{ current: std::cell::Cell::new(0), {} }}, windows))\n    }}", (0..groups.len()).map(field).collect::<Vec<_>>().join(", ")).unwrap();
    writeln!(w, "    /// Tests: shows every group window (their software windows then render on request).").unwrap();
    writeln!(w, "    #[cfg(test)]\n    pub fn show(&self) -> Result<(), slint::PlatformError> {{").unwrap();
    for k in 0..groups.len() {
        writeln!(w, "        slint::ComponentHandle::show(&*self.{})?;", field(k)).unwrap();
    }
    writeln!(w, "        Ok(())\n    }}").unwrap();
    writeln!(w, "    /// Tests: hides every group window (a shown component is held by Slint: hidden before it is dropped).").unwrap();
    writeln!(w, "    #[cfg(test)]\n    pub fn hide(&self) -> Result<(), slint::PlatformError> {{").unwrap();
    for k in 0..groups.len() {
        writeln!(w, "        slint::ComponentHandle::hide(&*self.{})?;", field(k)).unwrap();
    }
    writeln!(w, "        Ok(())\n    }}").unwrap();
    writeln!(w, "    /// Tests: goes to `section` without a surface (what `present` does, minus the bridge).").unwrap();
    writeln!(w, "    #[cfg(test)]\n    pub fn set_view_for_test(&self, section: i32) {{\n        self.set_section(section);\n        self.current.set(Self::view_of(section));\n    }}").unwrap();
    writeln!(w, "    /// View presenting `section` (out of range ⇒ the first group).\n    pub fn view_of(section: i32) -> usize {{\n        VIEW_OF_SECTION.get(section as usize).copied().unwrap_or(0)\n    }}").unwrap();
    writeln!(w, "    /// Presented view.\n    pub fn view(&self) -> usize {{\n        self.current.get()\n    }}").unwrap();
    writeln!(w, "    /// Goes to `section`: every group learns it (sidebar), the window presents the group that shows it.").unwrap();
    writeln!(w, "    pub fn present(&self, ctx: &mut Context, id: IdSurface, section: i32) {{\n        self.set_section(section);\n        self.current.set(Self::view_of(section));\n        ctx.present_view(id, self.current.get());\n    }}").unwrap();
    writeln!(w, "    /// Theme global (identical in every group: the first one is read).\n    pub fn theme(&self) -> {}::Theme<'_> {{\n        slint::ComponentHandle::global::<{}::Theme>(&*self.{})\n    }}", krate(&groups[0]), krate(&groups[0]), field(0)).unwrap();
    writeln!(w, "    /// AT-SPI targets: `note` plugged into every group (only the presented one renders, so only it answers).").unwrap();
    writeln!(w, "    pub fn on_targets_note(&self, f: impl FnMut(slint::SharedString, i32, bool, f32, f32, f32, f32) + 'static) {{\n        let f = std::rc::Rc::new(std::cell::RefCell::new(f));").unwrap();
    for (k, g) in groups.iter().enumerate() {
        writeln!(w, "        let c = f.clone();\n        slint::ComponentHandle::global::<{}::Targets>(&*self.{}).on_note(move |a, b, on, x, y, l, h| (c.borrow_mut())(a, b, on, x, y, l, h));", krate(g), field(k)).unwrap();
    }
    writeln!(w, "    }}\n    /// Asks the PRESENTED group to note its targets (contract of `targets.rs`, as `collect_targets!`).").unwrap();
    writeln!(w, "    pub fn request_targets(&self) {{\n        match self.current.get() {{").unwrap();
    for (k, g) in groups.iter().enumerate() {
        writeln!(w, "            {k} => {{\n                let t = slint::ComponentHandle::global::<{}::Targets>(&*self.{});\n                t.set_request(t.get_request().wrapping_add(1));\n            }}", krate(g), field(k)).unwrap();
    }
    writeln!(w, "            _ => {{}}\n        }}\n    }}").unwrap();
    for (name, ks) in &names {
        let d = decls[ks[0]].iter().find(|x| &x.name == name).expect("declaration");
        let id = name.replace('-', "_");
        match &d.ty {
            Some(ty) => {
                let t = rust(ks[0], ty);
                writeln!(w, "    pub fn set_{id}(&self, v: {t}) {{").unwrap();
                for (n, k) in ks.iter().enumerate() {
                    let v = if n + 1 == ks.len() { "v" } else { "v.clone()" };
                    writeln!(w, "        self.{}.set_{id}({v});", field(*k)).unwrap();
                }
                writeln!(w, "    }}\n    pub fn get_{id}(&self) -> {t} {{\n        match self.current.get() {{").unwrap();
                for k in ks.iter().skip(1) {
                    writeln!(w, "            {k} => self.{}.get_{id}(),", field(*k)).unwrap();
                }
                writeln!(w, "            _ => self.{}.get_{id}(),\n        }}\n    }}", field(ks[0])).unwrap();
            }
            None => {
                let args: Vec<String> = d.args.iter().map(|a| rust(ks[0], a)).collect();
                let vars: Vec<String> = (0..args.len()).map(|i| format!("a{i}")).collect();
                writeln!(w, "    pub fn on_{id}(&self, f: impl FnMut({}) + 'static) {{", args.join(", ")).unwrap();
                if ks.len() == 1 {
                    writeln!(w, "        self.{}.on_{id}(f);", field(ks[0])).unwrap();
                } else {
                    writeln!(w, "        let f = std::rc::Rc::new(std::cell::RefCell::new(f));").unwrap();
                    for k in ks {
                        writeln!(w, "        let c = f.clone();\n        self.{}.on_{id}(move |{}| (c.borrow_mut())({}));", field(*k), vars.join(", "), vars.join(", ")).unwrap();
                    }
                }
                writeln!(w, "    }}").unwrap();
            }
        }
    }
    writeln!(w, "}}").unwrap();
    let out = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR")).join("panel.rs");
    std::fs::write(out, o).expect("write panel.rs");
}
