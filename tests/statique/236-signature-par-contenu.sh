#!/bin/sh
# WHAT GRUB READS IS SIGNED AS IT IS, WHATEVER ITS DATE (30/12/2026, the operator's real PC, found by the rehearsal before he
# restarted): pacman gives a file the date it was built. amd-ucode.img came with an update, older than the signature of the file
# it replaced; the signer compared dates, said « already signed », and GRUB refused to start Linux (« bad signature »).
#   1. outils/grub-signer.sh PLAYED on a /boot of files with a gpg that writes the sum of what it signs: new content under an old
#      date, .sig damaged or copied, record lost ⇒ signed again; nothing changed ⇒ nothing written (no loop of grub-signer.path);
#   2. pacman's hook: every transaction, shipped, ranked after sbctl (it rewrites the kernel) and before the snapshot.
# The real start is played by outils/repetition.ps1 on the installed disk.
# couvre: outils/grub-signer.sh coquille/grub-signer.hook coquille/PKGBUILD
# sabotage: judged by the date ; .sig not looked at ; everything signed at every pass ; hook after the snapshot ; hook before sbctl ; hook for one package ; hook not shipped
. "$(dirname "$0")/commun.sh"
S="$racine/outils/grub-signer.sh"; H="$racine/coquille/grub-signer.hook"; P="$racine/coquille/PKGBUILD"; t=$(mktemp -d); mkdir "$t/bin"
cat > "$t/bin/gpg" <<'G'
#!/bin/sh
while [ $# -gt 1 ]; do [ "$1" != -o ] || o=$2; shift; done
[ -e "$1" ] && sha256sum < "$1" > "$o"
G
chmod +x "$t/bin/gpg"
joue() {   # joue <signer>: what goes wrong on a /boot of files
  d=$(mktemp -d "$t/dXXXXXX"); b=$d/boot; mkdir -p "$b/grub" "$d/key"
  sed "s#/var/lib/grub-gpg#$d/key#; s#find /boot #find $b #g" "$1" > "$d/s.sh"
  passe() { PATH="$t/bin:$PATH" sh "$d/s.sh" 2>&1 | sed -n 's/.*: \([0-9]*\) file.*/\1/p'; }
  bon() { for f in "$b"/ucode.img "$b"/vmlinuz "$b"/grub/grub.cfg; do [ "$(sha256sum < "$f")" = "$(cat "$f.sig" 2>/dev/null)" ] || echo "$1: ${f##*/} left with a wrong signature"; done; }
  echo 1 > "$b/ucode.img"; echo 1 > "$b/vmlinuz"; echo 1 > "$b/grub/grub.cfg"
  [ "$(passe)" = 3 ] || echo "first pass: not everything signed"; bon first
  [ "$(passe)" = 0 ] || echo "nothing changed, yet it writes (loop of grub-signer.path)"
  echo 2 > "$b/ucode.img"; touch -d 2020-01-01 "$b/ucode.img"; passe > /dev/null; bon "new content, old date"
  cp "$b/vmlinuz" "$d/v"; echo x > "$b/vmlinuz.sig"; passe > /dev/null; bon "damaged .sig"
  rm "$d/key/signed"; echo 3 > "$b/grub/grub.cfg"; touch -d 2020-01-01 "$b/grub/grub.cfg"; passe > /dev/null; bon "record lost"
  : > "$b/gone.new"; passe > /dev/null; rm "$b/gone.new"; [ "$(passe)" = 0 ] || echo "a temporary file gone: signed again for ever"; }
crochet() {   # crochet <hook> <PKGBUILD>
  grep -qx 'Target = [*]' "$1" && grep -qx 'When = PostTransaction' "$1" && [ "$(grep -c '^Operation' "$1")" = 3 ] || echo "a transaction can end with /boot unsigned"
  n=$(sed -n 's#.*install -Dm644 grub-signer[.]hook .*/usr/share/libalpm/hooks/\([^"]*\)".*#\1#p' "$2"); [ -n "$n" ] || { echo "hook not shipped"; return; }
  [ "$(printf '%s\n' zz-snap-pac-post.hook "$n" zz-sbctl.hook | sort | tr '\n' ' ')" = "zz-sbctl.hook $n zz-snap-pac-post.hook " ] || echo "hook out of rank: $n"; }
f=$(joue "$S"; crochet "$H" "$P")
[ -z "$f" ] && ok "what GRUB reads is signed by its content, at the end of every transaction" || ko "$(echo "$f" | tr '\n' ';')"
a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
sed 's/ > "$t\/due"$/ | while read -r f; do [ "$f" -nt "$f.sig" ] \&\& echo "$f"; done > "$t\/due"; rm -f "$g\/x"/' "$S" > "$t/x"; [ "$(cat "$S")" != "$(cat "$t/x")" ] || a="$a [date: nothing sabotaged]"; s "$(joue "$t/x")" "judged by the date"
sed 's/sum\[$0 ".sig"\]/"-"/; s/ s\[f ".sig"\] / "-" /' "$S" > "$t/x"; s "$(joue "$t/x")" ".sig not looked at"
sed 's/^  mv "$g\/signed.new".*/  :/' "$S" > "$t/x"; s "$(joue "$t/x")" "everything signed at every pass"
sed 's/zz-sign-grub/zzz-sign-grub/' "$P" > "$t/x"; s "$(crochet "$H" "$t/x")" "hook after the snapshot"
sed 's/zz-sign-grub/90-sign-grub/' "$P" > "$t/x"; s "$(crochet "$H" "$t/x")" "hook before sbctl"
sed 's/^Target.*/Target = linux/' "$H" > "$t/x"; s "$(crochet "$t/x" "$P")" "hook for one package"
sed '/grub-signer[.]hook/d' "$P" > "$t/x"; s "$(crochet "$H" "$t/x")" "hook not shipped"
rm -rf "$t"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
