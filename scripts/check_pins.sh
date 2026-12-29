#!/usr/bin/env bash
# Compara lo que dev-setup fija (paquetes del SDK, nvm, ffmpeg, y bats y ShellCheck en el CI) con lo último
# publicado, y comprueba que las URL que descarga siguen respondiendo. Dependabot solo ve las actions.
#
# Uso: scripts/check_pins.sh    Sale con 0 si todo está al día, con 1 si algo quedó atrás o no responde.
#
# No cambia nada: subir una versión es una decisión. Compatible con el Bash 3.2 de macOS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_REPO="https://dl.google.com/android/repository"
FFMPEG_SITE="https://ffmpeg.martin-riedl.de"
VALIDATE_WORKFLOW="$ROOT/.github/workflows/validate.yml"
problems=0

fetch() { curl -fsSL --proto '=https' --tlsv1.2 --connect-timeout 15 --max-time 120 "$1"; }

# highest: la versión más alta de las que llegan por stdin, una por línea.
highest() { sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | tail -n 1; }

# compare <nombre> <fijada> <última>
compare() {
  if [ -z "$2" ] || [ -z "$3" ]; then
    printf '✖ %s: no se pudo saber (fijada: %s, última: %s)\n' "$1" "${2:-?}" "${3:-?}"
  elif [ "$2" != "$3" ]; then
    printf '⚠ %s: está fijada %s y la última es %s\n' "$1" "$2" "$3"
  else
    printf '✔ %s %s\n' "$1" "$2"
    return 0
  fi
  problems=$((problems + 1))
}

# git_latest <repo de GitHub>: su tag de versión más alto, sin la v. Con git no hay límite de consultas.
git_latest() {
  git ls-remote --tags --refs "https://github.com/$1" 'v*' |
    sed -n 's|.*refs/tags/v\([0-9][0-9.]*\)$|\1|p' | highest
}

# android_latest <xml> <antes> <después>: la versión más alta de los paquetes <antes>X.Y<después>. Las beta y las
# rc llevan un sufijo, así que no coinciden.
android_latest() {
  grep -oE "path=\"$2[0-9.]+$3\"" <<<"$1" | sed -e "s|^path=\"$2||" -e "s|$3\"\$||" | highest
}

# android_pinned <antes> <después>: la versión de ese paquete en android/sdk-packages.txt.
android_pinned() { sed -n "s|^$1\([0-9.]*\)$2\( .*\)*\$|\1|p" "$ROOT/android/sdk-packages.txt"; }

check_android() {
  local packages images
  packages="$(fetch "$ANDROID_REPO/repository2-3.xml")" || packages=""
  images="$(fetch "$ANDROID_REPO/sys-img/google_apis_playstore/sys-img2-3.xml")" || images=""
  compare "Plataforma de Android" "$(android_pinned platforms/android- '')" \
    "$(android_latest "$packages" 'platforms;android-' '' || true)"
  compare "build-tools" "$(android_pinned build-tools/ '')" "$(android_latest "$packages" 'build-tools;' '' || true)"
  compare "Imagen del emulador" "$(android_pinned system-images/android- /google_apis_playstore_ps16k/arm64-v8a)" \
    "$(android_latest "$images" 'system-images;android-' ';google_apis_playstore_ps16k;arm64-v8a' || true)"
}

check_ffmpeg() {
  local page arch version url sha site_arch published
  page="$(fetch "$FFMPEG_SITE/")" || page=""
  while read -r arch version url sha; do
    case "$arch" in '' | '#'*) continue ;; esac
    site_arch="$arch"
    [ "$arch" != x86_64 ] || site_arch=amd64
    compare "ffmpeg ($arch)" "$version" \
      "$(grep -oE "/download/macos/$site_arch/[0-9]+_[0-9.]+/ffmpeg\.zip" <<<"$page" | sed 's|.*_\([0-9.]*\)/.*|\1|' | highest || true)"
    published="$(fetch "$url.sha256" | awk '{ print $1 }')" || published=""
    compare "SHA256 de ffmpeg ($arch)" "$sha" "$published"
  done <"$ROOT/ffmpeg/builds.txt"
}

check_tools() {
  local value
  value="$(sed -n 's/^NVM_VERSION="\(.*\)"$/\1/p' "$ROOT/modules/node.sh")"
  compare "nvm" "$value" "$(git_latest nvm-sh/nvm || true)"
  value="$(sed -n 's/^ *BATS_VERSION: v\(.*\)$/\1/p' "$VALIDATE_WORKFLOW")"
  compare "bats-core (CI)" "$value" "$(git_latest bats-core/bats-core || true)"
  value="$(sed -n 's/.*shellcheck-py==\([0-9.]*\).*/\1/p' "$VALIDATE_WORKFLOW")"
  compare "shellcheck-py (CI)" "$value" "$(git_latest shellcheck-py/shellcheck-py || true)"
}

# Las URL que dev-setup descarga: las variables *_URL de los módulos, el instalador del Android CLI y los zip.
download_urls() {
  local nvm_version
  nvm_version="$(sed -n 's/^NVM_VERSION="\(.*\)"$/\1/p' "$ROOT/modules/node.sh")"
  sed -n 's/^[A-Z_]*_URL="\(https:[^"]*\)"$/\1/p' "$ROOT"/modules/*.sh | sed "s/\\\$NVM_VERSION/$nvm_version/"
  printf 'https://dl.google.com/android/cli/latest/darwin_%s/install.sh\n' arm64 x86_64
  awk '!/^#/ && NF { print $3 }' "$ROOT/ffmpeg/builds.txt"
}

check_urls() {
  local url
  while IFS= read -r url; do
    if curl -fsSLI --proto '=https' --tlsv1.2 --connect-timeout 15 --max-time 60 -o /dev/null "$url"; then
      printf '✔ responde %s\n' "$url"
    else
      printf '✖ no responde %s\n' "$url"
      problems=$((problems + 1))
    fi
  done < <(download_urls)
}

main() {
  check_android
  check_ffmpeg
  check_tools
  check_urls
  if [ "$problems" -gt 0 ]; then
    printf '\n%s por revisar\n' "$problems"
    exit 1
  fi
  printf '\nTodo al día\n'
}

main "$@"
