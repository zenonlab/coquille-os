//! Slots of the bridge's surfaces (29/11/2026): a surface may be DESTROYED (window created on opening,
//! returned on closing: nothing at rest) and its slot REUSED (the list never grows beyond the
//! number of surfaces alive at the same time).
//!
//! 🛑 An `IdSurface` carries the GENERATION of its slot: an id kept after destruction (registry of the
//! AT-SPI targets, queued event) NEVER designates the surface created next at the same place; `get` refuses it.
//! ⚠️ Indexing `[i]` is reserved for the bridge's INTERNAL indices, taken from a live surface (`position`,
//! `focus_keyboard` emptied on destruction); the index of an empty slot is a programming fault (panic).

use std::ops::{Index, IndexMut};

pub struct Slots<T> {
    cases: Vec<Option<T>>,
    generations: Vec<u32>,
}

impl<T> Default for Slots<T> {
    fn default() -> Self {
        Slots { cases: Vec::new(), generations: Vec::new() }
    }
}

impl<T> Slots<T> {
    /// Puts `v` in the first free slot (or at the end); returns (index, generation).
    pub fn insert(&mut self, v: T) -> (usize, u32) {
        match self.cases.iter().position(Option::is_none) {
            Some(i) => {
                self.cases[i] = Some(v);
                self.generations[i] = self.generations[i].wrapping_add(1);
                (i, self.generations[i])
            }
            None => {
                self.cases.push(Some(v));
                self.generations.push(0);
                (self.cases.len() - 1, 0)
            }
        }
    }

    /// Empties the slot if `generation` is its own; returns the removed value.
    pub fn remove(&mut self, i: usize, generation: u32) -> Option<T> {
        if self.generations.get(i) != Some(&generation) {
            return None;
        }
        self.cases[i].take()
    }

    pub fn get(&self, i: usize, generation: u32) -> Option<&T> {
        if self.generations.get(i) != Some(&generation) {
            return None;
        }
        self.cases[i].as_ref()
    }

    pub fn get_mut(&mut self, i: usize, generation: u32) -> Option<&mut T> {
        if self.generations.get(i) != Some(&generation) {
            return None;
        }
        self.cases[i].as_mut()
    }

    /// Current generation of slot `i` (to build the id of a live surface).
    pub fn generation(&self, i: usize) -> u32 {
        self.generations.get(i).copied().unwrap_or(0)
    }

    /// Index of the first LIVE surface that satisfies `f`.
    pub fn position(&self, mut f: impl FnMut(&T) -> bool) -> Option<usize> {
        self.cases.iter().position(|c| c.as_ref().is_some_and(&mut f))
    }

    pub fn iter(&self) -> impl Iterator<Item = &T> {
        self.cases.iter().flatten()
    }

    pub fn iter_mut(&mut self) -> impl Iterator<Item = &mut T> {
        self.cases.iter_mut().flatten()
    }

    #[cfg(test)]
    pub fn capacity(&self) -> usize {
        self.cases.len()
    }
}

impl<T> Index<usize> for Slots<T> {
    type Output = T;
    fn index(&self, i: usize) -> &T {
        self.cases[i].as_ref().expect("empty surface slot (stale internal index)")
    }
}

impl<T> IndexMut<usize> for Slots<T> {
    fn index_mut(&mut self, i: usize) -> &mut T {
        self.cases[i].as_mut().expect("empty surface slot (stale internal index)")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stale_id_never_points_to_next_surface() {
        let mut e = Slots::default();
        let (a, ga) = e.insert("settings");
        let (b, _) = e.insert("barre");
        assert_eq!(e.remove(a, ga), Some("settings"));
        assert_eq!(e.remove(a, ga), None, "already removed");
        let (c, gc) = e.insert("settings reopened");
        assert_eq!(c, a, "slot reused: the list does not grow");
        assert_eq!(e.capacity(), 2);
        assert_ne!(gc, ga);
        assert_eq!(e.get(a, ga), None, "the old id is refused");
        assert_eq!(e.get(c, gc), Some(&"settings reopened"));
        assert_eq!(e.position(|s| *s == "barre"), Some(b));
        assert_eq!(e.iter().count(), 2);
    }
}
