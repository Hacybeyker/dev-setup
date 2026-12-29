#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  load_libs
}

@test "sin pasos pendientes lo dice" {
  run print_next_steps
  [ "$status" -eq 0 ]
  [[ "$output" == *"Nada pendiente"* ]] || false
}

@test "numera los pasos en orden" {
  next_step "primero"
  next_step "segundo"
  run print_next_steps
  [[ "$output" == *"1. primero"*"2. segundo"* ]] || false
}

@test "pide solo los logins que faltan" {
  export FAKE_GH_LOGGED_IN=0 FAKE_CLAUDE_LOGGED_IN=1 FAKE_ANDROID_LOGGED_IN=0
  accounts_next_steps
  [[ "$DEV_SETUP_NEXT_STEPS" == *"gh auth login"* ]] || false
  [[ "$DEV_SETUP_NEXT_STEPS" != *"claude auth login"* ]] || false
  [[ "$DEV_SETUP_NEXT_STEPS" != *"android auth login"* ]] || false
}

@test "doctor muestra el estado de las sesiones" {
  export FAKE_CLAUDE_LOGGED_IN=0
  run accounts_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"GitHub (gh)"* ]] || false
  [[ "$output" == *"Claude Code: sin sesión"* ]] || false
  FAKE_ANDROID_LOGGED_IN=0 run accounts_doctor
  [[ "$output" == *"opcional: android auth login"* ]] || false
}

@test "bootstrap termina con lo que te toca y la segunda vez ya no pide abrir otra terminal" {
  export DEV_SETUP_SKIP_OS_CHECK=1 FAKE_GH_LOGGED_IN=0
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"Lo que te toca"*"gh auth login"* ]] || false
  [[ "$output" == *"Android Studio desde JetBrains Toolbox"* ]] || false
  [[ "$output" == *"Abre una terminal nueva"* ]] || false
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" != *"Abre una terminal nueva"* ]] || false
}

@test "bootstrap termina con el resumen y los comandos para verificar" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> Resumen"*"==> Para verificar (en una terminal nueva)"*"==> Lo que te toca"*"==> Listo"* ]] || false
  [[ "$output" == *"Ya estaba (se respetó):"*"      tool-managed"* ]] || false
  [[ "$output" == *"Instalado:"*"      tool-missing"* ]] || false
  [[ "$output" == *"Configurado:"*"      bloque de dev-setup en ~/.zshrc"* ]] || false
  [[ "$output" == *"Omitido por tu elección:"$'\n'"      node, ios, ai-local, terminal, dev-tools"* ]] || false
  [[ "$output" == *"  android -V"*"  claude --version"*"  dev-setup doctor"* ]] || false
  [[ "$output" != *"  node --version"* ]] || false
}

@test "print_summary agrupa por categoria sin repetir" {
  load_libs
  summary_add instalado "uno"
  summary_add ya "dos"
  summary_add instalado "tres"
  summary_add instalado "uno"
  run print_summary
  [[ "$output" == *"Instalado:"$'\n'"      uno"$'\n'"      tres"$'\n'* ]] || false
  [ "$(grep -c '^      uno$' <<<"$output")" -eq 1 ]
  [[ "$output" == *"Ya estaba (se respetó):"$'\n'"      dos"* ]] || false
  [[ "$output" != *"Falló"* ]] || false
}

@test "dry-run no muestra resumen ni comandos para verificar" {
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"==> Resumen"* ]] || false
  [[ "$output" != *"Para verificar"* ]] || false
}

@test "dry-run no muestra pasos pendientes" {
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"Lo que te toca"* ]] || false
}

@test "un bloque incompleto en el archivo del shell no corta el cierre ni toca el archivo" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  printf '# >>> dev-setup >>>\nexport A=1\n' >"$HOME/.zshrc"
  cp "$HOME/.zshrc" "$BATS_TEST_TMPDIR/before"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"==> Resumen"*"Falló:"*"~/.zshrc: el bloque 'dev-setup' está incompleto o repetido (no se tocó)"* ]] || false
  [[ "$output" == *"==> Lo que te toca"*"Corrige ~/.zshrc: debe tener una sola línea"* ]] || false
  [[ "$output" != *"no aceptaste el cambio"* ]] || false
  cmp "$HOME/.zshrc" "$BATS_TEST_TMPDIR/before"
}

@test "un archivo que no se puede escribir queda igual, como falla, y lo demas sigue" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  mkdir -p "$HOME/.claude"
  printf '{"mia":1}\n' >"$HOME/.claude/settings.json"
  # cp falso: falla solo al escribir settings.json, como con un archivo de solo lectura (que root sí puede escribir).
  make_stub cp <<'STUB'
for last in "$@"; do :; done
case "$last" in */settings.json) echo "cp: $last: Permission denied" >&2; exit 1 ;; esac
exec /bin/cp "$@"
STUB
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"Falló:"*"~/.claude/settings.json: no se pudo escribir"* ]] || false
  [[ "$output" == *"Revisa los permisos de ~/.claude/settings.json"* ]] || false
  [[ "$output" != *"no aceptaste el cambio"* ]] || false
  [ "$(cat "$HOME/.claude/settings.json")" = '{"mia":1}' ]
  grep -qx '# >>> dev-setup >>>' "$HOME/.zshrc"
}

@test "sin respaldo no se escribe el archivo" {
  printf 'mio\n' >"$HOME/archivo"
  printf 'nuevo\n' >"$BATS_TEST_TMPDIR/nuevo"
  make_stub cp <<'STUB'
case "$1" in -p) exit 1 ;; esac
exec /bin/cp "$@"
STUB
  DEV_SETUP_ASSUME_YES=1
  if apply_file_change "$HOME/archivo" "$BATS_TEST_TMPDIR/nuevo" >/dev/null 2>&1; then false; fi
  [ "$(cat "$HOME/archivo")" = mio ]
  [ ! -e "$BATS_TEST_TMPDIR/nuevo" ]
}

@test "un claude que deja de arrancar al actualizarse queda como falla" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  make_stub claude <<'STUB'
case "$1" in
  update) : >"$FAKE_LOG.roto" ;;
  --version) [ ! -e "$FAKE_LOG.roto" ] || exit 1; echo "2.1.300 (Claude Code)" ;;
  plugin) echo "[]" ;;
esac
STUB
  run "$DEV_SETUP" update --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"Falló:"*"Claude Code: no se pudo actualizar"* ]] || false
}

@test "un claude que no arranca no corta update" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  make_stub claude <<'STUB'
exit 1
STUB
  run "$DEV_SETUP" update --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"==> Claude Code"*"==> Shell"*"==> Resumen"*"Falló:"*"Claude Code: no se pudo actualizar"* ]] || false
}

@test "si algo falla sin estar previsto, se dice en que paso y se muestra lo hecho" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  cp -R "$REPO_ROOT/bin" "$REPO_ROOT/lib" "$REPO_ROOT/modules" "$BATS_TEST_TMPDIR/"
  printf 'repos_install() { return 7; }\n' >>"$BATS_TEST_TMPDIR/modules/repos.sh"
  run "$BATS_TEST_TMPDIR/bin/dev-setup" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"==> Resumen"*"Instalado:"*"tool-missing"*"Falló:"*"se detuvo en el paso 'repos': los que siguen no corrieron"* ]] || false
  [[ "$output" == *"Lo que te toca"*"vuelve a correr dev-setup bootstrap"*"Log: $HOME/Library/Logs/dev-setup/"* ]] || false
  [[ "$output" != *"==> Listo"* ]] || false
}

@test "Ctrl-C muestra lo que se alcanzo a hacer y sale con 130" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  cp -R "$REPO_ROOT/bin" "$REPO_ROOT/lib" "$REPO_ROOT/modules" "$BATS_TEST_TMPDIR/"
  # shellcheck disable=SC2016
  printf 'repos_install() { kill -INT $$; }\n' >>"$BATS_TEST_TMPDIR/modules/repos.sh"
  run "$BATS_TEST_TMPDIR/bin/dev-setup" bootstrap --yes
  [ "$status" -eq 130 ]
  [[ "$output" == *"Interrumpido"*"==> Resumen"*"Instalado:"*"tool-missing"* ]] || false
  [[ "$output" != *"se detuvo en el paso"* ]] || false
}

@test "si algo falla, el cierre lo dice y sale con 1; en dry-run, con 0" {
  export DEV_SETUP_SKIP_OS_CHECK=1
  rm "$STUBS/android"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"==> Terminó con fallas"*"Log: "* ]] || false
  [[ "$output" != *"==> Listo"* ]] || false
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> Listo"* ]] || false
}

@test "lo que update no pudo actualizar queda como falla y no como revisado" {
  export DEV_SETUP_SKIP_OS_CHECK=1 FAKE_BREW_OUTDATED=tool-managed
  # Fallan las actualizaciones de Homebrew, del Android CLI, de Claude Code y de su plugin.
  sed -i.bak 's/^  upgrade).*/  upgrade) exit 1 ;;/' "$STUBS/brew"
  sed -i.bak '2i\
case "$1 ${2:-}" in "update "|"sdk update"|"skills update") exit 1 ;; esac
' "$STUBS/android"
  sed -i.bak '2i\
case "$*" in update|"plugin update "*) exit 1 ;; esac
' "$STUBS/claude"
  run "$DEV_SETUP" update
  [ "$status" -eq 1 ]
  failed="${output#*Falló:}"
  for text in 'tool-managed: no se pudo actualizar con Homebrew (sigue en 1.0)' 'Android CLI: falló android update' \
    'SDK de Android: no se pudo actualizar pkg-installed' 'skill oficial skill-installed para claude-code: no se pudo actualizar' \
    'Claude Code: no se pudo actualizar' 'plugin plugin-installed@market-installed: no se pudo actualizar'; do
    grep -qF "$text" <<<"$failed"
  done
  [ "$(grep -cE '^      (tool-managed|Claude Code|plugins de Claude Code)$' <<<"$output")" -eq 0 ]
}
