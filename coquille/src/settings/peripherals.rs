//! « Devices » section of Settings (device manager the Windows way): the hardware comes from the
//! core's `materiel` brick (sysfs, read on entering the section, updated by the kernel's messages while
//! it is visible, DROPPED on leaving). Here: the layout in rows, PURE (tested).
use coquille_foundation::{tr, trf};
use crate::hardware::{State, Peripheral};

/// One row of the list: category title (`header`) or device. `alert` = device without a driver.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Line {
    pub header: bool,
    pub title: String,
    pub detail: String,
    pub alert: bool,
}

/// Rows grouped by category (the list arrives sorted by `hardware::list`), title with the number of devices.
pub fn lines(v: &[Peripheral]) -> Vec<Line> {
    let mut l: Vec<Line> = Vec::new();
    let mut i = 0;
    while i < v.len() {
        let c = v[i].category;
        let n = v[i..].iter().take_while(|p| p.category == c).count();
        l.push(Line { header: true, title: format!("{} ({n})", c.name()), detail: String::new(), alert: false });
        for p in &v[i..i + n] {
            let state = match (p.state, &p.driver) {
                (State::WithoutDriver, _) => tr!("No driver: the device does not work").to_string(),
                (_, Some(pi)) => trf!("Driver {}", pi),
                (_, None) => String::new(),
            };
            let detail = [state, p.address.clone()].into_iter().filter(|s| !s.is_empty()).collect::<Vec<_>>().join("  ·  ");
            l.push(Line { header: false, title: p.name.clone(), detail, alert: p.state == State::WithoutDriver });
        }
        i += n;
    }
    l
}

/// Summary at the top of the section: number of devices, and those without a driver (said first if any).
pub fn summary(v: &[Peripheral]) -> String {
    let without = v.iter().filter(|p| p.state == State::WithoutDriver).count();
    match (v.len(), without) {
        (0, _) => tr!("No device read.").into(),
        (n, 0) => trf!("{} devices, all with their driver.", n),
        (n, 1) => trf!("{} devices, 1 of them without a driver.", n),
        (n, s) => trf!("{} devices, {} of them without a driver.", n, s),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hardware::Category;

    fn p(c: Category, name: &str, driver: Option<&str>, state: State, address: &str) -> Peripheral {
        Peripheral { category: c, name: name.into(), driver: driver.map(Into::into), state, address: address.into() }
    }

    #[test]
    fn grouped_lines_and_alert() {
        let v = vec![
            p(Category::CardsGraphics, "Radeon RX 9060 XT", Some("amdgpu"), State::Works, "0000:03:00.0"),
            p(Category::CardsGraphics, "Radeon RX 7900 XT", None, State::WithoutDriver, "0000:0c:00.0"),
            p(Category::Screens, "LG ULTRAGEAR", None, State::WithoutObject, "DP-1"),
            p(Category::Processors, "Ryzen 5 5600X (12 fils)", None, State::Works, ""),
        ];
        let l = lines(&v);
        let titles: Vec<&str> = l.iter().map(|x| x.title.as_str()).collect();
        assert_eq!(titles[..5], ["Graphics cards (2)", "Radeon RX 9060 XT", "Radeon RX 7900 XT", "Displays (1)", "LG ULTRAGEAR"]);
        assert_eq!(l[6].detail, "", "processor without a frequency driver nor address: nothing written");
        assert_eq!(l[1].detail, "Driver amdgpu  ·  0000:03:00.0");
        assert!(l[2].alert && l[2].detail.starts_with("No driver"), "Windows' yellow triangle");
        assert_eq!(l[4].detail, "DP-1", "a screen has no driver of its own: nothing worrying said");
        assert_eq!(summary(&v), "4 devices, 1 of them without a driver.");
        assert_eq!(summary(&[]), "No device read.");
    }
}
