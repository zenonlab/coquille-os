#!/bin/sh
# WSL half of the hand-over (outils/passer-a-linux.ps1, admin door, disk handed to WSL by outils/disque-wsl.ps1):
# brings the Linux disk's arch-config UP TO DATE with this repository, then leaves the hand-over file that the first
# Linux session reads (outils/claude-demarrage.sh: Claude started ONCE on the goal prompt).
# Usage (root): printf '%s\n' "<goal prompt>" | sh outils/passage-linux.sh <GPT guid of the Linux disk> <this repository>
# 🛑 Fast-forward ONLY: the copy on the Linux disk never loses a commit of its own. Commits of its own = code 5 with
#    a bundle of them for Windows (passer-a-linux.ps1 merges it, then plays the hand-over again).
# 🛑 This repository must be clean (no tracked file modified): uncommitted work would silently stay on Windows.
# 🛑 Everything written on the Linux disk keeps the OWNER of that user's home (uid read on the disk, never assumed).
# ⚠️ Read-only on Windows' side; on the Linux side only @home is mounted, unmounted at the end (trap).
set -eu
guid=${1:?"GPT GUID of the Linux disk"}; depot=${2:?"this repository (WSL path)"}
refus() { echo "REFUSED: $*"; exit 2; }
IFS= read -r invite || true; invite=$(printf '%s' "$invite" | tr -d '\r' | sed '1s/^\xEF\xBB\xBF//')
[ -n "$invite" ] || refus "goal prompt expected on standard input"
sale=$(git -C "$depot" -c safe.directory='*' -c core.autocrlf=false status --porcelain --untracked-files=no) || refus "git status of $depot failed"
[ -z "$sale" ] || refus "$depot has uncommitted changes: commit them first"
disque=$(sh "$(dirname "$0")/disque-gpt.sh" "$guid" 2>&1) || refus "$disque (disk handed over?)"
parts=$(sh "$(dirname "$0")/disque-gpt.sh" partitions "$disque")
! printf '%s\n' "$parts" | cut -f3 | grep -qx crypto_LUKS || refus "the Linux disk is encrypted: nothing can be handed over from Windows"
racine=$(printf '%s\n' "$parts" | awk -F'\t' '$3=="btrfs"{print $1; exit}')
[ -n "$racine" ] || refus "no btrfs partition on $disque"
m=$(mktemp -d /mnt/passage.XXXXXX)
# 🛑 The trap runs with `set +e` (under set -e a failed umount stopped it before rmdir) and a failed umount is a
#    REFUSAL (code 3): the disk is about to go back to Windows, it must never leave WSL still mounted.
trap 's=$?; set +e; if ! mountpoint -q "$m" || umount "$m"; then rmdir "$m"; exit $s; fi; echo "REFUSED: $m still mounted"; exit 3' EXIT
mount -o subvol=@home "$racine" "$m" || refus "@home of $racine not mountable"
clone=""; for c in "$m"/*/Desktop/arch-config; do [ -d "$c/.git" ] && { clone=$c; break; }; done
[ -n "$clone" ] || refus "no Desktop/arch-config in a home of $racine"
maison=$(dirname "$(dirname "$clone")"); proprio=$(stat -c %u:%g "$maison")
# 🛑 gc.auto=0 and maintenance.auto=false: a merge starts a DETACHED `git gc --auto` that keeps @home busy, the
#    umount failed and the script ended in code 32 after « PASSAGE OK » (measured 08/12 on a throwaway disk).
g() { git -C "$clone" -c safe.directory='*' -c gc.auto=0 -c maintenance.auto=false "$@"; }
avant=$(g rev-parse --short HEAD)
g fetch -q "$depot" HEAD || refus "fetch from $depot failed"
# Linux copy with commits of its own (work done under Linux): they go BACK first, never lost, never refused. A bundle
# in this repository's git folder (code 5, nothing changed on the Linux disk); passer-a-linux.ps1 merges it with
# Windows' own git and hooks, then plays the hand-over again, which is then a fast-forward (09/12/2026).
if ! g merge -q --ff-only FETCH_HEAD 2>/dev/null; then
  retour="$(git -C "$depot" -c safe.directory='*' rev-parse --absolute-git-dir)/linux-retour.bundle"
  g bundle create -q "$retour" HEAD ^FETCH_HEAD || refus "the Linux copy cannot fast-forward and has nothing to give back (uncommitted work on Linux?)"
  echo "LINUX AHEAD: $(g rev-list --count FETCH_HEAD..HEAD) commit(s) of the Linux copy written to $retour"
  exit 5
fi
chown -R "$proprio" "$clone"
# THE OTHER PROJECTS (23/12/2026): the commits made under Linux go back to Windows' repositories (linux/<branch>), then
# the ones already on the Linux disk move forward. As the user of that home: nothing written as root. A project that
# fails is said and never holds the hand-over back: its commits stay where they are, on both sides.
fenetres=$(dirname "$(dirname "$depot")"); lettre=$(printf %s "$fenetres" | sed -n 's|^/mnt/\([a-z]\)/.*|\1|p' | tr a-z A-Z)
projets() { setpriv --reuid="${proprio%:*}" --regid="${proprio#*:}" --clear-groups env HOME="$maison" sh "$(dirname "$0")/repliquer-projets.sh" "$@" || echo "PROJECTS: some did not follow (named above)"; }
projets --retour "$maison" "$fenetres"
projets --existants "$fenetres" "$lettre:${fenetres#/mnt/?}"
etat="$maison/.local/state"; mkdir -p "$etat"
printf '%s\n' "$invite" > "$etat/claude-passage"; chmod 600 "$etat/claude-passage"
chown "$proprio" "$maison/.local" "$etat" "$etat/claude-passage"
echo "PASSAGE OK: $(basename "$maison")'s arch-config $avant -> $(g rev-parse --short HEAD), goal prompt left for the first session"
