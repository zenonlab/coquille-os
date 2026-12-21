# A VM route that wants the coquille started with NO language blanks the locale variables with an EMPTY value
# (`set-environment LANG= …`), never by `unset-environment` before the restart. Paid on 05/12/2026: LANG read from
# /etc/locale.conf stays in the user manager after `unset-environment`, the coquille came back French and route 72 was
# RED (« no language set, Settings not English »). An empty value overrides it and counts as unset (gettext, i18n.rs;
# unit case « all blank = a fresh English system »). Since 07/12/2026 route 72 changes the language LIVE through
# Settings, without any restart: the rule stays for any route that restarts under another language.
# couvre: tests/vm
# sabotage: a route restarting after `unset-environment LANG`; the same with an empty LANG= left alone
. "$(dirname "$0")/commun.sh"
juger() {   # juger <route folder> : one line per fault, empty when sound
  awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*relancer[[:space:]]+unset-environment.*(LANG|LC_)/ { print FILENAME ": restart after unset-environment of the locale (it cannot blank /etc/locale.conf)" }
  ' "$1"/*.sh
}
r=$(juger "$racine/tests/vm")
[ -z "$r" ] && ok "VM routes blank the language with empty values, never by unset-environment" || ko "language blanking: $r"
d=$(mktemp -d)
mkdir "$d/a" "$d/b"
printf 'relancer unset-environment LANG LANGUAGE LC_ALL LC_MESSAGES\n' > "$d/a/99-essai.sh"
printf 'relancer set-environment LANG= LANGUAGE= LC_ALL= LC_MESSAGES=\n' > "$d/b/99-essai.sh"
[ -n "$(juger "$d/a")" ] && [ -z "$(juger "$d/b")" ] \
  && ok "language blanking judge: unset-environment restart seen RED, empty values left alone" || ko "language blanking judge BLIND"
rm -rf "$d"
exit $rouge
