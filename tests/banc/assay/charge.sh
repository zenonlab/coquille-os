#!/bin/sh
# load-check of assay.conf (assay C13, 17/12/2026): prints one line per FOREIGN heavy job running now, read from the
# memory door's ledger (`admit jobs`: pid, rank, yields, MB, name, tab-separated), the ONE place every heavy job of the
# PC is written. Nothing printed = no foreign load. A step over its budget beside a job named here is LOAD (not judged,
# bench UNKNOWN), never SLOW; a check that fails (door missing, unreadable) excuses nothing.
# 🛑 The bench's OWN jobs are never foreign: its VM and every copy (« bench VM », lieux.sh vm_qemu), its MOK proof
# (« MOK proof VM », prouver-mok.sh), the pass declaring its VM (« bench pass », detacher.sh) and its builds of the coquille (« forge coquille… », forge's BUILD_JOB + forge.conf
# name, worktrees included). A foreign build of the same project is then judged too (SLOW): the strict side, never a
# false excuse. A new heavy job of the bench MUST be added here (guard 166).
# Foreign on purpose (named, guard 166 reads this line): « trial VM » (the fake PC chain, run outside the bench).
# Foreign on purpose: « foreign load probe » (tests/banc/charge-sonde.sh: a dev build's stand-in, judged as one).
# Foreign on purpose: « lease asker » (tests/banc/faux-pc-porte.sh: a request waiting for room during the fake PC chain).
# Foreign on purpose: « install key » (outils/cle-usb.sh: made outside the bench; its trial, « install key trial », is a step of the bench: never foreign).
# Foreign on purpose: « session of the window » (outils/essayer-session.sh: the owner's session prepared for the trial window, outside the bench).
# Never load (a declaration, holds no work): « fake PC user » (tests/banc/faux-pc-porte.sh: needs « fake PC disk » for its life).
. "$(dirname "$0")/../../../coquille/outils/lieux.sh"
# CHARGE_PORTE: guard 166 points it at a fake door; the bench never sets it.
p=${CHARGE_PORTE:-$(porte_memoire)}
[ -n "$p" ] && [ -x "$p" ] || { echo "load-check: memory door (admit) missing at ${p:-?}" >&2; exit 2; }
j=$("$p" jobs) || { echo "load-check: \`admit jobs\` failed (code $?)" >&2; exit 2; }
printf '%s\n' "$j" | tr -d '\r' | awk -F'\t' '
  NF != 5 { if (NF) { print "load-check: unreadable ledger line: " $0 > "/dev/stderr"; bad = 1 }; next }
  $5 == "bench VM" || $5 == "bench pass" || $5 == "fake PC user" || $5 == "MOK proof VM" || $5 == "install key trial" || $5 == "forge coquille" || $5 ~ /^forge coquille-wt-/ { next }
  { print $5 }
  END { exit bad ? 2 : 0 }'
