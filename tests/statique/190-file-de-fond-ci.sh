# THE BACKGROUND QUEUE ON GITHUB (21/12/2026): outils/image-banc.sh builds the bench VM's disk from nothing,
# tests/ci/file-de-fond.sh plays the steps inside an Arch container, .github/workflows/file-de-fond.yml starts it.
# Rules held here: the disk script never overwrites a disk (the hand-made one carries the operator's environment),
# reads the frozen archive date in vm_theme.sh (one source, never a date of its own); the CI script refuses outside
# GitHub (it removes the checkout's public key); the workflow never runs on a push (tens of minutes each) and calls
# each step the CI script knows, and only those.
# The remote template (tests/ci/distant.sh) never sends a tree that is not HEAD's: UNKNOWN (3), named.
# couvre: outils/image-banc.sh tests/ci/file-de-fond.sh tests/ci/distant.sh .github/workflows/file-de-fond.yml vm_theme.sh
# sabotage: the archive date written in image-banc.sh
# sabotage: a concurrency group with cancel-in-progress in the workflow
. "$(dirname "$0")/commun.sh"
s=$racine/outils/image-banc.sh; c=$racine/tests/ci/file-de-fond.sh; w=$racine/.github/workflows/file-de-fond.yml
t=$(mktemp -d); : > "$t/disque.qcow2"
sortie=$(sh "$s" "$t/disque.qcow2" 2>&1); code=$?
[ "$code" = 2 ] && has "$sortie" 'never overwritten' && ok "bench disk: an existing disk is refused" \
  || ko "bench disk: an existing disk was not refused (code $code: $sortie)"
date_ecrite() { grep -v '^ *#' "$1" | grep -cE '[0-9]{4}/[0-9]{2}/[0-9]{2}'; }
[ "$(date_ecrite "$s")" = 0 ] && grep -q "^archive=.*ARCHIVE=.*vm_theme[.]sh" "$s" \
  && ok "bench disk: archive date read in vm_theme.sh" || ko "bench disk: archive date not read in vm_theme.sh (one source)"
sed 's|^archive=.*|archive=2026/11/29|' "$s" > "$t/sabote.sh"
[ "$(date_ecrite "$t/sabote.sh")" != 0 ] && ok "bench disk guard seen red on a written date" || ko "bench disk guard BLIND to a written date"
sortie=$(env -u GITHUB_ACTIONS sh "$c" outils 2>&1); code=$?
[ "$code" = 2 ] && has "$sortie" 'CI only' && ok "CI queue: refused outside GitHub" || ko "CI queue: ran outside GitHub (code $code)"
grep -qE '^ *(push|pull_request|schedule):' "$w" && ko "CI queue: the workflow starts on push, pull request or schedule" \
  || ok "CI queue: started by hand only (workflow_dispatch)"
etapes=$(sed -n 's/^\([a-z]*\))$/\1/p' "$c" | sort | tr '\n' ' ')
appelees=$(sed -n 's|.*tests/ci/file-de-fond[.]sh \([a-z]*\)$|\1|p' "$w" | sort | tr '\n' ' ')
[ -n "$etapes" ] && [ "$etapes" = "$appelees" ] && ok "CI queue: the workflow calls every step ($etapes)" \
  || ko "CI queue: steps « $etapes » against workflow « $appelees »"
sortie=$(ASSAY_TREE=0000000000000000000000000000000000000000 sh "$racine/tests/ci/distant.sh" 'true' 2>&1); code=$?
[ "$code" = 3 ] && has "$sortie" "is not HEAD's" && ok "remote template: a tree other than HEAD's is UNKNOWN, never sent" \
  || ko "remote template: a foreign tree was not refused as UNKNOWN (code $code: $sortie)"
# Anchor of spec/Remote.tla: the run checks out the commit its caller published and prints it, the caller refuses
# any other, and no concurrency group lets one dispatch end another caller's run.
remote_run_plays_its_own_commit() {  # $1 workflow, $2 remote template
  ! grep -q 'cancel-in-progress' "$1" && grep -qE 'ref: [$][{][{] *inputs[.]sha *[}][}]' "$1" \
    && grep -q 'assay-remote-commit: ' "$1" && grep -q 'assay-remote-commit: [$]sha' "$2"
}
d=$racine/tests/ci/distant.sh
remote_run_plays_its_own_commit "$w" "$d" && ok "remote: the run plays its caller's commit, never cancelled by another" \
  || ko "remote: the run may play another commit or be cancelled by another dispatch (spec/Remote.tla)"
sed 's/^permissions:/concurrency:\n  group: q\n  cancel-in-progress: true\npermissions:/' "$w" > "$t/annule.yml"
remote_run_plays_its_own_commit "$t/annule.yml" "$d" && ko "remote guard BLIND to cancel-in-progress" \
  || ok "remote guard seen red on cancel-in-progress"
rm -rf "$t"
exit $rouge
