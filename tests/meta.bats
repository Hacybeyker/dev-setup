#!/usr/bin/env bats

# Con el Bash 3.2 de macOS, bats no encuentra los tests cuyo nombre lleva ciertos caracteres
# no ASCII (por ejemplo la i con tilde): los salta y la suite falla solo en macOS.
@test "los nombres de los tests usan solo ASCII" {
  run env LC_ALL=C grep -n '^@test .*[^ -~]' "$BATS_TEST_DIRNAME"/*.bats
  [ "$status" -eq 1 ]
}

# Con Bash 3.2, un [[ ]] que falla a mitad de un test no lo hace fallar, y un comando negado con ! no lo hace en
# ninguna version: el test pasa sin comprobar nada. Con "|| false" al final, los dos fallan.
@test "ninguna comprobacion de los tests puede fallar en silencio" {
  run bash -c 'grep -nE "^[[:space:]]*(\[\[|!) " "$@" | grep -v "|| false$"' _ "$BATS_TEST_DIRNAME"/*.bats
  [ -z "$output" ]
  [ "$status" -eq 1 ]
}

@test "en el Brewfile, el valor por defecto de cada grupo es el de dev-setup" {
  root="$BATS_TEST_DIRNAME/.."
  # shellcheck source=/dev/null
  . "$root/lib/config.sh"
  while read -r var default; do
    group="$(printf '%s' "${var#DEV_SETUP_}" | tr '[:upper:]_' '[:lower:]-')"
    is_group "$group"
    [ "$default" = "$(group_default "$group")" ]
  done < <(sed -n 's/.*ENV.fetch("\([A-Z_]*\)", "\([01]\)").*/\1 \2/p' "$root/Brewfile")
  [ "$(grep -c 'ENV.fetch' "$root/Brewfile")" -ge 6 ]
}

@test "install.sh, el README y el CHANGELOG apuntan a la misma version" {
  root="$BATS_TEST_DIRNAME/.."
  ref="$(sed -n 's/.*DEV_SETUP_REF:-\([^}]*\)}.*/\1/p' "$root/install.sh")"
  [ -n "$ref" ]
  grep -qF "raw.githubusercontent.com/Hacybeyker/dev-setup/$ref/install.sh" "$root/README.md"
  grep -qF "## [${ref#v}]" "$root/CHANGELOG.md"
}
