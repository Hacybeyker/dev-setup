# scripts/check_pins.sh: compara lo fijado con lo último publicado. Aquí, sobre una copia y sin red.
load test_helper

setup() {
  setup_env
  ROOT="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$ROOT/scripts" "$ROOT/android" "$ROOT/ffmpeg" "$ROOT/modules" "$ROOT/.github/workflows"
  cp "$REPO_ROOT/scripts/check_pins.sh" "$ROOT/scripts/"
  printf '%s\n' '# comentario' platform-tools build-tools/37.0.0 platforms/android-37.2 \
    'system-images/android-37.2/google_apis_playstore_ps16k/arm64-v8a emulator' >"$ROOT/android/sdk-packages.txt"
  printf '%s\n' '# comentario' 'arm64 9.1 https://ffmpeg.example/arm64/1_9.1/ffmpeg.zip abc' \
    'x86_64 9.1 https://ffmpeg.example/amd64/2_9.1/ffmpeg.zip abc' >"$ROOT/ffmpeg/builds.txt"
  # shellcheck disable=SC2016
  printf '%s\n' 'NVM_VERSION="0.42.0"' 'NVM_INSTALL_URL="https://nvm.example/v$NVM_VERSION/install.sh"' >"$ROOT/modules/node.sh"
  printf '%s\n' '  BATS_VERSION: v1.14.0' '  pip install shellcheck-py==0.12.0.1' >"$ROOT/.github/workflows/validate.yml"

  # Lo publicado: con una beta y una rc más nuevas, que no cuentan.
  export FAKE_PLATFORM=37.2 FAKE_SHA=abc FAKE_DOWN=nada
  make_stub curl <<'STUB'
for url in "$@"; do :; done
printf 'curl %s\n' "$url" >>"$FAKE_LOG"
case "$url" in
  *"$FAKE_DOWN"*) exit 22 ;;
  *repository2-3.xml)
    for path in "platforms;android-9" "platforms;android-37.0" "platforms;android-$FAKE_PLATFORM" "platforms;android-38.0-beta2" \
      "build-tools;37.0.0" "build-tools;9.0.0" "build-tools;38.0.0-rc2"; do echo "<remotePackage path=\"$path\">"; done
    ;;
  *sys-img2-3.xml) echo '<remotePackage path="system-images;android-37.2;google_apis_playstore_ps16k;arm64-v8a">' ;;
  *.sha256) echo "$FAKE_SHA  ffmpeg.zip" ;;
  https://ffmpeg.martin-riedl.de/) for arch in arm64 amd64; do echo "<a href=\"/download/macos/$arch/3_N-1-gabc/ffmpeg.zip\"><a href=\"/download/macos/$arch/1_9.1/ffmpeg.zip\">"; done ;;
esac
STUB
  make_stub git <<'STUB'
case "$*" in
  *nvm-sh*) versions="v0.9.0 v0.42.0 v0.40.8" ;;
  *bats-core*) versions="v1.14.0 v1.9.0" ;;
  *) versions="v0.12.0.1 v0.11.0.1 v0.11.0.1-1" ;;
esac
for version in $versions; do printf 'abc\trefs/tags/%s\n' "$version"; done
STUB
}

@test "check_pins sale con 0 si todo esta al dia, sin contar betas ni rc" {
  run "$ROOT/scripts/check_pins.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"✔ Plataforma de Android 37.2"*"✔ build-tools 37.0.0"*"✔ Imagen del emulador 37.2"* ]] || false
  [[ "$output" == *"✔ ffmpeg (x86_64) 9.1"*"✔ nvm 0.42.0"*"✔ shellcheck-py (CI) 0.12.0.1"*"Todo al día"* ]] || false
  grep -qx 'curl https://nvm.example/v0.42.0/install.sh' "$FAKE_LOG"
}

@test "check_pins avisa de una version nueva y de un SHA256 que cambio" {
  FAKE_PLATFORM=37.10 FAKE_SHA=otro run "$ROOT/scripts/check_pins.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"⚠ Plataforma de Android: está fijada 37.2 y la última es 37.10"* ]] || false
  [[ "$output" == *"⚠ SHA256 de ffmpeg (arm64): está fijada abc y la última es otro"* ]] || false
  [[ "$output" == *"3 por revisar"* ]] || false
}

@test "check_pins no da por bueno lo que no pudo consultar" {
  FAKE_DOWN=.xml run "$ROOT/scripts/check_pins.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"✖ Plataforma de Android: no se pudo saber (fijada: 37.2, última: ?)"* ]] || false
  FAKE_DOWN=nvm.example run "$ROOT/scripts/check_pins.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"✖ no responde https://nvm.example/v0.42.0/install.sh"*"1 por revisar"* ]] || false
}

@test "check_pins lee cada version fijada de los archivos reales del repo" {
  for file in android/sdk-packages.txt ffmpeg/builds.txt modules/node.sh .github/workflows/validate.yml; do
    cp "$REPO_ROOT/$file" "$ROOT/$file"
  done
  run "$ROOT/scripts/check_pins.sh"
  [[ "$output" != *"fijada: ?"* ]] || false
}
