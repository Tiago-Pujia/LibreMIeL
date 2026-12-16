# Guía de Contribución — LibreMIeL

¡Gracias por tu interés en mejorar **LibreMIeL**!  
Este proyecto es gratuito, independiente y de código abierto bajo licencia [GPL-3.0](../LICENSE). Toda ayuda es bienvenida: desde reportar si MIeL cambió alguna pantalla hasta sumar nuevas funciones o corregir errores.

---

## 1. Antes de empezar (Humanos y Agentes de IA)

Si vas a modificar parsers, lógica de red o sincronización, **lee primero la documentación técnica en [`docs/README.md`](README.md)** y la guía de reglas en [`AGENTS.md`](AGENTS.md).

### Reglas inviolables del proyecto
1. **Privacidad primero (*local-first*):** Nunca envíes credenciales, DNIs, cookies (`PHPSESSID`, `SESSID`) ni datos de estudiantes a servidores de terceros.
2. **No romper el estado de lectura en MIeL web:**
   - No hagas polling ciego a `/contenido/archivos/comision/{id}` (el `GET` borra el badge de novedades y la marca amarilla en el servidor).
   - No abras `/mensajeria/verEntrada/...` durante la sincronización en segundo plano (marca el mensaje como leído).
   - En foros, consultá primero `/forov2/temas/comision/{id}` y respetá el modo configurado por el usuario.
3. **Respeto a los servidores de la UNLaM:** Usá peticiones secuenciales o concurrencia mínima, respetá los intervalos prudentes y frená reintentos automáticos si el login devuelve `estado` distinto de `0`.
4. **Propiedad intelectual:** No copies ni redistribuyas hojas de estilo, scripts, imágenes ni logotipos propietarios de MIeL/UNLaM.
5. **Cero datos personales en el repositorio:** Nunca subas archivos `.env`, capturas HTML sin anonimizar, capturas de pantalla con DNIs/nombres reales ni archivos de firma (`.jks`, `.keystore`, `key.properties`).

---

## 2. Cómo reportar si MIeL cambió una pantalla (Anonimizar HTML)

Como MIeL renderiza HTML del lado del servidor, una actualización de la plataforma puede cambiar clases CSS o tablas y romper un parser.  
Si encontrás un error de lectura en alguna materia, **podés ayudarnos enviando el HTML anonimizado** de esa pantalla para que actualicemos el parser y agreguemos un test.

### Paso a paso seguro

1. Abrí la página con el problema en tu navegador (por ejemplo, `Contenidos`, `Portafolio`, `Mensajería` o `Foro`).
2. Guardá la página como **Página web, solo HTML** (`Ctrl + S` → *"Página web, solo HTML"*).
3. Ejecutá el script anonimizador incluido en este repositorio (requiere solo **Python 3**, sin dependencias externas):

   ```bash
   python3 scripts/anonymize_html.py ruta/a/pagina_guardada.html -o fixture_anonimizado.html
   ```

   También podés verificar un archivo ya anonimizado o pasarle tus propios nombres/DNIs adicionales a ocultar:

   ```bash
   python3 scripts/anonymize_html.py entrada.html -o salida.html --extra "MI APELLIDO" "MI NOMBRE"
   ```

4. **Revisá manualmente `fixture_anonimizado.html`** con un editor de texto antes de compartirlo en un Issue o Pull Request:
   - Confirmá que no aparezca tu DNI, tu nombre, nombres de compañeros/docentes, correos electrónicos, teléfonos ni el contenido privado de mensajes o entregas.
   - El script conserva todas las etiquetas HTML, clases CSS y atributos `data-*` que necesitan los parsers.

---

## 3. Preparar el entorno de desarrollo (Flutter)

### Requisitos generales
- **Flutter SDK** (canal `stable`).  
  > En Linux se recomienda instalar Flutter desde el **tarball oficial** (y no desde Snap) para evitar problemas de enlace con `libsecret`.
- **Git** y **Python 3** (para scripts auxiliares).

### Dependencias nativas por plataforma

- **Linux (Debian / Ubuntu):**
  ```bash
  sudo apt-get update
  sudo apt-get install -y clang cmake ninja-build pkg-config \
    libgtk-3-dev libsecret-1-dev libjsoncpp-dev libayatana-appindicator3-dev libsqlite3-dev
  ```
- **Linux (Fedora / Red Hat):**
  ```bash
  sudo dnf install -y clang cmake ninja-build pkgconf-pkg-config \
    gtk3-devel libsecret-devel jsoncpp-devel libayatana-appindicator-gtk3-devel sqlite-devel
  ```
- **Linux (Arch Linux):**
  ```bash
  sudo pacman -S --needed clang cmake ninja pkgconf gtk3 libsecret jsoncpp libayatana-appindicator sqlite
  ```
- **Windows:** Visual Studio (carga *"Desarrollo para el escritorio con C++"*).
- **macOS:** Xcode + CocoaPods.
- **Android:** Android SDK (`cmdline-tools` / Android Studio) + OpenJDK 17.

### Comandos básicos del proyecto

El proyecto Flutter completo (código fuente, tests y plataformas `android/`, `linux/`, `windows/`, `macos/`) vive dentro de la subcarpeta [`app/`](../app).

```bash
# Entrar al directorio de la app Flutter
cd app

# 1. Instalar dependencias Dart/Flutter
flutter pub get

# 2. Generar código de base de datos local (Drift) si modificaste tablas
dart run build_runner build

# 3. Verificar formato y análisis estático
dart format --output=none --set-exit-if-changed lib test
flutter analyze

# 4. Ejecutar pruebas unitarias
flutter test

# 5. Ejecutar en escritorio Linux limitando trabajos paralelos de C++ (recomendado en equipos <= 16 GB RAM)
CMAKE_BUILD_PARALLEL_LEVEL=4 flutter run -d linux

# 6. Desde la raíz del repo: probar el script anonimizador
python3 -m unittest discover -s scripts -v
```

### Emulador Android (AVD) para Pruebas Locales y Asistidas por IA

El entorno cuenta con un dispositivo virtual oficial de Android configurado y acelerado por hardware (**KVM** en Linux):
- **Nombre del AVD:** `LibreMIeL_Pixel`
- **Perfil de dispositivo:** Google Pixel (pantalla 1080x2400)
- **Imagen del sistema:** Android 15 (API 35), arquitectura `x86_64` con Google APIs.

#### Comandos útiles para operar el emulador:

```bash
# Agregar Flutter y Android SDK al PATH si no están cargados en tu shell
export PATH="$HOME/development/flutter/bin:$HOME/Android/Sdk/emulator:$HOME/Android/Sdk/platform-tools:$PATH"

# Listar emuladores disponibles
flutter emulators

# Iniciar el emulador en Linux / Wayland (KDE Plasma, CachyOS, etc.)
# Nota: el binario Qt5 del emulador no incluye plugin nativo de Wayland;
# forzar XWayland con QT_QPA_PLATFORM=xcb evita cierres silenciosos al arrancar.
QT_QPA_PLATFORM=xcb ~/Android/Sdk/emulator/emulator -avd LibreMIeL_Pixel -gpu host &

# Verificar que el emulador ya esté conectado (debe figurar como "emulator-5554 device")
adb wait-for-device && adb devices

# Ejecutar LibreMIeL en el emulador con Hot Reload (usar JDK 21 si el sistema tiene JDK 27+)
cd app
export JAVA_HOME="/usr/lib/jvm/java-21-openjdk"
export PATH="$JAVA_HOME/bin:$HOME/development/flutter/bin:$PATH"
flutter run -d emulator-5554

# Compilar APK release para celulares físicos ARM (arm64-v8a y armeabi-v7a)
flutter build apk --release --target-platform android-arm64,android-arm

# Capturar una imagen de la pantalla actual (inspección visual automatizada):
~/Android/Sdk/platform-tools/adb exec-out screencap -p > /tmp/screenshot.png

# Instalar y abrir un APK compilado directamente:
~/Android/Sdk/platform-tools/adb install -r app/build/app/outputs/flutter-apk/app-release.apk
~/Android/Sdk/platform-tools/adb shell am start -n io.github.tiago_pujia.libremiel/.MainActivity
```

> **Tip:** si compilás el APK únicamente con `--target-platform android-arm64,android-arm` (celulares físicos), no lo instales sobre el emulador `x86_64`; para el emulador usá `flutter run -d emulator-5554` (o agregá `--release` para probarlo compilado).

---

## 4. Arquitectura del Código

El proyecto está organizado en capas independientes para facilitar contribuciones:

- `app/lib/core/network/`: Cliente HTTP (`MielApiClient` para sincronización segura y `MielInteractiveReader` para lectura/descarga interactiva), manejo de cookies (`PHPSESSID` + `SESSID`), sesión y reintentos.
- `app/lib/core/parsers/`: Funciones **puras** (`String html -> Modelo`) separadas por módulo de MIeL. Siempre deben incluir tests en `app/test/parsers/` con fixtures anonimizados en `app/test/fixtures/`.
- `app/lib/core/storage/`: Base de datos SQLite local (`Drift`) para snapshots, historial de notificaciones, aislamiento de cuenta y preferencias.
- `app/lib/core/sync/`: Motor de sincronización en dos ciclos (`SyncEngine`).
- `app/lib/core/theme/`: Sistema visual fiel a MIeL (claro/oscuro) e identidad LibreMIeL.
- `app/lib/platform/`: Integraciones nativas (almacén seguro de credenciales, notificaciones locales, descargas autenticadas, bandeja de escritorio, inicio automático del sistema, worker de Android).
- `app/lib/features/`: Pantallas de la interfaz (Login, Materias activas, Novedades, Ajustes y lectores nativos de Fase 2 para Contenidos, Portafolio, Mensajería, Foros y módulos secundarios).
- `packaging/` y `.github/workflows/`: Empaquetado para Windows, macOS, Linux (AppImage, `.deb`, `.rpm`, Arch `.pkg.tar.zst`, portable `.tar.gz`) y Android (`.apk`).

---

## 5. Flujo de Ramas (`DEV` / `main`), Pull Requests y Commits

Para el flujo completo de desarrollo en la rama **`DEV`**, el protocolo de verificación pre-producción (local + simulacro multiplataforma con `gh workflow run release.yml --ref DEV`) y el pase a **`main`**, consultá **[`docs/GIT_WORKFLOW.md`](GIT_WORKFLOW.md)**.

1. Trabajá sobre la rama `DEV` (o creá tu rama temporal desde `DEV`):
   ```bash
   git checkout DEV
   ```
2. Usá mensajes de commit claros siguiendo **Conventional Commits**:
   - `feat:` nueva funcionalidad
   - `fix:` corrección de error
   - `docs:` cambios en documentación
   - `test:` nuevos tests o fixtures anonimizados
   - `refactor:` reestructuración sin cambio de comportamiento
   - `chore:` / `ci:` tareas de mantenimiento, CI o empaquetado
3. Verificá que `dart format`, `flutter analyze` y `flutter test` pasen sin errores antes de subir cambios o integrar a `main`.
