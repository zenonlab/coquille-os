# EVERY COMMAND OF THE INITRAMFS PATH IS CARRIED BY THE IMAGE (17/12/2026, fake PC: `revenir.sh --device` ran `id`,
# absent from the image, « id: command not found », the return to the snapshot was refused and the boot went on
# unchanged). coquille/essai-demarrage.sh and outils/revenir.sh run in the initramfs; each command they call must be a
# shell builtin or keyword, a function of the script, the shell itself, or an `add_binary` of
# coquille/initcpio-install-coquille-essai: never left to the busybox applet set, which no one here controls.
# A line that never runs in the initramfs says so at its end: `# not in the initramfs: <reason>`.
# Read: code outside quotes, and the `$(...)` inside double quotes; single quotes and comments are text.
# couvre: coquille/essai-demarrage.sh outils/revenir.sh coquille/initcpio-install-coquille-essai
# sabotage: a command the image does not carry ; an add_binary removed
. "$(dirname "$0")/commun.sh"
juge() {   # juge <install hook> <script>...: one line per command not carried
  carried=$(sed -n 's/^[[:space:]]*add_binary[[:space:]]\{1,\}\([^[:space:]]*\).*/\1/p' "$1" | sed 's|.*/||' | tr '\n' ' ')
  shift
  for s in "$@"; do
    awk -v carried=" $carried " -v file="$s" '
      BEGIN {
        n = split("echo printf read set exit return cd trap shift case esac if then else elif fi for while until do done in [ test true false local export unset : . eval exec wait command type kill pwd umask break continue ! { } sh", b, " ")
        for (i = 1; i <= n; i++) ok[b[i]] = 1
      }
      /^[[:space:]]*#/ || /# not in the initramfs: / { next }
      { lines[NR] = $0; if (match($0, /^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*\(\)/)) { f = substr($0, RSTART, RLENGTH); sub(/^[[:space:]]*/, "", f); sub(/\(\)$/, "", f); ok[f] = 1 } }
      END {
        for (l = 1; l <= NR; l++) {
          if (!(l in lines)) continue
          s = lines[l]; code = ""; q = ""; depth = 0
          # Keep code outside quotes and the $(...) inside double quotes; blank the rest; stop at a comment.
          for (i = 1; i <= length(s); i++) {
            c = substr(s, i, 1)
            if (q == "'"'"'") { if (c == "'"'"'") q = ""; code = code " "; continue }
            if (q == "\"" && depth == 0) {
              if (c == "\"") { q = ""; code = code " "; continue }
              if (c == "$" && substr(s, i + 1, 1) == "(") { depth = 1; code = code " $("; i++; continue }
              if (c == "\\") i++
              code = code " "; continue
            }
            if (depth > 0) { if (c == "(") depth++; if (c == ")") { depth--; if (depth == 0) { code = code ") "; continue } } code = code c; continue }
            if (c == "\\") { code = code " "; i++; continue }
            if (c == "'"'"'" || c == "\"") { q = c; code = code " "; continue }
            if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:]]/)) break
            code = code c
          }
          gsub(/\$\{[^}]*\}/, "$v", code); gsub(/\$\(\([^)]*\)\)/, "$a", code)
          gsub(/\$\(/, " ; ", code); gsub(/\|\||&&|[|;&(){}`]/, " ; ", code)
          np = split(code, piece, " ; ")
          for (p = 1; p <= np; p++) {
            nw = split(piece[p], w, /[[:space:]]+/)
            for (k = 1; k <= nw; k++) {
              x = w[k]
              if (x == "" || x ~ /^(if|then|else|elif|do|while|until|!)$/) continue
              if (x ~ /^-/ || (x ~ /[=*$"<>\/\[\]0-9]/ && x != "[")) break
              if (!(x in ok) && index(carried, " " x " ") == 0) printf "%s:%d: `%s` is not carried by the image (add_binary)\n", file, l, x
              break
            }
          }
        }
      }' "$s"
  done
}
h=$racine/coquille/initcpio-install-coquille-essai
m=$(juge "$h" "$racine/coquille/essai-demarrage.sh" "$racine/outils/revenir.sh")
[ -z "$m" ] && ok "initramfs path: every command of essai-demarrage.sh and revenir.sh is carried by the image" || ko "$(echo "$m" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/^sync$/sync; hexdump -n 1 \/dev\/null/' "$racine/coquille/essai-demarrage.sh" > "$t/a.sh"
grep -v '^[[:space:]]*add_binary id$' "$h" > "$t/h"
a=$(juge "$h" "$t/a.sh"); b=$(juge "$t/h" "$racine/outils/revenir.sh")
case "$a|$b" in *"\`hexdump\`"*"|"*"\`id\`"*) ok "initramfs guard seen red on its two sabotages" ;;
  *) ko "initramfs guard BLIND: « $a » « $b »" ;; esac
rm -rf "$t"
exit $rouge
