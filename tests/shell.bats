#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  export DEV_SETUP_SKIP_OS_CHECK=1
}

@test "bootstrap --yes escribe el bloque en ~/.zshrc y la segunda vez no cambia nada" {
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  grep -qx '# >>> dev-setup >>>' "$HOME/.zshrc"
  grep -q 'HOME/.local/bin' "$HOME/.zshrc"
  grep -q 'java_home -F -v 17' "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$BATS_TEST_TMPDIR/first"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  cmp "$HOME/.zshrc" "$BATS_TEST_TMPDIR/first"
  [ "$(find "$HOME" -name '.zshrc.bak-*' | wc -l | tr -d ' ')" -eq 0 ]
}

@test "sin --yes ni terminal, bootstrap no toca ~/.zshrc" {
  printf 'alias ll="ls -l"\n' >"$HOME/.zshrc"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.zshrc")" = 'alias ll="ls -l"' ]
  [[ "$output" == *"Sin cambios en $HOME/.zshrc"* ]] || false
  [[ "$output" == *"==> Lo que te toca"*"Quedó sin aplicar el cambio en ~/.zshrc: corre dev-setup update en una terminal para revisarlo, o dev-setup update --yes"* ]] || false
  # Nadie dijo que no: no va con lo omitido por elección.
  [[ "$output" == *"Sin aplicar:"$'\n'*"      bloque de dev-setup en ~/.zshrc (no hay una terminal donde preguntarte)"* ]] || false
  [[ "$output" != *"no aceptaste el cambio"* ]] || false
}

@test "un cambio que rechazas queda como omitido, no como sin aplicar" {
  load_libs
  can_prompt() { return 0; }
  summary_declined "bloque de dev-setup"
  [ "$(summary_items omitido)" = "bloque de dev-setup (no aceptaste el cambio)" ]
  [ -z "$(summary_items pendiente)" ]
}

@test "con el cambio aplicado no queda ningun paso pendiente por el archivo" {
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" != *"Quedó sin aplicar"* ]] || false
}

@test "doctor avisa si falta el bloque y lo da por bueno despues de bootstrap" {
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Falta el bloque de dev-setup"* ]] || false
  "$DEV_SETUP" bootstrap --yes >/dev/null
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Bloque de dev-setup al día"* ]] || false
}

@test "doctor detecta un bloque desactualizado" {
  printf '# >>> dev-setup >>>\nexport VIEJO=1\n# <<< dev-setup <<<\n' >"$HOME/.zshrc"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"desactualizado"* ]] || false
}

@test "respeta ZDOTDIR" {
  export ZDOTDIR="$BATS_TEST_TMPDIR/zdot"
  mkdir -p "$ZDOTDIR"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  grep -qx '# >>> dev-setup >>>' "$ZDOTDIR/.zshrc"
  [ ! -e "$HOME/.zshrc" ]
}

@test "el bloque es valido para zsh y bash" {
  "$DEV_SETUP" bootstrap --yes >/dev/null
  bash -n "$HOME/.zshrc"
  if command -v zsh >/dev/null; then zsh -n "$HOME/.zshrc"; fi
}

@test "avisa si el shell no es zsh ni bash" {
  export SHELL=/usr/local/bin/fish
  run "$DEV_SETUP" doctor
  [[ "$output" == *"dev-setup configura zsh y bash; se usa ~/.zshrc"* ]] || false
}

@test "con bash, el bloque va en ~/.bash_profile y funciona en bash" {
  export SHELL=/bin/bash DEV_SETUP_SKIP_OS_CHECK=1
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  grep -qx '# >>> dev-setup >>>' "$HOME/.bash_profile"
  [ ! -e "$HOME/.zshrc" ]
  bash -n "$HOME/.bash_profile"
  [[ "$output" == *"source $HOME/.bash_profile"* ]] || false
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Bloque de dev-setup al día"* ]] || false
}

@test "con bash, el bloque va en el archivo que bash ya lee, sin taparlo" {
  export SHELL=/bin/bash
  load_libs
  for file in .profile .bash_login .bash_profile; do
    # Cada vuelta agrega uno que bash lee antes que los anteriores.
    printf 'export MI_VAR=%s\n' "$file" >"$HOME/$file"
    [ "$(shell_rc_path)" = "$HOME/$file" ]
  done
  rm "$HOME/.bash_login" "$HOME/.bash_profile"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  grep -qx '# >>> dev-setup >>>' "$HOME/.profile"
  [ ! -e "$HOME/.bash_profile" ]
  # shellcheck disable=SC2016
  [ "$(env -i HOME="$HOME" /bin/bash -lc 'printf %s "$MI_VAR"')" = .profile ]
  sh -n "$HOME/.profile"
}

@test "los cambios en archivos del usuario van al final, juntos y despues de instalar" {
  mkdir -p "$HOME/Applications/Android Studio.app" "$HOME/Library/Application Support/Google/AndroidStudio2026.1"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> Plugins de Claude Code"*"==> Android Studio"*"==> Claude Code (settings.json)"*"==> Shell"*"==> Resumen"* ]] || false
  [ -f "$HOME/.claude/settings.json" ]
  grep -qx -- '-Xmx4096m' "$HOME/Library/Application Support/Google/AndroidStudio2026.1/studio.vmoptions"
}

@test "update tambien revisa las configuraciones al final" {
  "$DEV_SETUP" bootstrap --yes >/dev/null
  rm "$HOME/.claude/settings.json"
  run "$DEV_SETUP" update --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> Plugins de Claude Code"*"==> Claude Code (settings.json)"*"==> Shell"* ]] || false
  [ -f "$HOME/.claude/settings.json" ]
}

@test "bootstrap pone ~/.local/bin en el PATH de los instaladores; doctor no cambia el PATH" {
  make_stub brew <<'STUB'
printf 'brew %s PATH=%s\n' "$1" "$PATH" >>"$FAKE_LOG"
[ "$1" != list ] || exit 1
[ "$1" != --version ] || echo "Homebrew 9.9.9"
exit 0
STUB
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -q "^brew install PATH=$HOME/.local/bin:" "$FAKE_LOG"
  : >"$FAKE_LOG"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  grep -q '^brew --version PATH=' "$FAKE_LOG"
  [ "$(grep -c "$HOME/.local/bin" "$FAKE_LOG")" -eq 0 ]
}

@test "shell_rc_defines encuentra la linea que define una variable fuera del bloque" {
  load_libs
  run shell_rc_defines JAVA_HOME
  [ "$status" -eq 1 ]
  printf '%s\n' '# mi zshrc' 'export JAVA_HOME=$(/usr/libexec/java_home -v 17)' \
    '# >>> dev-setup >>>' 'export JAVA_HOME="otro"' '# <<< dev-setup <<<' >"$HOME/.zshrc"
  [ "$(shell_rc_defines JAVA_HOME)" = 2 ]
  printf '%s\n' '# >>> dev-setup >>>' 'export JAVA_HOME="otro"' '# <<< dev-setup <<<' 'MI_JAVA_HOME=x' >"$HOME/.zshrc"
  run shell_rc_defines JAVA_HOME
  [ "$status" -eq 1 ]
}
