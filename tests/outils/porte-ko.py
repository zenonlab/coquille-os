"""EVIDENCE DOOR of the VM routes' reds (guard 137, 13/12/2026): every top-level $(...) inside a `ko "..."` message
MUST end in the door `extrait` / `journal_extrait` / `extrait_fichier` of tests/vm/commun.sh (never empty: it says
« EMPTY source » or « nothing matches » or names the missing file), or be a count (`grep -c`, `wc -l|-c`), never
empty either. An ALLOW-LIST, not a list of refused forms: the denylist of 10-12/12 (grep, tail, cat, head, <) left
239 other substitutions that could print nothing (`$(pgrep x)`, `$(gsettings get …)`).

usage: python3 porte-ko.py check <route>...   one line `file:line: <substitution>` per evidence outside the door
       python3 porte-ko.py wrap <route>...    rewrites each such $(X) as $({ X; } 2>&1 | extrait '' 3) in place

The scanner follows shell quoting inside $( ): single quotes, double quotes, nested $( ) and ( ) groups. A `ko "`
preceded by a letter, digit or `_` is another word (`echo_ko "`) and is skipped. Comment lines are skipped."""
import re
import sys

DOOR = re.compile(r"\b(extrait|journal_extrait|extrait_fichier)\b")
COUNT = re.compile(r"(\bgrep -[a-zA-Z]*c[a-zA-Z]*\b|\bwc -[lc]\b)")


def substitutions(line):
    """Top-level $( ) spans (start, end) inside every ko "..." string of the line."""
    out = []
    i = 0
    while True:
        k = line.find('ko "', i)
        if k < 0:
            return out
        if k > 0 and (line[k - 1].isalnum() or line[k - 1] == "_"):
            i = k + 1
            continue
        j = k + 4
        stack = []  # inside $( ): None = a $( level, "(" = a group, "'" / '"' = a quote
        start = None
        while j < len(line):
            c = line[j]
            if c == "\\":
                j += 2
                continue
            if not stack:
                if c == '"':
                    break
                if line.startswith("$(", j):
                    start = j
                    stack.append(None)
                    j += 2
                    continue
            else:
                top = stack[-1]
                if top == "'":
                    if c == "'":
                        stack.pop()
                elif top == '"':
                    if c == '"':
                        stack.pop()
                    elif line.startswith("$(", j):
                        stack.append(None)
                        j += 2
                        continue
                else:
                    if c == "'":
                        stack.append("'")
                    elif c == '"':
                        stack.append('"')
                    elif line.startswith("$(", j):
                        stack.append(None)
                        j += 2
                        continue
                    elif c == "(":
                        stack.append("(")
                    elif c == ")":
                        stack.pop()
                        if not stack:
                            out.append((start, j + 1))
            j += 1
        i = j + 1


def last_stage(body):
    """Last stage of a pipeline: after the last `|` outside quotes, groups and nested $( ) (never `||`)."""
    stack, cut, j = [], 0, 0
    while j < len(body):
        c = body[j]
        top = stack[-1] if stack else None
        if c == "\\" and top != "'":
            j += 2
            continue
        if top == "'":
            if c == "'":
                stack.pop()
        elif top == '"':
            if c == '"':
                stack.pop()
        elif c in "'\"":
            stack.append(c)
        elif c == "(":
            stack.append("(")
        elif c == ")" and stack:
            stack.pop()
        elif c == "|" and not stack:
            if body.startswith("||", j):
                j += 2
                continue
            cut = j + 1
        j += 1
    return body[cut:]


def at_door(text):
    last = last_stage(text[2:-1])
    return bool(DOOR.search(last)) or bool(COUNT.search(last))


def outside(line):
    if line.lstrip().startswith("#"):
        return []
    return [s for s in substitutions(line) if not at_door(line[s[0]:s[1]])]


def main():
    mode, files = sys.argv[1], sys.argv[2:]
    if mode not in ("check", "wrap"):
        sys.exit("usage: porte-ko.py check|wrap <route>...")
    for f in files:
        lines = open(f, encoding="utf-8").read().split("\n")
        changed = False
        for n, line in enumerate(lines):
            bad = outside(line)
            if mode == "check":
                for a, b in bad:
                    print("%s:%d: %s" % (f, n + 1, line[a:b][:120]))
                continue
            for a, b in reversed(bad):
                line = line[:a] + "$({ " + line[a + 2:b - 1].strip() + "; } 2>&1 | extrait '' 3)" + line[b:]
                changed = True
            lines[n] = line
        if changed:
            open(f, "w", encoding="utf-8", newline="\n").write("\n".join(lines))


main()
