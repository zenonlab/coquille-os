//! CAPPED collections: the ONE way a piece keeps a list or a table that grows with time (16/12/2026, operator:
//! « zero leak, impossible by design »). A piece's own state lives for the whole session; a list it only ever
//! appends to grows for life. Here the cap is part of the value: `push_back` past the cap forgets the OLDEST,
//! `push_front` (newest first: histories) forgets the one at the back, `CappedMap::insert` the SMALLEST key (call
//! numbers, ranks: the oldest). The cap is in the TYPE (`Capped<T, MAX_HISTORY>`): it is read where the field is
//! declared, a `#[derive(Default)]` state gets it for free, and a cap of 0 does not compile.
//! 🛑 The collection is READ through `Deref` (iter, len, get, contains…), never written through it: there is NO
//! `DerefMut`, so no `push` that skips the cap can exist. Shrinking (remove, retain, clear, pop) is always free.
//! 🛑 A piece that caps by hand (`while x.len() > N { pop }`, `truncate`, `remove(0)`) is RED: guard
//! `pieces::piece_state_caps_through_the_foundation` (typed exceptions only).
//! Before: the same « push then pop the oldest while over » was written by hand 10 times in 7 pieces.

use std::collections::{BTreeMap, VecDeque};
use std::ops::Deref;

/// A list that never holds more than `N` items.
#[derive(Debug, Clone)]
pub struct Capped<T, const N: usize> {
    items: VecDeque<T>,
}

impl<T, const N: usize> Default for Capped<T, N> {
    fn default() -> Self {
        Self::new()
    }
}

impl<T, const N: usize> Capped<T, N> {
    /// 🛑 `N` = 0 does not compile (a list that forgets everything is a bug, never a setting).
    pub fn new() -> Self {
        const { assert!(N > 0, "Capped<_, 0>") };
        Capped { items: VecDeque::new() }
    }

    pub fn cap(&self) -> usize {
        N
    }

    /// Adds at the back (newest last); past the cap the FRONT (oldest) goes and is handed back.
    pub fn push_back(&mut self, x: T) -> Option<T> {
        self.items.push_back(x);
        if self.items.len() > N { self.items.pop_front() } else { None }
    }

    /// Adds at the front (newest first: histories); past the cap the BACK (oldest) goes and is handed back.
    pub fn push_front(&mut self, x: T) -> Option<T> {
        self.items.push_front(x);
        if self.items.len() > N { self.items.pop_back() } else { None }
    }

    pub fn pop_front(&mut self) -> Option<T> {
        self.items.pop_front()
    }

    pub fn pop_back(&mut self) -> Option<T> {
        self.items.pop_back()
    }

    /// Takes every item out, oldest first (the list is empty after).
    pub fn drain(&mut self) -> std::collections::vec_deque::Drain<'_, T> {
        self.items.drain(..)
    }

    pub fn remove(&mut self, i: usize) -> Option<T> {
        self.items.remove(i)
    }

    pub fn retain(&mut self, f: impl FnMut(&T) -> bool) {
        self.items.retain(f)
    }

    pub fn clear(&mut self) {
        self.items.clear()
    }

    pub fn get_mut(&mut self, i: usize) -> Option<&mut T> {
        self.items.get_mut(i)
    }

    pub fn iter_mut(&mut self) -> std::collections::vec_deque::IterMut<'_, T> {
        self.items.iter_mut()
    }
}

impl<T, const N: usize> Deref for Capped<T, N> {
    type Target = VecDeque<T>;
    fn deref(&self) -> &VecDeque<T> {
        &self.items
    }
}

impl<'a, T, const N: usize> IntoIterator for &'a Capped<T, N> {
    type Item = &'a T;
    type IntoIter = std::collections::vec_deque::Iter<'a, T>;
    fn into_iter(self) -> Self::IntoIter {
        self.items.iter()
    }
}

/// A table that never holds more than `N` entries; past it, the SMALLEST key goes (call numbers grow: the oldest).
#[derive(Debug, Clone)]
pub struct CappedMap<K: Ord, V, const N: usize> {
    entries: BTreeMap<K, V>,
}

impl<K: Ord, V, const N: usize> Default for CappedMap<K, V, N> {
    fn default() -> Self {
        Self::new()
    }
}

impl<K: Ord, V, const N: usize> CappedMap<K, V, N> {
    /// 🛑 `N` = 0 does not compile, as for `Capped`.
    pub fn new() -> Self {
        const { assert!(N > 0, "CappedMap<_, _, 0>") };
        CappedMap { entries: BTreeMap::new() }
    }

    /// Inserts (or replaces); past the cap the smallest key goes and is handed back.
    pub fn insert(&mut self, k: K, v: V) -> Option<(K, V)> {
        self.entries.insert(k, v);
        if self.entries.len() > N { self.entries.pop_first() } else { None }
    }

    pub fn remove<Q: Ord + ?Sized>(&mut self, k: &Q) -> Option<V>
    where
        K: std::borrow::Borrow<Q>,
    {
        self.entries.remove(k)
    }

    pub fn get_mut<Q: Ord + ?Sized>(&mut self, k: &Q) -> Option<&mut V>
    where
        K: std::borrow::Borrow<Q>,
    {
        self.entries.get_mut(k)
    }

    pub fn retain(&mut self, f: impl FnMut(&K, &mut V) -> bool) {
        self.entries.retain(f)
    }

    pub fn clear(&mut self) {
        self.entries.clear()
    }
}

impl<K: Ord, V, const N: usize> Deref for CappedMap<K, V, N> {
    type Target = BTreeMap<K, V>;
    fn deref(&self) -> &BTreeMap<K, V> {
        &self.entries
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_list_forgets_its_oldest_past_the_cap() {
        let mut c = Capped::<i32, 3>::new();
        assert_eq!(c.push_back(1), None);
        c.push_back(2);
        assert_eq!(c.push_back(3), None);
        assert_eq!(c.push_back(4), Some(1));
        assert_eq!(c.iter().copied().collect::<Vec<_>>(), [2, 3, 4]);
        assert_eq!(c.push_front(0), Some(4));
        assert_eq!(c.iter().copied().collect::<Vec<_>>(), [0, 2, 3]);
        assert_eq!(c.len(), c.cap());
        c.retain(|x| *x != 2);
        assert_eq!(c.remove(0), Some(0));
        assert_eq!(c.pop_back(), Some(3));
        assert!(c.is_empty());
        c.push_back(8);
        c.push_back(9);
        assert_eq!(c.drain().collect::<Vec<_>>(), [8, 9]);
        assert_eq!((&c).into_iter().count(), 0);
    }

    #[test]
    fn a_table_forgets_its_smallest_key_past_the_cap() {
        let mut m = CappedMap::<i32, char, 2>::default();
        assert_eq!(m.insert(5, 'a'), None);
        assert_eq!(m.insert(7, 'b'), None);
        assert_eq!(m.insert(5, 'c'), None, "a replaced key never evicts");
        assert_eq!(m.insert(9, 'd'), Some((5, 'c')));
        assert_eq!(m.keys().copied().collect::<Vec<_>>(), [7, 9]);
        assert_eq!(m.remove(&7), Some('b'));
        assert_eq!(m.len(), 1);
    }
}
