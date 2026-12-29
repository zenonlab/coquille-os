#!/bin/sh
# WHAT A REPLACEMENT ERASES, judged on the disk itself (28/12/2026: an old Linux could not be replaced, its disk was skipped
# without a word). The launcher on Windows names the partitions (Get-BlocLinux, linux-gpt.ps1); this second lock asks the disk
# again and refuses whatever is not exactly « Linux's startup partition and all that follows it, Linux's alone, to the end ».
# Usage: sh outils/linux-a-remplacer.sh <disk> <GPT partition GUID>[,<GUID>...]
#   stdout: « -d <n> [-d <n>...] <GUID of the startup partition> », ready for sgdisk; or REFUSED on stdout, code 2.
# 🛑 READS ONLY. installer.sh erases, after its last refusal. Guard 231 plays it on disks that are files.
# 🛑 The kind of a partition is the name sgdisk gives its type (« Linux filesystem », « Linux x86-64 root (/) »...): never a
#    second list of GPT types beside linux-gpt.ps1.
set -eu
disque=${1:?"disk"}; voulus=$(printf '%s' "${2:?"GPT GUIDs of the partitions to erase"}" | tr 'a-f,' 'A-F ')
non() { echo "REFUSED: $*, nothing erased"; exit 2; }
table=$(for n in $(sgdisk -p "$disque" | awk '/^ +[0-9]+ /{print $1}'); do
  sgdisk -i "$n" "$disque" | awk -v n="$n" '
    /^Partition GUID code:/ { k = index($0, "(Linux ") ? "linux" : index($0, "(EFI ") ? "esp" : "other" }
    /^Partition unique GUID:/ { g = toupper($4) }
    /^First sector:/ { s = $3 }
    END { print s, n, k, g }'
done | sort -n)
sortie=$(printf '%s\n' "$table" | awk -v voulus="$voulus" '
  BEGIN { nb = split(voulus, v, " "); for (i = 1; i <= nb; i++) veut[v[i]] = 1 }
  { if ($4 in veut) { vu++
      if (vu == 1) { if ($3 != "esp") { print "partition no." $2 " is not a startup partition"; exit }; esp = $4 }
      else if ($3 != "linux") { print "partition no." $2 " is not Linux\047s"; exit }
      d = d "-d " $2 " " }
    else if (vu) { print "partition no." $2 " lies after the old Linux and was not named"; exit }
    else if ($3 == "linux") { print "another Linux partition, no." $2 ", lies before"; exit } }
  END { if (vu != nb || nb < 2) print "the partitions named are not the ones of this disk"; else print "OK " d esp }' | sed -n 1p)
case $sortie in "OK "*) echo "${sortie#OK }" ;; *) non "$sortie" ;; esac
