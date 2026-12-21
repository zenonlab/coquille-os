#!/bin/sh
# Runs a command in the preview VM (official « basic » Arch image: user arch, password arch).
# Address = the VM's UNIX socket, through the ssh config vm_demarrer.sh wrote (lieux.sh, VM_SSH_CONF); never a
# port (guard 121). Config missing = VM never started since WSL started: named, code 255 like any SSH failure.
. "$(dirname "$0")/coquille/outils/lieux.sh"
[ -r "$VM_SSH_CONF" ] || { echo "ROUGE: no ssh config for the preview VM ($VM_SSH_CONF): start it with vm_demarrer.sh" >&2; exit 255; }
exec sshpass -p arch ssh -F "$VM_SSH_CONF" arch-apercu "$@"
