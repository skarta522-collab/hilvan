#!/usr/bin/env bash
# m.sh plan <l> | m.sh mano <l> <i> | m.sh cierre
set -uo pipefail
export GIT_TERMINAL_PROMPT=0; L=${2:-a}; O=$([ "$L" = a ] && echo b || echo a); UMBRAL=6; MIN=4; T=${RUNNER_TEMP:-/tmp}
trae() { git fetch -q --depth 1 --filter=blob:none origin +refs/heads/q:refs/q 2>/dev/null; git ls-remote origin 'refs/m/*' 'refs/r/*' > "$T/refs" 2>/dev/null; git ls-tree --name-only refs/q a/ b/ x/ > "$T/cola" 2>/dev/null; }
hay() { grep -q "refs/$1$" "$T/refs"; }
quedan() { grep "^$1/.*\.bin$" "$T/cola" | while read -r f; do n=${f#*/}; i=${n%%.*}; hay "r/$1/$i" || hay "m/$1/$i" || echo "$f"; done; }
c() { openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -pass env:K "$@" 2>/dev/null; }
vacio=$(git hash-object -w -t tree /dev/null)
nudo() { GIT_AUTHOR_NAME=hilvan GIT_AUTHOR_EMAIL=hilvan@localhost GIT_COMMITTER_NAME=hilvan GIT_COMMITTER_EMAIL=hilvan@localhost git commit-tree "$1" -m "$2"; }
toma() { # marca un trabajo; solo una mano puede crear la marca
  local f=$1 n i; n=${f#*/}; i=${n%%.*}; git push -q --force-with-lease="refs/m/${f%%/*}/$i:" origin "$(nudo "$vacio" "$2 $(date +%s) $RANDOM"):refs/m/${f%%/*}/$i" 2>/dev/null; }
vencidas() { # marca de una mano que se cayó: pasados 40 minutos sin resultado, el trabajo vuelve a la fila
  grep 'refs/m/' "$T/refs" | while read -r s r; do hay "r/${r#refs/m/}" && continue; git fetch -q --depth 1 origin "$s" 2>/dev/null || continue; [ $(( $(date +%s) - $(git log -1 --format=%ct "$s") )) -gt 2400 ] && git push -q --force-with-lease="$r:$s" origin ":$r" 2>/dev/null; done; }
haz() { # hace un trabajo y guarda el resultado cifrado
  local f=$1 l=${1%%/*} n i x w t0; n=${f#*/}; i=${n%%.*}; x=${n#*.}; x=${x%.bin}; w="$T/t/$i"; mkdir -p "$w" "$T/x/$x" "$w.s"; t0=$(date +%s)
  if [ "$x" != 0 ] && [ ! -f "$T/x/$x/.ok" ]; then git cat-file blob "refs/q:x/$x.bin" | c -d | tar xz -C "$T/x/$x" 2>/dev/null && touch "$T/x/$x/.ok"; fi
  git cat-file blob "refs/q:$f" | c -d | tar xz -C "$w" 2>/dev/null; local e=1 v
  for v in 1 2; do ( cd "$w" && env -u K -u GH X="$T/x/$x" S="$w.s" timeout 600 bash haz.sh ) >> "$w.s/log.txt" 2>&1; e=$?; [ $e = 0 ] && break; done
  printf '{"id":"%s","de":"%s","hizo":"%s","mano":%s,"salida":%s,"vueltas":%s,"inicio":%s,"fin":%s}\n' "$i" "$l" "$L" "$3" "$e" "$v" "$t0" "$(date +%s)" > "$w.s/_.json"
  tar cz -C "$w.s" . | c -salt -out "$T/s.bin"; local b t; b=$(git hash-object -w "$T/s.bin"); t=$(printf '100644 blob %s\ts.bin\n' "$b" | git mktree)
  for v in 1 2 3; do git push -q -f origin "$(nudo "$t" "$i"):refs/r/$l/$i" 2>/dev/null && break; sleep $((v * 4)); done; rm -rf "${T:?}/t/${i:?}" "${T:?}/t/${i:?}.s"; }
case $1 in
  plan)
    trae; vencidas; trae; mio=$(quedan "$L" | wc -l); otro=$(quedan "$O" | wc -l); usa=0; usa1=0; mia=0
    for r in $(gh api "repos/$GITHUB_REPOSITORY/actions/runs?per_page=30" -q '.workflow_runs[]|select(.status!="completed")|"\(.id):\(.name)"' 2>/dev/null); do k=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/${r%%:*}/jobs?per_page=60" -q '[.jobs[]|select(.status!="completed" and (.name|startswith("b")))]|length' 2>/dev/null); [[ "$k" =~ ^[0-9]+$ ]] || k=0; usa=$((usa + k)); [ "${r#*:}" = b ] || usa1=$((usa1 + k)); [ "${r#*:}" != "$L" ] || mia=$((mia + k)); done
    # 20 trabajos a la vez en toda la cuenta; el carril a no deja nunca al b con menos de MIN, y al revés
    if [ "$mio" -gt 0 ]; then m=$(( mio < 8 ? mio : 8 )); [ "$L" = a ] && l=$((20 - MIN - usa1)) || l=$((20 - usa)); [ "$l" -lt "$MIN" ] && l=$MIN; [ "$m" -gt "$l" ] && m=$l; [ "$m" -gt $((8 - mia)) ] && m=$((8 - mia)); [ "$m" -lt 1 ] && m=1 # si ya hay manos mías trabajando, solo completa hasta 8
    elif [ "$otro" -ge "$UMBRAL" ]; then m=$(( otro / 2 < 8 ? otro / 2 : 8 )); l=$((20 - MIN - usa)); [ "$m" -gt "$l" ] && m=$l; [ "$m" -gt $((8 - mia)) ] && m=$((8 - mia)); [ "$m" -lt 0 ] && m=0
    else m=0; fi
    echo "n=$(python3 -c "print(list(range($m)))")";;
  mano)
    fin=$(( $(date +%s) + 16200 )); sleep "0.$((RANDOM % 9))"
    while [ "$(date +%s)" -lt "$fin" ]; do
      trae; f=$(quedan "$L" | shuf -n 1); if [ -z "$f" ]; then [ "$(quedan "$O" | wc -l)" -ge "$UMBRAL" ] || [ -n "${ayuda:-}" ] || break; f=$(quedan "$O" | shuf -n 1); ayuda=1; [ -n "$f" ] || break; fi
      if toma "$f" "$L$3"; then haz "$f" "$L" "$3"; malas=0; else malas=$((${malas:-0} + 1)); [ "$malas" -lt 20 ] || break; sleep "$((RANDOM % 3)).$((RANDOM % 9))"; fi
    done;;
  cierre)
    export GIT_INDEX_FILE="$T/ind"
    for v in 1 2 3 4 5; do trae; git read-tree refs/q
      grep '^[ab]/.*\.bin$' "$T/cola" | while read -r f; do n=${f#*/}; hay "r/${f%%/*}/${n%%.*}" && git rm -q --sparse --cached "$f"; done
      git ls-files x | grep '\.bin$' | while read -r f; do n=${f#x/}; git ls-files a b | grep -q "\.${n}$" || git rm -q --sparse --cached "$f"; done
      n=$(git write-tree --missing-ok); [ "$n" = "$(git rev-parse 'refs/q^{tree}')" ] && break
      git push -q origin "$(GIT_AUTHOR_NAME=hilvan GIT_AUTHOR_EMAIL=hilvan@localhost GIT_COMMITTER_NAME=hilvan GIT_COMMITTER_EMAIL=hilvan@localhost git commit-tree "$n" -p refs/q -m q):refs/heads/q" 2>/dev/null && break; sleep "$v"; done
    trae; grep 'refs/m/' "$T/refs" | while read -r s r; do hay "r/${r#refs/m/}" && git push -q origin ":$r" 2>/dev/null; done
    grep 'refs/r/' "$T/refs" | while read -r s r; do git fetch -q --depth 1 --filter=tree:0 origin "$s" 2>/dev/null || continue; [ $(( $(date +%s) - $(git log -1 --format=%ct "$s") )) -gt 604800 ] && git push -q origin ":$r" 2>/dev/null; done; exit 0;;
esac
