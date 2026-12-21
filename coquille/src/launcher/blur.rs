//! The launcher's FUZZY SEARCH: ranking by relevance, PURE functions (tested without a screen).
//!
//! 🔑 Tiers (score of a field, query and field « folded »: lower case, without accents):
//!   1000 equality · 900 start of the field · 800 start of a word · 700 contained · 100-399 letters in order (fuzzy).
//! A SECONDARY field (keywords) counts for 6/10: an exact keyword (600) comes AFTER a name that contains the
//! query (700). ⚠️ This is what gives « fusée » ⇒ 🚀 (exact name, 1000) BEFORE the astronaut 🧑‍🚀 (keyword, 600):
//! test `rocket_gives_the_rocket_first`. NEVER give the keywords the weight of the name.
//! Use (most used first): bonus BOUNDED to `BONUS_MAX` (100), lower than the gap between two name tiers:
//! habit breaks ties, it never puts a keyword ahead of an exact name.
//!
//! Complexity: O(N × fields × length) per keystroke, N ≈ 2,000 emojis at most; sort O(N log N). No
//! element-by-element loop (never O(N²)).

/// Lower case + French accents removed (« Fusée » ⇒ « fusee »): typing without accents still finds.
pub fn fold(s: &str) -> String {
    let mut r = String::with_capacity(s.len());
    for c in s.chars().flat_map(char::to_lowercase) {
        match c {
            'à' | 'â' | 'ä' | 'á' | 'ã' | 'å' => r.push('a'),
            'é' | 'è' | 'ê' | 'ë' => r.push('e'),
            'î' | 'ï' | 'í' | 'ì' => r.push('i'),
            'ô' | 'ö' | 'ó' | 'ò' | 'õ' => r.push('o'),
            'ù' | 'û' | 'ü' | 'ú' => r.push('u'),
            'ç' => r.push('c'),
            'ÿ' => r.push('y'),
            'ñ' => r.push('n'),
            'œ' => r.push_str("oe"),
            'æ' => r.push_str("ae"),
            '\u{2019}' => r.push('\''),
            _ => r.push(c),
        }
    }
    r
}

/// Weight of a field: 10 = name (main), 6 = keywords.
pub const MAIN: u32 = 10;
pub const SECONDARY: u32 = 6;
/// Maximum use bonus (4 points per past choice, 25 choices at most).
pub const BONUS_MAX: u32 = 100;

pub fn bonus_usage(n: u32) -> u32 {
    n.min(BONUS_MAX / 4) * 4
}

fn length(s: &str) -> u32 {
    s.chars().count().min(99) as u32
}

/// Score of ONE field (0 = no match). `q` and `c` already folded.
pub fn score_field(q: &str, c: &str) -> u32 {
    if q.is_empty() || c.is_empty() {
        return 0;
    }
    if c == q {
        return 1000;
    }
    if c.starts_with(q) {
        return 900 - (length(c) - length(q).min(length(c)));
    }
    let mut first = None;
    for (i, _) in c.match_indices(q) {
        first.get_or_insert(i);
        let before = c[..i].chars().next_back();
        if before.is_some_and(|a| !a.is_alphanumeric()) {
            return 800 - length(&c[..i]);
        }
    }
    if let Some(i) = first {
        return 700 - length(&c[..i]);
    }
    if q.chars().count() >= 2 { sub_suite(q, c).unwrap_or(0) } else { 0 }
}

/// Letters of `q` in order in `c` (fuzzy): 100 to 399, higher if the letters follow each other.
fn sub_suite(q: &str, c: &str) -> Option<u32> {
    let mut it = c.chars().enumerate();
    let mut previous: Option<usize> = None;
    let (mut followed, mut holes) = (0u32, 0u32);
    for x in q.chars() {
        let (pos, _) = it.by_ref().find(|&(_, y)| y == x)?;
        if let Some(p) = previous {
            if pos == p + 1 {
                followed += 1;
            } else {
                holes += (pos - p - 1).min(20) as u32;
            }
        }
        previous = Some(pos);
    }
    // Scattered letters ⇒ discarded: at least HALF of the letter pairs must follow each other (seen on the preview:
    // « fusée » brought « légume à feuilles vertes », no contiguous pair); and not too many gaps.
    let n = q.chars().count() as u32;
    let s = (300 + followed * 10).saturating_sub(holes * 3);
    if followed * 2 < n.saturating_sub(1) || s < 200 {
        return None;
    }
    Some(s.min(399))
}

/// Folded fields of an element, with their weight (`MAIN`, `SECONDARY`...).
pub type Fields = Vec<(String, u32)>;

fn best(q: &str, fields: &Fields) -> u32 {
    fields.iter().map(|(c, p)| score_field(q, c) * p / MAIN).max().unwrap_or(0)
}

/// Score of an element for an ALREADY folded query (0 = discarded). Whole query first; otherwise each word MUST
/// match (« visage rieur » finds « visage souriant aux yeux rieurs »), score = the lowest × 9/10.
pub fn score(q: &str, fields: &Fields) -> u32 {
    let q = q.trim();
    if q.is_empty() {
        return 0;
    }
    let integer = best(q, fields);
    if integer > 0 || !q.contains(' ') {
        return integer;
    }
    let mut min = u32::MAX;
    for word in q.split_whitespace() {
        let s = best(word, fields);
        if s == 0 {
            return 0;
        }
        min = min.min(s);
    }
    min * 9 / 10
}

/// Ranks the elements: empty query ⇒ most used then original order; otherwise relevance + bounded use
/// bonus, then use, then original order. Returns the INDICES of the kept elements, at most `plafond`.
pub fn sort(request: &str, fields: &[Fields], usages: &[u32], cap: usize) -> Vec<usize> {
    let q = fold(request);
    let mut r: Vec<(u32, u32, usize)> = Vec::with_capacity(fields.len());
    for (i, c) in fields.iter().enumerate() {
        let u = usages.get(i).copied().unwrap_or(0);
        if q.trim().is_empty() {
            r.push((0, u, i));
        } else {
            let s = score(&q, c);
            if s > 0 {
                r.push((s + bonus_usage(u), u, i));
            }
        }
    }
    r.sort_by(|a, b| b.0.cmp(&a.0).then(b.1.cmp(&a.1)).then(a.2.cmp(&b.2)));
    r.into_iter().take(cap).map(|(_, _, i)| i).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fields(name: &str, words: &[&str]) -> Fields {
        let mut c = vec![(fold(name), MAIN)];
        c.extend(words.iter().map(|m| (fold(m), SECONDARY)));
        c
    }

    #[test]
    fn fold_removes_accents_and_capitals() {
        assert_eq!(fold("Fusée Œuvre Ça"), "fusee oeuvre ca");
    }

    #[test]
    fn steps() {
        assert_eq!(score_field("fusee", "fusee"), 1000);
        assert!(score_field("fus", "fusee") > 800);
        assert_eq!(score_field("rieur", "visage rieur"), 800 - 7, "start of a word");
        assert_eq!(score_field("ieur", "visage rieur"), 700 - 8, "contenu");
        assert!((100..400).contains(&score_field("fsee", "fusee")));
        assert_eq!(score_field("zz", "fusee"), 0);
        assert_eq!(score_field("fusee", "legume a feuilles vertes"), 0, "scattered letters: discarded");
        assert_eq!(score_field("x", "fusee"), 0, "a single letter: never fuzzy");
    }

    #[test]
    fn exact_keyword_ranks_after_exact_name_even_with_max_usage() {
        let rocket = fields("fusée", &["décollage", "espace"]);
        let astro = fields("astronaute", &["fusée"]);
        let order = sort("fusée", &[astro, rocket], &[1000, 0], 10);
        assert_eq!(order, vec![1, 0]);
    }

    #[test]
    fn empty_query_most_used_first() {
        let c = vec![fields("a", &[]), fields("b", &[]), fields("c", &[])];
        assert_eq!(sort("", &c, &[0, 5, 2], 10), vec![1, 2, 0]);
        assert_eq!(sort("", &c, &[0, 5, 2], 2), vec![1, 2], "cap respected");
    }

    #[test]
    fn several_words() {
        let c = fields("visage souriant aux yeux rieurs", &["content"]);
        assert!(score(&fold("visage rieur"), &c) > 0);
        assert_eq!(score(&fold("visage zzz"), &c), 0);
    }
}
