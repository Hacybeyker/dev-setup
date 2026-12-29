#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  export DEV_SETUP_SKIP_OS_CHECK=1
  SETTINGS="$HOME/.claude/settings.json"
}

@test "doctor muestra Claude Code, marketplaces y plugins" {
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Claude Code 2.1.300 (Claude Code)"* ]] || false
  [[ "$output" == *"✔ Marketplace market-installed"* ]] || false
  [[ "$output" == *"Marketplace market-missing: falta"* ]] || false
  [[ "$output" == *"Marketplace market-optional: grupo terminal desactivado"* ]] || false
  [[ "$output" == *"✔ plugin-installed@market-installed"* ]] || false
  [[ "$output" == *"plugin-missing@market-installed: falta"* ]] || false
  [[ "$output" == *"plugin-optional@market-optional: grupo terminal desactivado"* ]] || false
  [[ "$output" != *"engineering"* ]] || false
}

@test "bootstrap agrega solo los marketplaces y plugins que faltan, en scope user" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'claude plugin marketplace add owner/market-missing --scope user' "$FAKE_LOG"
  grep -qx 'claude plugin install plugin-missing@market-installed --scope user' "$FAKE_LOG"
  [ "$(grep -c 'claude plugin marketplace add' "$FAKE_LOG")" -eq 1 ]
  [ "$(grep -c 'claude plugin install' "$FAKE_LOG")" -eq 1 ]
}

@test "--with terminal agrega el marketplace y el plugin del grupo" {
  run "$DEV_SETUP" bootstrap --with terminal
  [ "$status" -eq 0 ]
  grep -qx 'claude plugin marketplace add owner/market-optional --scope user' "$FAKE_LOG"
  grep -qx 'claude plugin install plugin-optional@market-optional --scope user' "$FAKE_LOG"
}

@test "bootstrap --dry-run no instala plugins" {
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"*"plugin install plugin-missing@market-installed --scope user"* ]] || false
  [ "$(grep -cE 'claude plugin (install|marketplace add)' "$FAKE_LOG")" -eq 0 ]
}

@test "sin Claude Code, bootstrap --dry-run muestra su instalador oficial" {
  rm "$STUBS/claude"
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"claude.ai/install.sh"* ]] || false
}

@test "update actualiza Claude Code y solo los plugins de la lista" {
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  grep -qx 'claude update' "$FAKE_LOG"
  grep -qx 'claude plugin marketplace update market-installed' "$FAKE_LOG"
  grep -qx 'claude plugin update plugin-installed@market-installed' "$FAKE_LOG"
  [ "$(grep -c 'claude plugin update' "$FAKE_LOG")" -eq 1 ]
  [[ "$output" == *"plugin-missing@market-installed: falta"* ]] || false
}

@test "update actualiza con Homebrew un Claude Code instalado con su cask" {
  export FAKE_BREW_CASKS="claude-code" FAKE_BREW_OUTDATED="claude-code"
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  grep -qx 'brew upgrade --cask claude-code' "$FAKE_LOG"
  [ "$(grep -c '^claude update' "$FAKE_LOG")" -eq 0 ]
}

@test "update no pide actualizar la cask de Claude Code si ya esta al dia" {
  export FAKE_BREW_CASKS="claude-code"
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  [ "$(grep -c 'brew upgrade --cask claude-code' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" == *"plugin-installed@market-installed revisado"* ]] || false
}

@test "bootstrap --yes crea settings.json con la atribucion vacia y las carpetas de skills" {
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [ "$(jq -r '.attribution.commit' "$SETTINGS")" = "" ]
  [ "$(jq -r '.attribution.sessionUrl' "$SETTINGS")" = false ]
  jq -e --arg d "$HOME/.claude/skills" '.permissions.additionalDirectories | index($d)' "$SETTINGS"
  # install.sh enlaza con la ruta física (pwd -P): en macOS /var es un enlace a /private/var.
  jq -e --arg d "$(cd "$DEV_SETUP_AGENT_SKILLS_DIR" && pwd -P)/skills" '.permissions.additionalDirectories | index($d)' "$SETTINGS"
}

@test "settings.json conserva lo que ya tienes y solo agrega lo que falta" {
  mkdir -p "$HOME/.claude"
  printf '%s\n' '{"model":"opus","attribution":{"commit":"mio"},"permissions":{"allow":["Bash(ls)"],"additionalDirectories":["/otra"]}}' >"$SETTINGS"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [ "$(jq -r '.model' "$SETTINGS")" = opus ]
  [ "$(jq -r '.attribution.commit' "$SETTINGS")" = mio ]
  [ "$(jq -r '.attribution.pr' "$SETTINGS")" = "" ]
  [ "$(jq -r '.permissions.allow[0]' "$SETTINGS")" = "Bash(ls)" ]
  [ "$(jq -r '.permissions.additionalDirectories[0]' "$SETTINGS")" = /otra ]
  jq -e --arg d "$HOME/.claude/skills" '.permissions.additionalDirectories | index($d)' "$SETTINGS"
  [ "$(find "$HOME/.claude" -name 'settings.json.bak-*' | wc -l | tr -d ' ')" -eq 1 ]
}

@test "settings.json: la segunda vez no cambia nada ni respalda" {
  "$DEV_SETUP" bootstrap --yes >/dev/null
  cp "$SETTINGS" "$BATS_TEST_TMPDIR/first"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  cmp "$SETTINGS" "$BATS_TEST_TMPDIR/first"
  [ "$(find "$HOME/.claude" -name 'settings.json.bak-*' | wc -l | tr -d ' ')" -eq 0 ]
  run "$DEV_SETUP" doctor
  [[ "$output" == *"tiene la configuración de dev-setup"* ]] || false
}

@test "un settings.json con formato distinto pero el mismo contenido no se reescribe" {
  "$DEV_SETUP" bootstrap --yes >/dev/null
  jq -c . "$SETTINGS" >"$BATS_TEST_TMPDIR/compacto" && cp "$BATS_TEST_TMPDIR/compacto" "$SETTINGS"
  run "$DEV_SETUP" bootstrap --yes
  cmp "$SETTINGS" "$BATS_TEST_TMPDIR/compacto"
}

@test "un settings.json invalido no se toca y bootstrap sigue" {
  mkdir -p "$HOME/.claude"
  printf '{ roto\n' >"$SETTINGS"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"no es JSON válido"* ]] || false
  [ "$(cat "$SETTINGS")" = "{ roto" ]
  grep -q 'claude plugin install' "$FAKE_LOG"
}

@test "bootstrap --dry-run no escribe settings.json" {
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$SETTINGS" ]
}

@test "respeta CLAUDE_CONFIG_DIR" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/claude-config"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [ -f "$CLAUDE_CONFIG_DIR/settings.json" ]
  [ ! -e "$SETTINGS" ]
}

@test "las listas reales de Claude Code son validas" {
  load_libs
  while read -r id group; do
    [[ "$id" == *@* ]] || false
    [ -z "$group" ] || is_group "$group"
  done < <(list_entries "$REPO_ROOT/claude/plugins.txt")
  while read -r name source group; do
    [[ "$source" == */* ]] || false
    [ -z "$group" ] || is_group "$group"
  done < <(list_entries "$REPO_ROOT/claude/marketplaces.txt")
  jq -e . "$REPO_ROOT/claude/settings.json"
}

@test "los comandos de claude no heredan la entrada de la terminal" {
  load_libs
  printf 'entrada\n' >"$BATS_TEST_TMPDIR/stdin"
  export FAKE_CLAUDE_STRICT_STDIN=1
  run claude_install_plugins <"$BATS_TEST_TMPDIR/stdin"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Marketplace market-installed"* ]] || false
  [[ "$output" == *"plugin-installed@market-installed"* ]] || false
  run accounts_doctor <"$BATS_TEST_TMPDIR/stdin"
  [[ "$output" == *"✔ Claude Code"* ]] || false
}

@test "si no se puede descargar Claude Code, bootstrap salta sus plugins y sigue" {
  rm "$STUBS/claude"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"No se pudo descargar https://claude.ai/install.sh"* ]] || false
  [[ "$output" == *"Sin Claude Code se saltan su configuración y sus plugins"* ]] || false
  [ "$(grep -c 'plugin install' "$FAKE_LOG")" -eq 0 ]
  [ ! -e "$HOME/.claude/settings.json" ]
  [[ "$output" == *"==> Shell"* ]] || false
  [[ "$output" == *"Lo que te toca"*"brew install --cask claude-code"* ]] || false
  [ "$(grep -c 'brew install --cask claude-code' "$FAKE_LOG")" -eq 0 ]
}

@test "si la red rechaza claude.ai, lo dice con el codigo HTTP" {
  rm "$STUBS/claude"
  make_stub curl <<'STUB'
printf 'curl %s\n' "$*" >>"$FAKE_LOG"
echo "curl: (22) The requested URL returned error: 403" >&2
exit 22
STUB
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"Falló:"*"      Claude Code: claude.ai rechazó la descarga (HTTP 403): puede que tu red o un proxy lo bloquee"* ]] || false
}

@test "sin el grupo claude no instala ni configura Claude Code" {
  rm "$STUBS/claude"
  run "$DEV_SETUP" bootstrap --without claude
  [ "$status" -eq 0 ]
  [ "$(grep -c 'claude.ai' "$FAKE_LOG")" -eq 0 ]
  [ ! -e "$HOME/.claude/settings.json" ]
  [[ "$output" != *"claude auth login"* ]] || false
}

# with_kotlin_lsp_plugin: la lista de plugins de prueba con kotlin-lsp atado a su grupo, como en la real, y el
# Brewfile con su entrada real.
with_kotlin_lsp_plugin() {
  cp -R "$REPO_ROOT/tests/fixtures/claude" "$BATS_TEST_TMPDIR/claude-data"
  printf '%s\n' 'kotlin-lsp@market-installed kotlin-lsp' >>"$BATS_TEST_TMPDIR/claude-data/plugins.txt"
  export DEV_SETUP_CLAUDE_DATA="$BATS_TEST_TMPDIR/claude-data"
  use_kotlin_lsp_brewfile
}

@test "el plugin kotlin-lsp se instala solo con el grupo kotlin-lsp" {
  with_kotlin_lsp_plugin
  run "$DEV_SETUP" bootstrap --without kotlin-lsp
  [ "$status" -eq 0 ]
  [ "$(grep -c 'claude plugin install kotlin-lsp' "$FAKE_LOG")" -eq 0 ]
  run "$DEV_SETUP" bootstrap --with kotlin-lsp
  [ "$status" -eq 0 ]
  grep -qx 'claude plugin install kotlin-lsp@market-installed --scope user' "$FAKE_LOG"
}

@test "doctor avisa como instalar kotlin-lsp si su grupo esta activo y falta el binario" {
  with_kotlin_lsp_plugin
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"kotlin-lsp@market-installed: falta"* ]] || false
  [[ "$output" == *"kotlin-lsp@market-installed necesita kotlin-lsp y no está en el PATH: instálalo con brew install JetBrains/utils/kotlin-lsp o dev-setup bootstrap --with kotlin-lsp"* ]] || false
  [[ "$output" != *"claude plugin disable"* ]] || false
  [ "$(grep -c 'brew install' "$FAKE_LOG")" -eq 0 ]
}

@test "doctor muestra donde esta el binario de kotlin-lsp" {
  with_kotlin_lsp_plugin
  make_stub kotlin-lsp <<'STUB'
exit 0
STUB
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"✔ kotlin-lsp en $STUBS/kotlin-lsp (lo usa kotlin-lsp@market-installed)"* ]] || false
  [[ "$output" != *"necesita kotlin-lsp"* ]] || false
}

@test "sin el grupo kotlin-lsp, doctor avisa si el plugin sigue activo sin el binario" {
  with_kotlin_lsp_plugin
  export FAKE_CLAUDE_PLUGINS="plugin-installed@market-installed kotlin-lsp@market-installed"
  run "$DEV_SETUP" doctor --without kotlin-lsp
  [ "$status" -eq 0 ]
  [[ "$output" == *"kotlin-lsp@market-installed: grupo kotlin-lsp desactivado"* ]] || false
  [[ "$output" == *"kotlin-lsp@market-installed necesita kotlin-lsp y no está en el PATH: instálalo con brew install JetBrains/utils/kotlin-lsp o dev-setup bootstrap --with kotlin-lsp; o desactiva el plugin con claude plugin disable kotlin-lsp@market-installed"* ]] || false
  [ "$(grep -cE 'claude plugin (install|disable)' "$FAKE_LOG")" -eq 0 ]
}

@test "sin el grupo kotlin-lsp, doctor no pide el binario si el plugin no esta activo" {
  with_kotlin_lsp_plugin
  run "$DEV_SETUP" doctor --without kotlin-lsp
  [ "$status" -eq 0 ]
  [[ "$output" == *"kotlin-lsp@market-installed: grupo kotlin-lsp desactivado"* ]] || false
  [[ "$output" != *"necesita kotlin-lsp"* ]] || false
  export FAKE_CLAUDE_PLUGINS="kotlin-lsp@market-installed" FAKE_CLAUDE_DISABLED_PLUGINS="kotlin-lsp@market-installed"
  run "$DEV_SETUP" doctor --without kotlin-lsp
  [ "$status" -eq 0 ]
  [[ "$output" != *"necesita kotlin-lsp"* ]] || false
}

@test "doctor no busca kotlin-lsp si el plugin no esta en la lista" {
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"necesita kotlin-lsp"* ]] || false
}

@test "cada plugin real que necesita un comando va con el grupo que lo instala" {
  load_libs
  DEV_SETUP_BREWFILE="$REPO_ROOT/Brewfile"
  while read -r id group; do
    bin="$(claude_plugin_binary "$id")" || continue
    want="$(brewfile_entries | awk -F'|' -v bin="$bin" '$4 == "bin" && $5 == bin { print $3; exit }')"
    [ -n "$want" ]
    [ "$group" = "$(group_name_from_var "$want")" ]
  done < <(list_entries "$REPO_ROOT/claude/plugins.txt")
}

@test "cada plugin real esta en un marketplace de la lista y va con su grupo" {
  load_libs
  while read -r id group; do
    market="$(list_entries "$REPO_ROOT/claude/marketplaces.txt" | awk -v m="${id#*@}" '$1 == m { print ($3 == "" ? "-" : $3); exit }')"
    [ -n "$market" ]
    [ "$market" = - ] || [ "$group" = "$market" ]
  done < <(list_entries "$REPO_ROOT/claude/plugins.txt")
}
