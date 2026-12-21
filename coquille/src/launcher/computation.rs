//! The launcher's calculator (the Spotlight way): the query is a calculation ⇒ its result at the top, Enter copies it.
//! Written by hand (no library, the shell's law). PURE, tested.
//!
//! Grammar (usual precedence):
//!   somme   = produit (('+' | '-') produit)*
//!   product = unary (('*' | '×' | 'x' between two numbers | '/' | '÷') unary)*
//!   unaire  = '-' unaire | puissance
//!   power = postfix ('^' unary)?            (right-associative: 2^3^2 = 2^9)
//!   postfixe  = atome '%'?                         (50% = 0,5 ; 200 * 10% = 20)
//!   atome   = nombre | '(' somme ')'
//! Number: digits, decimal comma OR point (« 2,5 » like « 2.5 »). Spaces ignored between tokens.
//! 🛑 A lone number is NOT a calculation (no result: the launcher must not answer « = 42 » to « 42 »).
//! Division by zero, infinite result or foreign text ⇒ `None`: never an invented result.

/// Length cap of a calculated query (a longer query is not a calculation typed by hand).
const CAP: usize = 200;

struct Reader<'a> {
    c: &'a [char],
    i: usize,
}

impl Reader<'_> {
    fn blank(&mut self) {
        while self.c.get(self.i).is_some_and(|c| c.is_whitespace()) {
            self.i += 1;
        }
    }

    fn see(&mut self) -> Option<char> {
        self.blank();
        self.c.get(self.i).copied()
    }

    fn sum(&mut self) -> Option<f64> {
        let mut v = self.product()?;
        loop {
            match self.see() {
                Some('+') => {
                    self.i += 1;
                    v += self.product()?;
                }
                Some('-' | '−') => {
                    self.i += 1;
                    v -= self.product()?;
                }
                _ => return Some(v),
            }
        }
    }

    fn product(&mut self) -> Option<f64> {
        let mut v = self.unary()?;
        loop {
            match self.see() {
                Some('*' | '×' | 'x' | 'X') => {
                    self.i += 1;
                    v *= self.unary()?;
                }
                Some('/' | '÷' | ':') => {
                    self.i += 1;
                    let d = self.unary()?;
                    if d == 0.0 {
                        return None;
                    }
                    v /= d;
                }
                _ => return Some(v),
            }
        }
    }

    fn unary(&mut self) -> Option<f64> {
        match self.see() {
            Some('-' | '−') => {
                self.i += 1;
                Some(-self.unary()?)
            }
            Some('+') => {
                self.i += 1;
                self.unary()
            }
            _ => self.power(),
        }
    }

    fn power(&mut self) -> Option<f64> {
        let b = self.postfix()?;
        if self.see() == Some('^') {
            self.i += 1;
            return Some(b.powf(self.unary()?));
        }
        Some(b)
    }

    fn postfix(&mut self) -> Option<f64> {
        let v = self.atom()?;
        if self.see() == Some('%') {
            self.i += 1;
            return Some(v / 100.0);
        }
        Some(v)
    }

    fn atom(&mut self) -> Option<f64> {
        match self.see()? {
            '(' => {
                self.i += 1;
                let v = self.sum()?;
                (self.see()? == ')').then_some(())?;
                self.i += 1;
                Some(v)
            }
            c if c.is_ascii_digit() || c == ',' || c == '.' => {
                let start = self.i;
                while self.c.get(self.i).is_some_and(|c| c.is_ascii_digit() || *c == ',' || *c == '.') {
                    self.i += 1;
                }
                let t: String = self.c[start..self.i].iter().map(|&c| if c == ',' { '.' } else { c }).collect();
                (t.matches('.').count() <= 1 && t != ".").then_some(())?;
                t.parse().ok()
            }
            _ => None,
        }
    }
}

/// Is the query a calculation? Its result, otherwise `None`.
pub fn compute(request: &str) -> Option<f64> {
    let q = request.trim().trim_end_matches('=').trim();
    if q.is_empty() || q.len() > CAP {
        return None;
    }
    // At least one operator AFTER a first character, or a parenthesis, or a percentage: otherwise a lone number.
    let operator = q.chars().skip(1).any(|c| "+-−*×/÷^%:(".contains(c)) || q.starts_with('(') || q.chars().skip(1).any(|c| c == 'x' || c == 'X');
    if !operator || !q.chars().any(|c| c.is_ascii_digit()) {
        return None;
    }
    let c: Vec<char> = q.chars().collect();
    let mut l = Reader { c: &c, i: 0 };
    let v = l.sum()?;
    (l.see().is_none() && v.is_finite()).then_some(v)
}

/// Groups the digits of an integer part by thousands (no-break space: Inter has no thin space).
/// SINGLE SOURCE of the launcher's grouping (the « 1 923 of 1 923 » counter included).
pub fn group(digits: &str) -> String {
    let mut r = String::new();
    for (i, c) in digits.chars().enumerate() {
        if i > 0 && (digits.len() - i) % 3 == 0 {
            r.push('\u{A0}');
        }
        r.push(c);
    }
    r
}

/// Result to READ: decimal comma, grouped thousands, 10 decimals at most, trailing zeros removed.
pub fn display(v: f64) -> String {
    let (sign, t) = raw(v);
    let (integer, decimals) = t.split_once(',').unwrap_or((t.as_str(), ""));
    let mut r = format!("{sign}{}", group(integer));
    if !decimals.is_empty() {
        r.push(',');
        r.push_str(decimals);
    }
    r
}

/// Result to COPY: decimal comma, without spaces (pastes into a French spreadsheet).
pub fn copy(v: f64) -> String {
    let (sign, t) = raw(v);
    format!("{sign}{t}")
}

fn raw(v: f64) -> (&'static str, String) {
    let v = if v == 0.0 { 0.0 } else { v };
    let sign = if v < 0.0 { "-" } else { "" };
    let mut t = format!("{:.10}", v.abs());
    if t.contains('.') {
        t = t.trim_end_matches('0').trim_end_matches('.').to_string();
    }
    (sign, t.replace('.', ","))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn precedence_parentheses_power_percent() {
        let c = |q: &str| compute(q);
        assert_eq!(c("2+3*4"), Some(14.0));
        assert_eq!(c("(2+3)*4"), Some(20.0));
        assert_eq!(c("2^3^2"), Some(512.0), "right-associative power");
        assert_eq!(c("-2^2"), Some(-4.0), "the minus applies after the power");
        assert_eq!(c("2,5 × 4"), Some(10.0), "comma and × sign");
        assert_eq!(c("10 ÷ 4"), Some(2.5));
        assert_eq!(c("200 * 10%"), Some(20.0));
        assert_eq!(c("3 x 4"), Some(12.0), "x between two numbers");
        assert_eq!(c("1.5+1,5="), Some(3.0), "point, comma and final =");
        assert_eq!(c("7 - -2"), Some(9.0));
    }

    #[test]
    fn never_an_invented_result() {
        for q in ["42", "", "firefox", "1/0", "2+", "(2+3", "1,2,3+1", "x", "2 3", "10^400", "rm -rf"] {
            assert_eq!(compute(q), None, "{q:?}");
        }
    }

    #[test]
    fn french_style_display() {
        assert_eq!(display(1234567.5), "1\u{A0}234\u{A0}567,5");
        assert_eq!(display(-0.1 - 0.2), "-0,3", "rounded to 10 decimals");
        assert_eq!(display(1.0 / 3.0), "0,3333333333");
        assert_eq!(display(-0.0), "0");
        assert_eq!(copy(1234.5), "1234,5");
        assert_eq!(group("1923"), "1\u{A0}923");
    }
}
