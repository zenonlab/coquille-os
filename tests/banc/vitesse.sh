# Production speed between two dates (git log): sh tests/banc/vitesse.sh "2026-11-30 01:25" ["end"]. Reference: vitesse.txt.
cd "$(dirname "$0")/../.." || exit 1
mesure() {  # mesure <name> <since> <until>
  h=$(git log --since="$2" --until="$3" --format='%ad' --date=format:'%d%H' | sort -u | wc -l)
  c=$(git log --since="$2" --until="$3" --format=%h | wc -l)
  src=$(git log --since="$2" --until="$3" --numstat --format= -- coquille/src coquille/theme | awk '{s+=$1+$2} END{print s+0}')
  tst=$(git log --since="$2" --until="$3" --numstat --format= -- tests | awk '{s+=$1+$2} END{print s+0}')
  echo "$1: active hours $h, commits $c, coquille code lines $src ($((src / (h ? h : 1)))/h), test lines $tst"
}
mesure "$1 -> ${2:-maintenant}" "$1" "${2:-2099-01-01}"
