#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  INSTALL="$REPO_ROOT/install.sh"
  export DEV_SETUP_SKIP_OS_CHECK=1
  export DEV_SETUP_DIR="$HOME/Claude/dev-setup"
  export DEV_SETUP_REF=v9.9.9
  export DEV_SETUP_REPO_URL="$BATS_TEST_TMPDIR/origin/dev-setup"
  make_fake_dev_setup_origin "$DEV_SETUP_REPO_URL"
  make_stub sleep <<'STUB'
exit 0
STUB
}

# Un repo dev-setup falso con el tag v9.9.9, cuyo bin/dev-setup solo registra sus argumentos.
make_fake_dev_setup_origin() {
  mkdir -p "$1/bin"
  printf '#!/usr/bin/env bash\nprintf "dev-setup %%s\\n" "$*" >>"$FAKE_LOG"\n' >"$1/bin/dev-setup"
  chmod +x "$1/bin/dev-setup"
  git -C "$1" init --quiet
  git -C "$1" add -A
  git -C "$1" -c user.name=test -c user.email=test@example.com commit --quiet -m inicial
  git -C "$1" tag v9.9.9
}

@test "clona la version fijada y corre bootstrap con los argumentos" {
  run bash "$INSTALL" --with node
  [ "$status" -eq 0 ]
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags)" = v9.9.9 ]
  grep -qx 'dev-setup bootstrap --with node' "$FAKE_LOG"
}

@test "clona una etiqueta anotada sin avisos de git" {
  git -C "$DEV_SETUP_REPO_URL" -c user.name=test -c user.email=test@example.com tag -a v9.9.8 -m anotada
  export DEV_SETUP_REF=v9.9.8
  run bash "$INSTALL"
  [ "$status" -eq 0 ]
  [[ "$output" != *"warning"* ]] || false
  [[ "$output" != *"detached"* ]] || false
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags)" = v9.9.8 ]
}

@test "si la version no existe, se detiene sin dejar un clon a medias" {
  export DEV_SETUP_REF=v0.0.0
  run bash "$INSTALL"
  [ "$status" -eq 1 ]
  [[ "$output" == *"No existe la versión v0.0.0"* ]] || false
  [ ! -e "$DEV_SETUP_DIR" ]
  mkdir -p "$DEV_SETUP_DIR"
  run bash "$INSTALL"
  [ "$status" -eq 1 ]
  [ -d "$DEV_SETUP_DIR" ]
  [ -z "$(ls -A "$DEV_SETUP_DIR")" ]
}

@test "funciona llegando por un pipe" {
  run bash -c 'cat "$1" | bash -s -- --yes' _ "$INSTALL"
  [ "$status" -eq 0 ]
  grep -qx 'dev-setup bootstrap --yes' "$FAKE_LOG"
}

@test "sin Command Line Tools las instala y espera a que terminen" {
  make_stub xcode-select <<'STUB'
printf 'xcode-select %s\n' "$*" >>"$FAKE_LOG"
case "$1" in
  --install) : >"$HOME/.clt-pedidas" ;;
  -p)
    [ -e "$HOME/.clt-pedidas" ] || exit 2
    printf x >>"$HOME/.clt-esperas"
    [ "$(wc -c <"$HOME/.clt-esperas" | tr -d ' ')" -ge 3 ] || exit 2
    echo /Library/Developer/CommandLineTools
    ;;
esac
STUB
  run bash "$INSTALL"
  [ "$status" -eq 0 ]
  grep -qx 'xcode-select --install' "$FAKE_LOG"
  grep -qx 'dev-setup bootstrap' "$FAKE_LOG"
}

@test "si las Command Line Tools no terminan, se detiene sin clonar" {
  export FAKE_NO_CLT=1
  run bash "$INSTALL"
  [ "$status" -eq 1 ]
  [[ "$output" == *"vuelve a correr este comando"* ]] || false
  [ ! -e "$DEV_SETUP_DIR" ]
}

@test "si la carpeta ya es un clon de dev-setup la usa sin tocarla" {
  git clone --quiet "$DEV_SETUP_REPO_URL" "$DEV_SETUP_DIR"
  printf 'mio\n' >"$DEV_SETUP_DIR/cambio-local"
  run bash "$INSTALL"
  [ "$status" -eq 0 ]
  [[ "$output" == *"se usa tal como está"* ]] || false
  [ -e "$DEV_SETUP_DIR/cambio-local" ]
  grep -qx 'dev-setup bootstrap' "$FAKE_LOG"
}

@test "si la carpeta existe y no es dev-setup no la toca" {
  mkdir -p "$DEV_SETUP_DIR"
  printf 'mio\n' >"$DEV_SETUP_DIR/archivo"
  run bash "$INSTALL"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no se toca"* ]] || false
  [ "$(cat "$DEV_SETUP_DIR/archivo")" = mio ]
  [ "$(grep -c '^dev-setup' "$FAKE_LOG")" -eq 0 ]
}

@test "fuera de macOS se niega" {
  unset DEV_SETUP_SKIP_OS_CHECK
  make_stub uname <<'STUB'
echo Linux
STUB
  run bash "$INSTALL"
  [ "$status" -eq 1 ]
  [[ "$output" == *"solo instala en macOS"* ]] || false
  [ ! -e "$DEV_SETUP_DIR" ]
}

# publish_newer <tag>: publica en el origin falso una versión posterior a v9.9.9.
publish_newer() {
  printf '%s\n' "$1" >"$DEV_SETUP_REPO_URL/VERSION"
  git -C "$DEV_SETUP_REPO_URL" add -A
  git -C "$DEV_SETUP_REPO_URL" -c user.name=test -c user.email=test@example.com commit --quiet -m "$1"
  git -C "$DEV_SETUP_REPO_URL" tag "$1"
}

# clone_pinned <tag>: un clon fijo en un tag, como lo deja este instalador.
clone_pinned() {
  git clone --quiet "$DEV_SETUP_REPO_URL" "$DEV_SETUP_DIR"
  git -C "$DEV_SETUP_DIR" -c advice.detachedHead=false checkout --quiet "$1"
}

@test "al clonar dice que esa carpeta es la instalacion" {
  run bash "$INSTALL"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Esa carpeta es la instalación"* ]] || false
}

@test "con --yes, pasa un clon fijo en una version anterior a la de este instalador" {
  clone_pinned v9.9.9
  publish_newer v9.9.10
  export DEV_SETUP_REF=v9.9.10
  run bash "$INSTALL" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"dev-setup pasó de v9.9.9 a v9.9.10"* ]] || false
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags --exact-match HEAD)" = v9.9.10 ]
  grep -qx 'dev-setup bootstrap --yes' "$FAKE_LOG"
}

@test "sin --yes ni terminal, deja el clon en su version y da el comando para cambiarla" {
  clone_pinned v9.9.9
  publish_newer v9.9.10
  export DEV_SETUP_REF=v9.9.10
  run bash "$INSTALL"
  [ "$status" -eq 0 ]
  [[ "$output" == *"en v9.9.9; este instalador es v9.9.10"* ]] || false
  [[ "$output" == *"Se usa v9.9.9 tal como está. Para pasar a v9.9.10: git -C $DEV_SETUP_DIR fetch --tags"* ]] || false
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags --exact-match HEAD)" = v9.9.9 ]
  grep -qx 'dev-setup bootstrap' "$FAKE_LOG"
}

@test "no cambia de version un clon con cambios locales, ni con --yes" {
  clone_pinned v9.9.9
  publish_newer v9.9.10
  printf '# mio\n' >>"$DEV_SETUP_DIR/bin/dev-setup"
  export DEV_SETUP_REF=v9.9.10
  run bash "$INSTALL" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"El clon tiene cambios locales: se usa v9.9.9 tal como está"* ]] || false
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags --exact-match HEAD)" = v9.9.9 ]
  [ "$(tail -n 1 "$DEV_SETUP_DIR/bin/dev-setup")" = "# mio" ]
}

@test "un archivo sin versionar, como local.env, no impide pasar de version y se conserva" {
  clone_pinned v9.9.9
  publish_newer v9.9.10
  printf 'DEV_SETUP_NODE=1\n' >"$DEV_SETUP_DIR/local.env"
  export DEV_SETUP_REF=v9.9.10
  run bash "$INSTALL" --yes
  [ "$status" -eq 0 ]
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags --exact-match HEAD)" = v9.9.10 ]
  [ "$(cat "$DEV_SETUP_DIR/local.env")" = "DEV_SETUP_NODE=1" ]
}

@test "no baja de version un clon mas nuevo que el instalador" {
  publish_newer v9.9.10
  clone_pinned v9.9.10
  run bash "$INSTALL" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"en v9.9.10, más nueva que este instalador (v9.9.9)"* ]] || false
  [ "$(git -C "$DEV_SETUP_DIR" describe --tags --exact-match HEAD)" = v9.9.10 ]
}

@test "un clon ya en la version del instalador se usa sin preguntar" {
  clone_pinned v9.9.9
  run bash "$INSTALL"
  [ "$status" -eq 0 ]
  [[ "$output" == *"dev-setup v9.9.9 ya está en $DEV_SETUP_DIR"* ]] || false
  grep -qx 'dev-setup bootstrap' "$FAKE_LOG"
}
