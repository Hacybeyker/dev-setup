#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
}

@test "--help lista los subcomandos y los grupos" {
  run "$DEV_SETUP" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *doctor* ]] || false
  [[ "$output" == *bootstrap* ]] || false
  [[ "$output" == *update* ]] || false
  [[ "$output" == *ai-local* ]] || false
}

@test "sin subcomando muestra el uso y sale con 2" {
  run "$DEV_SETUP"
  [ "$status" -eq 2 ]
  [[ "$output" == *Uso:* ]] || false
}

@test "un subcomando o una opcion desconocida sale con 2" {
  run "$DEV_SETUP" frob
  [ "$status" -eq 2 ]
  run "$DEV_SETUP" doctor --frob
  [ "$status" -eq 2 ]
}

@test "dos subcomandos salen con 2" {
  run "$DEV_SETUP" doctor update
  [ "$status" -eq 2 ]
}

@test "--with rechaza un grupo inexistente o vacio" {
  run "$DEV_SETUP" doctor --with frob
  [ "$status" -eq 2 ]
  [[ "$output" == *frob* ]] || false
  run "$DEV_SETUP" doctor --with
  [ "$status" -eq 2 ]
}

@test "--version imprime la version" {
  run "$DEV_SETUP" --version
  [ "$status" -eq 0 ]
  [[ "$output" == "dev-setup "* ]] || false
}

@test "funciona invocado por un enlace simbolico" {
  mkdir -p "$HOME/.local/bin"
  ln -s "$DEV_SETUP" "$HOME/.local/bin/dev-setup"
  run "$HOME/.local/bin/dev-setup" --version
  [ "$status" -eq 0 ]
}

@test "doctor no crea ningun archivo" {
  find "$HOME" | sort >"$BATS_TEST_TMPDIR/before"
  run "$DEV_SETUP" doctor --with node
  [ "$status" -eq 0 ]
  [ ! -e "$DEV_SETUP_LOCAL_ENV" ]
  find "$HOME" | sort | cmp - "$BATS_TEST_TMPDIR/before"
}

@test "bootstrap --dry-run no crea ningun archivo" {
  find "$HOME" | sort >"$BATS_TEST_TMPDIR/before"
  run "$DEV_SETUP" bootstrap --dry-run --with node
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]] || false
  [ ! -e "$DEV_SETUP_LOCAL_ENV" ]
  find "$HOME" | sort | cmp - "$BATS_TEST_TMPDIR/before"
}

@test "bootstrap fuera de macOS y sin --dry-run se niega" {
  [ "$(uname -s)" != Darwin ] || skip "solo aplica fuera de macOS"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 1 ]
  [[ "$output" == *"solo instala en macOS"* ]] || false
}

@test "bootstrap deja un log en ~/Library/Logs/dev-setup" {
  DEV_SETUP_SKIP_OS_CHECK=1 run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  ls "$HOME/Library/Logs/dev-setup/"dev-setup-bootstrap-*.log
}

@test "--help lista self-update, y el subcomando se reconoce" {
  run "$DEV_SETUP" --help
  [[ "$output" == *"self-update"* ]] || false
  run "$DEV_SETUP" self-update --dry-run
  [ "$status" -ne 2 ]
  [[ "$output" == *"==> dev-setup"* ]] || false
}

@test "doctor repite al final todos sus avisos, con su seccion" {
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  result="${output##*==> Resultado}"
  [[ "$result" == *" avisos:"*"⚠ Herramientas (Brewfile): tool-missing: falta"*"⚠ Shell ($HOME/.zshrc): Falta el bloque de dev-setup"* ]] || false
  body="${output%%==> Resultado*}"
  [ "$(grep -c '⚠' <<<"$result")" -eq "$(grep -c '⚠' <<<"$body")" ]
}

@test "si doctor se corta sin terminar, lo dice y no sale con 0" {
  cp -R "$REPO_ROOT/bin" "$REPO_ROOT/lib" "$REPO_ROOT/modules" "$BATS_TEST_TMPDIR/"
  printf 'repos_doctor() { return 1; }\n' >>"$BATS_TEST_TMPDIR/modules/repos.sh"
  run "$BATS_TEST_TMPDIR/bin/dev-setup" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"doctor se detuvo sin terminar"* ]] || false
  [[ "$output" != *"==> Resultado"* ]] || false
}

@test "doctor no dice que fallo si quien lee su salida la cierra" {
  # shellcheck disable=SC2016
  run bash -c '"$1" doctor 2>"$2" | head -n 2 >/dev/null' _ "$DEV_SETUP" "$BATS_TEST_TMPDIR/err"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'se detuvo' "$BATS_TEST_TMPDIR/err")" -eq 0 ]
  # Con SIGPIPE ignorada, como en los runners de GitHub, no llega una senal: falla cada printf.
  # shellcheck disable=SC2016
  run bash -c 'trap "" PIPE; "$1" doctor 2>"$2" | head -n 2 >/dev/null' _ "$DEV_SETUP" "$BATS_TEST_TMPDIR/err"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'se detuvo' "$BATS_TEST_TMPDIR/err")" -eq 0 ]
}

@test "doctor sin avisos lo dice" {
  load_libs
  run print_warnings
  [[ "$output" == *"✔ Sin avisos"* ]] || false
  warn "uno solo" 2>/dev/null
  run print_warnings
  [[ "$output" == *"1 aviso:"*"⚠ uno solo"* ]] || false
}
