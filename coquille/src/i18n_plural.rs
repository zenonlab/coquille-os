//! Plural rules of gettext (`Plural-Forms`): parsed once, evaluated on a count.
use super::*;

/// A gettext plural rule (`nplurals=N; plural=EXPR;`), the C expression subset gettext itself accepts: `n`,
/// integers, `( )`, `!`, `* / %`, `+ -`, `< <= > >=`, `== !=`, `&&`, `||`, `? :`. Division by zero gives 0.
#[derive(Clone, Debug, PartialEq)]
pub struct Plural {
    count: usize,
    rule: Expr,
}

#[derive(Clone, Debug, PartialEq)]
pub(super) enum Expr {
    N,
    Num(u64),
    Not(Box<Expr>),
    Bin(Op, Box<Expr>, Box<Expr>),
    If(Box<Expr>, Box<Expr>, Box<Expr>),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Op {
    Or,
    And,
    Eq,
    Ne,
    Lt,
    The,
    Gt,
    Ge,
    Add,
    Sub,
    Mul,
    Div,
    Rem,
}

impl Plural {
    /// English and every language of the `n != 1` family; gettext's default when a catalogue has no header.
    pub fn germanic() -> Plural {
        Plural::parse(GERMANIC).expect("GERMANIC parses")
    }

    /// PURE: the value of a `Plural-Forms` header (`nplurals=2; plural=(n > 1);`).
    pub fn parse(header: &str) -> Result<Plural, String> {
        let field = |name: &str| {
            header.split(';').find_map(|p| {
                let (k, v) = p.split_once('=')?;
                (k.trim() == name).then(|| v.trim())
            })
        };
        let count = field("nplurals")
            .and_then(|v| v.parse::<usize>().ok())
            .filter(|c| *c >= 1)
            .ok_or_else(|| format!("Plural-Forms without a valid nplurals: {header}"))?;
        let text = field("plural").ok_or_else(|| format!("Plural-Forms without plural=: {header}"))?;
        let mut p = Parser { s: text.as_bytes(), i: 0 };
        let rule = p.ternary()?;
        p.blank();
        if p.i != p.s.len() {
            return Err(format!("Plural-Forms: unexpected {:?} in {text}", &text[p.i..]));
        }
        Ok(Plural { count, rule })
    }

    /// The form index for `n`; `None` when the rule points past `nplurals` (gettext then shows the source).
    pub fn index(&self, n: u64) -> Option<usize> {
        usize::try_from(eval(&self.rule, n)).ok().filter(|i| *i < self.count)
    }
}

pub(super) fn eval(e: &Expr, n: u64) -> u64 {
    match e {
        Expr::N => n,
        Expr::Num(v) => *v,
        Expr::Not(a) => u64::from(eval(a, n) == 0),
        Expr::If(c, a, b) => {
            if eval(c, n) != 0 {
                eval(a, n)
            } else {
                eval(b, n)
            }
        }
        Expr::Bin(op, a, b) => {
            let (x, y) = (eval(a, n), eval(b, n));
            match op {
                Op::Or => u64::from(x != 0 || y != 0),
                Op::And => u64::from(x != 0 && y != 0),
                Op::Eq => u64::from(x == y),
                Op::Ne => u64::from(x != y),
                Op::Lt => u64::from(x < y),
                Op::The => u64::from(x <= y),
                Op::Gt => u64::from(x > y),
                Op::Ge => u64::from(x >= y),
                Op::Add => x.wrapping_add(y),
                Op::Sub => x.wrapping_sub(y),
                Op::Mul => x.wrapping_mul(y),
                Op::Div => x.checked_div(y).unwrap_or(0),
                Op::Rem => x.checked_rem(y).unwrap_or(0),
            }
        }
    }
}

/// Recursive descent, one level per C precedence.
pub(super) struct Parser<'a> {
    s: &'a [u8],
    i: usize,
}

impl Parser<'_> {
    pub(super) fn blank(&mut self) {
        while self.s.get(self.i).is_some_and(u8::is_ascii_whitespace) {
            self.i += 1;
        }
    }

    /// Consumes `tok` if it comes next (after blanks), not when it is the start of a longer operator
    /// (`<` of `<=`, `=` of `==`, `!` of `!=`).
    pub(super) fn eat(&mut self, tok: &str) -> bool {
        self.blank();
        let t = tok.as_bytes();
        if !self.s[self.i..].starts_with(t) {
            return false;
        }
        if matches!(tok, "<" | ">" | "!") && self.s.get(self.i + 1) == Some(&b'=') {
            return false;
        }
        self.i += t.len();
        true
    }

    pub(super) fn ternary(&mut self) -> Result<Expr, String> {
        let c = self.binary(0)?;
        if !self.eat("?") {
            return Ok(c);
        }
        let a = self.ternary()?;
        if !self.eat(":") {
            return Err("Plural-Forms: `?` without its `:`".into());
        }
        let b = self.ternary()?;
        Ok(Expr::If(Box::new(c), Box::new(a), Box::new(b)))
    }

    /// Levels, loosest first; each is left-associative.
    const LEVELS: [&'static [(&'static str, Op)]; 6] = [
        &[("||", Op::Or)],
        &[("&&", Op::And)],
        &[("==", Op::Eq), ("!=", Op::Ne)],
        &[("<=", Op::The), (">=", Op::Ge), ("<", Op::Lt), (">", Op::Gt)],
        &[("+", Op::Add), ("-", Op::Sub)],
        &[("*", Op::Mul), ("/", Op::Div), ("%", Op::Rem)],
    ];

    pub(super) fn binary(&mut self, level: usize) -> Result<Expr, String> {
        let Some(ops) = Self::LEVELS.get(level) else { return self.unary() };
        let mut left = self.binary(level + 1)?;
        'more: loop {
            for (tok, op) in ops.iter() {
                if self.eat(tok) {
                    let right = self.binary(level + 1)?;
                    left = Expr::Bin(*op, Box::new(left), Box::new(right));
                    continue 'more;
                }
            }
            return Ok(left);
        }
    }

    pub(super) fn unary(&mut self) -> Result<Expr, String> {
        if self.eat("!") {
            return Ok(Expr::Not(Box::new(self.unary()?)));
        }
        if self.eat("(") {
            let e = self.ternary()?;
            return if self.eat(")") { Ok(e) } else { Err("Plural-Forms: `(` without its `)`".into()) };
        }
        self.blank();
        if self.eat("n") {
            return Ok(Expr::N);
        }
        let start = self.i;
        while self.s.get(self.i).is_some_and(u8::is_ascii_digit) {
            self.i += 1;
        }
        std::str::from_utf8(&self.s[start..self.i])
            .ok()
            .and_then(|d| d.parse().ok())
            .map(Expr::Num)
            .ok_or_else(|| format!("Plural-Forms: expected n, a number or `(` at {:?}", String::from_utf8_lossy(&self.s[start..])))
    }
}
