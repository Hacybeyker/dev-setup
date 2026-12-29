#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  export DEV_SETUP_SKIP_OS_CHECK=1
}

@test "doctor clasifica los paquetes del SDK y las skills" {
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Android CLI 1.1.0"* ]] || false
  [[ "$output" == *"✔ pkg-installed"* ]] || false
  [[ "$output" == *"pkg/missing-1: falta"* ]] || false
  [[ "$output" == *"✔ skill-installed"* ]] || false
  [[ "$output" == *"skill-missing: falta"* ]] || false
  [ "$(grep -cE 'android (sdk install|skills add)' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap instala solo los paquetes y las skills que faltan" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'android sdk install pkg/missing-1 pkg/missing-2' "$FAKE_LOG"
  grep -qx 'android skills add --agent=claude-code skill-missing' "$FAKE_LOG"
  [ "$(grep -c 'android skills add' "$FAKE_LOG")" -eq 1 ]
}

@test "con varios agentes en local.env, bootstrap instala solo para los que faltan" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude-code,github-copilot\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'android skills add --agent=claude-code skill-missing' "$FAKE_LOG"
  grep -qx 'android skills add --agent=github-copilot skill-installed' "$FAKE_LOG"
  grep -qx 'android skills add --agent=github-copilot skill-missing' "$FAKE_LOG"
  [ "$(grep -c 'android skills add' "$FAKE_LOG")" -eq 3 ]
}

@test "update actualiza cada skill solo para los agentes donde ya esta" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude-code,github-copilot\n' >"$DEV_SETUP_LOCAL_ENV"
  export FAKE_ANDROID_SKILLS="claude-code:skill-installed github-copilot:skill-missing"
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  grep -qx 'android skills update --agent=claude-code skill-installed' "$FAKE_LOG"
  grep -qx 'android skills update --agent=github-copilot skill-missing' "$FAKE_LOG"
  [ "$(grep -c 'android skills update' "$FAKE_LOG")" -eq 2 ]
}

@test "doctor muestra para que agente falta cada skill" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude-code,github-copilot\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skills oficiales de Android (claude-code,github-copilot)"* ]] || false
  [[ "$output" == *"✔ skill-installed (claude-code)"* ]] || false
  [[ "$output" == *"skill-installed: falta para github-copilot"* ]] || false
  [ "$(grep -c 'android skills add' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap nunca usa android init, que instala la skill en todos los agentes" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ "$(grep -c 'android init' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap --dry-run anuncia los cambios de Android sin hacerlos" {
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"*"sdk install pkg/missing-1 pkg/missing-2"* ]] || false
  [[ "$output" == *"[dry-run]"*"skills add --agent=claude-code skill-missing"* ]] || false
  [ "$(grep -cE 'android (sdk install|skills add)' "$FAKE_LOG")" -eq 0 ]
}

@test "sin Android CLI, bootstrap --dry-run muestra su instalador oficial" {
  rm "$STUBS/android"
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"dl.google.com/android/cli/latest/darwin_"*"/install.sh"* ]] || false
}

@test "update actualiza el CLI y solo lo que dev-setup instala" {
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  grep -qx 'android update' "$FAKE_LOG"
  grep -qx 'android sdk update pkg-installed' "$FAKE_LOG"
  [ "$(grep -c 'android sdk update' "$FAKE_LOG")" -eq 1 ]
  grep -qx 'android skills update --agent=claude-code skill-installed' "$FAKE_LOG"
  [ "$(grep -c 'android skills update' "$FAKE_LOG")" -eq 1 ]
  [[ "$output" == *"pkg/missing-1: falta"* ]] || false
  [[ "$output" == *"Para instalar lo que falta del SDK de Android (pkg/missing-1 pkg/missing-2), corre dev-setup bootstrap"* ]] || false
}

@test "update dice de que version a cual paso el Android CLI" {
  run "$DEV_SETUP" update
  [[ "$output" == *"Revisado"*"      Android CLI, SDK de Android y skills oficiales de Android"* ]] || false
  sed -i.bak '2i\
if [ "$*" = update ]; then : >"$FAKE_LOG.cli"; fi; if [ "$1" = -V ] && [ -e "$FAKE_LOG.cli" ]; then echo 1.2.0; exit 0; fi
' "$STUBS/android"
  rm -f "$FAKE_LOG.cli"
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Actualizado:"*"      Android CLI 1.1.0 → 1.2.0"*"Revisado"*"      SDK de Android y skills oficiales de Android"* ]] || false
}

@test "avisa de las copias de skills que Android Studio ve dos veces, sin borrarlas" {
  mkdir -p "$HOME/.agents/skills/repetida" "$HOME/.android-studio/skills/repetida" "$HOME/.android-studio/skills/enlazada"
  printf 'v1\n' | tee "$HOME/.agents/skills/repetida/SKILL.md" >"$HOME/.android-studio/skills/repetida/SKILL.md"
  ln -s "$BATS_TEST_TMPDIR" "$HOME/.agents/skills/enlazada"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"repetida también está copiada en ~/.agents/skills"*"rm -rf ~/.agents/skills/repetida"* ]] || false
  [[ "$output" != *"enlazada"*"~/.agents/skills"* ]] || false
  [ -d "$HOME/.agents/skills/repetida" ]
}

@test "si la copia de ~/.agents/skills es distinta, avisa que puede estar desactualizada" {
  mkdir -p "$HOME/.agents/skills/repetida" "$HOME/.android-studio/skills/repetida"
  printf 'v1\n' >"$HOME/.agents/skills/repetida/SKILL.md"
  printf 'v2\n' >"$HOME/.android-studio/skills/repetida/SKILL.md"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠ repetida en ~/.agents/skills es distinta"*"probablemente desactualizada"* ]] || false
  [ "$(cat "$HOME/.agents/skills/repetida/SKILL.md")" = v1 ]
}

@test "detecta Android Studio instalado por Toolbox en ~/Applications" {
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Falta Android Studio: instálalo desde JetBrains Toolbox"* ]] || false
  mkdir -p "$HOME/Applications/Android Studio.app"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Android Studio: $HOME/Applications/Android Studio.app"* ]] || false
}

@test "las skills se revisan con android skills list, no buscando carpetas" {
  mkdir -p "$HOME/.claude/skills/skill-missing"
  touch "$HOME/.claude/skills/skill-missing/SKILL.md"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  grep -qx 'android skills list --agent=claude-code' "$FAKE_LOG"
  [[ "$output" == *"✔ skill-installed (claude-code)"* ]] || false
  [[ "$output" == *"skill-missing: falta para claude-code"* ]] || false
}

@test "las listas reales de Android son validas" {
  load_libs
  run list_entries "$REPO_ROOT/android/sdk-packages.txt"
  [ "$status" -eq 0 ]
  [[ "$output" == *platform-tools* ]] || false
  # Una o dos columnas: el paquete y, si lo tiene, un grupo que existe.
  while read -r package group extra; do
    [ -n "$package" ] && [ -z "$extra" ]
    [ -z "$group" ] || is_group "$group"
  done <<<"$output"
  [[ "$output" == *"emulator emulator"* ]] || false
  run list_entries "$REPO_ROOT/android/skills.txt"
  [[ "$output" == *android-cli* ]] || false
  [[ "$output" != *testing-setup* ]] || false
}

@test "list_entries ignora comentarios, espacios y lineas vacias" {
  load_libs
  printf '# comentario\n\n  uno  \ndos # al final\n' >"$BATS_TEST_TMPDIR/lista"
  run list_entries "$BATS_TEST_TMPDIR/lista"
  [ "$output" = "$(printf 'uno\ndos')" ]
}

@test "un agente que el CLI no reconoce se salta con aviso y bootstrap sigue" {
  export FAKE_ANDROID_INVALID_AGENTS=copylot
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude-code,copylot\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"no reconoce el agente 'copylot'"* ]] || false
  grep -qx 'android skills add --agent=claude-code skill-missing' "$FAKE_LOG"
  [ "$(grep -c 'skills add --agent=copylot' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" == *"Lo que te toca"*"Android CLI no reconoce copylot"* ]] || false
  [[ "$output" == *"==> Shell"* ]] || false
}

@test "doctor y update avisan del agente desconocido en vez de marcar las skills como faltantes" {
  export FAKE_ANDROID_INVALID_AGENTS=copylot
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=copylot\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"no reconoce el agente 'copylot'"* ]] || false
  [[ "$output" != *"falta para copylot"* ]] || false
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  [ "$(grep -c 'skills update --agent=copylot' "$FAKE_LOG")" -eq 0 ]
}

@test "android-studio se omite con un aviso" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=android-studio,claude-code\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"android-studio se omite"* ]] || false
  [[ "$output" == *"Skills oficiales de Android (claude-code)"* ]] || false
  [ "$(grep -c -- '--agent=android-studio' "$FAKE_LOG")" -eq 0 ]
}

@test "con common, las copias de ~/.agents/skills dan un solo aviso y no sugieren borrarlas" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude-code,common\n' >"$DEV_SETUP_LOCAL_ENV"
  mkdir -p "$HOME/.agents/skills/skill-installed" "$HOME/.android-studio/skills/skill-installed"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Con common, Android Studio ve dos veces"* ]] || false
  [[ "$output" != *"rm -rf ~/.agents/skills"* ]] || false
}

@test "si solo queda android-studio, no instala skills para ningun agente" {
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=android-studio\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skills oficiales de Android (solo Android Studio, que ya las trae)"* ]] || false
  [[ "$output" != *"android-studio se omite"* ]] || false
  [[ "$output" != *"no reconoce"* ]] || false
  [ "$(grep -c 'android skills' "$FAKE_LOG")" -eq 0 ]
}

@test "si no se puede descargar el Android CLI, bootstrap salta el SDK y sigue" {
  rm "$STUBS/android"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"No se pudo descargar"*"Sin Android CLI se saltan el SDK"* ]] || false
  [[ "$output" == *"==> Shell"* ]] || false
  [[ "$output" == *"Falló:"$'\n'"      Android CLI: no se pudo descargar de dl.google.com"* ]] || false
  [[ "$output" == *"Lo que te toca"*"Android CLI no se instaló: no se pudo descargar de dl.google.com"* ]] || false
}

@test "sin el grupo emulator no instala el emulador ni su imagen" {
  cat >"$BATS_TEST_TMPDIR/sdk-packages.txt" <<'EOF'
pkg-installed
pkg/missing-1
emulador-falso emulator
EOF
  mkdir -p "$BATS_TEST_TMPDIR/android"
  cp "$BATS_TEST_TMPDIR/sdk-packages.txt" "$BATS_TEST_TMPDIR/android/"
  cp "$DEV_SETUP_ANDROID_DATA/skills.txt" "$BATS_TEST_TMPDIR/android/"
  export DEV_SETUP_ANDROID_DATA="$BATS_TEST_TMPDIR/android"
  run "$DEV_SETUP" bootstrap --yes --without emulator
  [ "$status" -eq 0 ]
  grep -qx 'android sdk install pkg/missing-1' "$FAKE_LOG"
  run "$DEV_SETUP" bootstrap --yes --with emulator
  grep -qx 'android sdk install pkg/missing-1 emulador-falso' "$FAKE_LOG"
}

@test "sin el grupo android no instala nada de Android" {
  rm "$STUBS/android"
  run "$DEV_SETUP" bootstrap --yes --without android
  [ "$status" -eq 0 ]
  [ "$(grep -c 'dl.google.com\|get.perfetto.dev' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" != *"==> Android"* ]] || false
  [[ "$output" != *"==> Perfetto"* ]] || false
}

@test "el bloque del shell agrega emulator aunque platform-tools ya este en el PATH" {
  load_libs
  sdk="$BATS_TEST_TMPDIR/sdk"
  mkdir -p "$sdk/platform-tools" "$sdk/emulator"
  result="$(ANDROID_HOME="$sdk" PATH="/usr/bin:/bin:$sdk/platform-tools" bash -c "$(android_shell)"$'\nprintf %s "$PATH"')"
  [[ ":$result:" == *":$sdk/emulator:"* ]] || false
  [ "$(printf '%s' "$result" | tr ':' '\n' | grep -cx "$sdk/platform-tools")" -eq 1 ]
}

@test "sin terminal no pregunta por los agentes y usa claude-code si esta el grupo claude" {
  load_libs
  android_ask
  [ -z "${DEV_SETUP_ANDROID_SKILL_AGENTS:-}" ]
  [ "$(android_skill_agents)" = claude-code ]
  DEV_SETUP_CLAUDE=0
  [ -z "$(android_skill_agents)" ]
}

@test "propone los agentes que encuentra en la maquina" {
  load_libs
  mkdir -p "$HOME/.copilot" "$HOME/.junie" "$HOME/.config/opencode"
  [ "$(android_detect_agents)" = claude-code,github-copilot,junie,opencode ]
  rm -rf "$HOME/.copilot" "$HOME/.junie" "$HOME/.config/opencode"
  DEV_SETUP_CLAUDE=0
  # ~/.claude existe (lo crean los enlaces de agent-skills), pero sin el grupo claude cuenta el comando.
  [ "$(android_detect_agents)" = claude-code ]
  rm "$STUBS/claude"
  hash -r
  [ "$(android_detect_agents)" = android-studio ]
}

@test "bootstrap muestra una linea por agente al instalar las skills oficiales" {
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  grep -qx 'android skills add --agent=claude-code skill-missing' "$FAKE_LOG"
  [[ "$output" == *"claude-code: 1 ya estaba, 1 instalada (skill-missing)"* ]] || false
  [[ "$output" != *"ya está para"* ]] || false
  grep -q 'skill-installed ya está para claude-code' "$HOME"/Library/Logs/dev-setup/*.log
}

@test "con todas las skills oficiales, bootstrap muestra una sola linea por agente" {
  export FAKE_ANDROID_SKILLS="claude-code:skill-installed claude-code:skill-missing github-copilot:skill-installed"
  printf 'DEV_SETUP_ANDROID_SKILL_AGENTS=claude-code,github-copilot\n' >>"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"claude-code: las 2 ya están"* ]] || false
  [[ "$output" == *"github-copilot: 1 ya estaba, 1 instalada (skill-missing)"* ]] || false
  [ "$(grep -c 'android skills add' "$FAKE_LOG")" -eq 1 ]
}

@test "si todas faltan, bootstrap dice cuantas instalo; con --dry-run, ninguna" {
  export FAKE_ANDROID_SKILLS=""
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"claude-code: las 2 instaladas"* ]] || false
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"*"skills add --agent=claude-code skill-installed"* ]] || false
  [[ "$output" != *"instaladas"* ]] || false
}

@test "si una skill oficial falla, queda en su linea y el resto en la del agente" {
  make_stub android <<'STUB'
printf 'android %s\n' "$*" >>"$FAKE_LOG"
[ "$1 ${2:-}" != "skills add" ] || exit 1
[ "$1 ${2:-}" != "skills list" ] || printf 'skill-installed\nDescripcion.\n\n'
exit 0
STUB
  run "$DEV_SETUP" bootstrap --yes
  [[ "$output" == *"✖ No se pudo instalar la skill skill-missing para claude-code: el detalle está en el log"* ]] || false
  [[ "$output" == *"✔ claude-code: 1 ya estaba"$'\n'* ]] || false
  [[ "$output" != *"instalada"* ]] || false
}

@test "doctor dice que JDK usa la terminal y que linea del shell define JAVA_HOME" {
  mkdir -p "$HOME/jdks/jdk-11"
  printf 'IMPLEMENTOR="Fake"\nJAVA_VERSION="11.0.20"\n' >"$HOME/jdks/jdk-11/release"
  export JAVA_HOME="$HOME/jdks/jdk-11"
  printf 'export JAVA_HOME=%s\n' "$JAVA_HOME" >"$HOME/.zshrc"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"JAVA_HOME: $JAVA_HOME (JDK 11.0.20)"* ]] || false
  [[ "$output" == *"dev-setup propone el JDK 17 para la terminal, pero respeta tu JAVA_HOME: lo define la línea 1 de ~/.zshrc"* ]] || false
}

@test "doctor no comenta un JAVA_HOME que ya es el JDK propuesto, y avisa si la carpeta no existe" {
  mkdir -p "$HOME/jdks/jdk-17"
  printf 'JAVA_VERSION="17.0.9"\n' >"$HOME/jdks/jdk-17/release"
  JAVA_HOME="$HOME/jdks/jdk-17" run "$DEV_SETUP" doctor
  [[ "$output" == *"(JDK 17.0.9)"* ]] || false
  [[ "$output" != *"dev-setup propone el JDK"* ]] || false
  JAVA_HOME="$HOME/no-existe" run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"JAVA_HOME apunta a una carpeta que no existe: $HOME/no-existe"* ]] || false
}
