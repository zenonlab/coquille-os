#!/bin/sh
# OFFICIAL `main` branch of the private repository on GitHub (the `origin` remote) (operator, 01/12/2026: « the official repository,
# on which everything must pass all the tests to be validated »). SINGLE DOOR to `main`: only sends the current
# commit there IF the three proofs are met, otherwise says which one is missing and sends nothing (code 0: this is not
# an error: the « llama-local sauvegarde » scheduled task pushes ALL the work to `sauvegarde/<machine>` every
# 30 min):
#   1. full bench suite FINISHED on THIS commit (`.git/assay/full`, set by assay at the end of the background suite);
#   2. no red or waiting route (`.git/assay/queued-red`, `.git/assay/queued` empty);
#   3. clean folder (what leaves is exactly what was tested).
# 🛑 Never --force: `main` only moves by fast-forward. Never a push to `main` anywhere other than this script.
# Usage: sh publier.sh  (started alone at each exit of the bench: assay.conf's `on-exit`).
set -u
cd "$(dirname "$0")" || exit 2
# 🛑 Under WSL (the bench), git MUST be Windows' one: only it has the GitHub credentials (measured on 01/12).
. coquille/outils/lieux.sh; G=$(programme_windows git.exe) || G=git   # never by bare name: no Windows PATH in a unit (guard 126)
m=$(etat_git .)/assay; tete=$("$G" rev-parse HEAD); arbre=$("$G" rev-parse "HEAD^{tree}")
manque() { echo "official: $(echo "$tete" | cut -c1-7) NOT published on main: $1"; exit 0; }
# 🛑 The full suite certifies a TREE (assay, C12: measured again after each test, « mixed » if it changed), never a
# commit: comparing to the commit published a tree nobody had tested whole (files changed during the suite).
{ read -r teste _ < "$m/full"; } 2>/dev/null || teste=""   # braces: the error of a missing file is silenced too
[ "$teste" = "$arbre" ] || manque "full suite never finished on this commit's tree"
[ -s "$m/queued-red" ] && manque "red routes: $(tr '\n' ' ' < "$m/queued-red")"
[ -s "$m/queued" ] && manque "routes waiting: $(wc -l < "$m/queued")"
[ -z "$("$G" status --porcelain)" ] || manque "uncommitted work"
GIT_TERMINAL_PROMPT=0 "$G" push -q origin "$tete:refs/heads/main" && echo "official: main = $(echo "$tete" | cut -c1-7) (full bench green)"
