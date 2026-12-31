# WHAT BREAKS, ONE TABLE (operator, 31/12/2026: « at least at the level of the best systems », « impossible to diverge »).
# coquille/ecarts-windows-macos.md, « When something breaks »: every failure has a proof that EXISTS (route, guard, test) or a
# written decision. One file says « an application stopped »; one generator restarts every service, no list.
# couvre: coquille/ecarts-windows-macos.md coquille/pannes coquille/PKGBUILD coquille/src tests/vm tests/statique
# sabotage: a row without proof ; a proof that does not exist ; the services of the session forgotten ; services given up after 5 falls ; an application started again ; the owner's unit changed ; a passer-by ends programs ; a frozen desktop never noticed ; crash reports without a bound ; the lock screen tied to hypridle ; a second place that says a crash
. "$(dirname "$0")/commun.sh"
# The generator is RUN on units made for it: what it writes is what systemd reads.
relances() {   # relances <generator>
  g=$(mktemp -d); mkdir -p "$g/u/system" "$g/u/user" "$g/a" "$g/etc/system" "$g/s" "$g/p"
  unite() { printf '%b' "$2" > "$g/u/$1"; }
  unite system/sound.service '[Service]\nExecStart=/x\n'; unite system/polite.service '[Service]\nRestart=on-abort\nExecStart=/x\n'
  unite system/login.service '[Service]\nRestart=always\nExecStart=/x\n'; unite system/once.service '[Service]\nType=oneshot\nExecStart=/x\n'
  unite system/night.service '[Service]\nExecStart=/x\n'; : > "$g/u/system/night.timer"
  unite system/rescue.service '[Unit]\nDefaultDependencies=no\n[Service]\nExecStart=/x\n'; unite system/never.service '[Service]\nRestart=no\nExecStart=/x\n'
  unite system/owned.service '[Service]\nExecStart=/x\n'; : > "$g/etc/system/owned.service"; unite 'system/many@.service' '[Service]\nExecStart=/x\n'
  unite user/files.service '[Service]\nExecStart=/x\n'; : > "$g/a/files.desktop"; unite user/idle.service '[Service]\nExecStart=/x\n'
  for x in system user; do SYSTEMD_SCOPE=$x COQUILLE_UNITES=$g/u COQUILLE_APPLIS=$g/a COQUILLE_SIENNES=$g/etc HOME=$g sh "$1" "$g/s" "$g/p" "$g/p"; done
  [ "$(cd "$g/s" && echo *)" = 'idle.service.d login.service.d polite.service.d sound.service.d' ] || echo "restarted: $(cd "$g/s" && echo *)"
  lit() { tr '\n' ' ' < "$g/s/$1.service.d/00-coquille-relance.conf" 2>/dev/null; }
  [ "$(lit sound)" = '[Unit] StartLimitIntervalSec=0 [Service] Restart=on-failure RestartSteps=6 RestartMaxDelaySec=30s ' ] || echo "a fallen service: $(lit sound)"
  [ "$(lit polite)" = '[Unit] StartLimitIntervalSec=0 [Service] RestartSteps=6 RestartMaxDelaySec=30s ' ] || echo "the author's choice lost: $(lit polite)"
  [ "$(lit login)" = '[Unit] StartLimitIntervalSec=0 [Service] RestartSec=1s ' ] || echo "the login screen slower each time: $(lit login)"
  rm -rf "$g"
}
fautes() {   # fautes <root> [<file changed>: the generator is played again only for itself]
  c=$1/coquille
  l=$(awk '/^## /{ d = /When something breaks/ } d && /^\|/ && !/^\|---/ && !/^\| Failure/' "$c/ecarts-windows-macos.md")
  [ "$(printf '%s\n' "$l" | grep -c .)" -ge 18 ] || echo "table of the failures shortened"
  printf '%s\n' "$l" | while IFS='|' read -r _ panne _ preuve _; do
    case $preuve in *[Rr]oute*|*[Gg]uard*|*'Rust test'*|*Decision*|*'(5)'*) ;; *) echo "no proof:$panne" ;; esac
    for n in $(printf '%s' "$preuve" | sed 's/([^)]*)//g' | grep -oE '[Rr]outes? [0-9, ]+' | grep -oE '[0-9]+'); do
      ls "$1/tests/vm/$n-"*.sh >/dev/null 2>&1 || echo "route $n does not exist:$panne"
    done
    for n in $(printf '%s' "$preuve" | grep -oE '[Gg]uards? [0-9]+' | grep -oE '[0-9]+'); do
      ls "$1/tests/statique/$n-"*.sh >/dev/null 2>&1 || echo "guard $n does not exist:$panne"
    done
  done
  case ${2:-relance-generateur} in *relance-generateur*) relances "$c/pannes/relance-generateur.sh" ;; esac
  for g in system user; do grep -qF "pannes/relance-generateur.sh \"\$pkgdir/usr/lib/systemd/$g-generators/coquille-relance\"" "$c/PKGBUILD" || echo "services that fall never come back: $g"; done
  grep -qx 'kernel.sysrq = 176' "$c/pannes/sysctl.conf" && grep -qF 'sysctl.d/99-coquille-pannes.conf' "$c/PKGBUILD" || echo "computer frozen: no clean way out from the keyboard"
  grep -qF 'core_frozen::minute();' "$c/src/core.rs" || echo "a frozen desktop is never noticed"
  grep -qE '^ExternalSizeMax=[0-9]+M$' "$c/pannes/rapports.conf" && grep -qF 'coredump.conf.d/coquille.conf' "$c/PKGBUILD" || echo "crash reports without a bound"
  grep -qF 'KillMode=process' "$c/pannes/hypridle.conf" && grep -qF 'hypridle.service.d/coquille-verrou.conf' "$c/PKGBUILD" || echo "the lock screen dies with hypridle"
  [ "$(grep -rlE 'stopped unexpectedly|the memory was full' "$c/src" | sed 's/.*src.//')" = dock/crashes.rs ] || echo "« an application stopped » said elsewhere than in dock/crashes.rs"
}
v=$(fautes "$racine"); [ -z "$v" ] && ok "failures: one table, every row proven or decided" || ko "failures table: $v"
t=$(mktemp -d); a=
essai() {   # essai <name> <file> <sed expression>
  rm -rf "$t/r"; mkdir -p "$t/r/coquille/src/dock" "$t/r/coquille/src/disks" "$t/r/tests"
  cp -r "$racine/coquille/pannes" "$racine/coquille/PKGBUILD" "$racine/coquille/ecarts-windows-macos.md" "$t/r/coquille/"
  cp "$racine/coquille/src/core.rs" "$t/r/coquille/src/"; cp "$racine/coquille/src/dock/crashes.rs" "$t/r/coquille/src/dock/"; cp "$racine/coquille/src/disks/mod.rs" "$t/r/coquille/src/disks/"
  ln -s "$racine/tests/vm" "$racine/tests/statique" "$t/r/tests/"
  [ -z "$(fautes "$t/r" "$2")" ] || a="$a [intact copy judged wrong]"
  sed -i "$3" "$t/r/$2"; [ -n "$(fautes "$t/r" "$2")" ] || a="$a [$1]"
}
essai "row without proof" coquille/ecarts-windows-macos.md 's/| Route 115 |/| |/'
essai "proof that does not exist" coquille/ecarts-windows-macos.md 's/| Route 115 |/| Route 999 |/'
essai "session services forgotten" coquille/PKGBUILD '/user-generators/d'
essai "given up after 5 falls" coquille/pannes/relance-generateur.sh 's/StartLimitIntervalSec=0/StartLimitIntervalSec=10/'
essai "an application started again" coquille/pannes/relance-generateur.sh '/find "$applis"/d'
essai "the owner's unit changed" coquille/pannes/relance-generateur.sh '/find "$siennes"/d'
essai "a passer-by ends programs" coquille/pannes/sysctl.conf 's/= 176/= 1/'
essai "a frozen desktop never noticed" coquille/src/core.rs '/core_frozen::minute/d'
essai "reports without a bound" coquille/pannes/rapports.conf '/ExternalSizeMax/d'
essai "lock screen tied to hypridle" coquille/PKGBUILD '/coquille-verrou.conf/d'
essai "second place" coquille/src/disks/mod.rs '1a // stopped unexpectedly'
rm -rf "$t"
[ -z "$a" ] && ok "failures table guard seen red on its sabotages" || ko "failures table guard BLIND:$a"
exit $rouge
