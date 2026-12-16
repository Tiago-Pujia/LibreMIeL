# LibreMIeL

Alternativa **gratuita, libre y open source** para usar **MIeL** desde tus dispositivos, creada por y para estudiantes.

> **Aviso:** LibreMIeL es un proyecto independiente de la comunidad. No es una aplicación oficial ni está afiliado a la Universidad Nacional de La Matanza.

---

## 🎯 Objetivo

Mejorar la experiencia diaria de cursada incorporando funciones útiles que hoy faltan en la plataforma oficial, manteniendo una interfaz ágil y fiel a MIeL.

**Funcionalidades principales:**

- **Notificaciones y widgets:** enterate al instante de nuevos archivos, entregas, mensajes, foros o evaluaciones, y accedé directo a cada materia desde las notificaciones o desde el widget de pantalla de inicio en Android.
- **MIeL Histórico integrado:** detectá automáticamente los cuatrimestres e ingresos que cursaste (agrupados en cajitas por año), revisá contenidos, mensajes, portafolios y foros en modo solo lectura con sesiones y cookies aisladas por período, y respaldá apuntes de años anteriores sin salir de la aplicación.
- **Sincronización no invasiva:** revisa novedades en segundo plano sin borrar tus carteles rojos en la web oficial de MIeL, con filtro opcional en foros para recibir alertas solo cuando te mencionan o responden.
- **Modo sin conexión ante caídas:** activado de forma predeterminada para seguir consultando materias, contenidos, mensajes, foros y entregas visitadas incluso si te quedás sin internet o si el servidor de MIeL está caído.
- **Experiencia fiel a MIeL, mensajería y apertura rápida de archivos:** interfaz nativa en modo claro y oscuro para leer y responder mensajes, seleccionar con un clic a **todos los alumnos (sin docentes)** al redactar, abrir PDFs y consignas directamente con el visor nativo del sistema o guardarlos en `Descargas/LibreMIeL`, subir entregas de Portafolio, revisar asistencias y participar en foros.
- **Respaldo completo de materias:** descargá foros enteros (Markdown, JSON y HTML offline) y todo el material de tus materias actuales o históricos ordenado por carpetas con un solo clic.
- **Sesión siempre activa:** iniciá sesión una sola vez con reconexión automática y protección anti-bloqueo, cerrando tu cuenta únicamente cuando vos lo decidas.
- **Actualizaciones desde la app:** mantené LibreMIeL al día con avisos de nuevas versiones, verificación SHA-256 obligatoria y actualización directa desde la aplicación.

**Próximamente:**

- **Asistente de estudio con IA** (*local-first* o con tu propia clave) para resumir apuntes, consultar dudas sobre el material de la cátedra y organizar el estudio.
- **Soporte para iPhone y iPad (iOS/iPadOS)** para llevar la misma experiencia local y privada al ecosistema móvil de Apple.

---

## 🖼️ Vista Previa

### Inicio de sesión
![Pantalla de inicio de sesión de LibreMIeL](docs/screenshots/login.png)

### Panel principal — Materias activas y MIeL Histórico
![Panel principal de materias activas en LibreMIeL con acceso a MIeL Histórico](docs/screenshots/materias-activas.png)

---

## 💻 Sistemas Compatibles y Descargas

🌐 **Sitio web y centro de descargas:** **[tiago-pujia.github.io/LibreMIeL](https://tiago-pujia.github.io/LibreMIeL/)** *(o desde [GitHub Releases](https://github.com/Tiago-Pujia/LibreMIeL/releases))*

| Sistema Operativo                                                    | Arquitecturas                                                        | Formatos disponibles                                              |
| -------------------------------------------------------------------- | -------------------------------------------------------------------- | ----------------------------------------------------------------- |
| **Windows** (10 / 11)                                                | `x86_64` (64 bits)                                                   | Instalador (`.exe`) y portable (`.zip`)                           |
| **macOS**                                                            | Universal (`Intel x86_64` + `Apple Silicon ARM64`)                   | Instalador (`.dmg`) y portable (`.zip`)                           |
| **Linux** (Debian/Ubuntu, Fedora/Red Hat, Arch/CachyOS y derivadas)  | `x86_64` (`amd64`) y `ARM64` (`aarch64`)                             | `AppImage`, `.deb`, `.rpm`, `.pkg.tar.zst` y portable (`.tar.gz`) |
| **Android**                                                          | Universal, `ARM64` (`arm64-v8a`), `ARMv7` (`armeabi-v7a`) y `x86_64` | Instalador `.apk`                                                 |

> [!TIP]
> **Notificaciones fiables en segundo plano en Android (Samsung One UI, Xiaomi MIUI/HyperOS, Motorola):**  
> Para que las notificaciones sigan llegando de forma puntual con la pantalla apagada o la app cerrada, configurá en tu dispositivo:  
> **Ajustes > Aplicaciones > LibreMIeL > Batería > Seleccionar "Sin restricciones"** *(Unrestricted)*.

---

## 📖 Documentación

Toda la documentación técnica, funcional y operativa del proyecto se encuentra centralizada y organizada en la carpeta `docs/`.

👉 **Accedé al índice y mapa de navegación completo en:** **[docs/README.md](docs/README.md)**
