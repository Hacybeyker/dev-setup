#!/usr/bin/env bash
# Entrada remota de dev-setup para una Mac nueva, sin git ni Homebrew:
#
#   curl -fsSL https://raw.githubusercontent.com/Hacybeyker/dev-setup/vX.Y.Z/install.sh | bash
#
# Instala las Command Line Tools (traen git), clona dev-setup en la versión de este instalador y
# corre `dev-setup bootstrap`, que instala Homebrew y todo lo demás. Los argumentos pasan a
# bootstrap: ... | bash -s -- --with node
#
# El clon es la instalación: el comando dev-setup corre desde esa carpeta. Si ya existe, se usa; si está fijo
# en una versión más antigua que la de este instalador y no tiene cambios, ofrece pasarlo a ella.
#
# Opciones por variable de entorno:
#   DEV_SETUP_DIR       carpeta del clon (por defecto ~/Claude/dev-setup)
#   DEV_SETUP_REF       tag o rama que se clona (por defecto, la de este instalador)
#   DEV_SETUP_REPO_URL  repo que se clona (por defecto, el oficial)
#
# Compatible con el Bash 3.2 de macOS. Todo va dentro de main: si la descarga se corta a medias,
# no se ejecuta nada.
set -euo pipefail

main() {
  # El release fija aquí el tag publicado.
  local ref="${DEV_SETUP_REF:-v1.6.1}"
  local repo_url="${DEV_SETUP_REPO_URL:-https://github.com/Hacybeyker/dev-setup.git}"
  local dir="${DEV_SETUP_DIR:-$HOME/Claude/dev-setup}"

  # git corta el clon si en 60 segundos no llega casi nada, en vez de esperar para siempre.
  export GIT_HTTP_LOW_SPEED_LIMIT="${GIT_HTTP_LOW_SPEED_LIMIT:-1000}" GIT_HTTP_LOW_SPEED_TIME="${GIT_HTTP_LOW_SPEED_TIME:-60}"

  say "dev-setup: instalación inicial ($ref)"
  check_macos
  ensure_clt
  ensure_clone "$repo_url" "$ref" "$dir" "$@"
  run_bootstrap "$dir" "$@"
}

say() { printf '\n==> %s\n' "$1"; }
ok() { printf '  ✔ %s\n' "$1"; }
info() { printf '  · %s\n' "$1"; }
die() {
  printf '  ✖ %s\n' "$1" >&2
  exit 1
}

# Los tests lo saltan con DEV_SETUP_SKIP_OS_CHECK=1.
check_macos() {
  if [ "${DEV_SETUP_SKIP_OS_CHECK:-0}" != 1 ] && [ "$(uname -s)" != Darwin ]; then
    die "dev-setup solo instala en macOS"
  fi
  if [ "$(uname -m)" != arm64 ]; then
    info "Está pensado para Apple silicon (arm64); en $(uname -m) puede faltar algo"
  fi
}

# Abre la ventana de macOS para instalar las Command Line Tools y espera hasta una hora.
ensure_clt() {
  local waited=0 poll=15 limit=3600
  if xcode-select -p >/dev/null 2>&1; then
    ok "Command Line Tools: $(xcode-select -p)"
    return 0
  fi
  info "Instalando las Command Line Tools: acepta la ventana que abre macOS"
  xcode-select --install >/dev/null 2>&1 || true
  until xcode-select -p >/dev/null 2>&1; do
    if [ "$waited" -ge "$limit" ]; then
      die "Las Command Line Tools no terminaron de instalarse. Cuando terminen, vuelve a correr este comando."
    fi
    sleep "$poll"
    waited=$((waited + poll))
  done
  ok "Command Line Tools instaladas"
}

is_version() { printf '%s\n' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; }

# version_lt <a> <b>: a es menor que b (versiones X.Y.Z).
version_lt() {
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" = "$1" ]
}

# ask_yes <pregunta> [argumentos de bootstrap...]: sí con --yes entre los argumentos; si no, pregunta en la
# terminal, aunque este script llegue por un pipe (Enter = sí). Sin terminal es no.
ask_yes() {
  local question="$1" arg answer
  shift
  for arg in "$@"; do
    case "$arg" in -y | --yes) return 0 ;; esac
  done
  [ "${DEV_SETUP_NONINTERACTIVE:-0}" != 1 ] || return 1
  { : </dev/tty; } 2>/dev/null || return 1
  printf '  ? %s [s/n] (Enter = sí) ' "$question" >/dev/tty
  read -r answer </dev/tty || answer=""
  case "$answer" in
    [nN]*) return 1 ;;
    *) return 0 ;;
  esac
}

# use_clone <ref> <carpeta> [argumentos de bootstrap...]: un clon que ya existe se usa tal como está, salvo
# que esté fijo en una versión más antigua que la de este instalador y sin cambios locales: entonces ofrece
# pasarlo a ella, porque quien corre el instalador de una versión espera esa versión. Nunca toca un clon en una
# rama, con cambios locales o en una versión más nueva.
use_clone() {
  local ref="$1" dir="$2" current manual
  shift 2
  manual="git -C $dir fetch --tags && git -C $dir checkout $ref"
  current="$(git -C "$dir" describe --tags --exact-match HEAD 2>/dev/null || true)"
  if git -C "$dir" symbolic-ref -q HEAD >/dev/null 2>&1 || ! is_version "$current" || ! is_version "$ref"; then
    ok "dev-setup ya está en $dir: se usa tal como está"
    return 0
  fi
  if [ "$current" = "$ref" ]; then
    ok "dev-setup $ref ya está en $dir"
    return 0
  fi
  if ! version_lt "${current#v}" "${ref#v}"; then
    ok "dev-setup ya está en $dir en $current, más nueva que este instalador ($ref): se usa tal como está"
    return 0
  fi
  info "dev-setup ya está en $dir en $current; este instalador es $ref"
  # Los archivos sin versionar (local.env, repos.txt) no cuentan: git checkout no los toca.
  if [ -n "$(git -C "$dir" status --porcelain --untracked-files=no 2>/dev/null || true)" ]; then
    info "El clon tiene cambios locales: se usa $current tal como está"
    info "Para pasar a $ref, guárdalos o descártalos y corre: $manual"
    return 0
  fi
  if ! ask_yes "¿Pasar dev-setup de $current a $ref?" "$@"; then
    info "Se usa $current tal como está. Para pasar a $ref: $manual"
    return 0
  fi
  if git -C "$dir" fetch --quiet --tags origin &&
    git -C "$dir" -c advice.detachedHead=false checkout --quiet "$ref"; then
    ok "dev-setup pasó de $current a $ref"
  else
    info "No se pudo pasar a $ref: se usa $current tal como está. A mano: $manual"
  fi
}

# Clona dev-setup. Si la carpeta ya es un clon de dev-setup, la usa (ver use_clone); si es otra cosa, no la
# toca.
ensure_clone() {
  local repo_url="$1" ref="$2" dir="$3" origin existed=1
  shift 3
  if [ -e "$dir/.git" ]; then
    origin="$(git -C "$dir" remote get-url origin 2>/dev/null || true)"
    case "$origin" in
      */dev-setup | */dev-setup.git | "$repo_url")
        use_clone "$ref" "$dir" "$@"
        return 0
        ;;
    esac
    die "$dir es otro repo (${origin:-sin origin}): no se toca. Elige otra carpeta con DEV_SETUP_DIR"
  fi
  if [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    die "$dir ya existe y no es un clon de dev-setup: no se toca. Elige otra carpeta con DEV_SETUP_DIR"
  fi
  info "Clonando dev-setup ($ref) en $dir"
  # Sin checkout y después checkout de la versión: con `clone --branch` y una etiqueta anotada, algunas
  # versiones de git avisan "is not a commit!" aunque todo salga bien.
  [ -e "$dir" ] || existed=0
  git clone --quiet --no-checkout -- "$repo_url" "$dir"
  if ! git -C "$dir" -c advice.detachedHead=false checkout --quiet "$ref"; then
    # La carpeta estaba vacía o no existía: se deja igual que antes para poder reintentar.
    rm -rf "$dir"
    [ "$existed" = 0 ] || mkdir -p "$dir"
    die "No existe la versión $ref en $repo_url"
  fi
  ok "dev-setup clonado en $dir"
  info "Esa carpeta es la instalación: el comando dev-setup corre desde ahí. No la borres"
}

# bootstrap lee de la terminal aunque este script llegue por un pipe.
run_bootstrap() {
  local cli="$1/bin/dev-setup"
  shift
  if (exec </dev/tty) 2>/dev/null; then
    exec "$cli" bootstrap "$@" </dev/tty
  fi
  exec "$cli" bootstrap "$@"
}

main "$@"
