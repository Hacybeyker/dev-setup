# shellcheck shell=bash
# Único punto por el que pasa todo cambio en la máquina: respeta --dry-run y queda en el log.

is_dry_run() { [ "${DEV_SETUP_DRY_RUN:-0}" = 1 ]; }

# Devuelve el comando citado como se escribiría en la terminal: entre comillas simples solo
# los argumentos que lo necesitan.
quote_cmd() {
  local out="" arg escaped q="'\\''"
  for arg in "$@"; do
    case "$arg" in
      '') arg="''" ;;
      *[!A-Za-z0-9_./:=@%+,-]*)
        # Sin comillas dobles: así el Bash 3.2 de macOS trata la comilla del patrón igual que Bash 5.
        escaped=${arg//\'/$q}
        arg="'$escaped'"
        ;;
    esac
    out="$out $arg"
  done
  printf '%s' "${out# }"
}

REMOTE_INSTALLER_ERROR=""
REMOTE_INSTALLER_NOTED=0

# Una sola vez por ejecución, antes del primer instalador oficial: varios terminan pidiendo editar el PATH,
# correr source o abrir otra terminal, y eso contradice lo que dev-setup dice al final. Su salida no se oculta:
# si un instalador preguntara algo, tiene que verse.
remote_installer_note() {
  [ "$REMOTE_INSTALLER_NOTED" = 0 ] || return 0
  REMOTE_INSTALLER_NOTED=1
  info "Si un instalador oficial te pide editar el PATH, correr source o abrir otra terminal, no hace falta: dev-setup lo deja listo y al final te dice lo que te toca"
}

url_host() { printf '%s' "$1" | sed -e 's|^[a-z]*://||' -e 's|/.*||'; }

# Checksums de los archivos de arranque del shell, para saber si un instalador externo los cambió.
profile_checksums() {
  local file
  for file in .zshrc .zprofile .bash_profile .bash_login .bashrc .profile; do
    printf '%s %s\n' "$file" "$({ cksum <"$HOME/$file"; } 2>/dev/null || printf 'no-existe')"
  done
}

# Por qué falló la última descarga, para el resumen.
DOWNLOAD_ERROR=""

# download <url> <archivo>: la única forma de descargar. Solo HTTPS, también en las redirecciones, y con límites:
# 15 segundos para conectar y 30 sin que llegue casi nada. Sin ellos, curl espera para siempre a un servidor que
# deja de responder. Si falla la conexión lo intenta tres veces; si el servidor rechaza la descarga (HTTP 4xx o
# 5xx), una. No usa --retry: con él, el curl 8.14.1 de macOS termina con 0 aunque la descarga falle.
# Si falla, muestra el error de curl y deja el motivo en DOWNLOAD_ERROR.
download() {
  local url="$1" file="$2" errors host code attempt status
  host="$(url_host "$url")"
  errors="$(new_temp_file)"
  DOWNLOAD_ERROR=""
  for attempt in 1 2 3; do
    status=0
    run_cmd curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 15 --speed-limit 1024 --speed-time 30 \
      -o "$file" "$url" 2>"$errors" || status=$?
    [ "$status" -ne 0 ] || break
    cat "$errors" >&2
    case "$status" in
      # No resuelve, no conecta, se cortó, tardó demasiado o falló TLS: puede pasar al reintentar.
      6 | 7 | 18 | 28 | 35 | 52 | 55 | 56 | 92) ;;
      *) break ;;
    esac
    [ "$attempt" -lt 3 ] || break
    info "Se cortó la conexión con $host: se intenta otra vez ($((attempt + 1)) de 3)"
    sleep "${DEV_SETUP_RETRY_WAIT:-3}"
  done
  code="$(sed -n 's/.*returned error: \([0-9][0-9]*\).*/\1/p' "$errors" | head -n 1)"
  rm -f "$errors"
  [ "$status" -ne 0 ] || return 0
  if [ -n "$code" ]; then
    DOWNLOAD_ERROR="$host rechazó la descarga (HTTP $code): puede que tu red o un proxy lo bloquee"
  elif [ "$status" -eq 28 ]; then
    DOWNLOAD_ERROR="$host dejó de responder: revisa tu conexión"
  else
    DOWNLOAD_ERROR="no se pudo descargar de $host: revisa tu conexión"
  fi
  return 1
}

# run_remote_installer <url> [VARIABLE=valor...]: descarga un instalador oficial a un archivo temporal y lo
# corre con bash y esas variables. Con `curl | bash`, una descarga fallida le pasa a bash un script vacío
# que termina bien; aquí, si la descarga falla no se corre nada. Si algo falla, avisa, deja el motivo en
# REMOTE_INSTALLER_ERROR y devuelve el código de error: quien lo llama decide si sigue y lo anota con
# installer_failed. Si el instalador cambió un archivo de arranque del shell, lo deja en el resumen.
run_remote_installer() {
  local url="$1" host script status=0 before after file
  shift
  host="$(url_host "$url")"
  REMOTE_INSTALLER_ERROR=""
  if is_dry_run; then
    printf '  %s[dry-run]%s curl -fsSL %s | %s\n' "$C_YELLOW" "$C_RESET" "$url" "$(quote_cmd "$@" bash)"
    return 0
  fi
  script="$(new_temp_file)"
  if ! download "$url" "$script"; then
    rm -f "$script"
    REMOTE_INSTALLER_ERROR="$DOWNLOAD_ERROR"
    error "No se pudo descargar $url: $REMOTE_INSTALLER_ERROR"
    return 1
  fi
  remote_installer_note
  before="$(profile_checksums)"
  run_cmd env "$@" /bin/bash "$script" || status=$?
  after="$(profile_checksums)"
  rm -f "$script"
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    warn "El instalador de $host cambió ~/$file"
    summary_add externo "$(display_path "$HOME/$file") (instalador de $host)"
  done < <(awk 'NR == FNR { seen[$1] = $0; next } seen[$1] != $0 { print $1 }' \
    <(printf '%s\n' "$before") <(printf '%s\n' "$after"))
  if [ "$status" -ne 0 ]; then
    REMOTE_INSTALLER_ERROR="su instalador falló (código $status)"
    error "El instalador de $url falló (código $status)"
  fi
  return "$status"
}

# installer_failed <nombre> [motivo]: anota la falla en el resumen y en "Lo que te toca". Sin motivo, usa el
# de run_remote_installer.
installer_failed() {
  local reason="${2:-${REMOTE_INSTALLER_ERROR:-falló su instalador}}"
  summary_add fallo "$1: $reason"
  next_step "$1 no se instaló: $reason. Cuando lo resuelvas, vuelve a correr dev-setup bootstrap"
}

# run_logged <comando> [args...]: como run_cmd, pero su salida va solo al log.
run_logged() {
  if is_dry_run; then
    run_cmd "$@"
    return 0
  fi
  run_cmd "$@" >>"${DEV_SETUP_LOG_FILE:-/dev/null}" 2>&1
}

# run_cmd <comando> [args...]: lo ejecuta, o solo lo anuncia en --dry-run.
# Devuelve el código de salida del comando.
run_cmd() {
  local cmd status=0
  cmd="$(quote_cmd "$@")"
  if is_dry_run; then
    printf '  %s[dry-run]%s %s\n' "$C_YELLOW" "$C_RESET" "$cmd"
    return 0
  fi
  log_to_file CMD "$cmd"
  "$@" || status=$?
  if [ "$status" -ne 0 ]; then
    log_to_file ERROR "falló con código $status: $cmd"
  fi
  return "$status"
}
