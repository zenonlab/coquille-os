# Which of the public's hardware (materiel-public.txt) the installed kernel drives (24/12/2026, guard 216).
# Input: etape=1 sans-micrologiciel, etape=2 « alias » lines (modules.alias and the built-in ones), etape=3 the public's list.
# Output: « kind copies driven percent » per kind, then « - kind maker model copies » per model without driver.
# Same rules as `manquants` of pilotes-du-pc.sh, which asks a real PC; here only numbers are known, so when in doubt
# the model counts as NOT driven: a card that is a bus (its module has the name of a bus) needs a known, driven radio.
etape == 1 { nu[$1] = 1; next }
etape == 2 {
  m = $3; gsub(/-/, "_", m)
  bus[substr($2, 1, index($2, ":") - 1)] = 1
  if ($2 ~ /id0812rev/) { a = $2; sub(/[*]$/, "", a); radio[++nr] = a; de[nr] = m; next }
  if ($2 !~ /^pci:v/) next
  s = tolower(substr($2, 5)); v = d = "*"
  if (substr(s, 2, 1) != "*") { v = substr(s, 6, 4); s = substr(s, 10) } else s = substr(s, 3)
  if (substr(s, 2, 1) != "*") d = substr(s, 6, 4)
  c = "**"; if (match(s, /bc[0-9a-f*][0-9a-f]?sc[0-9a-f*][0-9a-f]?i/)) { c = substr(s, RSTART + 2, RLENGTH - 3); sub(/sc/, " ", c) }
  k = v " " d; pris[k] = pris[k] " " m "/" substr(c, 1, 2); next
}
/^#/ || NF < 4 { next }
function hexa(x,   i, r) { r = 0; for (i = 1; i <= length(x); i++) r = r * 16 + index("0123456789abcdef", substr(x, i, 1)) - 1; return r }
# preneurs(kind, maker, model): the modules that take it, by its numbers or by its class (never for a network card:
# a class-wide module there is a virtual machine's own)
function preneurs(g, v, d,   t, i, x, l, r, classe) {
  classe = g == "carte" ? "03" : g == "son" ? "04" : g == "disques" ? "01" : g == "usb" ? "0c" : "02"
  l = pris[v " " d] pris[v " *"]; if (classe != "02") l = l pris["* *"]
  t = split(l, x, " "); r = ""
  for (i = 1; i <= t; i++) { split(x[i], q, "/"); if (q[2] == classe || q[2] ~ /^[*]/) r = r " " q[1] }
  return r
}
function pilote(g, v, d, rad,   t, i, j, x) {
  t = split(preneurs(g, v, d), x, " ")
  if (g != "wifi" && g != "reseau") return t > 0
  for (i = 1; i <= t; i++) if (x[i] in bus) {
    for (j = 1; j <= nr; j++) if (rad != "" && index(rad, radio[j]) == 1 && !(de[j] in nu)) return 1
    return 0
  }
  for (i = 1; i <= t; i++) if (!(x[i] in nu)) return 1
  return 0
}
{
  tout[$1] += $4; ok = pilote($1, $2, $3, $5)
  # The second function of a card whose first one is driven is no part of its own.
  if (!ok && $1 == "carte" && hexa($3) % 16 > 0) ok = pilote($1, $2, sprintf("%04x", hexa($3) - 1), "")
  if (ok) bon[$1] += $4; else sans[++ns] = $1 " " $2 " " $3 " " $4
}
END {
  if (!nr && !length(pris)) { print "REFUSED: no alias read"; exit 2 }
  for (g in tout) printf "%s %d %d %.2f\n", g, tout[g], bon[g], 100 * bon[g] / tout[g] | "sort"
  close("sort"); for (i = 1; i <= ns; i++) print "- " sans[i]
}
