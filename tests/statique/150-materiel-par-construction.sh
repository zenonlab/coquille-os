#!/bin/sh
# WORKS ON ANY PC BY CONSTRUCTION, NEVER BY A LIST (operator 13/12/2026: « mine, and statistically every other one »;
# 09/12: never a list of names, ask the OS). Shipped code that names a vendor, a model, a PCI/USB id, a connector or
# a card works on the machines it names and silently not on the others: everything is ASKED to the OS (DRM, PipeWire,
# NetworkManager, UDisks, BlueZ, upower, pacman's file lists, /proc). Paid 14/12: `needs_restart` decided a reboot
# from a list (amd-ucode, intel-ucode, nvidia…): a kernel or firmware of any other name was never announced; it now
# asks pacman which files a package lays and /proc which replaced files are still mapped.
# Judged: coquille/src/**/*.rs before its test module, coquille/*.sh, outils/*.sh; comments ignored (a trailing `//`
# or `#` comment too). Typed exceptions only, in EXCEPTIONS below (`fichier|motif|type|raison`, type closed:
# `donnee-test` = data of a test helper compiled for the tests only); dead exception = RED.
# couvre: coquille/src coquille/*.sh outils/*.sh
# sabotage: a vendor name in shipped Rust ; a maker named bare in a package list ; a PCI id in a shipped script ; a connector name in shipped Rust ; a dead exception
. "$(dirname "$0")/commun.sh"
EXCEPTIONS=''   # none on 14/12 (a `#[cfg(any(test, …))] mod` counts as the test module: monitors.rs's fixtures are not judged)
MOTIF='(^|[^a-z0-9])(nvidia|radeon|amdgpu|amd|intel|realtek|broadcom|qualcomm|mediatek|tp-?link|logitech|geforce|(rtx|rx|gtx) ?[0-9][0-9][0-9][0-9]?|(e?dp|hdmi-a|dvi-[di]|vga)-[0-9]|card[0-9]|[0-9a-f][0-9a-f][0-9a-f][0-9a-f]:[0-9a-f][0-9a-f][0-9a-f][0-9a-f])([^a-z0-9]|$)'
fautes() {   # fautes <files...>: file:line: text of every hardware name written in shipped code
  awk -v m="$MOTIF" '
    FNR == 1 { done = 0; prev = "" }
    done { next }
    FILENAME ~ /\.rs$/ && /^[[:space:]]*(pub )?mod [a-z_]+ \{/ && prev ~ /^[[:space:]]*#\[cfg\((any\()?test/ { done = 1; next }
    /[^[:space:]]/ { prev = $0 }
    { t = $0
      if (FILENAME ~ /\.rs$/) { if (t ~ /^[[:space:]]*\/\//) next; sub(/[[:space:]]\/\/.*/, "", t) }
      else { if (t ~ /^[[:space:]]*#/) next; sub(/[[:space:]]#.*/, "", t) }
      if (tolower(t) ~ m) print FILENAME ":" FNR ": " t }' "$@"
}
exception_couvre() {   # exception_couvre <fault line>: 0 if a declared exception covers it
  echo "$EXCEPTIONS" | while IFS='|' read -r f p ty r; do
    [ -z "$f" ] && continue
    case "$1" in "$racine/$f:"*"$p"*) exit 0 ;; esac
  done
}
fichiers=$(cd "$racine" && { git ls-files 'coquille/src/*.rs'; ls coquille/*.sh outils/*.sh; } | sed "s|^|$racine/|" | sans_tests "$racine/coquille/src")
toutes=$(fautes $fichiers)
d=$(echo "$toutes" | while IFS= read -r l; do [ -z "$l" ] || exception_couvre "$l" || echo "$l"; done)
[ -z "$d" ] && ok "no vendor, model, PCI/USB id, connector or card name in shipped code (asked to the OS)" \
  || ko "hardware named in shipped code (ask the OS instead): $(echo "$d" | sed "s|$racine/||" | cut -c1-160 | tr '\n' ';')"
morte=$(echo "$EXCEPTIONS" | while IFS='|' read -r f p ty r; do
  [ -z "$f" ] && continue
  case "$ty" in donnee-test) ;; *) echo "$f: type « $ty » not in the closed list" ;; esac
  has "$toutes" "$racine/$f:" && echo "$toutes" | grep "$racine/$f:" | grep -qF "$p" || echo "$f: dead exception « $p »"
done)
[ -z "$morte" ] && ok "every hardware exception is typed and still used" || ko "exception: $morte"
t=$(mktemp -d)
printf 'pub fn gpu() -> bool { name.contains("NVIDIA") }\n#[cfg(test)]\nmod tests {\n    const X: &str = "Radeon RX 9060 XT";\n}\n' > "$t/a.rs"
[ "$(fautes "$t/a.rs" | wc -l)" = 1 ] && ok "seen red: a vendor name in shipped Rust (its test module ignored)" || ko "guard BLIND or wrong: $(fautes "$t/a.rs")"
printf '# 10de:2684 in a comment\nlspci -d 1002:7480 >/dev/null\n' > "$t/b.sh"
[ "$(fautes "$t/b.sh" | wc -l)" = 1 ] && ok "seen red: a PCI id in a shipped script (comment ignored)" || ko "guard BLIND on a PCI id"
printf 'let out = "HDMI-A-1"; // eDP-1 in a trailing comment\nlet t = "12:30"; let w = "intelligent";\n' > "$t/c.rs"
[ "$(fautes "$t/c.rs" | wc -l)" = 1 ] && ok "seen red: a connector name in shipped Rust (time, longer word, trailing comment pass)" || ko "guard wrong on c.rs: $(fautes "$t/c.rs")"
printf 'systeme="base linux amd-ucode btrfs-progs"\nARCH=amd64\n' > "$t/d.sh"
[ "$(fautes "$t/d.sh" | wc -l)" = 1 ] && ok "seen red: a maker named bare in a package list (amd64 passes)" || ko "guard BLIND on a bare maker: $(fautes "$t/d.sh")"
rm -rf "$t"
exit $rouge
