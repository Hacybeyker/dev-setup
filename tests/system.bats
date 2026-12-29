#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  load_libs
  export DEV_SETUP_UPDATE_CHECK=1
  ORIGIN="$BATS_TEST_TMPDIR/origin/dev-setup"
  make_released_origin "$ORIGIN"
  DEV_SETUP_ROOT="$HOME/Claude/dev-setup"
}

# Un dev-setup publicado con v1.0.0, v1.1.0 y v1.10.0, y un tag de prueba que no es una versión.
make_released_origin() {
  local tag
  mkdir -p "$1"
  git -C "$1" init --quiet
  for tag in v1.0.0 v1.1.0 v1.10.0 v2.0.0-beta.1; do
    printf '%s\n' "$tag" >"$1/VERSION"
    git -C "$1" add -A
    git -C "$1" -c user.name=test -c user.email=test@example.com commit --quiet -m "$tag"
    git -C "$1" tag "$tag"
  done
}

# clone_at <ref>: clona el origin en DEV_SETUP_ROOT, como install.sh (fijo en un tag) o en una rama.
clone_at() {
  git -c advice.detachedHead=false clone --quiet --branch "$1" "$ORIGIN" "$DEV_SETUP_ROOT"
}

@test "avisa la version nueva si el clon esta fijo en un tag mas antiguo" {
  clone_at v1.1.0
  run dev_setup_newer_release
  [ "$status" -eq 0 ]
  [ "$output" = v1.10.0 ]
  system_next_steps
  [[ "$DEV_SETUP_NEXT_STEPS" == *"(v1.10.0). Para pasar a ella: dev-setup self-update"* ]] || false
}

@test "doctor muestra el aviso de version nueva" {
  clone_at v1.0.0
  run system_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"Hay una versión nueva de dev-setup (v1.10.0)"* ]] || false
}

@test "en la ultima version no avisa" {
  clone_at v1.10.0
  run dev_setup_newer_release
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "en una rama, como main, no avisa aunque el commit tenga un tag" {
  # -B: la rama main puede existir ya si git crea los repos con main por defecto.
  git -C "$ORIGIN" checkout --quiet -B main v1.1.0
  clone_at main
  run dev_setup_newer_release
  [ "$status" -eq 1 ]
}

@test "sin conexion no dice nada" {
  clone_at v1.1.0
  git -C "$DEV_SETUP_ROOT" remote set-url origin "$BATS_TEST_TMPDIR/no-existe"
  run dev_setup_newer_release
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "si la consulta tarda, se corta sin esperar" {
  clone_at v1.1.0
  make_stub git <<'STUB'
case " $* " in *" ls-remote "*) exec sleep 30 ;; esac
exec /usr/bin/git "$@"
STUB
  export DEV_SETUP_UPDATE_CHECK_TIMEOUT=1
  SECONDS=0
  run dev_setup_newer_release
  [ "$status" -eq 1 ]
  [ "$SECONDS" -lt 5 ]
}

@test "con DEV_SETUP_UPDATE_CHECK=0 no consulta el origin" {
  clone_at v1.1.0
  make_stub git <<'STUB'
printf 'git %s\n' "$*" >>"$FAKE_LOG"
exec /usr/bin/git "$@"
STUB
  export DEV_SETUP_UPDATE_CHECK=0
  run dev_setup_newer_release
  [ "$status" -eq 1 ]
  [ "$(grep -c 'ls-remote' "$FAKE_LOG")" -eq 0 ]
}

@test "self-update pasa un clon fijo en un tag a la ultima version" {
  clone_at v1.1.0
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Versión instalada: v1.1.0"* ]] || false
  [[ "$output" == *"dev-setup pasó de v1.1.0 a v1.10.0"* ]] || false
  [[ "$output" == *"Ahora corre dev-setup update"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.10.0 ]
  [ "$(cat "$DEV_SETUP_ROOT/VERSION")" = v1.10.0 ]
}

@test "self-update trae un tag publicado despues de clonar" {
  clone_at v1.10.0
  printf 'v1.11.0\n' >"$ORIGIN/VERSION"
  git -C "$ORIGIN" -c user.name=test -c user.email=test@example.com commit --quiet -am v1.11.0
  git -C "$ORIGIN" tag v1.11.0
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 0 ]
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.11.0 ]
}

@test "self-update en la ultima version no cambia nada" {
  clone_at v1.10.0
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Ya tienes la última versión (v1.10.0)"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.10.0 ]
}

@test "self-update sin confirmacion no cambia nada" {
  clone_at v1.1.0
  run system_self_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"Hay una versión nueva: v1.1.0 → v1.10.0"* ]] || false
  [[ "$output" == *"Sin cambios: dev-setup sigue en v1.1.0"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.1.0 ]
}

@test "self-update --dry-run muestra los comandos sin mover el clon" {
  clone_at v1.1.0
  DEV_SETUP_DRY_RUN=1 run system_self_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] git -C $DEV_SETUP_ROOT checkout --quiet v1.10.0"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.1.0 ]
}

@test "self-update no toca un clon con cambios locales, ni siquiera con --yes" {
  clone_at v1.1.0
  printf 'mio\n' >>"$DEV_SETUP_ROOT/VERSION"
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 1 ]
  [[ "$output" == *"el clon tiene cambios locales: no se toca"* ]] || false
  [[ "$output" == *"VERSION"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.1.0 ]
  [ "$(tail -n 1 "$DEV_SETUP_ROOT/VERSION")" = mio ]
}

@test "self-update no toca un clon en una rama y dice como actualizarla" {
  git -C "$ORIGIN" checkout --quiet -B main v1.1.0
  clone_at main
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 0 ]
  [[ "$output" == *"El clon está en la rama main"* ]] || false
  [[ "$output" == *"git -C ~/Claude/dev-setup pull"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" rev-parse --abbrev-ref HEAD)" = main ]
}

@test "self-update no toca un clon en un commit sin version" {
  clone_at v2.0.0-beta.1
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 1 ]
  [[ "$output" == *"no está en una versión publicada"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v2.0.0-beta.1 ]
}

@test "self-update sin conexion falla sin tocar nada" {
  clone_at v1.1.0
  git -C "$DEV_SETUP_ROOT" remote set-url origin "$BATS_TEST_TMPDIR/no-existe"
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 1 ]
  [[ "$output" == *"No se pudo consultar la última versión"* ]] || false
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.1.0 ]
}

@test "self-update conserva los archivos sin versionar, como local.env, y no los cuenta como cambios" {
  clone_at v1.1.0
  printf 'DEV_SETUP_NODE=1\n' >"$DEV_SETUP_ROOT/local.env"
  : >"$DEV_SETUP_ROOT/.DS_Store"
  DEV_SETUP_ASSUME_YES=1
  run system_self_update
  [ "$status" -eq 0 ]
  [ "$(git -C "$DEV_SETUP_ROOT" describe --tags --exact-match HEAD)" = v1.10.0 ]
  [ "$(cat "$DEV_SETUP_ROOT/local.env")" = "DEV_SETUP_NODE=1" ]
}
