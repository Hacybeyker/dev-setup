#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  export DEV_SETUP_SKIP_OS_CHECK=1
}

@test "doctor clasifica cada herramienta del Brewfile" {
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"tool-managed (Homebrew)"* ]] || false
  [[ "$output" == *"tool-external: instalado fuera de Homebrew"* ]] || false
  [[ "$output" == *"tool-missing: falta"* ]] || false
  [[ "$output" == *"app-external: instalado fuera de Homebrew"* ]] || false
  [[ "$output" == *"jdk-external: ya hay un JDK 17 fuera de Homebrew, se respeta"* ]] || false
  [[ "$output" == *"app-optional: grupo ai-local desactivado"* ]] || false
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap instala solo lo que falta y respeta lo que existe fuera de Homebrew" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'brew install tool-missing' "$FAKE_LOG"
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 1 ]
}

@test "--with instala las herramientas del grupo" {
  run "$DEV_SETUP" bootstrap --with ai-local
  [ "$status" -eq 0 ]
  grep -qx 'brew install --cask app-optional' "$FAKE_LOG"
}

@test "bootstrap --dry-run anuncia la instalacion sin hacerla" {
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"*"install tool-missing"* ]] || false
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "update solo actualiza lo que gestiona Homebrew" {
  export FAKE_BREW_CASKS="app-managed" FAKE_BREW_OUTDATED="tool-managed"
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  grep -qx 'brew update' "$FAKE_LOG"
  grep -qx 'brew upgrade --formula tool-managed' "$FAKE_LOG"
  [ "$(grep -c 'brew upgrade --cask' "$FAKE_LOG")" -eq 0 ]
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" == *"tool-missing: falta"* ]] || false
  [[ "$output" == *"Actualizado:"$'\n'"      tool-managed 1.0 → 2.0"* ]] || false
}

@test "update dice la version nueva aunque la anterior siga instalada" {
  # Como el brew real sin limpieza: lista las dos, y no siempre en el mismo orden.
  make_stub brew <<'STUB'
case "$1" in
  list) [ "$4" = tool-managed ] || exit 1; if [ -e "$FAKE_LOG.up" ]; then echo "tool-managed $FAKE_VERSIONS"; else echo "tool-managed 1.9"; fi ;;
  outdated) [ "$2" != --formula ] || echo tool-managed ;;
  upgrade) : >"$FAKE_LOG.up" ;;
esac
STUB
  for versions in "1.10 1.9" "1.9 1.10"; do
    rm -f "$FAKE_LOG.up"
    FAKE_VERSIONS="$versions" run "$DEV_SETUP" update
    [[ "$output" == *"Actualizado:"$'\n'"      tool-managed 1.9 → 1.10"* ]] || false
  done
}

@test "si falla la actualizacion de algo de un tap, queda como falla" {
  # brew outdated lo nombra con su tap y brew list, sin él.
  make_stub brew <<'STUB'
case "$1" in
  list) [ "$4" = tool-managed ] || exit 1; echo "tool-managed 1.0" ;;
  outdated) [ "$2" != --formula ] || echo usuario/tap/tool-managed ;;
  upgrade) exit 1 ;;
esac
STUB
  run "$DEV_SETUP" update
  [ "$status" -eq 1 ]
  [[ "$output" == *"Falló:"$'\n'"      tool-managed: no se pudo actualizar con Homebrew (sigue en 1.0)"* ]] || false
}

@test "update no le pide a Homebrew actualizar lo que ya esta al dia" {
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  grep -qx 'brew outdated --formula --quiet tool-managed' "$FAKE_LOG"
  [ "$(grep -c 'brew upgrade' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" == *"Revisado (se actualizó si había versión nueva):"$'\n'"      tool-managed"* ]] || false
}

@test "bootstrap corre un solo brew update, antes de instalar, con su salida en el log" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ "$(grep -cx 'brew update' "$FAKE_LOG")" -eq 1 ]
  [ "$(grep -n 'brew update' "$FAKE_LOG" | cut -d: -f1)" -lt "$(grep -n 'brew install' "$FAKE_LOG" | head -n 1 | cut -d: -f1)" ]
}

@test "brewfile_jdk no falla aunque haya muchas entradas despues del JDK" {
  load_libs
  set -o pipefail
  # Más de lo que cabe en un pipe: si awk no lee todo, brewfile_entries falla siempre y no a veces.
  {
    printf 'cask "un-jdk"  # jdk: 21\n'
    for ((i = 0; i < 3000; i++)); do printf 'brew "herramienta-con-un-nombre-largo-%s"  # bin: x\n' "$i"; done
  } >"$BATS_TEST_TMPDIR/Brewfile"
  DEV_SETUP_BREWFILE="$BATS_TEST_TMPDIR/Brewfile"
  run brewfile_jdk
  [ "$status" -eq 0 ]
  [ "$output" = 21 ]
}

@test "si brew install falla, avisa y sigue con lo demas" {
  make_stub brew <<'STUB'
printf 'brew %s\n' "$*" >>"$FAKE_LOG"
case "$1" in
  list) [ "$4" = tool-managed ] && { echo "tool-managed 1.0"; exit 0; }; exit 1 ;;
  install) [ "$2" = tool-missing ] && exit 1 ;;
esac
exit 0
STUB
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 1 ]
  [[ "$output" == *"No se pudo instalar tool-missing con Homebrew; se sigue con lo demás"* ]] || false
  [[ "$output" == *"Falló:"$'\n'"      tool-missing: falló brew install tool-missing"* ]] || false
  [[ "$output" == *"==> Shell"* ]] || false
}

@test "dev-setup corre Homebrew sin auto update, limpieza, consejos ni confirmaciones" {
  make_stub brew <<'STUB'
printf 'brew %s %s%s%s%s\n' "$1" "$HOMEBREW_NO_AUTO_UPDATE" "$HOMEBREW_NO_INSTALL_CLEANUP" "$HOMEBREW_NO_ENV_HINTS" "$HOMEBREW_NO_ASK" >>"$FAKE_LOG"
[ "$1" != list ] || exit 1
exit 0
STUB
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'brew install 1111' "$FAKE_LOG"
}

@test "un JDK de otra version no pasa por el del Brewfile: falta y se instala" {
  export FAKE_JDKS="11"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"jdk-external: falta"* ]] || false
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'brew install --cask jdk-external' "$FAKE_LOG"
}

@test "la deteccion del JDK usa java_home con -F y sin JAVA_HOME" {
  export JAVA_HOME=/fake/jdk-11
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  grep -qx 'java_home -F -v 17 JAVA_HOME=' "$FAKE_LOG"
  [ "$(grep -c '^java_home -v' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap nombra el JDK que ya existe, no la cask que no instala" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"JDK 17 ya está instalado fuera de Homebrew: se respeta y no se instala jdk-external"* ]] || false
  [[ "$output" == *"      JDK 17 (fuera de Homebrew)"* ]] || false
}

@test "el bloque del shell solo exporta JAVA_HOME si hay un JDK de esa version" {
  load_libs
  [[ "$(base_shell)" == *'/usr/libexec/java_home -F -v 17 >/dev/null 2>&1; then export JAVA_HOME="$(/usr/libexec/java_home -F -v 17)"'* ]] || false
}

@test "al instalar de un tap ajeno a Homebrew avisa en que se confia" {
  use_kotlin_lsp_brewfile
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"kotlin-lsp viene del tap JetBrains/utils, ajeno a Homebrew"* ]] || false
}

@test "base_verify lista los comandos de lo que se elige del Brewfile" {
  load_libs
  run base_verify
  [[ "$output" == *"brew --version"* ]] || false
  [[ "$output" == *"tool-managed-bin --version"* ]] || false
  [[ "$output" == *"java -version"* ]] || false
  [[ "$output" != *"App Optional"* ]] || false
}

@test "sin Homebrew, bootstrap --dry-run muestra su instalador oficial" {
  rm "$STUBS/brew"
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"* ]] || false
  [[ "$output" == *"brew install tool-missing"* ]] || false
}

@test "con Homebrew pero sin Command Line Tools, bootstrap las pide y se detiene" {
  export FAKE_NO_CLT=1
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 1 ]
  grep -qx 'xcode-select --install' "$FAKE_LOG"
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap enlaza dev-setup en ~/.local/bin" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.local/bin/dev-setup")" = "$REPO_ROOT/bin/dev-setup" ]
  [[ "$output" == *"Comando dev-setup en $HOME/.local/bin/dev-setup"* ]] || false
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Comando dev-setup en $HOME/.local/bin/dev-setup"* ]] || false
}

@test "bootstrap no reemplaza un ~/.local/bin/dev-setup ajeno" {
  mkdir -p "$HOME/.local/bin"
  printf 'mio\n' >"$HOME/.local/bin/dev-setup"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.local/bin/dev-setup")" = mio ]
  [[ "$output" == *"no apunta a este repo"* ]] || false
}

@test "cada entrada del Brewfile real indica como detectarla fuera de Homebrew" {
  load_libs
  DEV_SETUP_BREWFILE="$REPO_ROOT/Brewfile"
  run brewfile_entries
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  while IFS='|' read -r kind name group htype hvalue; do
    [ -n "$name" ]
    case "$htype" in bin | app | jdk) ;; *) echo "sin detección: $name" >&2; return 1 ;; esac
    [ -n "$hvalue" ]
  done <<<"$output"
}

@test "el Brewfile real usa solo grupos que existen" {
  load_libs
  DEV_SETUP_BREWFILE="$REPO_ROOT/Brewfile"
  while IFS='|' read -r kind name group htype hvalue; do
    [ -z "$group" ] || is_group "$(group_name_from_var "$group")"
  done < <(brewfile_entries)
}

@test "si no se puede descargar Homebrew, bootstrap se detiene con un mensaje claro" {
  rm "$STUBS/brew"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"No se pudo descargar"*"Homebrew/install"*"No se pudo instalar Homebrew"* ]] || false
}

@test "bootstrap instala kotlin-lsp de JetBrains con Homebrew y la segunda vez no lo reinstala" {
  use_kotlin_lsp_brewfile
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'brew install JetBrains/utils/kotlin-lsp' "$FAKE_LOG"
  : >"$FAKE_LOG"
  export FAKE_BREW_FORMULAE="JetBrains/utils/kotlin-lsp"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"JetBrains/utils/kotlin-lsp ya está (Homebrew)"* ]] || false
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "bootstrap no reinstala kotlin-lsp si ya esta en el PATH" {
  use_kotlin_lsp_brewfile
  make_stub kotlin-lsp <<'STUB'
exit 0
STUB
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"JetBrains/utils/kotlin-lsp ya está instalado fuera de Homebrew: se respeta"* ]] || false
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "sin el grupo kotlin-lsp, o sin claude, no instala kotlin-lsp" {
  use_kotlin_lsp_brewfile
  run "$DEV_SETUP" bootstrap --without kotlin-lsp
  [ "$status" -eq 0 ]
  rm "$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" bootstrap --without claude
  [ "$status" -eq 0 ]
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "update con un local.env anterior y sin claude no avisa que falta kotlin-lsp" {
  use_kotlin_lsp_brewfile
  printf 'DEV_SETUP_CLAUDE=0\n' >"$DEV_SETUP_LOCAL_ENV"
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  [[ "$output" != *"kotlin-lsp: falta"* ]] || false
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "brewfile_install_hint da el comando de Homebrew y, si es de un grupo, el de dev-setup" {
  load_libs
  DEV_SETUP_BREWFILE="$REPO_ROOT/Brewfile"
  [ "$(brewfile_install_hint kotlin-lsp)" = "brew install JetBrains/utils/kotlin-lsp o dev-setup bootstrap --with kotlin-lsp" ]
  DEV_SETUP_BREWFILE="$REPO_ROOT/tests/fixtures/Brewfile"
  [ "$(brewfile_install_hint tool-missing-bin)" = "brew install tool-missing" ]
  run brewfile_install_hint no-existe
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}
