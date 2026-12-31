//! NAME of the systemd scope an application runs in, written and read back HERE ONLY (31/12/2026): the core names it when
//! it opens an application, the dock reads it back when systemd says that scope was closed for lack of memory.

const PREFIX: &str = "app-coquille-";

/// An application's identifier as a unit name accepts it (a dash would split the convention's fields).
pub fn clean(id: &str) -> String {
    let base = id.strip_suffix(".desktop").unwrap_or(id);
    base.chars().map(|c| if c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | ':') { c } else { '_' }).collect()
}

/// systemd's convention for desktops: `app-<launcher>-<ApplicationID>-<RANDOM>.scope`, the pid as the unique part.
pub fn name(id: &str, pid: u32) -> String {
    format!("{PREFIX}{}-{pid}.scope", clean(id))
}

/// Unit of a D-Bus object path of systemd (`…/unit/app_2dfoo_2escope`: every byte but letters and digits is `_xx`).
pub fn unit_of(path: &str) -> Option<String> {
    let mut rest = path.rsplit_once("/unit/")?.1;
    let mut out = Vec::new();
    while let Some(b) = rest.bytes().next() {
        if b == b'_' {
            out.push(u8::from_str_radix(rest.get(1..3)?, 16).ok()?);
            rest = &rest[3..];
        } else {
            out.push(b);
            rest = rest.get(1..)?;
        }
    }
    String::from_utf8(out).ok()
}

/// The `clean` identifier in a scope named by `name`; `None` for any other unit.
pub fn application(unit: &str) -> Option<&str> {
    let (id, pid) = unit.strip_prefix(PREFIX)?.strip_suffix(".scope")?.rsplit_once('-')?;
    (!id.is_empty() && !pid.is_empty() && pid.bytes().all(|b| b.is_ascii_digit())).then_some(id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_named_is_read_back() {
        for id in ["org.gnome.Loupe.desktop", "libreoffice-writer.desktop", "my app-2"] {
            assert_eq!(application(&name(id, 4242)), Some(clean(id).as_str()), "{id}");
        }
        for other in ["foot.service", "run-p12-i13.scope", "app-coquille-foot-.scope", "app-coquille-foot-x1.scope", "app-coquille--12.scope"] {
            assert_eq!(application(other), None, "{other}");
        }
    }

    #[test]
    fn the_unit_is_read_in_the_object_path() {
        let path = "/org/freedesktop/systemd1/unit/app_2dcoquille_2da_5fb_2d1_2escope";
        assert_eq!(unit_of(path).as_deref(), Some("app-coquille-a_b-1.scope"), "path read in the VM on 31/12/2026");
        assert_eq!(unit_of("/org/freedesktop/systemd1"), None);
        assert_eq!(unit_of("/org/freedesktop/systemd1/unit/a_2"), None, "cut");
    }
}
