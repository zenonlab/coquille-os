#!/bin/sh
# Called by outils/compiler.ps1 BEFORE cargo (development): sh outils/couverture-zone.sh <zone>
# 🛑 cargo DOES NOT SEE what a RUSTC_WRAPPER adds (measured on 29/11: wrapper set, only the binary recompiled, socle and
# pieces left WITHOUT counters, bench map silently wrong). So: fingerprint of the wrapper kept in the zone;
# changed or missing ⇒ the coquille's crates ONLY are cleaned (cargo clean -p, slint and the rest kept), then
# recompiled with the wrapper. NEVER remove this guard.
# 🛑 Comment and blank lines are NOT the wrapper's behaviour: hashing them cleaned 2.6 GiB and rebuilt our 45 crates
# (50.6 s) for a translated comment (05/12/2026). `--empreinte <wrapper>` prints the fingerprint (guard 23).
set -eu
empreinte() { grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$1" | md5sum | cut -c1-32; }
[ "$1" = --empreinte ] && { empreinte "$2"; exit 0; }
zone=$1
e=$(empreinte outils/rustc-couverture.sh)
[ "$(cat "$zone/couverture.empreinte" 2>/dev/null)" = "$e" ] && exit 0
p=$(cargo metadata --no-deps --format-version 1 --offline | grep -o '"name":"coquille[a-z0-9-]*","version"' | cut -d'"' -f4 | sort -u | sed 's/^/-p /' | tr '\n' ' ')
[ -n "$p" ] || { echo "REFUSED: no crate of the coquille found (cargo metadata)"; exit 1; }
# shellcheck disable=SC2086 : liste d'options voulue
CARGO_TARGET_DIR=$zone cargo clean --profile dev $p
echo "$e" > "$zone/couverture.empreinte"
echo "coverage: the coquille's crates cleaned (counter setting changed)"
