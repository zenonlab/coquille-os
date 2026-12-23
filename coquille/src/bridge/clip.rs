//! What the CLIPPING ancestors of an element leave visible in its window (a list, a scrolled page). ONE walk of the Slint
//! tree, read by the click by name (`Bridge::view_of`: an entry scrolled out of its list is brought back before the click)
//! and by the layout judge (`preview_memory`).
//! 🛑 A `Target` notes its box whatever clips it: its centre may fall on ANOTHER element drawn there (21/12/2026: « Sound »,
//! scrolled above Settings' side list, lies under the « Settings » title). Never click a noted box without `view`.

use i_slint_core::item_tree::ItemRc;

/// An item, its own box, the box its clipping ancestors leave visible ([left, top, right, bottom]), shown or not.
pub type Placed = (ItemRc, [f32; 4], [f32; 4], bool);

/// No clipping ancestor.
const UNCLIPPED: [f32; 4] = [f32::MIN, f32::MIN, f32::MAX, f32::MAX];

/// A noted target is rounded to the pixel (`targets::note`): its right and bottom edges may move by one.
const ROUNDING: f32 = 1.01;

/// Every item of the window with its own box, the box [left, top, right, bottom] its clipping ancestors leave visible
/// (window coordinates) and whether Slint SHOWS it (`is_visible`, which also answers false for an item clipped away
/// entirely: 21/12/2026, the side entries of Settings scrolled under its title were never found, so judged whole).
/// ONE walk for the drawn leaves (`content`: shown items only) and the targets (`clipped_targets`: all of them).
/// 🛑 Reads i-slint-core INTERNALS of the pinned 1.19.1 (`ItemRc`, `clips_children`): to re-read at every Slint upgrade.
pub fn visible_items(window: &slint::Window) -> Vec<Placed> {
    let Some(tree) = i_slint_core::window::WindowInner::from_pub(window).try_component() else { return Vec::new() };
    let mut out = Vec::new();
    let mut stack = vec![(ItemRc::new(tree, 0), UNCLIPPED, true)];
    while let Some((item, clip, parent_shown)) = stack.pop() {
        let shown = parent_shown && item.is_visible();
        let g = item.geometry();
        let o = item.map_to_window(g.origin);
        let own = [o.x, o.y, o.x + g.width(), o.y + g.height()];
        let inner = if item.borrow().as_ref().clips_children() { visible_box(clip, own) } else { clip };
        let mut child = item.first_child();
        while let Some(c) = child {
            child = c.next_sibling();
            stack.push((c, inner, shown));
        }
        out.push((item, own, clip, shown));
    }
    out
}

/// The part of `own` that `clip` leaves visible (both [left, top, right, bottom]); empty = right <= left.
pub fn visible_box(clip: [f32; 4], own: [f32; 4]) -> [f32; 4] {
    [clip[0].max(own[0]), clip[1].max(own[1]), clip[2].min(own[2]), clip[3].min(own[3])]
}

/// What the clipping ancestors of the element whose box is `own` leave visible: the item with the NEAREST box, at most the
/// rounding away on each side; none (an element that left) ⇒ nothing clips it.
pub fn clip_of(items: &[Placed], own: [f32; 4]) -> [f32; 4] {
    let away = |o: &[f32; 4]| (0..4).map(|i| (o[i] - own[i]).abs()).fold(0.0, f32::max);
    items.iter().filter(|p| away(&p.1) < ROUNDING).min_by(|a, b| away(&a.1).total_cmp(&away(&b.1))).map_or(UNCLIPPED, |p| p.2)
}

/// The area of the window where an element can be seen: its clip inside the window; an empty one (its list is itself
/// scrolled away) ⇒ the whole window, the outer page scrolls first. Pure.
pub fn view(clip: [f32; 4], width: f32, height: f32) -> [f32; 4] {
    let window = [0.0, 0.0, width, height];
    let v = visible_box(clip, window);
    if v[2] > v[0] && v[3] > v[1] { v } else { window }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_element_is_seen_inside_its_list_and_its_window() {
        assert_eq!(view([10.0, 80.0, 230.0, 900.0], 960.0, 640.0), [10.0, 80.0, 230.0, 640.0]);
        assert_eq!(view(UNCLIPPED, 960.0, 640.0), [0.0, 0.0, 960.0, 640.0]);
        assert_eq!(view([10.0, 700.0, 230.0, 900.0], 960.0, 640.0), [0.0, 0.0, 960.0, 640.0], "its list is below the window");
        assert_eq!(view([970.0, 80.0, 990.0, 90.0], 960.0, 640.0), [0.0, 0.0, 960.0, 640.0], "its list is beside the window");
    }
}
