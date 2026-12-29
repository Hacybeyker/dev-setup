#!/usr/bin/env bats

setup() {
  load test_helper
  setup_env
  export DEV_SETUP_SKIP_OS_CHECK=1
}

@test "doctor lista cada skill HB y dice en que carpeta le falta el enlace" {
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> Skills HB (agent-skills)"* ]] || false
  [[ "$output" == *"agent-skills en $DEV_SETUP_AGENT_SKILLS_DIR"* ]] || false
  [[ "$output" == *"hb-fake: falta su enlace en ~/.claude/skills y ~/.agents/skills"* ]] || false
  "$DEV_SETUP" bootstrap >/dev/null
  run "$DEV_SETUP" doctor
  [[ "$output" == *"✔ hb-fake"* ]] || false
  [[ "$output" == *"Enlazadas en ~/.claude/skills (Claude Code) y ~/.agents/skills (Copilot, Junie, Codex y Gemini en Android Studio)"* ]] || false
  rm "$HOME/.agents/skills/hb-fake"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"hb-fake: falta su enlace en ~/.agents/skills"* ]] || false
}

@test "un enlace roto de una skill HB no pasa por bueno" {
  "$DEV_SETUP" bootstrap >/dev/null
  # Como cuando se mueve el clon: el enlace sigue ahí y apunta a donde estaba.
  ln -sfn /no/existe/hb-fake "$HOME/.agents/skills/hb-fake"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"hb-fake: su enlace en ~/.agents/skills está roto: quítalo con rm ~/.agents/skills/hb-fake y corre dev-setup update"* ]] || false
  [[ "$output" != *"✔ hb-fake"* ]] || false
  rm "$HOME/.claude/skills/hb-fake"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"hb-fake: falta su enlace en ~/.claude/skills; su enlace en ~/.agents/skills está roto"* ]] || false
  [ -L "$HOME/.agents/skills/hb-fake" ]
}

@test "bootstrap muestra las skills HB en una linea y solo los avisos de install.sh" {
  export FAKE_SKILLS_WARNING="⚠️  algo existe y no es un enlace: no lo toco"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> Skills HB (agent-skills)"* ]] || false
  [[ "$output" == *"1 enlazada en ~/.claude/skills y ~/.agents/skills: hb-fake"* ]] || false
  [[ "$output" == *"algo existe y no es un enlace"* ]] || false
  [[ "$output" != *"✔ $HOME/.claude/skills/hb-fake"* ]] || false
  grep -q "✔ $HOME/.claude/skills/hb-fake" "$HOME"/Library/Logs/dev-setup/*.log
  [[ "$output" == *"Configurado:"*"skills HB en ~/.claude/skills y ~/.agents/skills (1)"* ]] || false
}

@test "la lista de skills HB sale del clon: una skill nueva aparece sola" {
  mkdir -p "$DEV_SETUP_AGENT_SKILLS_DIR/skills/hb-otra" "$DEV_SETUP_AGENT_SKILLS_DIR/skills/sin-skill-md"
  printf -- '---\nname: hb-otra\n---\n' >"$DEV_SETUP_AGENT_SKILLS_DIR/skills/hb-otra/SKILL.md"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"2 enlazadas en ~/.claude/skills y ~/.agents/skills: hb-fake, hb-otra"* ]] || false
  run "$DEV_SETUP" doctor
  [[ "$output" == *"✔ hb-fake"*"✔ hb-otra"* ]] || false
  [[ "$output" != *"sin-skill-md"* ]] || false
}

@test "si los enlaces ya estaban, las skills HB no quedan como configuradas" {
  "$DEV_SETUP" bootstrap >/dev/null
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" != *"skills HB en ~/.claude/skills y ~/.agents/skills"* ]] || false
  [[ "$output" == *"Ya estaba (se respetó):"*"skills HB enlazadas (1)"* ]] || false
}

@test "la seccion testigo muestra la skill testigo-flows, copiada o enlazada" {
  skill="$HOME/.claude/skills/testigo-flows"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Sin la skill testigo-flows (opcional, para escribir flows con IA): la instala testigo setup"* ]] || false
  mkdir -p "$skill"
  printf -- '---\nname: testigo-flows\n---\n' >"$skill/SKILL.md"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"==> testigo"*"Skill testigo-flows en ~/.claude/skills"* ]] || false
  [[ "$output" != *"(enlace a"* ]] || false
  run "$DEV_SETUP" bootstrap
  [[ "$output" == *"==> testigo"*"Skill testigo-flows en ~/.claude/skills"* ]] || false
  mv "$skill" "$BATS_TEST_TMPDIR/testigo-flows"
  ln -s "$BATS_TEST_TMPDIR/testigo-flows" "$skill"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Skill testigo-flows en ~/.claude/skills (enlace a $BATS_TEST_TMPDIR/testigo-flows)"* ]] || false
  rm -rf "$BATS_TEST_TMPDIR/testigo-flows"
  run "$DEV_SETUP" doctor
  [[ "$output" == *"Skill testigo-flows: ~/.claude/skills/testigo-flows es un enlace roto"* ]] || false
  [ -L "$skill" ]
}

@test "sin Claude Code ni la skill, la seccion testigo no habla de testigo-flows" {
  rm "$STUBS/claude"
  run "$DEV_SETUP" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"==> testigo"* ]] || false
  [[ "$output" != *"testigo-flows"* ]] || false
}

@test "sin el grupo skills no clona agent-skills ni instala testigo" {
  rm -rf "$DEV_SETUP_AGENT_SKILLS_DIR"
  rm "$STUBS/testigo"
  run "$DEV_SETUP" bootstrap --without skills
  [ "$status" -eq 0 ]
  [ ! -e "$DEV_SETUP_AGENT_SKILLS_DIR" ]
  [ "$(grep -c '^curl' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" == *"Omitido por tu elección:"*skills* ]] || false
}

@test "bootstrap corre install.sh del clon existente" {
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  grep -qx 'agent-skills install.sh' "$FAKE_LOG"
  [ -L "$HOME/.claude/skills/hb-fake" ]
}

@test "bootstrap clona agent-skills si falta" {
  rm -rf "$DEV_SETUP_AGENT_SKILLS_DIR"
  make_fake_agent_skills "$DEV_SETUP_AGENT_SKILLS_REPO"
  rm -rf "$DEV_SETUP_AGENT_SKILLS_REPO/.git"
  git -C "$DEV_SETUP_AGENT_SKILLS_REPO" init --quiet
  git -C "$DEV_SETUP_AGENT_SKILLS_REPO" add -A
  git -C "$DEV_SETUP_AGENT_SKILLS_REPO" -c user.name=t -c user.email=t@t commit --quiet -m init
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [ -d "$DEV_SETUP_AGENT_SKILLS_DIR/.git" ]
  [ -L "$HOME/.claude/skills/hb-fake" ]
}

@test "no toca una carpeta agent-skills que no es un clon" {
  rm -rf "$DEV_SETUP_AGENT_SKILLS_DIR"
  mkdir -p "$DEV_SETUP_AGENT_SKILLS_DIR"
  printf 'mio\n' >"$DEV_SETUP_AGENT_SKILLS_DIR/notas.txt"
  run "$DEV_SETUP" bootstrap
  [ "$status" -eq 0 ]
  [[ "$output" == *"no es un clon de agent-skills: no lo toco"* ]] || false
  [ "$(ls "$DEV_SETUP_AGENT_SKILLS_DIR")" = notas.txt ]
}

@test "bootstrap --dry-run no clona ni enlaza" {
  rm -rf "$DEV_SETUP_AGENT_SKILLS_DIR"
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] git clone"* ]] || false
  [ ! -e "$DEV_SETUP_AGENT_SKILLS_DIR" ]
}

@test "sin testigo, bootstrap --dry-run muestra su instalador y testigo setup" {
  rm "$STUBS/testigo"
  run "$DEV_SETUP" bootstrap --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"raw.githubusercontent.com/Hacybeyker/testigo/HEAD/install.sh"* ]] || false
  [[ "$output" == *"[dry-run]"*"testigo setup"* ]] || false
  [ "$(grep -c '^curl' "$FAKE_LOG")" -eq 0 ]
}

@test "update actualiza testigo solo si lo instalo su instalador oficial" {
  run "$DEV_SETUP" update
  [[ "$output" == *"testigo instalado de otra forma"* ]] || false
  [ "$(grep -c '^curl' "$FAKE_LOG")" -eq 0 ]
  mkdir -p "$HOME/.testigo/cli/1.0/bin" "$HOME/.local/bin"
  cp "$STUBS/testigo" "$HOME/.testigo/cli/1.0/bin/testigo"
  ln -s "$HOME/.testigo/cli/1.0/bin/testigo" "$HOME/.local/bin/testigo"
  run "$DEV_SETUP" update
  grep -q '^curl .* https://raw.githubusercontent.com/Hacybeyker/testigo/HEAD/install.sh$' "$FAKE_LOG"
}

@test "update dice de que version a cual paso testigo, sin repetir su nombre" {
  mkdir -p "$HOME/.testigo/cli/1.0/bin" "$HOME/.local/bin"
  printf '#!/bin/sh\necho "testigo version 1.0.0"\n' >"$HOME/.testigo/cli/1.0/bin/testigo"
  chmod +x "$HOME/.testigo/cli/1.0/bin/testigo"
  ln -s "$HOME/.testigo/cli/1.0/bin/testigo" "$HOME/.local/bin/testigo"
  # shellcheck disable=SC2016 # $HOME es del instalador falso
  printf '%s\n' 'printf "#!/bin/sh\necho testigo version 1.1.0\n" >"$HOME/.testigo/cli/1.0/bin/testigo"' >"$BATS_TEST_TMPDIR/instalador"
  FAKE_INSTALLER_SCRIPT="$BATS_TEST_TMPDIR/instalador" run "$DEV_SETUP" update
  [[ "$output" == *"Actualizado:"*"      testigo 1.0.0 → 1.1.0"* ]] || false
}

# clone_agent_skills: el clon de agent-skills pasa a ser uno real, en una rama con remoto.
clone_agent_skills() {
  rm -rf "$DEV_SETUP_AGENT_SKILLS_DIR"
  make_fake_agent_skills "$DEV_SETUP_AGENT_SKILLS_REPO"
  rm -rf "$DEV_SETUP_AGENT_SKILLS_REPO/.git"
  git -C "$DEV_SETUP_AGENT_SKILLS_REPO" init --quiet
  commit_in "$DEV_SETUP_AGENT_SKILLS_REPO" init
  git clone --quiet "$DEV_SETUP_AGENT_SKILLS_REPO" "$DEV_SETUP_AGENT_SKILLS_DIR"
}

# commit_in <repo> <nombre>: un commit con un archivo nuevo.
commit_in() {
  printf '%s\n' "$2" >"$1/$2.md"
  git -C "$1" add -A
  git -C "$1" -c user.name=t -c user.email=t@t commit --quiet -m "$2"
}

@test "update trae los cambios del clon con git pull --ff-only" {
  clone_agent_skills
  commit_in "$DEV_SETUP_AGENT_SKILLS_REPO" NUEVO
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  [ -f "$DEV_SETUP_AGENT_SKILLS_DIR/NUEVO.md" ]
  [[ "$output" == *"Actualizado:"*"      agent-skills"* ]] || false
}

@test "si git pull no puede avanzar sin merge, queda como falla y vuelve a enlazar" {
  clone_agent_skills
  commit_in "$DEV_SETUP_AGENT_SKILLS_REPO" SUYO
  commit_in "$DEV_SETUP_AGENT_SKILLS_DIR" MIO
  run "$DEV_SETUP" update
  [ "$status" -eq 1 ]
  [[ "$output" == *"No se pudo actualizar $DEV_SETUP_AGENT_SKILLS_DIR sin merge"* ]] || false
  [[ "$output" == *"Falló:"*"agent-skills: no se pudo actualizar"* ]] || false
  [ -f "$DEV_SETUP_AGENT_SKILLS_DIR/MIO.md" ]
  grep -qx 'agent-skills install.sh' "$FAKE_LOG"
}

@test "un clon de agent-skills en una rama sin remoto no se actualiza y no es una falla" {
  clone_agent_skills
  git -C "$DEV_SETUP_AGENT_SKILLS_DIR" checkout --quiet -b mi-rama
  run "$DEV_SETUP" update
  [ "$status" -eq 0 ]
  [[ "$output" == *"no está en una rama con remoto: no se actualiza"* ]] || false
  grep -qx 'agent-skills install.sh' "$FAKE_LOG"
}

@test "si no se puede descargar testigo, no corre testigo setup y sigue" {
  rm "$STUBS/testigo"
  run "$DEV_SETUP" bootstrap --yes
  [ "$status" -eq 1 ]
  [[ "$output" == *"Sin testigo se salta testigo setup"* ]] || false
  [ "$(grep -c 'testigo setup' "$FAKE_LOG")" -eq 0 ]
  [[ "$output" == *"==> Shell"* ]] || false
}
