#!/bin/sh
# OFFICIAL `main` branch of the private repository on GitHub (the `origin` remote) (operator, 01/12/2026: « the official repository,
# on which everything must pass all the tests to be validated »). SINGLE DOOR to `main`: only sends the current
# commit there IF the three proofs are met, otherwise says which one is missing and sends nothing (code 0: this is not
# an error: the « llama-local sauvegarde » scheduled task pushes ALL the work to `sauvegarde/<machine>` every
# 30 min):
#   1. EVERY queue test has a green that still holds for HEAD's tree, none red, none waiting: asked to assay itself
#      (`assay proven`, C38: the same marks and selector as a run);
#   2. the static checks and the Rust tests are green on that very tree (their step marks);
#   3. clean folder (what leaves is exactly what was tested).
# 🛑 Never `.git/assay/full` again (24/12/2026): it certifies one unbroken LOCAL run of the whole suite, which no
# longer exists since the queue plays on GitHub and only what changed is replayed; `main` had never been published.
# 🛑 Never --force: `main` only moves by fast-forward. Never a push to `main` anywhere other than this script.
# Usage: sh publier.sh  (started alone at each exit of the bench: assay.conf's `on-exit`).
set -u
cd "$(dirname "$0")" || exit 2
# 🛑 Under WSL (the bench), git MUST be Windows' one: only it has the GitHub credentials (measured on 01/12).
. coquille/outils/lieux.sh; G=$(programme_windows git.exe) || G=git   # never by bare name: no Windows PATH in a unit (guard 126)
m=$(etat_git .)/assay; tete=$("$G" rev-parse HEAD); arbre=$("$G" rev-parse "HEAD^{tree}")
manque() { echo "official: $(echo "$tete" | cut -c1-7) NOT published on main: $1"; exit 0; }
# 🛑 A proof is worth a TREE, never a commit nor the folder: files changed during a suite had been certified (04/12).
preuve=$(assay proven 2>&1) || manque "$(echo "$preuve" | grep -E '^(NOT PROVEN|REFUSED)' | tr '\n' ' ' | cut -c1-300)"
for e in statique rust; do
  { read -r vert _ < "$m/$e"; } 2>/dev/null || vert=""   # braces: the error of a missing file is silenced too
  [ "$vert" = "$arbre" ] || manque "step $e not green on this commit's tree"
done
[ -z "$("$G" status --porcelain)" ] || manque "uncommitted work"
GIT_TERMINAL_PROMPT=0 "$G" push -q origin "$tete:refs/heads/main" && echo "official: main = $(echo "$tete" | cut -c1-7) (every test green on its tree)"
