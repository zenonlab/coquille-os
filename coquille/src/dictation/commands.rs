//! PURE: from a recognised sentence to ACTIONS on the active window (text to type, keys, erasing, stop).
//! Voice commands taken from Windows 11 voice typing (Win+H, official article « Use voice typing to talk
//! instead of type on your PC », support.microsoft.com), ONE DATA FILE PER LANGUAGE: `voice/<code>.txt` (FILES).
//! 🛑 Never a spoken command written in this Rust: a language = its file + its line in FILES (guard 100 judges the
//! Rust literals; test `every_language_file_read`). Language = the chosen Canary's, else the session's
//! (`Choice::commands_language`); no file ⇒ English, like Windows offers its commands only in its listed languages.
//! BETTER than Windows: more spoken forms, punctuation said at the END of a recognised sentence (« c'est vrai point
//! d'interrogation » ⇒ « C'est vrai ? »), erasing of the LAST typed sentence exactly, all local.
//! 🛑 A command is recognised only if the WHOLE sentence is the command (or, for punctuation and the line
//! break, if it ENDS it): « il a marqué un point » stays text (`alone` in the file).

/// What the piece does for a sentence.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    /// Text to type as is.
    TypeText(String),
    /// Keys named for wtype (`Return`, `BackSpace`).
    Key(&'static str, usize),
    /// End of dictation asked by voice.
    Stop,
}

/// Languages with voice commands, one file each. ⚠️ FILES[0] = English = the fallback (test `every_language_file_read`).
const FILES: [(&str, &str); 4] = [
    ("en", include_str!("voice/en.txt")),
    ("fr", include_str!("voice/fr.txt")),
    ("de", include_str!("voice/de.txt")),
    ("es", include_str!("voice/es.txt")),
];

/// A said punctuation sign.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Sign {
    words: String,
    sign: String,
    /// Narrow no-break space before the sign (French typography).
    thin: bool,
    /// Also recognised at the END of a sentence; false = only as the whole sentence (ambiguous word).
    at_end: bool,
}

/// The voice commands of ONE language.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Commands {
    pub language: &'static str,
    stop: Vec<String>,
    erase: Vec<String>,
    line: Vec<String>,
    paragraph: Vec<String>,
    /// Longest words first: « punto y coma » before « coma ».
    signs: Vec<Sign>,
}

/// Reads a `voice/<code>.txt` (format in `voice/fr.txt`). Named refusal: unknown entry, words not in spoken form,
/// a kind of command missing.
fn parse(language: &'static str, text: &str) -> Result<Commands, String> {
    let mut c = Commands { language, stop: Vec::new(), erase: Vec::new(), line: Vec::new(), paragraph: Vec::new(), signs: Vec::new() };
    for (i, l) in text.lines().enumerate() {
        let l = l.trim();
        if l.is_empty() || l.starts_with('#') {
            continue;
        }
        let spoken = |w: &str| if !w.is_empty() && shape_spoken(w) == w { Ok(w.to_string()) } else { Err(format!("{language} line {}: words not in spoken form: {w}", i + 1)) };
        let flag = |v: &str, yes: &str, no: &str| if v == yes { Ok(true) } else if v == no { Ok(false) } else { Err(format!("{language} line {}: {v} is neither {yes} nor {no}", i + 1)) };
        match l.split('|').collect::<Vec<_>>().as_slice() {
            ["stop", w] => c.stop.push(spoken(w)?),
            ["erase", w] => c.erase.push(spoken(w)?),
            ["line", w] => c.line.push(spoken(w)?),
            ["paragraph", w] => c.paragraph.push(spoken(w)?),
            ["sign", s, space, place, w] if !s.is_empty() => {
                c.signs.push(Sign { words: spoken(w)?, sign: s.to_string(), thin: flag(space, "thin", "none")?, at_end: flag(place, "end", "alone")? })
            }
            _ => return Err(format!("{language} line {}: unknown entry: {l}", i + 1)),
        }
    }
    if [&c.stop, &c.erase, &c.line, &c.paragraph].iter().any(|k| k.is_empty()) || c.signs.is_empty() {
        return Err(format!("{language}: a kind of command is missing (stop, erase, line, paragraph, sign)"));
    }
    c.signs.sort_by_key(|s| std::cmp::Reverse(s.words.chars().count()));
    Ok(c)
}

/// The commands of a language code (`fr`), English when it has no file. A broken file (impossible once the test
/// passed) = no command at all, said in the journal: the dictation still types.
pub fn for_language(code: &str) -> Commands {
    let (language, text) = FILES.iter().find(|(l, _)| *l == code).unwrap_or(&FILES[0]);
    parse(language, text).unwrap_or_else(|e| {
        eprintln!("coquille: dictation: voice commands unreadable ({e})");
        Commands { language, stop: Vec::new(), erase: Vec::new(), line: Vec::new(), paragraph: Vec::new(), signs: Vec::new() }
    })
}

/// Sentence brought to its spoken form: lower case, straight apostrophes, dashes and punctuation removed, single spaces.
pub fn shape_spoken(t: &str) -> String {
    let t = t.to_lowercase().replace(['\u{2019}', '\u{2018}'], "'").replace('-', " ");
    let t: String = t.chars().map(|c| if c.is_alphanumeric() || c == '\'' || c.is_whitespace() { c } else { ' ' }).collect();
    t.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Removes from the end of `texte` (original form) the last `n` words, and the punctuation that follows.
fn without_last_words(text: &str, n: usize) -> String {
    let mut rest = text.trim_end();
    for _ in 0..n {
        rest = rest.trim_end_matches(|c: char| !c.is_alphanumeric()).trim_end();
        match rest.rfind(|c: char| c.is_whitespace() || c == '-') {
            Some(i) => rest = &rest[..i],
            None => rest = "",
        }
    }
    rest.trim_end_matches(|c: char| c == ',' || c == '.' || c.is_whitespace()).to_string()
}

/// Typing session: remembers what was typed (for « supprime ça ») and the start of line (space).
pub struct Input {
    /// Length in characters of each typed piece (last = top). Bounded to `HISTORY`.
    tapes: crate::capped::Capped<usize, HISTORY>,
    start: bool,
    commands: Commands,
}

const HISTORY: usize = 64;

impl Input {
    pub fn new(commands: Commands) -> Input {
        Input { tapes: crate::capped::Capped::new(), start: true, commands }
    }

    fn type_text(&mut self, actions: &mut Vec<Action>, text: &str) {
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        let chunk = if self.start { text.to_string() } else { format!(" {text}") };
        self.tapes.push_back(chunk.chars().count());
        self.start = false;
        actions.push(Action::TypeText(chunk));
    }

    fn line(&mut self, actions: &mut Vec<Action>, n: usize) {
        actions.push(Action::Key("Return", n));
        self.tapes.push_back(n);
        self.start = true;
    }

    /// The actions of a recognised sentence.
    pub fn phrase(&mut self, text: &str) -> Vec<Action> {
        let speaks = shape_spoken(text);
        let mut actions = Vec::new();
        if speaks.is_empty() {
            return actions;
        }
        if self.commands.stop.contains(&speaks) {
            return vec![Action::Stop];
        }
        if self.commands.erase.contains(&speaks) {
            if let Some(n) = self.tapes.pop_back() {
                actions.push(Action::Key("BackSpace", n));
            }
            self.start = self.tapes.is_empty();
            return actions;
        }
        let ends = |w: &str| speaks.ends_with(&format!(" {w}"));
        let line = [(&self.commands.paragraph, 2usize), (&self.commands.line, 1)].into_iter().find_map(|(list, n)| {
            list.iter().find(|c| speaks == **c || ends(c)).map(|c| (c.split(' ').count(), speaks == *c, n))
        });
        if let Some((words, whole, n)) = line {
            let before = if whole { String::new() } else { without_last_words(text, words) };
            self.type_text(&mut actions, &before);
            self.line(&mut actions, n);
            return actions;
        }
        let sign = self.commands.signs.iter().find(|s| speaks == s.words || (s.at_end && ends(&s.words))).map(|s| {
            (speaks == s.words, s.words.split(' ').count(), if s.thin { format!("\u{202F}{}", s.sign) } else { s.sign.clone() })
        });
        if let Some((only, words, sign)) = sign {
            if only {
                actions.push(Action::TypeText(sign.clone()));
                self.tapes.push_back(sign.chars().count());
            } else {
                let before = without_last_words(text, words);
                self.type_text(&mut actions, &format!("{before}{sign}"));
            }
            return actions;
        }
        self.type_text(&mut actions, text);
        actions
    }
}

/// `wtype` command lines of an action (text after `--`: a text that starts with a dash stays text).
pub fn argv_wtype(a: &Action) -> Option<Vec<String>> {
    match a {
        Action::TypeText(t) => Some(vec!["wtype".into(), "--".into(), t.clone()]),
        Action::Key(name, n) if *n > 0 => {
            let mut v = vec!["wtype".to_string()];
            for _ in 0..*n {
                v.push("-k".into());
                v.push((*name).into());
            }
            Some(v)
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plain_text_space_between_sentences() {
        let mut s = Input::new(for_language("fr"));
        assert_eq!(s.phrase("Bonjour à tous."), vec![Action::TypeText("Bonjour à tous.".into())]);
        assert_eq!(s.phrase("Il a marqué un point."), vec![Action::TypeText(" Il a marqué un point.".into())]);
        assert_eq!(s.phrase("   "), vec![]);
    }

    #[test]
    fn windows_commands_and_spoken_forms() {
        let mut s = Input::new(for_language("fr"));
        assert_eq!(s.phrase("Arrêter la dictée."), vec![Action::Stop]);
        assert_eq!(s.phrase("Arrête l’écoute !"), vec![Action::Stop]);
        s.phrase("Première phrase.");
        s.phrase("Deuxième phrase.");
        // « supprime ça » erases EXACTLY the last sentence, space included.
        assert_eq!(s.phrase("Supprime ça."), vec![Action::Key("BackSpace", " Deuxième phrase.".chars().count())]);
        assert_eq!(s.phrase("Effacer ceci."), vec![Action::Key("BackSpace", "Première phrase.".chars().count())]);
        assert_eq!(s.phrase("Supprime ça."), vec![], "nothing to erase: nothing");
    }

    #[test]
    fn line_break_alone_or_at_sentence_end() {
        let mut s = Input::new(for_language("fr"));
        assert_eq!(s.phrase("Cher Paul, à la ligne."), vec![Action::TypeText("Cher Paul".into()), Action::Key("Return", 1)]);
        assert_eq!(s.phrase("Merci pour hier."), vec![Action::TypeText("Merci pour hier.".into())], "no space at the start of a line");
        assert_eq!(s.phrase("Nouveau paragraphe."), vec![Action::Key("Return", 2)]);
        assert_eq!(s.phrase("Supprime ça."), vec![Action::Key("BackSpace", 2)], "the paragraph is erased too");
    }

    #[test]
    fn punctuation_said() {
        let mut s = Input::new(for_language("fr"));
        assert_eq!(s.phrase("C'est vrai point d'interrogation."), vec![Action::TypeText("C'est vrai\u{202F}?".into())]);
        assert_eq!(s.phrase("Virgule."), vec![Action::TypeText(",".into())]);
        assert_eq!(s.phrase("Point."), vec![Action::TypeText(".".into())]);
        assert_eq!(s.phrase("Super point d'exclamation"), vec![Action::TypeText(" Super\u{202F}!".into())]);
        // « point » at the end of a sentence stays text (ambiguous).
        assert_eq!(s.phrase("Il a gagné un point."), vec![Action::TypeText(" Il a gagné un point.".into())]);
    }

    #[test]
    fn wtype_argv_safe_and_bounded() {
        assert_eq!(argv_wtype(&Action::TypeText("-5 degrés".into())).unwrap(), vec!["wtype", "--", "-5 degrés"]);
        assert_eq!(argv_wtype(&Action::Key("Return", 2)).unwrap(), vec!["wtype", "-k", "Return", "-k", "Return"]);
        assert_eq!(argv_wtype(&Action::Key("BackSpace", 0)), None);
        assert_eq!(argv_wtype(&Action::Stop), None);
        assert_eq!(crate::programs::allowed("wtype"), Ok(()), "the shell's door");
    }

    #[test]
    fn history_bound() {
        let mut s = Input::new(for_language("fr"));
        for i in 0..200 {
            s.phrase(&format!("Phrase {i}."));
        }
        assert_eq!(s.tapes.len(), HISTORY);
    }

    #[test]
    fn every_language_file_read() {
        assert_eq!(FILES[0].0, "en", "FILES[0] is the fallback");
        for (code, text) in FILES {
            let c = parse(code, text).unwrap_or_else(|e| panic!("{e}"));
            assert_eq!(for_language(code), c, "{code}");
        }
        assert_eq!(for_language("it").language, "en", "no file: English, never nothing");
        assert_eq!(for_language("").language, "en");
        assert!(parse("xx", "stop|stop\nerase|e\nline|l\nparagraph|p\nsign|.|none|end|dot\nbogus|x").unwrap_err().contains("line 6: unknown entry"));
        assert!(parse("xx", "stop|Stop now").unwrap_err().contains("spoken form"), "upper case never matches a shaped sentence");
        assert!(parse("xx", "stop|s\nerase|e\nline|l\nparagraph|p\nsign|.|thin|maybe|dot").unwrap_err().contains("neither end nor alone"));
        assert!(parse("xx", "stop|s\nerase|e\nline|l\nsign|.|none|end|dot").unwrap_err().contains("missing"), "paragraph absent");
    }

    #[test]
    fn commands_follow_the_language() {
        let mut en = Input::new(for_language("en"));
        assert_eq!(en.phrase("Is it true question mark"), vec![Action::TypeText("Is it true?".into())], "no thin space outside French");
        assert_eq!(en.phrase("A long period."), vec![Action::TypeText(" A long period.".into())], "ambiguous word alone only");
        assert_eq!(en.phrase("Dear Paul, new line."), vec![Action::TypeText(" Dear Paul".into()), Action::Key("Return", 1)]);
        assert_eq!(en.phrase("Scratch that."), vec![Action::Key("BackSpace", 1)], "the line break is erased");
        assert_eq!(en.phrase("Stop listening."), vec![Action::Stop]);
        assert_eq!(en.phrase("Arrêter la dictée."), vec![Action::TypeText(" Arrêter la dictée.".into())], "French command in English: text");
        let mut de = Input::new(for_language("de"));
        assert_eq!(de.phrase("Das stimmt Fragezeichen"), vec![Action::TypeText("Das stimmt?".into())]);
        assert_eq!(de.phrase("Neuer Absatz."), vec![Action::Key("Return", 2)]);
        assert_eq!(de.phrase("Diktat stoppen."), vec![Action::Stop]);
        let mut es = Input::new(for_language("es"));
        assert_eq!(es.phrase("Hola punto y coma"), vec![Action::TypeText("Hola;".into())], "longest words first, never « coma »");
        assert_eq!(es.phrase("Detén el dictado."), vec![Action::Stop]);
    }
}
