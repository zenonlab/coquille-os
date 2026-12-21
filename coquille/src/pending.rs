//! Asynchronous calls on the SYSTEM bus waiting for their reply: ONE door for every piece (send, note, cap,
//! answer). 🛑 NEVER a blocking call to NetworkManager, BlueZ, login1 or polkit from a piece: the loop would
//! freeze until the service answers. A piece notes what it waits for (`A`), the reply comes back as an event and
//! `answer` hands the note back. Born on 07/12/2026: Settings and the password agent each carried their own copy
//! of `call` and of the Reply/Error arms (guard 90, once it read files over 1000 lines).

use crate::bus::dbus::Genre;
use crate::capped::CappedMap;
use crate::bus::{Message, Value, WhichBus};
use crate::piece::Context;

/// The calls sent and not answered yet, by call number, never more than `cap` (the oldest forgotten: a service
/// that never answers must not grow the table for life).
pub struct Pending<A> {
    waits: CappedMap<u32, A, CAP>,
}

/// Calls in flight a piece keeps at most: beyond, the oldest are forgotten (the former cap of Settings).
pub const CAP: usize = 256;

impl<A> Default for Pending<A> {
    fn default() -> Self {
        Pending { waits: CappedMap::new() }
    }
}

impl<A> Pending<A> {
    /// Sends `method` on the system bus and notes `a` under the call's number. `Err` = not sent (the piece says it).
    pub fn call(&mut self, ctx: &mut Context, dest: &str, path: &str, iface: &str, method: &str, args: Vec<Value>, a: A) -> Result<(), String> {
        let n = Message::call(dest, path, iface, method).and_then(|mut m| {
            m.add(&args)?;
            ctx.dbus(WhichBus::System)?.send(&m)
        })?;
        self.note(n, a);
        Ok(())
    }

    /// No call in flight (a setting asked by key is answered only then).
    pub fn is_empty(&self) -> bool {
        self.waits.is_empty()
    }

    fn note(&mut self, n: u32, a: A) {
        self.waits.insert(n, a);
    }

    /// The reply or error to one of OUR calls: its note with the reply (`Ok`) or the error's name and text (`Err`).
    /// Any other message (a signal, a call we never sent) = `None`, left to the piece.
    pub fn answer<'m>(&mut self, message: &'m Message) -> Option<(A, Result<&'m Message, (String, String)>)> {
        match message.genre() {
            Genre::Reply => self.waits.remove(&message.number_answered()).map(|a| (a, Ok(message))),
            Genre::Error => self.waits.remove(&message.number_answered()).map(|a| {
                let text = message.arguments().first().and_then(|v| v.string().map(String::from)).unwrap_or_default();
                (a, Err((message.name_error().unwrap_or_default(), text)))
            }),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn waits_capped_by_the_oldest() {
        let mut p = Pending::default();
        for i in 1..=CAP as u32 + 6 {
            p.note(i, ());
        }
        assert_eq!(p.waits.len(), CAP);
        assert_eq!(p.waits.keys().next(), Some(&7), "the 6 oldest forgotten");
    }
}
