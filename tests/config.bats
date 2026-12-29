#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  export DEV_SETUP_SKIP_OS_CHECK=1
}

# Node.js ya está: el grupo node no descarga nada, que sin red quedaría como una falla.
fake_node() { make_stub node <<<'echo v22.0.0'; }

@test "sin terminal, cada grupo queda con su valor por defecto" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  for key in ANDROID EMULATOR IDE GITHUB SKILLS CLAUDE KOTLIN_LSP; do grep -qx "DEV_SETUP_$key=1" "$DEV_SETUP_LOCAL_ENV"; done
  for key in NODE IOS AI_LOCAL TERMINAL DEV_TOOLS; do grep -qx "DEV_SETUP_$key=0" "$DEV_SETUP_LOCAL_ENV"; done
}

@test "sin Android tampoco se instala el emulador" {
  run "$DEV_SETUP" bootstrap --without android
  [ "$status" -eq 0 ]
  grep -qx 'DEV_SETUP_EMULATOR=0' "$DEV_SETUP_LOCAL_ENV"
}

@test "sin Claude Code tampoco se instala kotlin-lsp" {
  run "$DEV_SETUP" bootstrap --without claude
  [ "$status" -eq 0 ]
  grep -qx 'DEV_SETUP_KOTLIN_LSP=0' "$DEV_SETUP_LOCAL_ENV"
}

@test "un grupo sin valor sigue al grupo del que depende, salvo que se elija" {
  load_libs
  group_enabled kotlin-lsp
  DEV_SETUP_CLAUDE=0
  ! group_enabled kotlin-lsp || false
  DEV_SETUP_KOTLIN_LSP=1
  group_enabled kotlin-lsp
  DEV_SETUP_ANDROID=0
  ! group_enabled emulator || false
}

@test "doctor muestra desactivado un grupo cuyo grupo padre lo esta" {
  printf 'DEV_SETUP_CLAUDE=0\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"kotlin-lsp: no (por defecto)"* ]] || false
}

@test "sin valor en local.env, un grupo usa su valor por defecto" {
  load_libs
  group_enabled android
  group_enabled claude
  ! group_enabled node || false
  ! group_enabled dev-tools || false
  DEV_SETUP_CLAUDE=0
  ! group_enabled claude || false
}

@test "--with y --without se guardan en local.env" {
  fake_node
  run "$DEV_SETUP" bootstrap --with node --without=ios
  [ "$status" -eq 0 ]
  [[ "$output" == *"Tus elecciones quedaron guardadas en $DEV_SETUP_LOCAL_ENV"* ]] || false
  [ "$(printf '%s\n' "$output" | grep -c 'guardad')" -eq 1 ]
  grep -qx 'DEV_SETUP_NODE=1' "$DEV_SETUP_LOCAL_ENV"
  grep -qx 'DEV_SETUP_IOS=0' "$DEV_SETUP_LOCAL_ENV"
}

@test "update aplica --with sin preguntar por los demas grupos" {
  run "$DEV_SETUP" update --with terminal
  [ "$status" -eq 0 ]
  grep -qx 'DEV_SETUP_TERMINAL=1' "$DEV_SETUP_LOCAL_ENV"
  [ "$(grep -c 'DEV_SETUP_NODE' "$DEV_SETUP_LOCAL_ENV")" -eq 0 ]
}

@test "local.env ignora una lista de agentes invalida y usa claude-code" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude code\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"DEV_SETUP_ANDROID_SKILL_AGENTS=claude code"* ]] || false
  [[ "$output" == *"Skills oficiales de Android (claude-code)"* ]] || false
}

@test "bootstrap dos veces no cambia local.env" {
  fake_node
  "$DEV_SETUP" bootstrap --with node >/dev/null
  cp "$DEV_SETUP_LOCAL_ENV" "$BATS_TEST_TMPDIR/first"
  "$DEV_SETUP" bootstrap >/dev/null
  cmp "$DEV_SETUP_LOCAL_ENV" "$BATS_TEST_TMPDIR/first"
}

@test "al actualizar local.env conserva comentarios y otras lineas" {
  fake_node
  printf '# mi comentario\nDEV_SETUP_NODE=0\nDEV_SETUP_IOS=1\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" update --with node
  [ "$status" -eq 0 ]
  grep -qx '# mi comentario' "$DEV_SETUP_LOCAL_ENV"
  grep -qx 'DEV_SETUP_NODE=1' "$DEV_SETUP_LOCAL_ENV"
  grep -qx 'DEV_SETUP_IOS=1' "$DEV_SETUP_LOCAL_ENV"
  [ "$(grep -c 'DEV_SETUP_NODE' "$DEV_SETUP_LOCAL_ENV")" -eq 1 ]
}

@test "local.env nunca se ejecuta y las lineas desconocidas se ignoran" {
  # shellcheck disable=SC2016
  printf '%s\n' 'touch "$HOME/hackeado"' 'DEV_SETUP_NODE=$(touch "$HOME/hackeado")' 'DEV_SETUP_ROOT=/tmp' 'DEV_SETUP_IOS=1' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/hackeado" ]
  [[ "$output" == *"línea ignorada"* ]] || false
  [[ "$output" == *"ios: sí"* ]] || false
}

@test "el example es un local.env valido" {
  cp "$REPO_ROOT/local.env.example" "$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"línea ignorada"* ]] || false
  [[ "$output" == *"node: no"* ]] || false
}

@test "DEV_SETUP_STUDIO_XMX acepta solo un numero con m o g" {
  load_libs
  config_valid_entry DEV_SETUP_STUDIO_XMX 6144m
  config_valid_entry DEV_SETUP_STUDIO_XMX 8g
  local bad
  for bad in "" m 6144 6144mb 6g4m '$(touch x)'; do
    run config_valid_entry DEV_SETUP_STUDIO_XMX "$bad"
    [ "$status" -eq 1 ]
  done
}

@test "local.env fija la memoria de Android Studio" {
  load_libs
  printf 'DEV_SETUP_STUDIO_XMX=5g\n' >"$DEV_SETUP_LOCAL_ENV"
  config_load
  [ "$DEV_SETUP_STUDIO_XMX" = 5g ]
}

@test "con los grupos ya elegidos no pregunta y dice cuales estan activos" {
  fake_node
  for key in ANDROID EMULATOR IDE GITHUB SKILLS CLAUDE AI_LOCAL IOS DEV_TOOLS; do printf 'DEV_SETUP_%s=0\n' "$key"; done >"$DEV_SETUP_LOCAL_ENV"
  printf 'DEV_SETUP_TERMINAL=1\nDEV_SETUP_NODE=1\n' >>"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"Activos: node, terminal."* ]] || false
}

@test "sin terminal dice que usa los valores por defecto" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"Sin terminal para preguntar, se usan los valores por defecto. Activos: android, emulator, ide, github, skills, claude, kotlin-lsp"* ]] || false
}

@test "bootstrap guarda las elecciones con una sola linea en pantalla y el detalle en el log" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'guardad')" -eq 1 ]
  grep -q 'DEV_SETUP_ANDROID=1 guardado en' "$HOME/Library/Logs/dev-setup/"dev-setup-bootstrap-*.log
  run "$DEV_SETUP" bootstrap
  [[ "$output" != *"quedaron guardadas"* ]] || false
}

@test "avisa de un grupo activado a mano sin el grupo del que depende" {
  run "$DEV_SETUP" bootstrap --dry-run --with kotlin-lsp --without claude
  [ "$status" -eq 0 ]
  [[ "$output" == *"El grupo 'kotlin-lsp' está activado sin 'claude', del que depende"* ]] || false
  run "$DEV_SETUP" bootstrap --dry-run --without claude
  [[ "$output" != *"del que depende"* ]] || false
  run "$DEV_SETUP" bootstrap --dry-run
  [[ "$output" != *"del que depende"* ]] || false
}
