# KEY OF EACH STATIC CHECK = what it reads (operator, 15/12/2026: « make this class of slowness impossible »).
# Input: « <sha256>  <path> » of every file of the repository (paths relative to its root).
# -v C=<file>: « <check> <patterns…> » (its `# couvre:` line); -v F=<file>: « <check> <extra line of its key> »
# (its own script, commun.sh, tools, HEAD: written by verifier.sh); -v O=<folder>: one file per check is written there,
# the lines its key is made of. A check that covers `tout` gets every file.
# 🛑 Pattern semantics = the shell `case "$f" in $c|$c/*)` that assay's `select covers` keeps (assay_select::matches), EXACTLY: a pattern names the path itself
# or a folder above it; `*` matches any characters, `/` included; `?` one character. Both sides proven identical on
# every path × every pattern of the repository by tests/statique/163-memo-controles.sh (sabotages seen red).
# Literal patterns are looked up by each ANCESTOR of the path (hash table, O(paths × depth)); only the glob patterns
# (a few dozen) are matched as regular expressions: never a loop path × every pattern.
function rx(p,   r, i, ch) {
  r = ""
  for (i = 1; i <= length(p); i++) {
    ch = substr(p, i, 1)
    if (ch == "*") r = r ".*"
    else if (ch == "?") r = r "."
    else if (index("\\^$.[]|()+{}", ch)) r = r "\\" ch
    else r = r ch
  }
  return "^" r "(/.*)?$"
}
BEGIN {
  while ((getline l < C) > 0) {
    n = split(l, a, " ")
    for (i = 2; i <= n; i++) {
      if (a[i] == "tout") { tout[a[1]] = 1; continue }
      if (a[i] ~ /[*?]/) { ng++; gp[ng] = rx(a[i]); gc[ng] = a[1] }
      else lit[a[i]] = lit[a[i]] " " a[1]
    }
    chk[a[1]] = 1
  }
  close(C)
}
{
  sha = $1; path = substr($0, length($1) + 3)
  line = sha " " path
  delete got
  for (c in tout) got[c] = 1
  # every ancestor of the path, and the path itself
  k = split(path, seg, "/"); pre = ""
  for (i = 1; i <= k; i++) {
    pre = (i == 1) ? seg[1] : pre "/" seg[i]
    if (pre in lit) { m = split(lit[pre], cs, " "); for (j = 1; j <= m; j++) got[cs[j]] = 1 }
  }
  for (g = 1; g <= ng; g++) if (path ~ gp[g]) got[gc[g]] = 1
  for (c in got) print line > (O "/" c)
}
END {
  while ((getline l < F) > 0) {
    split(l, a, " ")
    if (a[1] in chk) print substr(l, length(a[1]) + 2) > (O "/" a[1])
  }
  for (c in chk) close(O "/" c)
}
