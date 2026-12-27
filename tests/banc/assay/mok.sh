#!/bin/sh
# assay's `mok` step (11/12/2026): the end-to-end proof of the key staged from Windows (outils/prouver-mok.sh).
#   sh tests/banc/assay/mok.sh choisir   prints « preuve » when a file of the path changed since the step's last green
#                                        (no base yet = « preuve »), nothing otherwise
#   sh tests/banc/assay/mok.sh preuve    runs the whole proof (VM with the factory Microsoft keys, real MokManager)
# 🛑 Path = the files whose change can break the real enrolment. If you add a file to that path (a script the staging
#    calls), you MUST add it to $chemin: a change outside the list is never proven (guard 142 checks the list).
# 🛑 Native Linux (no Windows beside, POWERSHELL empty): nothing selected, ON PURPOSE: the staging is a Windows tool and
#    the proof runs its real Windows code. Declared, never a green: the step simply does not exist there.
# remade-when: bench
chemin="outils/mok-depuis-windows.ps1 outils/esp-linux.ps1 outils/linux-gpt.ps1 outils/poser-shim.sh outils/prouver-mok.sh outils/mok-ecrans.sh"
case ${1:-} in
  choisir)
    . "$PWD/coquille/outils/lieux.sh"
    [ -n "${POWERSHELL:-}" ] || exit 0
    if [ -z "${ASSAY_BASE:-}" ] || [ -z "${ASSAY_TREE:-}" ]; then echo preuve; exit 0; fi
    # shellcheck disable=SC2086 # $chemin is a word list on purpose
    git -C "$PWD" -c safe.directory='*' diff --quiet "$ASSAY_BASE" "$ASSAY_TREE" -- $chemin || echo preuve
    exit 0 ;;
  *) sh outils/prouver-mok.sh tout ;;
esac
