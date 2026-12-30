use super::*;

#[test]
fn placed_from_what_was_clicked_and_rounded() {
    use crate::bridge::spec::Corners;
    for (p, top, margins) in [
        (Place::UnderFromLeft(120), true, [GAP, 0, 0, 120]),
        (Place::UnderFromRight(40), true, [GAP, 40, 0, 0]),
        (Place::Above(300, 80), false, [0, 0, 80, 300]),
        (Place::UnderFromLeft(-5), true, [GAP, 0, 0, 0]),
    ] {
        let s = spec("coquille-barre-menu", p, 200, Output::Named("DP-1".into()));
        assert_eq!((s.validate(), s.anchor.top, s.anchor.bottom, s.margins), (Ok(()), top, !top, margins), "{p:?}");
        assert!(matches!(s.corners, Corners::Rounded(_)), "a menu floats: rounded");
        assert_eq!(s.output, Output::Named("DP-1".into()), "the screen of the click, never the compositor's choice");
    }
    assert_eq!(spec("coquille-dock-menu", Place::Above(0, 0), 0, Output::Compositor).height, 1, "never a height 0 (stretched)");
}

#[test]
fn a_click_elsewhere_closes_never_one_in_the_menu() {
    let [menu, bar, other] = [1usize, 2, 3].map(|slot| IdSurface::new(slot, 1));
    let click = |data: &str| Event::Hypr(EventHypr::Other { name: "custom".into(), data: data.into() });
    let e = click(CLICK);
    assert!(elsewhere(&e, None, menu, Some(bar)), "on a window or the bare desktop");
    assert!(elsewhere(&e, None, menu, None));
    assert!(elsewhere(&e, Some(other), menu, Some(bar)), "on another surface of ours");
    assert!(!elsewhere(&e, Some(menu), menu, Some(bar)), "in the menu: the line decides");
    assert!(!elsewhere(&e, Some(bar), menu, Some(bar)), "on what opened it: its own click decides");
    assert!(!elsewhere(&click("other"), None, menu, None));
    assert!(!elsewhere(&Event::Minute, None, menu, None));
}

#[test]
fn height_of_menu() {
    assert_eq!(height(&[false, true, false], false), 2 * MARGIN + LINE + SEPARATOR + LINE);
    assert_eq!(height(&[], true), 2 * MARGIN + LINE);
    assert_eq!((MARGIN, LINE, SEPARATOR), (6, 28, 10), "the menu's sizes of ui.slint (Theme.dim-*)");
}

#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("MenuWindow", crate::MenuWindow::new, |_| ());
}

#[test]
fn every_window_of_the_piece_is_square() {
    crate::preview_memory::window_judged_square("MenuWindow", crate::MenuWindow::new, |m| {
        m.set_lines(ModelRc::new(VecModel::from(vec![
            item("Show the main window of the application"),
            separator(),
            ticked("Start with the session", true),
            ticked("Do not disturb", false),
            LineMenu { sub_menu: true, ..item("Status") },
            LineMenu { active: false, ..item("Quit") },
        ])));
        m.set_back(true);
        m.set_column_checked(true);
    }, [WIDTH, height(&[false, true, false, false, false, false], true)]);
}
