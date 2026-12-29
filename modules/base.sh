# shellcheck shell=bash
# Base: Command Line Tools, Homebrew, las herramientas del Brewfile y el comando dev-setup en ~/.local/bin.

HOMEBREW_INSTALL_URL="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

# Rutas que los tests reemplazan para no depender de la máquina.
brewfile_path() { printf '%s' "${DEV_SETUP_BREWFILE:-$DEV_SETUP_ROOT/Brewfile}"; }
homebrew_prefix() { printf '%s' "${DEV_SETUP_HOMEBREW_PREFIX:-/opt/homebrew}"; }
java_home_cmd() { printf '%s' "${DEV_SETUP_JAVA_HOME_CMD:-/usr/libexec/java_home}"; }
cli_link_path() { printf '%s' "$HOME/.local/bin/dev-setup"; }

# Ruta de brew, aunque todavía no esté en el PATH (recién instalado).
brew_cmd() {
  if command -v brew >/dev/null 2>&1; then
    command -v brew
  elif [ -x "$(homebrew_prefix)/bin/brew" ]; then
    printf '%s' "$(homebrew_prefix)/bin/brew"
  else
    return 1
  fi
}

has_clt() { xcode-select -p >/dev/null 2>&1; }

# Una línea por entrada del Brewfile: tipo|nombre|variable de grupo|detección|valor
brewfile_entries() {
  local line kind rest name group htype hvalue
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      'brew "'* | 'cask "'*) ;;
      *) continue ;;
    esac
    kind="${line%% *}"
    rest="${line#*\"}"
    name="${rest%%\"*}"
    group=""
    case "$line" in
      *'ENV.fetch("'*)
        group="${line#*ENV.fetch(\"}"
        group="${group%%\"*}"
        ;;
    esac
    htype=""
    hvalue=""
    case "$line" in
      *'# bin: '*) htype=bin hvalue="${line##*# bin: }" ;;
      *'# app: '*) htype=app hvalue="${line##*# app: }" ;;
      *'# jdk: '*) htype=jdk hvalue="${line##*# jdk: }" ;;
    esac
    hvalue="${hvalue%"${hvalue##*[![:space:]]}"}"
    printf '%s|%s|%s|%s|%s\n' "$kind" "$name" "$group" "$htype" "$hvalue"
  done <"$(brewfile_path)"
}

# DEV_SETUP_AI_LOCAL → ai-local
group_name_from_var() { printf '%s' "${1#DEV_SETUP_}" | tr '[:upper:]_' '[:lower:]-'; }

entry_enabled() { [ -z "$1" ] || group_enabled "$(group_name_from_var "$1")"; }

# brewfile_install_hint <comando>: cómo instalar el comando con la entrada del Brewfile que lo detecta
# (# bin:) y, si es de un grupo, con dev-setup. Falla si el Brewfile no lo tiene.
brewfile_install_hint() {
  local kind name group htype hvalue
  while IFS='|' read -r kind name group htype hvalue; do
    if [ "$htype" = bin ] && [ "$hvalue" = "$1" ]; then
      if [ "$kind" = cask ]; then printf 'brew install --cask %s' "$name"; else printf 'brew install %s' "$name"; fi
      [ -z "$group" ] || printf ' o dev-setup bootstrap --with %s' "$(group_name_from_var "$group")"
      return 0
    fi
  done < <(brewfile_entries)
  return 1
}

# Versión que tiene Homebrew de una fórmula o cask, como "gh 2.103.3". Después de actualizar, la anterior sigue
# instalada (HOMEBREW_NO_INSTALL_CLEANUP) y brew lista las dos en cualquier orden: vale la más alta.
brew_item_version() {
  local brew="$1" kind="$2" name="$3" flag=--formula line
  [ "$kind" != cask ] || flag=--cask
  line="$("$brew" list "$flag" --versions "$name" 2>/dev/null || true)"
  [ -n "$line" ] || return 0
  printf '%s %s\n' "${line%% *}" "$(tr ' ' '\n' <<<"${line#* }" | sort -V | tail -n 1)"
}

# brew_outdated <brew> <--formula|--cask> [nombres...]: los que tienen versión nueva, separados por espacios.
# brew outdated sale con 1 si encuentra alguno: solo importa lo que imprime.
brew_outdated() {
  local brew="$1" flag="$2"
  shift 2
  [ "$#" -gt 0 ] || return 0
  "$brew" outdated "$flag" --quiet "$@" 2>/dev/null | tr '\n' ' ' | sed 's/ *$//' || true
}

BREW_REFRESHED=0

# Un solo `brew update` por ejecución, antes de la primera instalación: dev-setup corre con
# HOMEBREW_NO_AUTO_UPDATE para que brew no lo repita en cada install. Su salida queda en el log.
brew_refresh() {
  [ "$BREW_REFRESHED" = 0 ] || return 0
  BREW_REFRESHED=1
  info "Actualizando la lista de Homebrew (el detalle queda en el log)"
  run_logged "$1" update || warn "brew update falló: se sigue con la lista que ya tenías"
}

# jdk_installed <versión>: hay un JDK de esa versión. Con -F (--failfast): sin él, cuando ninguno cumple,
# java_home devuelve otro JDK y termina bien, y un JDK 17 pasaría por el 21. Sin JAVA_HOME, para que responda
# por lo instalado y no por esa variable.
jdk_installed() { (unset JAVA_HOME && "$(java_home_cmd)" -F -v "$1") >/dev/null 2>&1; }

detected_outside_brew() {
  case "$1" in
    bin) command -v "$2" >/dev/null 2>&1 ;;
    app) [ -d "/Applications/$2" ] || [ -d "$HOME/Applications/$2" ] ;;
    jdk) jdk_installed "$2" ;;
    *) return 1 ;;
  esac
}

# brew_external_label <nombre> <detección> <valor>: cómo nombrar lo que ya existe fuera de Homebrew. Un JDK se
# detecta por versión, no por distribución: lo que hay es "un JDK 21", no necesariamente la cask del Brewfile.
brew_external_label() {
  if [ "$2" = jdk ]; then printf 'JDK %s' "$3"; else printf '%s' "$1"; fi
}

# brew_entry_tap <nombre>: el tap de una entrada con nombre completo (usuario/tap/nombre). Falla si es de los
# taps de Homebrew.
brew_entry_tap() {
  case "$1" in
    */*/*) printf '%s' "${1%/*}" ;;
    *) return 1 ;;
  esac
}

# Versión de JDK que pide el Brewfile para la terminal (su entrada con # jdk:), o nada. awk lee todo, sin exit: si
# cierra el pipe antes de tiempo, brewfile_entries falla al escribir y, con pipefail, también esta función.
brewfile_jdk() { brewfile_entries | awk -F'|' '$4 == "jdk" && !found++ { print $5 }'; }

# brew_item_status <tipo> <nombre> <detección> <valor>: imprime managed, external o missing.
brew_item_status() {
  local kind="$1" name="$2" brew flag=--formula
  [ "$kind" != cask ] || flag=--cask
  if brew="$(brew_cmd)" && "$brew" list "$flag" --versions "$name" >/dev/null 2>&1; then
    printf managed
  elif detected_outside_brew "$3" "$4"; then
    printf external
  else
    printf missing
  fi
}

# Instala Homebrew si falta. Su instalador también instala las Command Line Tools.
base_ensure_homebrew() {
  local brew
  if brew="$(brew_cmd)"; then
    ok "Homebrew: $brew"
    summary_add ya "Homebrew"
    if ! has_clt; then
      # Falla si la ventana ya estaba abierta: igual hay que esperar a que termine.
      run_cmd xcode-select --install || true
      is_dry_run || die "Termina de instalar las Command Line Tools (se abrió una ventana) y vuelve a correr dev-setup bootstrap"
    fi
    return 0
  fi
  info "Instalando Homebrew con su instalador oficial (pide tu contraseña de macOS)"
  run_remote_installer "$HOMEBREW_INSTALL_URL" ||
    die "No se pudo instalar Homebrew (${REMOTE_INSTALLER_ERROR:-falló su instalador}), y sin él no se puede seguir"
  is_dry_run && return 0
  brew="$(brew_cmd)" || die "Homebrew no quedó instalado; revisa el mensaje de su instalador"
  eval "$("$brew" shellenv)"
  ok "Homebrew: $brew"
  summary_add instalado "Homebrew y las Command Line Tools"
}

# Instala lo que falta del Brewfile. Lo que ya existe, venga de donde venga, se respeta. Si una instalación
# falla, avisa y sigue con lo demás.
base_install_brewfile() {
  local kind name group htype hvalue brew cmd label tap
  brew="$(brew_cmd)" || brew=brew
  while IFS='|' read -r kind name group htype hvalue <&3; do
    entry_enabled "$group" || continue
    case "$(brew_item_status "$kind" "$name" "$htype" "$hvalue")" in
      managed)
        ok "$name ya está (Homebrew)"
        summary_add ya "$name"
        ;;
      external)
        label="$(brew_external_label "$name" "$htype" "$hvalue")"
        if [ "$label" = "$name" ]; then
          ok "$name ya está instalado fuera de Homebrew: se respeta"
        else
          ok "$label ya está instalado fuera de Homebrew: se respeta y no se instala $name"
        fi
        summary_add ya "$label (fuera de Homebrew)"
        ;;
      missing)
        brew_refresh "$brew"
        if tap="$(brew_entry_tap "$name")"; then
          info "${name##*/} viene del tap $tap, ajeno a Homebrew: al instalarlo, Homebrew confía solo en esa entrada, no en todo el tap"
        fi
        if [ "$kind" = cask ]; then cmd="install --cask"; else cmd=install; fi
        # Las palabras de cmd se separan a propósito.
        # shellcheck disable=SC2086
        if run_cmd "$brew" $cmd "$name"; then
          is_dry_run || summary_add instalado "$name"
        else
          error "No se pudo instalar $name con Homebrew; se sigue con lo demás"
          summary_add fallo "$name: falló brew $cmd $name"
          next_step "Revisa el error de brew $cmd $name y vuelve a correr dev-setup bootstrap"
        fi
        ;;
    esac
  done 3< <(brewfile_entries)
}

# Deja el comando dev-setup en ~/.local/bin sin pisar un archivo ajeno.
base_ensure_cli_link() {
  local link target
  link="$(cli_link_path)"
  target="$DEV_SETUP_ROOT/bin/dev-setup"
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then
    ok "Comando dev-setup en $link"
    summary_add ya "comando dev-setup"
  elif [ -e "$link" ] || [ -L "$link" ]; then
    warn "$link ya existe y no apunta a este repo: no lo toco"
    summary_add ya "$link (no es de este repo: no se tocó)"
  else
    if ! run_cmd mkdir -p "$(dirname "$link")" || ! run_cmd ln -s "$target" "$link"; then
      error "No se pudo crear $link"
      summary_add fallo "comando dev-setup: no se pudo crear $(display_path "$link")"
      next_step "Revisa los permisos de $(display_path "$(dirname "$link")") y vuelve a correr dev-setup bootstrap"
      return 0
    fi
    is_dry_run || ok "Comando dev-setup en $link"
    summary_add configurado "comando dev-setup en ~/.local/bin"
  fi
}

base_doctor() {
  local brew kind name group htype hvalue link
  section "Base"
  if has_clt; then
    case "$(xcode-select -p)" in
      *Xcode*.app/*) ok "Xcode (incluye las Command Line Tools): $(xcode-select -p)" ;;
      *) ok "Command Line Tools: $(xcode-select -p)" ;;
    esac
  else
    warn "Faltan las Command Line Tools de Xcode"
  fi
  if brew="$(brew_cmd)"; then
    ok "$("$brew" --version | head -n 1) en $brew"
  else
    warn "Falta Homebrew"
  fi
  link="$(cli_link_path)"
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$DEV_SETUP_ROOT/bin/dev-setup" ]; then
    ok "Comando dev-setup en $link"
  elif [ -e "$link" ] || [ -L "$link" ]; then
    warn "$link existe y no apunta a este repo"
  else
    warn "Falta el comando dev-setup en $link"
  fi

  section "Herramientas (Brewfile)"
  while IFS='|' read -r kind name group htype hvalue <&3; do
    if ! entry_enabled "$group"; then
      info "$name: grupo $(group_name_from_var "$group") desactivado"
      continue
    fi
    case "$(brew_item_status "$kind" "$name" "$htype" "$hvalue")" in
      managed) ok "$name (Homebrew)" ;;
      external)
        if [ "$htype" = jdk ]; then
          ok "$name: ya hay un JDK $hvalue fuera de Homebrew, se respeta"
        else
          ok "$name: instalado fuera de Homebrew, se respeta"
        fi
        ;;
      missing) warn "$name: falta" ;;
    esac
  done 3< <(brewfile_entries)
}

base_install() {
  section "Base"
  base_ensure_homebrew
  base_ensure_cli_link
  section "Herramientas (Brewfile)"
  base_install_brewfile
}

# Actualiza solo lo que Homebrew gestiona y está en el Brewfile. En el resumen, lo que cambió de versión
# queda como actualizado; lo que tenía versión nueva y no cambió porque brew falló, como falla; y lo demás, como
# revisado.
base_update() {
  local brew kind name group htype hvalue formulae="" casks="" managed="" missing="" failed="" before after label
  section "Herramientas (Brewfile)"
  if ! brew="$(brew_cmd)"; then
    warn "Falta Homebrew: corre dev-setup bootstrap"
    return 0
  fi
  brew_refresh "$brew"
  while IFS='|' read -r kind name group htype hvalue <&3; do
    entry_enabled "$group" || continue
    case "$(brew_item_status "$kind" "$name" "$htype" "$hvalue")" in
      managed)
        managed="$managed $kind:$name"
        if [ "$kind" = cask ]; then casks="$casks $name"; else formulae="$formulae $name"; fi
        ;;
      external)
        label="$(brew_external_label "$name" "$htype" "$hvalue")"
        info "$label: instalado fuera de Homebrew, se actualiza por su cuenta"
        summary_add ya "$label (fuera de Homebrew, se actualiza por su cuenta)"
        ;;
      missing)
        warn "$name: falta"
        missing="$missing $name"
        ;;
    esac
  done 3< <(brewfile_entries)
  [ -z "$missing" ] || next_step "Para instalar lo que falta (${missing# }), corre dev-setup bootstrap"
  before="$(for name in $managed; do brew_item_version "$brew" "${name%%:*}" "${name#*:}"; done)"
  # Solo se actualiza lo que tiene versión nueva: con lo que ya está al día, brew upgrade solo da un aviso.
  # Los nombres de Homebrew no tienen espacios: aquí y abajo, la separación en palabras es intencional.
  # shellcheck disable=SC2086
  formulae="$(brew_outdated "$brew" --formula $formulae)"
  # shellcheck disable=SC2086
  casks="$(brew_outdated "$brew" --cask $casks)"
  # shellcheck disable=SC2086
  if [ -n "$formulae" ] && ! run_cmd "$brew" upgrade --formula $formulae; then
    warn "brew upgrade falló para alguna fórmula"
    failed="$formulae"
  fi
  # Las casks que se actualizan solas (como Toolbox) las salta Homebrew.
  # shellcheck disable=SC2086
  if [ -n "$casks" ] && ! run_cmd "$brew" upgrade --cask $casks; then
    warn "brew upgrade falló para alguna cask"
    failed="$failed $casks"
  fi
  after="$(for name in $managed; do brew_item_version "$brew" "${name%%:*}" "${name#*:}"; done)"
  while IFS='|' read -r kind name; do
    [ -z "$name" ] || summary_add "$kind" "$name"
  # brew outdated nombra con su tap lo que viene de uno (usuario/tap/nombre) y brew list, no: se compara sin él.
  done < <(awk -v failed="$failed" 'BEGIN { n = split(failed, names, " "); for (i = 1; i <= n; i++) { sub(/.*\//, "", names[i]); bad[names[i]] = 1 } }
    NR == FNR { old[$1] = $0; next }
    !NF { next }
    ($1 in old) && old[$1] != $0 { print "actualizado|" old[$1] " → " $NF; next }
    $1 in bad { print "fallo|" $1 ": no se pudo actualizar con Homebrew (sigue en " $NF ")"; next }
    { print "revisado|" $1 }' \
    <(printf '%s\n' "$before") <(printf '%s\n' "$after"))
}

# Comandos para comprobar lo instalado desde el Brewfile.
base_verify() {
  local kind name group htype hvalue
  printf '%s\n' 'brew --version'
  while IFS='|' read -r kind name group htype hvalue <&3; do
    entry_enabled "$group" || continue
    case "$htype" in
      bin) printf '%s --version\n' "$hvalue" ;;
      jdk) printf '%s\n' 'java -version' ;;
    esac
  done 3< <(brewfile_entries)
}

# Líneas del bloque del archivo de arranque del shell. Cada una respeta lo que el usuario ya tenga definido.
base_shell() {
  local jdk
  # shellcheck disable=SC2016
  printf '%s\n' 'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac'
  # shellcheck disable=SC2016
  printf '%s\n' 'if ! command -v brew >/dev/null 2>&1 && [ -x /opt/homebrew/bin/brew ]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi'
  jdk="$(brewfile_jdk)"
  [ -n "$jdk" ] || return 0
  # Con -F: sin él, java_home devuelve otro JDK cuando no hay uno de esa versión (ver jdk_installed).
  # shellcheck disable=SC2016
  printf 'if [ -z "${JAVA_HOME:-}" ] && /usr/libexec/java_home -F -v %s >/dev/null 2>&1; then export JAVA_HOME="$(/usr/libexec/java_home -F -v %s)"; fi\n' "$jdk" "$jdk"
}
