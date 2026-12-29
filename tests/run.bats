#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  load_libs
}

@test "run_cmd ejecuta el comando" {
  run_cmd touch "$HOME/archivo"
  [ -e "$HOME/archivo" ]
}

@test "run_cmd en --dry-run no ejecuta y lo anuncia" {
  DEV_SETUP_DRY_RUN=1
  run run_cmd touch "$HOME/archivo"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] touch"* ]] || false
  [ ! -e "$HOME/archivo" ]
}

@test "run_cmd devuelve el codigo de salida del comando" {
  run run_cmd sh -c 'exit 3'
  [ "$status" -eq 3 ]
}

@test "run_cmd registra el comando y sus fallos en el log" {
  log_init prueba
  run_cmd true
  run_cmd false || true
  grep -q '\[CMD\] true' "$DEV_SETUP_LOG_FILE"
  grep -q '\[ERROR\] falló con código 1: false' "$DEV_SETUP_LOG_FILE"
}

@test "confirm sin terminal ni --yes rechaza, y con --yes acepta" {
  run confirm "¿Seguro?"
  [ "$status" -ne 0 ]
  DEV_SETUP_ASSUME_YES=1
  run confirm "¿Seguro?"
  [ "$status" -eq 0 ]
}

@test "con terminal, Enter acepta una confirmacion; sin terminal sigue rechazando" {
  # Con terminal, confirm pregunta con sí por defecto (Enter = sí), como las preguntas de los grupos.
  can_prompt() { return 0; }
  ask_yes_no() { printf '%s|%s' "$1" "$2"; }
  run confirm "¿Seguro?"
  [ "$status" -eq 0 ]
  [ "$output" = "¿Seguro?|s" ]
  # Sin terminal no se llega a preguntar: se rechaza aunque el valor por defecto sea sí.
  can_prompt() { return 1; }
  run confirm "¿Seguro?"
  [ "$status" -ne 0 ]
  [ -z "$output" ]
}

@test "quote_cmd cita solo lo necesario y se puede pegar en la terminal" {
  [ "$(quote_cmd brew install gh)" = "brew install gh" ]
  [ "$(quote_cmd echo 'a b' '')" = "echo 'a b' ''" ]
  eval "set -- $(quote_cmd "it's" 'x"$HOME' '~/a b' '')"
  [ "$#" -eq 4 ]
  [ "$1" = "it's" ]
  # shellcheck disable=SC2016
  [ "$2" = 'x"$HOME' ]
  [ "$3" = '~/a b' ]
  [ -z "$4" ]
}

@test "run_remote_installer descarga el instalador y lo corre con las variables indicadas" {
  export FAKE_INSTALLER_SCRIPT="$BATS_TEST_TMPDIR/instalador.sh"
  printf 'printf "corrio con X=%%s\\n" "$X" >>"$FAKE_LOG"\n' >"$FAKE_INSTALLER_SCRIPT"
  run run_remote_installer https://example.com/install.sh X=1
  [ "$status" -eq 0 ]
  grep -q '^curl -fsSL -o .* https://example.com/install.sh$' "$FAKE_LOG"
  grep -qx 'corrio con X=1' "$FAKE_LOG"
}

@test "si la descarga falla, run_remote_installer no corre nada y deja el motivo" {
  run run_remote_installer https://example.com/install.sh
  [ "$status" -eq 1 ]
  [[ "$output" == *"No se pudo descargar https://example.com/install.sh"* ]] || false
  if run_remote_installer https://example.com/install.sh 2>/dev/null; then false; fi
  [ "$REMOTE_INSTALLER_ERROR" = "no se pudo descargar de example.com: revisa tu conexión" ]
  installer_failed Ejemplo
  [[ "$DEV_SETUP_NEXT_STEPS" == *"Ejemplo no se instaló: no se pudo descargar de example.com"* ]] || false
  [[ "$DEV_SETUP_SUMMARY" == *"fallo|Ejemplo: no se pudo descargar de example.com"* ]] || false
}

@test "si el servidor rechaza la descarga, el motivo dice el codigo HTTP" {
  make_stub curl <<'STUB'
echo "curl: (22) The requested URL returned error: 403" >&2
exit 22
STUB
  if run_remote_installer https://example.com/install.sh 2>/dev/null; then false; fi
  [ "$REMOTE_INSTALLER_ERROR" = "example.com rechazó la descarga (HTTP 403): puede que tu red o un proxy lo bloquee" ]
}

@test "si el instalador cambia un archivo de arranque del shell, queda en el resumen" {
  export FAKE_INSTALLER_SCRIPT="$BATS_TEST_TMPDIR/instalador.sh"
  printf 'printf "export PATH=x\\n" >>"$HOME/.bash_profile"\n' >"$FAKE_INSTALLER_SCRIPT"
  run_remote_installer https://example.com/install.sh 2>/dev/null
  [[ "$DEV_SETUP_SUMMARY" == *"externo|~/.bash_profile (instalador de example.com)"* ]] || false
}

@test "si el instalador falla, run_remote_installer devuelve su codigo" {
  export FAKE_INSTALLER_SCRIPT="$BATS_TEST_TMPDIR/instalador.sh"
  printf 'exit 3\n' >"$FAKE_INSTALLER_SCRIPT"
  run run_remote_installer https://example.com/install.sh
  [ "$status" -eq 3 ]
  [[ "$output" == *"falló (código 3)"* ]] || false
}

@test "en dry-run, run_remote_installer solo anuncia la descarga" {
  DEV_SETUP_DRY_RUN=1 run run_remote_installer https://example.com/install.sh X=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] curl -fsSL https://example.com/install.sh | X=1 bash"* ]] || false
  [ ! -s "$FAKE_LOG" ]
}

@test "las preguntas de si o no dicen con palabras que hace Enter" {
  [ "$(yes_no_hint s)" = "[s/n] (Enter = sí)" ]
  [ "$(yes_no_hint n)" = "[s/n] (Enter = no)" ]
}

@test "antes del primer instalador oficial avisa, una sola vez, que no hay que seguir sus pasos" {
  export FAKE_INSTALLER_SCRIPT="$BATS_TEST_TMPDIR/instalador.sh"
  printf 'echo "Please restart your terminal"\n' >"$FAKE_INSTALLER_SCRIPT"
  run_remote_installer https://example.com/a.sh >"$BATS_TEST_TMPDIR/out" 2>&1
  run_remote_installer https://example.com/b.sh >>"$BATS_TEST_TMPDIR/out" 2>&1
  [ "$(grep -c 'Si un instalador oficial te pide' "$BATS_TEST_TMPDIR/out")" -eq 1 ]
  [ "$(grep -c 'Please restart your terminal' "$BATS_TEST_TMPDIR/out")" -eq 2 ]
  # El aviso va antes de la salida del instalador.
  [ "$(grep -n 'Si un instalador oficial' "$BATS_TEST_TMPDIR/out" | cut -d: -f1)" -lt "$(grep -n 'Please restart' "$BATS_TEST_TMPDIR/out" | head -n 1 | cut -d: -f1)" ]
}

@test "en dry-run no hay aviso de instaladores" {
  DEV_SETUP_DRY_RUN=1 run run_remote_installer https://example.com/install.sh
  [[ "$output" != *"Si un instalador oficial"* ]] || false
}
