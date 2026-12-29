# Changelog

Todos los cambios notables de este proyecto se documentan en este archivo.

El formato se basa en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y el proyecto sigue [Versionado Semántico](https://semver.org/lang/es/).

## [Unreleased]

## [1.7.1] - 2026-12-29

### Fixed

- Si fallaba la actualización de algo que viene de un tap (`kotlin-lsp`), el resumen de `update` decía "Revisado" y terminaba con 0. Ahora queda en "Falló", como lo demás.
- El resumen de `update` mostraba la versión anterior en vez de la nueva (`kotlin-lsp 271.4960.0 → 271.4960.0`) si Homebrew conservaba las dos, daba por "revisado" el Android CLI aunque se hubiera actualizado y repetía el nombre de testigo.
- Sin una terminal donde preguntar, el resumen decía que no aceptaste el cambio en un archivo. Ahora va en "Sin aplicar" y dice por qué. El paso pendiente propone `dev-setup update`, que aplica solo eso, y no `bootstrap`, que además instala lo que falte.

## [1.7.0] - 2026-12-29

### Added

- `doctor` termina con la lista de todos sus avisos, con la sección de cada uno. Su salida pasa de las 100 líneas y un aviso suelto en medio se perdía. Si se corta sin terminar, lo dice y no sale con 0.

### Changed

- Versiones al día: plataforma de Android 37.2, build-tools 37.0.0, la imagen del emulador 37.2 (unos 2,4 GB), nvm 0.42.0 y `ffmpeg` 9.1. `bootstrap` agrega las del SDK que falten y no quita las que ya tienes; `update` pasa a la nueva versión de nvm y de `ffmpeg` si los instaló dev-setup.
- `bootstrap` y `update` terminan con código 1 si algo falló; antes terminaban con 0 aunque el resumen dijera "Falló". Si un script tuyo los corre, ahora se entera. `--help` lista los códigos de salida.
- Lo que `update` no pudo actualizar (con Homebrew, el Android CLI, su SDK, una skill, Claude Code, un plugin o agent-skills) aparece en "Falló"; antes aparecía como revisado. Un clon de agent-skills en una rama sin remoto no se actualiza y no cuenta como falla.

### Fixed

- `bootstrap` y `update` podían dañar el `studio.vmoptions` de Android Studio: si su última línea no terminaba en salto de línea, `-Xmx` quedaba pegado a ella (`-Dide.x=true-Xmx4096m`), así que se perdían las dos opciones, y el resumen decía que no aceptaste el cambio. Ahora va en su propia línea. Si te pasó, corrige esa línea a mano o restaura el respaldo `studio.vmoptions.bak-<fecha>` que está al lado.
- Con bash, `bootstrap` creaba `~/.bash_profile` aunque ya tuvieras `~/.profile` o `~/.bash_login`. Bash lee solo el primero que encuentra, así que dejaba de leer el tuyo y se perdían tus variables. Ahora el bloque va en el archivo que bash ya lee. Si te pasó, agrega `. ~/.profile` (o `. ~/.bash_login`) al inicio de `~/.bash_profile`.
- `doctor`, `bootstrap` y `update` daban por buena una skill HB cuyo enlace estaba roto (por ejemplo, porque moviste el clon de agent-skills). Ahora lo avisan y dicen cómo arreglarlo.
- Una descarga se quedaba esperando para siempre si el servidor dejaba de responder. Ahora se corta a los 15 segundos sin conectar o a los 30 sin recibir casi nada, se intenta tres veces y el resumen dice qué pasó. Los clones de git por HTTPS también tienen límite (60 segundos).
- `bootstrap` y `update` podían cortarse sin resumen ni explicación: con el bloque de dev-setup incompleto en el archivo de arranque del shell, con un archivo de solo lectura o con un `claude` que no arranca. Ahora ese paso queda en "Falló", con lo que te toca hacer, y los demás siguen. Si algo falla sin estar previsto, o si cortas con Ctrl-C, igual se muestra lo que se alcanzó a hacer.
- `doctor` se cortaba a veces en la sección Android, sin decir nada, si tenías `JAVA_HOME` definido: era una carrera entre dos procesos al leer el `Brewfile`.

## [1.6.1] - 2026-12-29

### Fixed

- `doctor` avisaba con ⚠ cuando otro `ffmpeg` iba antes en el `PATH` que el de dev-setup y no tenía `drawtext` (por ejemplo, el de Homebrew). Era una falsa alarma, agregada en la 1.6.0: `hb-performance`, lo único que usa ese `ffmpeg`, no toma el del `PATH` a ciegas, sino el primero con `drawtext` y un codificador H.264 entre el del `PATH`, el de `~/.local/bin` y el `ffmpeg-full` de Homebrew. Se quitó la comprobación.

## [1.6.0] - 2026-12-28

### Added

- `dev-setup self-update`: pasa dev-setup a su última versión publicada, mostrando de cuál a cuál y con confirmación. Solo mueve un clon fijo en una versión y sin cambios locales, y nunca baja de versión; en una rama dice cómo actualizarla. `doctor`, `bootstrap` y `update` ya avisaban de la versión nueva: ahora el aviso apunta a este comando.
- `install.sh` sobre un clon que ya existe: si está fijo en una versión anterior a la del instalador y no tiene cambios locales, ofrece pasarlo a ella (antes corría la versión vieja sin decirlo). Un clon en una rama, con cambios o más nuevo se sigue usando tal como está.
- `doctor` dice qué JDK usa la terminal (la versión de `JAVA_HOME`) y, si no es el que propone dev-setup, qué línea del archivo de arranque lo define. También avisa si `JAVA_HOME` apunta a una carpeta que no existe, y si otro `ffmpeg` va antes en el `PATH` que el de dev-setup.
- Aviso si un grupo se activa a mano sin el grupo del que depende (por ejemplo, `--with kotlin-lsp --without claude`, que instala el servidor sin el plugin que lo usa).

### Changed

- Las preguntas de sí o no dicen con palabras qué hace Enter (`[s/n] (Enter = sí)`), en vez de `[S/n]` y `[s/N]`, que se leía como "hay que escribir esa letra".
- En la confirmación de un cambio en tus archivos, Enter ahora acepta, como en las demás preguntas: con Enter = no, el cambio se rechazaba por costumbre y, por ejemplo, el bloque del shell se quedaba sin aplicar. Si respondes `n`, "Lo que te toca" dice cómo aplicarlo después. Sin terminal sigue sin aplicarse nada, salvo con `--yes`.
- `bootstrap` y `update` ya no se detienen a mitad de camino: los cambios en tus archivos (`settings.json` de Claude Code, memoria de Android Studio y el bloque del shell) se proponen al final, juntos, cada uno con su diff y su confirmación.
- Homebrew corre con `HOMEBREW_NO_ASK`: ya no detiene la instalación para confirmar dependencias ni la confianza de un tap ajeno. Antes de instalar `kotlin-lsp`, dev-setup avisa que viene del tap de JetBrains y que Homebrew confía solo en esa fórmula.
- `bootstrap` y `update` ponen `~/.local/bin` en su `PATH` antes de correr los instaladores oficiales, para que no avisen que falta ni propongan editar el archivo de arranque del shell. Antes del primero, una línea aclara que no hay que seguir los pasos que sugieran (editar el `PATH`, `source`, abrir otra terminal).
- Menos ruido: guardar las elecciones en `local.env` ocupa una línea en pantalla (el detalle queda en el log) y el clon de agent-skills ya no muestra el progreso de git.
- Un JDK que ya existe se nombra por lo que es ("JDK 21 ya está instalado fuera de Homebrew"), no por la cask que no se instala.
- El README y `install.sh` aclaran que el clon de `~/Claude/dev-setup` es la instalación, no una copia para contribuir.

### Fixed

- Un JDK de otra versión pasaba por el JDK 21: con solo un JDK 17 instalado, `bootstrap` daba Temurin 21 por presente y no lo instalaba, y `doctor` lo marcaba como instalado. `java_home -v 21` devuelve otro JDK y termina bien cuando ninguno cumple; ahora se usa con `-F`, también en la línea de `JAVA_HOME` del bloque del shell (que exportaba ese otro JDK). `update` propondrá el cambio del bloque.
- Los tests de `ffmpeg` fallaban en una máquina con `ffmpeg` en `/usr/bin` (por ejemplo, en Linux): ahora lo ocultan del `PATH` de prueba.

## [1.5.0] - 2026-12-28

### Added

- Grupo `kotlin-lsp`, activado por defecto y que solo se pregunta con `claude`: instala con Homebrew (`JetBrains/utils/kotlin-lsp`) el servidor de lenguaje de JetBrains que necesita el plugin `kotlin-lsp` de Claude Code. Descarga unos 370 MB y ocupa unos 1,2 GB. Si `kotlin-lsp` ya está en el `PATH`, no lo reinstala.
- `doctor` revisa que el comando `kotlin-lsp` esté en el `PATH` cuando el plugin va a instalarse y, si falta, muestra cómo instalarlo. Con el grupo desactivado, avisa si el plugin quedó activo de una versión anterior y ofrece también desactivarlo (`claude plugin disable`).

### Changed

- El plugin `kotlin-lsp` de Claude Code se instala solo con el grupo `kotlin-lsp`: sin su servidor no funciona. Su comentario en `claude/plugins.txt` se corrige: el servidor sigue en alpha, pero ya soporta KMP; Android (AGP) es experimental.
- `ffmpeg` se instala solo si también está el grupo `skills`: lo usa únicamente la skill `hb-performance`. Un `ffmpeg` que ya instaló dev-setup no se toca.
- `repos.txt.example` propone clonar el repo privado en `~/Developer/android/apps/<repo-privado>` en vez de `~/Projects/<repo-privado>`.

### Fixed

- Un grupo que depende de otro (`emulator` de `android`, `kotlin-lsp` de `claude`) y no se eligió queda desactivado si ese otro lo está: `doctor` ya no lo muestra como activado y `update` no avisa que falta.

## [1.4.1] - 2026-11-20

### Changed

- `bootstrap` muestra las skills oficiales de Android en una línea por agente: cuántas ya estaban y cuáles instaló. `doctor` sigue mostrando cada una, y el log también.
- Las skills propias de agent-skills pasan a llamarse "skills HB". `doctor` lista cada una y avisa en qué carpeta le falta el enlace; `bootstrap` y `update` las muestran en una línea, con sus nombres. La lista sale del clon de agent-skills: una skill nueva aparece sola.
- La sección `testigo` muestra si está la skill `testigo-flows` en `~/.claude/skills` (copiada por `testigo setup` o como enlace), o que es opcional si falta.

### Fixed

- La descripción del grupo `android` (en `doctor`, en la pregunta de `bootstrap` y en `local.env.example`) no mencionaba `ffmpeg`.

## [1.4.0] - 2026-11-20

### Added

- `bootstrap` pregunta qué instalar la primera vez, con un valor por defecto para cada grupo. Nuevos grupos: `android`, `emulator`, `ide`, `github`, `skills` y `claude` (por defecto sí) y `dev-tools` (por defecto no). Siempre se instalan las Command Line Tools, Homebrew, `jq`, el comando `dev-setup` y el bloque del shell. Un `local.env` anterior sigue igual: los grupos nuevos usan su valor por defecto.
- ffmpeg: con el grupo `android`, `bootstrap` instala un build estático de `ffmpeg` en `~/.local/bin`, sin root ni Homebrew, para el video de evidencia de la skill `hb-performance`. La versión está fijada en `ffmpeg/builds.txt` y se verifica por SHA256 antes de instalar; después se comprueba que tenga el filtro `drawtext`. `update` lo actualiza solo si cambió la versión fijada. Uno instalado de otra forma se respeta y, si le falta `drawtext`, se avisa.
- `bootstrap` pregunta para qué agentes instalar las skills oficiales de Android y propone los que encuentra en la máquina (Claude Code, Copilot, Junie, Codex, Gemini, Cursor u OpenCode).
- `bootstrap` y `update` terminan con un resumen (instalado, actualizado, configurado, ya estaba, omitido, falló y cambiado por un instalador externo) y con los comandos para verificar lo instalado, como `android -V` o `claude --version`.
- Soporte para bash: con bash, el bloque va en `~/.bash_profile`.
- Si el instalador de Claude Code falla, `bootstrap` ofrece probar con Homebrew (`brew install --cask claude-code`).

### Changed

- Un instalador oficial que falla dice el motivo: sin conexión, o el código HTTP con el que el servidor rechazó la descarga (por ejemplo, una red de empresa que bloquea claude.ai).
- Homebrew corre un solo `brew update`, antes de la primera instalación y con su salida en el log, y sin limpieza ni consejos en cada comando. Si `brew install` falla, dev-setup avisa y sigue con lo demás.
- Sin Claude Code, `bootstrap` no toca `~/.claude/settings.json`.
- Menos ruido: `update` solo le pide a Homebrew actualizar lo que tiene versión nueva (sin avisos de "already installed") y muestra una línea por agente y por plugin. `bootstrap` también muestra una línea por agente al instalar las skills oficiales. El detalle de las skills oficiales, los plugins de Claude Code y el `install.sh` de agent-skills queda en el log; en pantalla, solo sus avisos.
- `shellcheck` y `bats-core` pasan al grupo `dev-tools`, desactivado por defecto: solo hacen falta para contribuir a dev-setup. Si ya los tienes, siguen instalados.
- `doctor` muestra cuántas skills propias están enlazadas en `~/.claude/skills` y en `~/.agents/skills`, que leen Copilot, Junie, Codex y Gemini en Android Studio.

### Fixed

- `emulator` faltaba en el `PATH` si `platform-tools` ya estaba: ahora cada carpeta se revisa por separado.
- `install.sh` ya no muestra el aviso "is not a commit!" de git al clonar una versión.

## [1.3.0] - 2026-11-06

### Added

- Perfetto: `bootstrap` instala `trace_processor` en `~/.local/bin`, sin root, para la skill `hb-performance`, y lo verifica con `trace_processor --version`. `update` lo actualiza si cambió el script oficial; `doctor` muestra su versión sin ejecutarlo. Uno instalado de otra forma se respeta.

## [1.2.0] - 2026-11-02

### Added

- `doctor`, `bootstrap` y `update` avisan cuando hay una versión nueva de dev-setup y muestran los comandos para pasar a ella. Solo si el clon está fijo en un tag, como lo deja `install.sh`; sin conexión no dicen nada.

## [1.1.1] - 2026-11-01

### Changed

- README: cómo pasar a una versión nueva de dev-setup, ya que `dev-setup update` actualiza las herramientas y no el propio dev-setup.

### Fixed

- Instaladores oficiales (Homebrew, Android CLI, testigo, Claude Code y nvm): una descarga fallida ya no pasa por instalación exitosa. Se descargan a un archivo antes de correrlos; si algo falla, dev-setup lo avisa, lo deja en "Lo que te toca" y, salvo con Homebrew, sigue con lo demás.

## [1.1.0] - 2026-11-01

### Added

- Android: `DEV_SETUP_ANDROID_SKILL_AGENTS` en `local.env` elige para qué agentes se instalan las skills oficiales (por defecto, `claude-code`). `android-studio` se omite con un aviso y un agente que el CLI no reconoce se salta sin detener `bootstrap` ni `update`.

### Changed

- Android: `bootstrap`, `update` y `doctor` revisan cada skill oficial por agente con `android skills list --agent`, en vez de buscarla en `~/.claude/skills`.
- Claude Code: `claude/plugins.txt` explica para qué está cada plugin y cuáles se quitaron, quedan para cuando hagan falta o se descartaron.
- README: aclara que dev-setup no gestiona lo que sincroniza la cuenta de claude.ai y cómo dejar de cargarlo en Claude Code.

## [1.0.0] - 2026-10-31

Primera versión publicada.

### Added

- CLI `dev-setup` para macOS (Apple silicon) con `doctor` (solo lectura), `bootstrap` y `update`, y las opciones `--dry-run`, `--yes`, `--with` y `--without`. Compatible con el Bash 3.2 del sistema.
- `install.sh`: instalación en una Mac nueva con un solo comando (`curl ... | bash`). Instala las Command Line Tools, clona dev-setup en el tag publicado y corre `bootstrap`.
- Base: Homebrew y las herramientas del `Brewfile` (gh, jq, shellcheck, bats-core, Temurin 21 y JetBrains Toolbox). Lo instalado fuera de Homebrew se detecta y se respeta.
- Android: Android CLI, paquetes del SDK de `android/sdk-packages.txt`, skills oficiales de `android/skills.txt` para Claude Code y memoria de Android Studio según la RAM.
- Agentes: Claude Code con los plugins y marketplaces de `claude/`, `~/.claude/settings.json` sin atribución de IA (fusionado, conserva lo existente), agent-skills y testigo con sus propios instaladores.
- Grupos opcionales guardados en `local.env`: `ai-local` (LM Studio), `terminal` (Warp y su plugin para Claude Code), `node` (nvm, Node.js LTS y pnpm) e `ios` (revisión de Xcode).
- `repos.txt`: clona los repos propios que faltan, sin pull y sin tocar carpetas que ya existen.
- Bloque administrado en `~/.zshrc` (`PATH`, Homebrew, `JAVA_HOME`, `ANDROID_HOME`, herramientas del SDK y nvm) que respeta lo ya definido.
- "Lo que te toca" al final de `bootstrap` y `update` con los pasos manuales pendientes, y estado de las sesiones en `doctor`.
- Cambios seguros: nunca desinstala, borra, usa `--force` ni `sudo`. En los archivos de configuración solo agrega lo que falta, con respaldo, diff y confirmación. Todo queda en `~/Library/Logs/dev-setup/`.
- Tests con bats-core y CI en Linux y en macOS con el Bash 3.2 del sistema.

[Unreleased]: https://github.com/Hacybeyker/dev-setup/compare/v1.7.1...HEAD
[1.7.1]: https://github.com/Hacybeyker/dev-setup/compare/v1.7.0...v1.7.1
[1.7.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.6.1...v1.7.0
[1.6.1]: https://github.com/Hacybeyker/dev-setup/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/Hacybeyker/dev-setup/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/Hacybeyker/dev-setup/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/Hacybeyker/dev-setup/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/Hacybeyker/dev-setup/releases/tag/v1.0.0
