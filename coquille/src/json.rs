//! CORE — the shell's SINGLE JSON reader (Hyprland's `j/clients`, `j/monitors`, `j/activewindow` answers;
//! PipeWire's `Spa:String:JSON` values of the « default »). PURE function, tested.
//! 🛑 Written by hand: the rule « a feature adds no library » forbids serde_json.
//! 🛑 SINGLE SOURCE (merge of 28/11 of the dock's and the settings' readers): a piece MUST NEVER copy a
//! JSON reader, it imports `crate::Json`.
//! Complete and STRICT RFC 8259 grammar (objects, arrays, strings with \uXXXX escapes and surrogate
//! pairs, numbers, booleans, null). Invalid text ⇒ NAMED refusal (`Err`), never a panic nor an invented
//! value: raw control character, lone surrogate, unknown escape are refused.
//! Bounded depth (`DEPTH_MAX`): a hostile text does not overflow the stack.

#[derive(Clone, Debug, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    Number(f64),
    Text(String),
    List(Vec<Json>),
    /// Pairs in the text's order (linear search: objects of a few tens of keys; duplicate key ⇒ the
    /// LAST one wins, like the dock's reader it replaces).
    Object(Vec<(String, Json)>),
}

/// Beyond this, the text is refused (Hyprland nests 3 levels at most).
const DEPTH_MAX: usize = 64;

impl Json {
    pub fn read(text: &str) -> Result<Json, String> {
        let mut l = Reader { o: text.as_bytes(), i: 0 };
        let v = l.value(0)?;
        l.blanks();
        if l.i != l.o.len() {
            return Err(format!("JSON: extra text at byte {}", l.i));
        }
        Ok(v)
    }

    pub fn field(&self, key: &str) -> Option<&Json> {
        match self {
            Json::Object(p) => p.iter().rev().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }

    pub fn text(&self) -> Option<&str> {
        match self {
            Json::Text(s) => Some(s),
            _ => None,
        }
    }

    pub fn number(&self) -> Option<f64> {
        match self {
            Json::Number(n) => Some(*n),
            _ => None,
        }
    }

    pub fn integer(&self) -> Option<i64> {
        self.number().filter(|n| n.is_finite()).map(|n| n as i64)
    }

    pub fn boolean(&self) -> Option<bool> {
        match self {
            Json::Bool(b) => Some(*b),
            _ => None,
        }
    }

    pub fn list(&self) -> &[Json] {
        match self {
            Json::List(v) => v,
            _ => &[],
        }
    }
}

struct Reader<'a> {
    o: &'a [u8],
    i: usize,
}

impl Reader<'_> {
    fn blanks(&mut self) {
        while self.i < self.o.len() && matches!(self.o[self.i], b' ' | b'\n' | b'\r' | b'\t') {
            self.i += 1;
        }
    }

    fn wait(&mut self, c: u8) -> Result<(), String> {
        self.blanks();
        if self.o.get(self.i) == Some(&c) {
            self.i += 1;
            Ok(())
        } else {
            Err(format!("JSON: '{}' expected at byte {}", c as char, self.i))
        }
    }

    fn word(&mut self, m: &str, v: Json) -> Result<Json, String> {
        if self.o[self.i..].starts_with(m.as_bytes()) {
            self.i += m.len();
            Ok(v)
        } else {
            Err(format!("JSON: unknown word at byte {}", self.i))
        }
    }

    fn value(&mut self, depth: usize) -> Result<Json, String> {
        if depth > DEPTH_MAX {
            return Err("JSON: nesting too deep".into());
        }
        self.blanks();
        match self.o.get(self.i) {
            None => Err("JSON: unexpected end of text".into()),
            Some(b'{') => {
                self.i += 1;
                let mut pairs = Vec::new();
                self.blanks();
                if self.o.get(self.i) == Some(&b'}') {
                    self.i += 1;
                    return Ok(Json::Object(pairs));
                }
                loop {
                    self.blanks();
                    let k = self.string()?;
                    self.wait(b':')?;
                    let v = self.value(depth + 1)?;
                    pairs.push((k, v));
                    self.blanks();
                    match self.o.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b'}') => {
                            self.i += 1;
                            return Ok(Json::Object(pairs));
                        }
                        _ => return Err(format!("JSON: ',' or '}}' expected at byte {}", self.i)),
                    }
                }
            }
            Some(b'[') => {
                self.i += 1;
                let mut v = Vec::new();
                self.blanks();
                if self.o.get(self.i) == Some(&b']') {
                    self.i += 1;
                    return Ok(Json::List(v));
                }
                loop {
                    v.push(self.value(depth + 1)?);
                    self.blanks();
                    match self.o.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b']') => {
                            self.i += 1;
                            return Ok(Json::List(v));
                        }
                        _ => return Err(format!("JSON: ',' or ']' expected at byte {}", self.i)),
                    }
                }
            }
            Some(b'"') => Ok(Json::Text(self.string()?)),
            Some(b't') => self.word("true", Json::Bool(true)),
            Some(b'f') => self.word("false", Json::Bool(false)),
            Some(b'n') => self.word("null", Json::Null),
            Some(b'-' | b'0'..=b'9') => self.number(),
            Some(_) => Err(format!("JSON: value expected at byte {}", self.i)),
        }
    }

    fn number(&mut self) -> Result<Json, String> {
        let start = self.i;
        while self.i < self.o.len() && matches!(self.o[self.i], b'0'..=b'9' | b'-' | b'+' | b'.' | b'e' | b'E') {
            self.i += 1;
        }
        let t = std::str::from_utf8(&self.o[start..self.i]).unwrap_or("");
        t.parse::<f64>().map(Json::Number).map_err(|_| format!("JSON: invalid number at byte {start}"))
    }

    fn hex4(&mut self) -> Result<u32, String> {
        let t = self.o.get(self.i..self.i + 4).ok_or("JSON: \\u cut short")?;
        let v = u32::from_str_radix(std::str::from_utf8(t).unwrap_or("x"), 16).map_err(|_| "JSON: invalid \\u")?;
        self.i += 4;
        Ok(v)
    }

    fn string(&mut self) -> Result<String, String> {
        if self.o.get(self.i) != Some(&b'"') {
            return Err(format!("JSON: string expected at byte {}", self.i));
        }
        self.i += 1;
        let mut s: Vec<u8> = Vec::new();
        loop {
            let Some(&c) = self.o.get(self.i) else { return Err("JSON: unclosed string".into()) };
            self.i += 1;
            match c {
                b'"' => return String::from_utf8(s).map_err(|_| "JSON: invalid UTF-8".into()),
                b'\\' => {
                    let Some(&e) = self.o.get(self.i) else { return Err("JSON: escape cut short".into()) };
                    self.i += 1;
                    let ch = match e {
                        b'"' => '"',
                        b'\\' => '\\',
                        b'/' => '/',
                        b'b' => '\u{8}',
                        b'f' => '\u{c}',
                        b'n' => '\n',
                        b'r' => '\r',
                        b't' => '\t',
                        b'u' => {
                            let h = self.hex4()?;
                            if (0xD800..0xDC00).contains(&h) {
                                // UTF-16 surrogate pair (emoji of a device name, window title).
                                if self.o.get(self.i..self.i + 2) != Some(b"\\u") {
                                    return Err("JSON: orphan high surrogate".into());
                                }
                                self.i += 2;
                                let b = self.hex4()?;
                                if !(0xDC00..0xE000).contains(&b) {
                                    return Err("JSON: low surrogate expected".into());
                                }
                                char::from_u32(0x10000 + ((h - 0xD800) << 10) + (b - 0xDC00)).ok_or("JSON: invalid \\u")?
                            } else {
                                char::from_u32(h).ok_or("JSON: orphan low surrogate")?
                            }
                        }
                        _ => return Err(format!("JSON: unknown escape at byte {}", self.i)),
                    };
                    let mut b = [0u8; 4];
                    s.extend_from_slice(ch.encode_utf8(&mut b).as_bytes());
                }
                c if c < 0x20 => return Err(format!("JSON: raw control character at byte {}", self.i - 1)),
                c => s.push(c),
            }
        }
    }
}

/// Escapes a string to write it INSIDE a JSON text (value `{"name":"..."}` of PipeWire's « default »).
pub fn escape(s: &str) -> String {
    let mut o = String::with_capacity(s.len() + 2);
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grammar_complete() {
        let j = Json::read(r#" [{"a": 1, "b": [true, false, null], "c": "x\"\u00e9\ud83d\ude80"}, -2.5e1] "#).unwrap();
        assert_eq!(j.list()[0].field("a").and_then(Json::integer), Some(1));
        assert_eq!(j.list()[0].field("b").map(|b| b.list().len()), Some(3));
        assert_eq!(j.list()[0].field("c").and_then(Json::text), Some("x\"é🚀"));
        assert_eq!(j.list()[1].number(), Some(-25.0));
        assert_eq!(Json::read(" { } ").unwrap(), Json::Object(vec![]));
        assert_eq!(Json::read("[]").unwrap(), Json::List(vec![]));
        assert_eq!(Json::read("null").unwrap(), Json::Null);
        assert_eq!(Json::read(r#"{"k":1,"k":2}"#).unwrap().field("k").and_then(Json::integer), Some(2), "the last key wins");
    }

    #[test]
    fn reads_a_hyprland_screen() {
        let j = Json::read(r#"[{"id":0,"name":"DP-1","scale":1.00,"disabled":false,"availableModes":["2560x1440@143.91Hz","1920x1080@60.00Hz"],"description":"Ecran \"32\" \u00e9"}]"#).unwrap();
        let e = &j.list()[0];
        assert_eq!(e.field("name").and_then(Json::text), Some("DP-1"));
        assert_eq!(e.field("scale").and_then(Json::number), Some(1.0));
        assert_eq!(e.field("disabled").and_then(Json::boolean), Some(false));
        assert_eq!(e.field("availableModes").map(|m| m.list().len()), Some(2));
        assert_eq!(e.field("description").and_then(Json::text), Some("Ecran \"32\" é"));
        assert_eq!(e.field("absent"), None);
    }

    #[test]
    fn refusal_named() {
        for fake in ["", "{", "[1,", "{\"a\" 1}", "\"abc", "tru", "[1] 2", "1x", "[1] x", "\"\\q\"", "\"\u{1}\"", "\"\\ud83d\"", "\"\\ude80\"", "x"] {
            assert!(Json::read(fake).is_err(), "wrongly accepted: {fake:?}");
        }
        let deep = "[".repeat(100) + &"]".repeat(100);
        assert!(Json::read(&deep).unwrap_err().contains("too deep"));
    }

    #[test]
    fn escape_go_back() {
        let s = "alsa_output.\"pci\"\\x\n";
        let t = format!("\"{}\"", escape(s));
        assert_eq!(Json::read(&t).unwrap(), Json::Text(s.into()));
    }
}
