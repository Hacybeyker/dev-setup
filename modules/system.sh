# shellcheck shell=bash
# Sistema y dev-setup: no instala nada, solo informa.

is_macos() { [ "$(uname -s)" = Darwin ]; }

dev_setup_version() {
  # --no-optional-locks: doctor no debe escribir ni el índice de git.
  git --no-optional-locks -C "$DEV_SETUP_ROOT" describe --tags --always --dirty 2>/dev/null || printf 'desconocida'
}

# Última versión publicada: el tag vX.Y.Z más alto del origin. Vacía si no hay red, el clon no tiene
# origin o la consulta tarda más de DEV_SETUP_UPDATE_CHECK_TIMEOUT segundos (5). Nunca pregunta nada.
dev_setup_latest_release() {
  local out pid waited=0 limit="${DEV_SETUP_UPDATE_CHECK_TIMEOUT:-5}"
  out="$(new_temp_file)"
  GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=$limit" \
    git --no-optional-locks -C "$DEV_SETUP_ROOT" ls-remote --tags --refs origin 'v*' >"$out" 2>/dev/null 3>&- &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge $((limit * 10)) ]; then
      kill "$pid" 2>/dev/null || true
      break
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  wait "$pid" 2>/dev/null || true
  sed -n 's|.*refs/tags/v\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$|\1|p' "$out" |
    sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1 | sed 's/^/v/'
  rm -f "$out"
}

# La versión nueva, si el clon está fijo en un tag más antiguo que la última publicada (como lo deja
# install.sh). En una rama, como main, no dice nada: ahí se actualiza con git pull. Los tests la apagan
# con DEV_SETUP_UPDATE_CHECK=0 para no usar la red.
dev_setup_newer_release() {
  local current latest
  [ "${DEV_SETUP_UPDATE_CHECK:-1}" = 1 ] || return 1
  current="$(dev_setup_pinned_version)" || return 1
  latest="$(dev_setup_latest_release)"
  [ -n "$latest" ] && version_lt "${current#v}" "${latest#v}" || return 1
  printf '%s' "$latest"
}

# El tag de versión (vX.Y.Z) en el que está fijo el clon, como lo deja install.sh. Falla en una rama o en un
# commit sin tag de versión.
dev_setup_pinned_version() {
  local current
  git --no-optional-locks -C "$DEV_SETUP_ROOT" symbolic-ref -q HEAD >/dev/null 2>&1 && return 1
  current="$(git --no-optional-locks -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD 2>/dev/null)" || return 1
  printf '%s\n' "$current" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || return 1
  printf '%s' "$current"
}

# Comandos para pasar el clon a <versión> a mano, con ~ en vez de la carpeta personal.
dev_setup_upgrade_cmd() {
  local dir="$DEV_SETUP_ROOT"
  case "$dir" in "$HOME"/*) dir='~'"${dir#"$HOME"}" ;; esac
  printf 'git -C %s fetch --tags && git -C %s checkout %s' "$dir" "$dir" "$1"
}

system_next_steps() {
  local newer
  if newer="$(dev_setup_newer_release)"; then
    next_step "Hay una versión nueva de dev-setup ($newer). Para pasar a ella: dev-setup self-update"
  fi
}

# self-update: pasa el clon a la última versión publicada (el tag vX.Y.Z más alto del origin), con
# confirmación. Solo mueve un clon fijo en una versión y sin cambios locales: uno en una rama se actualiza con
# git pull, y uno con cambios o en un commit sin versión no se toca. Nunca baja de versión. Los archivos sin
# versionar (local.env, repos.txt, un .DS_Store) no cuentan como cambios: git checkout no los toca y, si uno
# chocara con un archivo de la versión nueva, se detiene sin cambiar nada.
system_self_update() {
  local root="$DEV_SETUP_ROOT" dir current latest branch changes
  dir="$(display_path "$root")"
  section "dev-setup"
  if ! git --no-optional-locks -C "$root" rev-parse --git-dir >/dev/null 2>&1; then
    error "$root no es un clon de git: no se puede actualizar. Vuelve a instalar con el comando del README"
    return 1
  fi
  if branch="$(git --no-optional-locks -C "$root" symbolic-ref -q --short HEAD 2>/dev/null)"; then
    info "El clon está en la rama $branch, no fijo en una versión: no se toca"
    info "Una rama se actualiza con: git -C $dir pull"
    return 0
  fi
  if ! current="$(dev_setup_pinned_version)"; then
    error "El clon no está en una versión publicada ($(dev_setup_version)): no se toca"
    info "Para pasar a una, elige el tag en Releases y corre: git -C $dir fetch --tags && git -C $dir checkout vX.Y.Z"
    return 1
  fi
  info "Versión instalada: $current"
  # A pedido del usuario se espera más que en el aviso de doctor, que no debe demorar nada.
  latest="$(DEV_SETUP_UPDATE_CHECK_TIMEOUT="${DEV_SETUP_UPDATE_CHECK_TIMEOUT:-30}" dev_setup_latest_release)"
  if [ -z "$latest" ]; then
    error "No se pudo consultar la última versión de dev-setup: revisa tu conexión y vuelve a intentarlo"
    return 1
  fi
  if ! version_lt "${current#v}" "${latest#v}"; then
    ok "Ya tienes la última versión ($current)"
    return 0
  fi
  changes="$(git --no-optional-locks -C "$root" status --porcelain --untracked-files=no 2>/dev/null || true)"
  if [ -n "$changes" ]; then
    error "Hay una versión nueva ($latest), pero el clon tiene cambios locales: no se toca"
    printf '%s\n' "$changes" | sed -n '1,10s/^/      /p'
    info "Guárdalos o descártalos y vuelve a correr dev-setup self-update"
    return 1
  fi
  info "Hay una versión nueva: $current → $latest"
  if is_dry_run; then
    run_cmd git -C "$root" fetch --quiet --tags origin
    run_cmd git -C "$root" checkout --quiet "$latest"
    return 0
  fi
  if ! confirm "¿Pasar dev-setup de $current a $latest?"; then
    warn "Sin cambios: dev-setup sigue en $current"
    return 0
  fi
  if ! run_cmd git -C "$root" fetch --quiet --tags origin ||
    ! run_cmd git -C "$root" -c advice.detachedHead=false checkout --quiet "$latest"; then
    error "No se pudo pasar a $latest: dev-setup sigue en $(dev_setup_version). A mano: $(dev_setup_upgrade_cmd "$latest")"
    return 1
  fi
  ok "dev-setup pasó de $current a $latest"
  info "Qué cambió: $dir/CHANGELOG.md"
  info "Ahora corre dev-setup update, que actualiza tus herramientas con las listas de $latest"
  info "Si $latest trae grupos nuevos, dev-setup bootstrap te pregunta por ellos"
}

system_doctor() {
  local group state var newer
  section "Sistema"
  info "dev-setup $(dev_setup_version) en $DEV_SETUP_ROOT"
  if newer="$(dev_setup_newer_release)"; then
    warn "Hay una versión nueva de dev-setup ($newer). Para pasar a ella: dev-setup self-update"
  fi
  if is_macos; then
    info "macOS $(sw_vers -productVersion) ($(uname -m))"
    [ "$(uname -m)" = arm64 ] || warn "Probado solo en Apple silicon"
  else
    warn "$(uname -s) no es macOS: dev-setup solo instala en macOS"
  fi
  info "Bash $BASH_VERSION"

  section "Grupos"
  for group in $DEV_SETUP_GROUPS; do
    var="$(group_var "$group")"
    case "${!var:-}" in
      1) state="sí" ;;
      0) state="no" ;;
      *) if group_enabled "$group"; then state="sí (por defecto)"; else state="no (por defecto)"; fi ;;
    esac
    info "$group: $state — $(group_description "$group")"
  done
}
