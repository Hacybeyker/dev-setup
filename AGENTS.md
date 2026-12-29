# dev-setup

CLI que instala, diagnostica y actualiza el entorno de desarrollo en macOS (Apple silicon): Android y KMP, Android CLI y agentes de IA. El repo es público: cualquiera puede usarlo.

## Stack

- Perfil: hb-stack-cli-bash
- Variante: cli
- Lenguaje: Bash compatible con el Bash 3.2 de macOS (`#!/usr/bin/env bash`, `set -euo pipefail`).
- Sistemas y distribución: macOS en Apple silicon; en Linux solo corren los tests y `--dry-run`. Clon fijado a un tag en `~/Claude/dev-setup`, con el comando enlazado en `~/.local/bin`.
- Homebrew (`Brewfile`) para herramientas y apps. Android Studio y los IDEs de JetBrains se instalan desde JetBrains Toolbox.
- Tests con `bats-core`. CI con GitHub Actions (`.github/workflows/validate.yml`) y Dependabot para las actions. En cada PR y en `main` corren `shellcheck` y los tests en Linux (`validate`) y los tests en macOS con su Bash 3.2 (`validate-macos`, en `macos-15-intel`, el que consigue máquina). Si `validate-macos` se cancela sin haber empezado, vuelve a correr solo ese job. El workflow `Versiones fijadas` corre cada semana y no es obligatorio.

## Comandos

| Para | Comando |
| --- | --- |
| Diagnosticar la máquina (solo lectura) | `dev-setup doctor` |
| Ver qué haría, sin tocar nada | `dev-setup bootstrap --dry-run` |
| Instalar lo que falta | `dev-setup bootstrap` |
| Actualizar lo que gestiona dev-setup | `dev-setup update` |
| Pasar dev-setup a su última versión | `dev-setup self-update` |
| Elegir qué instalar | `--with <grupo>` / `--without <grupo>` |
| Analizar los scripts | `git ls-files -z '*.sh' 'bin/*' \| xargs -0 shellcheck` (`brew install shellcheck`) |
| Correr los tests | `scripts/run_tests.sh` (en paralelo, un proceso por archivo; necesita `brew install bats-core`). Uno solo: `bats tests/<archivo>.bats` |
| Correr los tests como en una Mac nueva (Bash 3.2) | `PATH="/bin:$PATH" scripts/run_tests.sh` |
| Ver si lo fijado (SDK de Android, nvm, `ffmpeg`, bats y ShellCheck) quedó atrás | `scripts/check_pins.sh` (usa la red; corre cada semana en el workflow `Versiones fijadas`) |

## DoD

Antes de dar una tarea por terminada:

1. `git ls-files -z '*.sh' 'bin/*' | xargs -0 shellcheck` sin advertencias.
2. `scripts/run_tests.sh` en verde. Todo comportamiento nuevo llega con su test, que corre en un `HOME` temporal.
3. En una Mac, `PATH="/bin:$PATH" scripts/run_tests.sh` en verde antes de abrir el PR: son los tests con el Bash 3.2 del sistema, los mismos que corre `validate-macos`.
4. Correr dos veces seguidas el comando modificado: la segunda vez no debe cambiar nada.

## Arquitectura

Sigue el perfil, con dos excepciones: no hay `--uninstall`, porque dev-setup nunca desinstala ni borra (`## Reglas del proyecto`), y un módulo puede usar las funciones de detección de otro (`claude_cmd`, `android_cmd`, `claude_skills_dir`), pero no las que cambian la máquina.

- `install.sh`: entrada remota para una Mac sin `git`, fijada a un tag (`curl -fsSL https://raw.githubusercontent.com/Hacybeyker/dev-setup/vX.Y.Z/install.sh | bash`). Instala las Command Line Tools, clona el repo en `~/Claude/dev-setup` en el tag de `DEV_SETUP_REF` y corre `dev-setup bootstrap` leyendo de `/dev/tty`; Homebrew y el enlace en `~/.local/bin` los pone el módulo base. Es autónomo: no usa `lib/`. Opciones: `DEV_SETUP_DIR`, `DEV_SETUP_REF` y `DEV_SETUP_REPO_URL`. Un clon que ya existe se usa tal como está (`use_clone`); solo si está fijo en una versión anterior a la del instalador y sin cambios locales ofrece pasarlo a ella, con `--yes` o preguntando en `/dev/tty`. Nunca toca un clon en una rama, con cambios o en una versión más nueva.
- `bin/dev-setup`: el CLI. Subcomandos `doctor`, `bootstrap`, `update` y `self-update`, con las banderas `--dry-run`, `--yes`, `--with` y `--without`. Códigos de salida: 0 bien; 1 si algo falló (`has_failures`: hay un `fallo` en el resumen); 2 uso incorrecto; 130 con Ctrl-C. `doctor` y `--dry-run` salen con 0 aunque falte algo. `doctor` termina con la lista de sus avisos (`print_warnings`: `warn` guarda cada uno con su sección) y, si se corta sin terminar, lo dice y no sale con 0. `bootstrap` y `update` ponen `~/.local/bin` en el `PATH` del proceso (`use_local_bin`), para que los instaladores oficiales no avisen ni editen el archivo de arranque del shell por no encontrarlo; `doctor` no, porque muestra la terminal tal como está.
- `lib/`: utilidades compartidas. `log.sh` (mensajes y log), `run.sh` (`run_cmd`, `download`, `run_remote_installer` e `installer_failed`), `prompt.sh` (preguntas, leídas de `/dev/tty`), `fs.sh` (`backup_file` y `ensure_block`), `config.sh` (`local.env` y grupos), `shell.sh` (el bloque del shell: `~/.zshrc` con zsh y, con bash, el primero que exista de `~/.bash_profile`, `~/.bash_login` y `~/.profile`, que es el único que bash lee) y `steps.sh` (el cierre de `bootstrap` y `update`: `summary_add` para el resumen, los comandos para verificar y `next_step` para lo que le toca al usuario). **Todo cambio en la máquina pasa por `run_cmd`**, que respeta `--dry-run` y lo registra en el log. **Toda descarga pasa por `download`**: solo HTTPS, con límites de tiempo y tres intentos si se corta la conexión, sin `curl --retry` (el curl 8.14.1 de macOS termina con 0 aunque falle). Los clones de git tienen su límite en `GIT_HTTP_LOW_SPEED_LIMIT` y `GIT_HTTP_LOW_SPEED_TIME`.
- `modules/<área>.sh`: un módulo por área (system, base, android, studio, perfetto, ffmpeg, agents, claude, node, ios, accounts, repos), registrado en `DEV_SETUP_MODULES` de `bin/dev-setup`. Cada uno define las funciones que necesite: `<módulo>_doctor`, `<módulo>_install`, `<módulo>_update`, `<módulo>_ask` (preguntas de `bootstrap`, guardadas en `local.env` con `DEV_SETUP_ASKED_KEYS`), `<módulo>_configure` (cambios en archivos del usuario, que piden confirmación: corren después de todos los `_install` o `_update` y justo antes del bloque del shell, para que las confirmaciones lleguen juntas al final y no detengan la instalación a medias), `<módulo>_shell` (líneas para el bloque del shell, que deben funcionar en zsh y bash y respetar lo que el usuario ya tenga definido), `<módulo>_verify` (comandos para que el usuario compruebe lo instalado) y `<módulo>_next_steps` (pasos manuales pendientes, con `next_step`). `module_groups` de `bin/dev-setup` ata un módulo a sus grupos: si falta alguno, ninguna de sus funciones corre (ffmpeg, que solo usa `hb-performance`, necesita `android` y `skills`).
- Resumen: cada paso anota con `summary_add <categoría> <texto>` lo que hizo (`instalado`, `actualizado`, `revisado`, `configurado`, `ya`, `omitido`, `pendiente`, `fallo` o `externo`). Un cambio en un archivo del usuario que no se aplicó va con `summary_declined`: `omitido` si dijo que no, `pendiente` si no había terminal donde preguntarle. Un instalador oficial que falla no detiene nada, salvo Homebrew: se anota con `installer_failed`, con el motivo (sin conexión o el código HTTP con el que el servidor la rechazó), y queda en "Lo que te toca". Si un instalador externo cambia un archivo de arranque del shell, queda como `externo`. Ningún paso corta los demás: el que puede fallar lo anota con `summary_add fallo` y sigue. `on_early_exit` (un `trap EXIT` de `bootstrap` y `update`) es la red para lo que nadie previó: dice en qué paso se detuvo y muestra igual el resumen.
- Los datos van separados del código: `Brewfile` y listas de texto (paquetes del SDK, skills oficiales de Android, plugins de Claude Code, builds de `ffmpeg`). Agregar una herramienta es editar una lista, no un script.
- Android: `android/sdk-packages.txt` (una segunda columna opcional ata el paquete a un grupo, como `emulator`) y `android/skills.txt`. Las skills oficiales se instalan para los agentes de `DEV_SETUP_ANDROID_SKILL_AGENTS` en `local.env`, que `bootstrap` pregunta proponiendo los agentes que encuentra en la máquina (sin elegir: `claude-code` si está el grupo `claude`), y se revisan por agente con `android skills list --agent=<agente>`. `android-studio` no instala nada: Android Studio ya las trae en `~/.android-studio/skills`; solo significa "ninguno más" y, junto a otros agentes, se omite con un aviso. `common` (`~/.agents/skills`, que Android Studio también lee) se acepta solo para agentes sin nombre propio. Un agente que el CLI no reconoce (`skills list` sale con 1) se salta con un aviso y queda como paso pendiente: nunca detiene `bootstrap` ni `update`. Nunca se usa `android init`, que instala su skill en todos los agentes que detecta.
- ffmpeg: `ffmpeg/builds.txt` fija, por arquitectura (`uname -m`), la versión, la URL del zip y su SHA256 del build estático de [Martin Riedl](https://ffmpeg.martin-riedl.de) (firmado y con libfreetype, que necesita `drawtext`). La marca `~/.local/share/dev-setup/ffmpeg.version` (versión y SHA256 del binario) distingue el que instaló dev-setup de cualquier otro.
- Claude Code: `claude/plugins.txt`, `claude/marketplaces.txt` (una tercera columna opcional ata la entrada a un grupo) y `claude/settings.json`, que se fusiona con `~/.claude/settings.json` con `jq`: lo existente gana, se agregan las claves que faltan y las listas se unen. Las carpetas de skills de `permissions.additionalDirectories` se calculan a partir de los enlaces de `~/.claude/skills` y `~/.agents/skills`. Un plugin que necesita un comando que no trae consigo (el servidor de `kotlin-lsp`) se declara en `claude_plugin_binary` y va atado al grupo que instala ese comando, para no instalar un plugin que no puede funcionar; cada plugin va además con el grupo de su marketplace (los tests lo exigen). `doctor` revisa que el comando esté en el `PATH` y, si falta, muestra cómo instalarlo según su entrada del `Brewfile`; con el grupo desactivado, avisa solo si el plugin sigue activo. Todos los comandos de `claude` van con `</dev/null`: Claude Code se cae si su entrada es `/dev/tty`, que es como `install.sh` deja a `bootstrap`.
- Cada entrada del `Brewfile` lleva `# bin: <comando>`, `# app: <App.app>` o `# jdk: <versión>` para detectar si ya existe fuera de Homebrew; un test lo exige. El JDK se detecta con `java_home -F -v <versión>` (`jdk_installed`): sin `-F`, `java_home` devuelve otro JDK y termina bien cuando ninguno cumple, y un JDK 17 pasaría por el 21. La línea de `JAVA_HOME` del bloque del shell lo usa igual.
- Homebrew corre con `HOMEBREW_NO_ASK=1`: sin él, en una terminal `brew install` se detiene a confirmar cuando hay dependencias y cuando la entrada es de un tap ajeno (la confianza del tap). Una entrada con nombre completo (`usuario/tap/nombre`) se avisa antes de instalarla: Homebrew confía solo en esa entrada.
- Lo propio de cada máquina no se versiona: `local.env` (lo elegido y ajustes) y `repos.txt` (repos a clonar, que pueden ser privados). Los `.example` documentan su formato.
- Lo que mantiene otro repo se instala con su propio instalador, nunca se copia aquí: las skills HB con `install.sh` de [agent-skills](https://github.com/Hacybeyker/agent-skills) y `testigo` con `testigo setup`.
- Logs en `~/Library/Logs/dev-setup/`, uno por ejecución de `bootstrap` o `update` (nunca en `doctor` ni en `--dry-run`).
- `tests/*.bats` aíslan la máquina con un `HOME` temporal y las variables `DEV_SETUP_LOCAL_ENV`, `DEV_SETUP_NONINTERACTIVE`, `DEV_SETUP_SKIP_OS_CHECK`, `DEV_SETUP_BREWFILE`, `DEV_SETUP_HOMEBREW_PREFIX`, `DEV_SETUP_JAVA_HOME_CMD`, `DEV_SETUP_ANDROID_DATA`, `DEV_SETUP_FFMPEG_DATA`, `DEV_SETUP_CLAUDE_DATA`, `DEV_SETUP_AGENT_SKILLS_DIR`, `DEV_SETUP_AGENT_SKILLS_REPO`, `DEV_SETUP_REPOS`, `DEV_SETUP_RAM_GIB`, `DEV_SETUP_XCODE_APP`, `DEV_SETUP_UPDATE_CHECK`, `DEV_SETUP_UPDATE_CHECK_TIMEOUT` y `DEV_SETUP_RETRY_WAIT`, que existen solo para los tests. Corren con un `PATH` mínimo y comandos falsos (`tests/test_helper.bash`): nunca llaman a `brew`, `android`, `claude`, `gh`, `testigo`, `ffmpeg` ni `curl` reales. El `java_home` falso se porta como el real (sin `-F` responde aunque ningún JDK cumpla), y `hide_host_command` quita del `PATH` un comando real de la máquina (un `ffmpeg` en `/usr/bin`, por ejemplo) para probar el caso "no está instalado". El CI los corre en Linux y en macOS con el Bash 3.2 del sistema. Los nombres de test van en ASCII, sin tildes: con el Bash 3.2 de macOS, bats no lee algunos caracteres. Una comprobación con `[[ … ]]` o con `!` termina en `|| false`: con Bash 3.2, un `[[ ]]` que falla a mitad de un test no lo hace fallar, y un comando negado con `!` no lo hace en ninguna versión. `tests/meta.bats` verifica las dos cosas.

## Estructura

Una sola unidad: todo el repo. No tiene repos vecinos ni cliente HTTP (las descargas van con `curl`, por `download`).

### Documentos

| Documento | Léelo cuando… |
| --- | --- |
| `README.md` | Cambia algo que el usuario ve: opciones, grupos, qué se instala o qué no hace |
| `CHANGELOG.md` | Vas a agregar la entrada de un cambio o a cortar una versión |

## Siempre y grupos

- **Siempre:** Command Line Tools, Homebrew, `jq`, el comando `dev-setup` y el bloque del shell.
- **Grupos activados por defecto:** `android` (Android CLI, SDK, skills oficiales, memoria de Android Studio, `trace_processor` y, con `skills`, `ffmpeg`), `emulator` (emulador e imagen; solo se pregunta con `android`), `ide` (Temurin 21 y JetBrains Toolbox), `github` (`gh`), `skills` (agent-skills y testigo), `claude` (Claude Code, sus plugins y su configuración) y `kotlin-lsp` (el servidor de lenguaje de JetBrains, con Homebrew, y el plugin `kotlin-lsp` que lo usa; solo se pregunta con `claude`).
- **Grupos desactivados por defecto:** `node` (nvm, Node.js LTS y pnpm), `ios` (revisa Xcode, sin instalar nada), `ai-local` (LM Studio), `terminal` (Warp) y `dev-tools` (`shellcheck` y `bats-core`).
- La primera vez se pregunta por cada grupo, con su valor por defecto (`group_default`), y la respuesta se guarda en `local.env`. Sin terminal, o con un `local.env` de una versión anterior, cada grupo sin valor usa el suyo por defecto; uno que depende de otro (`group_parent`) queda desactivado si ese otro lo está. En el `Brewfile`, cada grupo se condiciona con `ENV.fetch("DEV_SETUP_<GRUPO>", "<por defecto>")`; un test exige que ese valor coincida con `group_default`.
- `local.env` nunca se ejecuta: se leen solo las líneas `CLAVE=valor` conocidas y válidas.

## Modernización

- Ninguna decidida. Los agentes no migran ni proponen migrar fuera de lo decidido aquí.

## Reglas del proyecto

**Proteger lo que ya existe** (regla principal):

- Detectar antes de instalar. Si una herramienta ya existe y funciona, se instaló como se haya instalado, no se reinstala, no se mueve ni se reemplaza: solo se reporta en `doctor`.
- Nada de `brew bundle` a ciegas: los elementos que ya existen fuera de Homebrew se saltan.
- Nunca: `--force`, `brew uninstall`, `brew bundle cleanup --force`, `android sdk remove`, ni borrar archivos.
- Si `JAVA_HOME`, `ANDROID_HOME` o `user.name`/`user.email` de git ya tienen valor válido, se respetan.
- Archivos de configuración: solo se agregan las claves que faltan, nunca se reemplazan. Antes de cualquier cambio hay un respaldo (`<archivo>.bak-<AAAAMMDD-HHMMSS>`), se muestra el diff y se pide confirmación (salvo `--yes`). Esos cambios van en `<módulo>_configure`, no en `_install` ni en `_update`: ninguna pregunta a mitad de la instalación.
- Preguntas: las de sí o no dicen qué hace Enter con palabras (`yes_no_hint`: `[s/n] (Enter = sí)`), nunca con la convención `[S/n]`. En `confirm` (cambios en archivos del usuario, `self-update`), Enter acepta, como en las preguntas de los grupos: con Enter = no, quien venía aceptando con Enter rechazaba el cambio por costumbre. Sin terminal `confirm` rechaza siempre, salvo con `--yes`. Un cambio rechazado deja un paso en "Lo que te toca". En el archivo de arranque del shell se escribe un único bloque marcado (`# >>> dev-setup >>>`). Los JSON se combinan con `jq`.
- Android Studio solo desde Toolbox: nunca la cask `android-studio`. Los pasos que dependen del IDE se saltan con un aviso si no está instalado. Su memoria (`-Xmx`) solo se agrega si `studio.vmoptions` no tiene una.
- Node.js: si ya existe, o lo gestiona otra herramienta (fnm, volta, mise, asdf), no se instala nvm. nvm se instala fijado a una versión y con `PROFILE=/dev/null`, para que no toque el perfil del shell; `update` nunca cambia la versión de Node.js ni baja la de nvm.
- Aviso de versión nueva de dev-setup (`modules/system.sh`): solo si el clon está fijo en un tag, como lo deja `install.sh`, nunca en una rama. Consulta los tags del origin con `git ls-remote`, sin preguntar nada y con un límite de 5 segundos: sin conexión no dice nada.
- `self-update` (`system_self_update`): pasa el clon al tag `vX.Y.Z` más alto del origin, con confirmación. Solo si el clon está fijo en una versión y sin cambios en archivos versionados (los sin versionar, como `local.env`, no cuentan); en una rama dice cómo hacer `git pull`, y nunca baja de versión. `update` no lo hace: actualiza herramientas, no dev-setup. `cmd_self_update` termina con `exit`, porque después de mover el clon `bin/dev-setup` ya es el de la versión nueva.
- `JAVA_HOME` en `doctor`: muestra la versión del JDK (del archivo `release`, sin ejecutarlo) y, si no es la del `Brewfile`, la línea del archivo de arranque que lo define (`shell_rc_defines`). Solo informa: nunca lo cambia.
- Perfetto (`modules/perfetto.sh`): el script oficial `trace_processor` va en `~/.local/bin`. Se descarga a un archivo temporal y solo se instala si es el de Perfetto (Python, con sus binarios fijados); si ya está igual, no cambia nada. Uno ajeno en esa ruta, un enlace u otro `trace_processor` en el `PATH` se respetan. `doctor` no lo ejecuta, porque la primera vez descarga el binario.
- ffmpeg (`modules/ffmpeg.sh`): el build estático va en `~/.local/bin`, sin root ni Homebrew. Se descarga a un archivo temporal y solo se instala si su SHA256 es el de `ffmpeg/builds.txt`; después se verifican `ffmpeg -version` y el filtro `drawtext`. Solo es propio si coincide con su marca: uno ajeno en esa ruta, un enlace u otro `ffmpeg` en el `PATH` se respetan, aunque les falte `drawtext` (se avisa y queda como paso pendiente). `update` solo cambia el propio, y solo si cambió la versión fijada. Si macOS lo deja en cuarentena, la marca no se quita: se muestra el comando `xattr`. `doctor` no ejecuta el propio.
- Sin `sudo`: si un paso lo necesita (por ejemplo, `xcode-select -s`), se muestra el comando para que lo corra el usuario.
- No se toca `~/.gradle/gradle.properties`: pisa la configuración de cada proyecto, que es la que también corre en el CI.
- `repos.txt`: solo se clonan los repos que faltan. Nunca se hace pull ni se toca una carpeta que ya existe.
- Sesiones: dev-setup nunca inicia sesión. Revisa con `gh auth status`, `claude auth status` y `android auth status`; los pasos pendientes listan solo los logins necesarios (gh y Claude Code), y la sesión opcional del Android CLI aparece solo en `doctor`.

**Código:**

- Idempotencia: cada paso verifica el estado antes de actuar.
- Compatible con el Bash 3.2 de macOS: sin arrays asociativos, `mapfile` ni `${var,,}`, porque `install.sh` corre antes de que exista Homebrew.
- Rutas con `$HOME`, nunca rutas absolutas de un usuario.
- Estilo de la guía de shell de Google: sangría de 2 espacios, funciones en `snake_case` y variables entre comillas.
- La interfaz de `agent-skills/install.sh` es un contrato que protege el CI de ese repo: si hace falta cambiarla, se coordina allá.

## Git

- Commits: Conventional Commits, en español, sin emoji. El módulo va como scope (`feat(android): ...`). Título de 72 caracteres como máximo.
- Rama principal: `main`, protegida. Se trabaja en ramas cortas `<tipo>/<descripción>` y se integra por PR con squash.
- La IA commitea solo cuando se le pide y nunca agrega atribución de IA.
- Pide aprobación antes de `git push`, de crear un release y de publicar.

## Versionado y release

- SemVer con tags `vX.Y.Z` y `CHANGELOG.md` según Keep a Changelog. Cada cambio agrega su entrada en `[Unreleased]`.
- El comando de instalación remota del README y `DEV_SETUP_REF` de `install.sh` apuntan siempre al último tag publicado (`tests/meta.bats` lo verifica).
- Release: un PR `chore(release): vX.Y.Z` que pasa `[Unreleased]` a la nueva versión del CHANGELOG y fija el tag en el README y en `install.sh`. Al mergearlo, tag anotado sobre ese commit y release de GitHub con las notas de esa versión.

## Seguridad

- El repo es público: nada de secretos, tokens, datos personales ni de trabajo.
- Las autenticaciones (`gh`, Claude Code, Android CLI) son siempre interactivas: ningún script guarda credenciales.
- Los secretos de los proyectos (keystores, `google-services.json`) no los gestiona dev-setup: se restauran desde un gestor de contraseñas.
- Los instaladores remotos se descargan solo de fuentes oficiales y por HTTPS.
