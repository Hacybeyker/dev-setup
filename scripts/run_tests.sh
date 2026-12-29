#!/usr/bin/env bash
# Corre los tests en paralelo, un proceso de bats por archivo: la suite completa tarda lo que su archivo más
# largo, no la suma. Muestra una línea por archivo y, si uno falla, su salida completa.
#
# Uso: scripts/run_tests.sh [archivos .bats]    Sin archivos, todos los de tests/.
# DEV_SETUP_TEST_JOBS: cuántos a la vez (por defecto, los núcleos de la máquina).
#
# bats --jobs hace algo parecido, pero necesita GNU parallel. Compatible con el Bash 3.2 de macOS.
set -euo pipefail

# run_one <carpeta> <archivo>: corre un archivo y guarda su salida; al terminar la muestra de una vez, para que
# no se mezcle con la de los demás. Comprueba también que corrieron tantos tests como declara el archivo.
run_one() {
  local out="$1/${2##*/}.tap" file="$2" status=0 expected ran
  bats --tap "$file" >"$out" 2>&1 || status=$?
  expected="$(grep -c '^@test ' "$file" || true)"
  ran="$(grep -cE '^(not )?ok ' "$out" || true)"
  if [ "$status" -eq 0 ] && [ "$expected" -eq "$ran" ]; then
    printf 'ok      %s (%s)\n' "$file" "$ran"
    return 0
  fi
  printf 'FALLÓ   %s: corrieron %s de %s tests\n%s\n' "$file" "$ran" "$expected" "$(cat "$out")"
  return 1
}

if [ "${1:-}" = --one ]; then
  run_one "$2" "$3"
  exit
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v bats >/dev/null 2>&1 || {
  echo "Falta bats: brew install bats-core" >&2
  exit 2
}
[ $# -gt 0 ] || set -- tests/*.bats
jobs="${DEV_SETUP_TEST_JOBS:-$(getconf _NPROCESSORS_ONLN)}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/dev-setup-tests.XXXXXX")"
trap 'rm -rf "${tmp:?}"' EXIT

status=0
# Primero los que tienen más tests: con pocos núcleos, dejar uno largo para el final alarga todo.
grep -c '^@test ' /dev/null "$@" | sed 1d | sort -t: -k2,2nr | cut -d: -f1 | tr '\n' '\0' |
  xargs -0 -n 1 -P "$jobs" "$BASH" scripts/run_tests.sh --one "$tmp" || status=1
printf '%s tests en %s archivos, %s a la vez\n' "$(cat "$tmp"/*.tap | grep -cE '^(not )?ok ' || true)" "$#" "$jobs"
[ "$status" -eq 0 ] || echo "Hay tests que fallan" >&2
exit "$status"
