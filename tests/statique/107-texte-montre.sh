# Text SHOWN to the user goes through the catalogue: no sentence handed to a screen sink (`.set_<property>(…)`,
# `.message = …`, `.say(…)`) and no sentence built by `format!` outside the developer and error channels, in the
# coquille's code outside its tests.
# Paid on 05/12/2026: « {} programmes ouverts » (dashboard, built by format! then shown), « Parlez… » (dictation),
# « Proxy : … », the Tor and VPN messages: French shown in an English session and English shown in a French one,
# all missed by guard 100 (its French vocabulary only knows the words of fr.po). Sentences = `tr!`/`trf!`/`trn!`;
# a value alone (`"{} px"`, `"~/{}"`: no word of 3 letters once the placeholders are removed) stays free.
# A piece's OWN display helper is a sink too: a literal on the line after `.show(` outside tr!/trf!/trn!/trc!/n_! = RED.
# Paid on 07/12/2026: the dictation badge still said « Parlez… » / « Chargement… » through `self.show(ctx, warm, …)`
# in every language, seen by neither this guard nor guard 100. Known limit: a call wrapped over several lines.
# ERROR shown: a variable bound by `Err(x)` (6 lines above at most) handed to a screen sink (`say`, `.message =`,
# `.note =`, `_message =`, `.reply =`, `set_…(`, `notifier(`) or to a `trf!` = RED, unless the line goes through the
# porte `failure(…)` (coquille_i18n: translated sentence on screen, detail in the journal). Paid on 05/12/2026: 58
# sites showed « Slideshow: No such file or directory (os error 2) », English in every language.
# ERROR HANDED ON as text (`Err(x) => x`, `.clone()`/`.to_string()`/`.into()` included, `unwrap_or_else(|x| x)`):
# the error becomes a plain value that a sink shows lines or functions later, out of sight of the rule above = RED,
# unless the line goes through `failure(` or is declared `traduit`. Paid on 07/12/2026: « VPN not set: {}. » was
# declared `traduit` while `values::set` fed it « 'data' missing » (English, technical): a `traduit` source DOES go
# through `failure` for every refusal it did not write itself (network_private.rs `write`).
# EXCEPTIONS: closed list below, `file|start of the literal|type`; type = fichier (content of a written file),
# journal (proof or developer line), agent (answer of `coquille ordi` to an agent, English by contract);
# `file|piece of the line|traduit` = the error IS a sentence translated at its source (`tr!`/`trf!` in its `Err`).
# couvre: coquille/src
# sabotage: the dashboard writes « {} programmes ouverts » by format! again ; a Settings message in format! ; an error kept as the message by `Err(e) => e` ; the dictation badge hands « Parlez… » to `self.show(` again
. "$(dirname "$0")/commun.sh"
EXCEPTIONS='src/switches.rs|# {}: written by Settings.|fichier
src/settings/background.rs|# Wallpaper slideshow: written by|fichier
src/core_app.rs|{} hidden character(s)|journal
src/computer.rs|'"'"'{target}'"'"' activated under|agent
src/computer.rs|'"'"'{target}'"'"' written under|agent
src/settings/screens_piece.rs|self.say(&refusal);|traduit
src/settings/radios_piece.rs|ui.set_pwd_error(e.as_str().into());|traduit
src/settings/proxy_piece.rs|trf!("Proxy: {}.", e)|traduit
src/settings/network_private_piece.rs|trf!("VPN not set: {}.", e)|traduit
src/settings/network_private_piece.rs|trf!("File refused: {}.", e)|traduit
src/settings/network_private_piece.rs|trf!("VPN not created: {}.", e)|traduit
src/settings/share_connection_piece.rs|trf!("Mobile hotspot: {}.", e)|traduit
src/dnd_schedule.rs|# Scheduled do not disturb: written by Settings|fichier
src/settings/updates.rs|# Updates paused: written by Settings|fichier
src/settings/privacy_piece.rs|cliphist wipe: code|journal
src/settings/access_piece.rs|path refused by the Lua dialect|journal
src/settings/updates/health.rs|pacman code|journal
src/settings/updates/health.rs|failed units|journal
src/settings/boot_health.rs|connected screens unknown to Hyprland|journal
src/settings/boot_health.rs|Hyprland holds cards outside|journal
src/settings/boot_health.rs|failed units:|journal
src/settings/boot_health.rs|damaged data returned by|journal
src/settings/boot_health.rs|kernel crash reports:|journal
src/settings/actions.rs|Err(r) => self.say(r.text())|traduit
src/launcher/mod.rs|Err(err) => err,|traduit
src/settings/updates_piece.rs|note_back = r.unwrap_or_else(|traduit
src/settings/updates_piece.rs|Err(p) => p.clone(),|traduit'
juger() {   # juger <exceptions> <files...> : one line per fault; comments and the final test module skipped
  ex=$1; shift
  printf '%s\n' "$ex" > "${TMPDIR:-/tmp}/107-ex.$$"
  LC_ALL=C awk -v exf="${TMPDIR:-/tmp}/107-ex.$$" '
    BEGIN { while ((getline l < exf) > 0) { if (l == "") continue; split(l, p, "|"); if (p[3] !~ /^(fichier|journal|agent|traduit)$/) { print exf ": unknown exception type: " l; continue }
              if (p[3] == "traduit") TR[p[1] "|" p[2]] = l; else EX[p[1] "|" p[2]] = l } }
    function traduit(ligne,   k, f) { for (k in TR) { split(k, f, "|"); if (index(FILENAME, f[1]) && index(ligne, f[2])) { VUT[k] = 1; return 1 } } return 0 }
    function mot(lit) { sub(/".*/, "", lit); gsub(/\{[^}]*\}/, "", lit)
      gsub(/\303[\200-\277]/, "a", lit); gsub(/[\200-\377]/, "", lit)   # accented letter = a letter, « … » = none
      return lit ~ /[A-Za-z][A-Za-z][A-Za-z]/ }
    function excepte(lit,   k, f) { for (k in EX) { split(k, f, "|"); if (index(FILENAME, f[1]) && index(lit, f[2]) == 1) { VU[k] = 1; return 1 } } return 0 }
    FNR == 1 { tests = 0; pend = 0; split("", ERRV) }
    pend && /[^[:space:]]/ { pend = 0; if ($0 ~ /^[[:space:]]*(pub(\([a-z]+\))? )?mod [a-z_0-9]+ *\{/) tests = 1 }
    /^[[:space:]]*#\[cfg\(test\)\][[:space:]]*$/ { pend = 1 }
    tests || /^[[:space:]]*\/\// { next }
    { for (v in ERRV) if (FNR - ERRV[v] > 6) delete ERRV[v]
      s = $0; while (match(s, /Err\([a-z_]+\)/)) { ERRV[substr(s, RSTART + 4, RLENGTH - 5)] = FNR; s = substr(s, RSTART + RLENGTH) } }
    # Error handed on as text: the bound name IS the value (`Err(x) => x`, `|x| x`), awk has no backreference.
    !/failure\(/ && (match($0, /Err\([a-z_]+\) => &?[a-z_]+(\.clone\(\)|\.to_string\(\)|\.into\(\))?[ ]*(,|}|$)/) || match($0, /unwrap_or_else\(\|[a-z_]+\| &?[a-z_]+(\.clone\(\)|\.to_string\(\)|\.into\(\))?\)/)) {
      m = substr($0, RSTART, RLENGTH); a = m; sub(/^(Err\(|unwrap_or_else\(\|)/, "", a); sub(/[^a-z_].*/, "", a)
      b = m; sub(/^(Err\([a-z_]+\) => |unwrap_or_else\(\|[a-z_]+\| )&?/, "", b); sub(/[^a-z_].*/, "", b)
      if (a == b && !traduit($0)) print FILENAME ":" FNR ": error handed on as text, not through failure(…): " $0 }
    # n_!( on the line = an English sentence handed to a porte that calls failure (say of the capture).
    !/failure\(|n_!\(/ && /(\.say\(|\.message = |\.note = |_message = |\.reply = |\.set_[a-z_0-9]+\(|notifier\(|trf!\()/ {
      t = $0; gsub(/Err\([a-z_]+\)/, "", t)
      for (v in ERRV) if (match(t, "[(&, ]" v "([),.;]|$)")) { if (!traduit($0)) print FILENAME ":" FNR ": error detail shown raw, not through failure(…): " $0; break } }
    match($0, /(\.set_[a-z_0-9]+\(|\.message = |\.say\()&?(format!\()?"/) {
      lit = substr($0, RSTART + RLENGTH); if (mot(lit) && !excepte(lit)) { print FILENAME ":" FNR ": sentence shown outside tr!/trf!/trn!: " $0; next } }
    # A piece hands its text to its OWN display helper (`self.show(ctx, …, "…")`), out of sight of the sinks above:
    # every literal after `.show(` that is not the argument of tr!/trf!/trn!/trc!/n_! is a sentence shown raw.
    match($0, /\.show\(/) {
      rest = substr($0, RSTART + RLENGTH)
      # ONLY the arguments of the call (07/12: c.show().expect("show") was read as a shown sentence): cut at the
      # parenthesis that closes `.show(`, strings skipped.
      d = 1; q = 0
      for (i = 1; i <= length(rest) && d > 0; i++) { c = substr(rest, i, 1)
        if (q) { if (c == "\\") i++; else if (c == "\"") q = 0 }
        else if (c == "\"") q = 1; else if (c == "(") d++; else if (c == ")") d-- }
      rest = substr(rest, 1, i - 1)
      gsub(/(trn|trc)!\("([^"\\]|\\.)*", *"([^"\\]|\\.)*"/, "", rest); gsub(/(tr|trf|n_)!\("([^"\\]|\\.)*"/, "", rest)
      while (match(rest, /"([^"\\]|\\.)*"/)) { lit = substr(rest, RSTART + 1); rest = substr(rest, RSTART + RLENGTH)
        if (mot(lit) && !excepte(lit)) { print FILENAME ":" FNR ": sentence handed to a display helper outside tr!/trf!/trn!: " $0; break } } }
    # journal( = the journal helper of a piece (dictation: it was named say, like a screen sink, 07/12).
    /(eprintln|println|panic|assert[a-z_]*|expect|writeln|write|journal)!?\(|Err\(|map_err|ok_or|io::Error|error\(|Error/ { next }
    match($0, /format!\("/) {
      lit = substr($0, RSTART + RLENGTH); w = lit; sub(/".*/, "", w); gsub(/\{[^}]*\}/, "", w)
      if (w ~ /[A-Za-z][A-Za-z][A-Za-z]+ [A-Za-z][A-Za-z]/ && !excepte(lit)) print FILENAME ":" FNR ": sentence built by format!, not tr!/trf!/trn!: " $0 }
    END { for (k in EX) if (!(k in VU) && ENVIRON["MORTES"] == "1") print "dead exception: " EX[k]
          for (k in TR) if (!(k in VUT) && ENVIRON["MORTES"] == "1") print "dead exception: " TR[k] }
  ' "$@"
  rm -f "${TMPDIR:-/tmp}/107-ex.$$"
}
f=$(find "$racine/coquille/src" -name '*.rs' ! -name 'i18n*.rs' | sans_tests "$racine/coquille/src")
r=$(MORTES=1 juger "$EXCEPTIONS" $f)
[ -z "$r" ] && ok "every sentence shown by the coquille goes through the catalogue (typed exceptions all used)" || ko "$r"
d=$(mktemp -d)
sed 's/trn!("{} program open", "{} programs open", self\.all\.len())/format!("{} programmes ouverts", self.all.len())/' \
  "$racine/coquille/src/dashboard/display.rs" > "$d/a.rs"
printf 'fn f(&mut self, e: &str) {\n    self.px.message = format!("Proxy : {e}.");\n    u.set_x(format!("{} px", 3).into());\n}\n' > "$d/b.rs"
[ -n "$(juger "" "$d/a.rs")" ] && [ "$(juger "" "$d/b.rs" | wc -l)" -eq 1 ] \
  && [ -n "$(juger 'x|y|libre' "$d/b.rs" | grep 'unknown exception type')" ] \
  && [ -n "$(MORTES=1 juger 'src/nulle.rs|rien|journal' "$d/b.rs" | grep 'dead exception')" ] \
  && ok "shown text judge: dashboard summary and proxy message seen RED, a bare value free, untyped and dead exceptions RED" \
  || ko "shown text judge BLIND"
# Sabotage of the error rule: the slideshow error shown raw again (trf! then bare), the porte left free, a translated
# refusal declared `traduit` free, a dead `traduit` RED.
sed 's/self\.say(failure("settings", n_!("The slideshow could not change\."), &e))/self.say(\&trf!("Slideshow: {}", e))/' \
  "$racine/coquille/src/settings/background_piece.rs" > "$d/c.rs"
printf 'fn g(&mut self) {\n    if let Err(e) = x() {\n        self.say(&e);\n    }\n    if let Err(e) = y() {\n        self.say(failure("s", n_!("No."), &e));\n    }\n    if let Err(refusal) = z() {\n        self.say(&refusal);\n    }\n}\n' > "$d/d.rs"
[ "$(juger "" "$d/c.rs" | grep -c 'error detail shown raw')" -ge 3 ] \
  && [ "$(juger 'd.rs|self.say(&refusal);|traduit' "$d/d.rs" | grep -c 'error detail shown raw')" -eq 1 ] \
  && [ -n "$(MORTES=1 juger 'd.rs|nulle part|traduit' "$d/d.rs" | grep 'dead exception')" ] \
  && ok "shown error judge: raw slideshow errors and a bare error seen RED, the porte and a declared translation free" \
  || ko "shown error judge BLIND"
# Sabotage of the hand-on rule: an error kept as the message by a match arm and by unwrap_or_else RED (2), the porte
# free, the arm declared `traduit` free (1 left).
printf 'fn h(&mut self) {\n    self.m = match x() {\n        Ok(()) => String::new(),\n        Err(e) => e,\n    };\n    self.n = y().unwrap_or_else(|e| e.to_string());\n    self.o = z().unwrap_or_else(|e| failure("s", n_!("No."), &e).to_string());\n}\n' > "$d/e.rs"
[ "$(juger "" "$d/e.rs" | grep -c 'error handed on as text')" -eq 2 ] \
  && [ "$(juger 'e.rs|Err(e) => e,|traduit' "$d/e.rs" | grep -c 'error handed on as text')" -eq 1 ] \
  && ok "error hand-on judge: an error kept as text by a match arm and by unwrap_or_else seen RED, the porte free" \
  || ko "error hand-on judge BLIND"
# Sabotage of the display-helper rule: the dictation badge hands « Parlez… » to `self.show(` again RED (1); tr!, trn!
# (two literals), trc! (context + text) and a bare value free.
sed 's/self\.show(ctx, warm, badge_state(warm));/self.show(ctx, warm, if warm { "Parlez…" } else { "Chargement…" });/' \
  "$racine/coquille/src/dictation/mod.rs" > "$d/f.rs"
printf 'fn k(&mut self) {\n    self.show(ctx, true, tr!("Speak…"));\n    self.show(ctx, n, trn!("{} file", "{} files", n));\n    self.show(ctx, false, trc!("folder", "Screenshots"));\n    self.show(ctx, false, "{} px");\n    c.show().expect("the window cannot show itself");\n}\n' > "$d/g.rs"
[ "$(juger "" "$d/f.rs" | grep -c 'display helper')" -eq 1 ] && [ -z "$(juger "" "$d/g.rs")" ] \
  && ok "display helper judge: « Parlez… » handed to self.show( seen RED, tr!/trn!/trc! and a bare value free" \
  || ko "display helper judge BLIND"
rm -rf "$d"
exit $rouge
