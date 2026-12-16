# Plan de Implementación — Fase 13: Integración con MIeL Histórico (`mielhistorico.unlam.edu.ar`)

*Última actualización: 16 de diciembre de 2026*  
*Estado: ⏳ Planificado*

Este documento consolida el relevamiento técnico anonimizado de `https://mielhistorico.unlam.edu.ar/` y define la arquitectura, contratos HTTP, invariantes de seguridad y diseño de interfaz para incorporar **MIeL Histórico** dentro de **LibreMIeL** mediante un botón con selector de cuatrimestre en la barra lateral izquierda.

---

## 1. Relevamiento Técnico de `mielhistorico.unlam.edu.ar`

### 1.1 Índice público de cuatrimestres (`GET https://mielhistorico.unlam.edu.ar/`)
- La raíz `https://mielhistorico.unlam.edu.ar/` es **pública** (no solicita login ni emite sesión).
- Renderiza una página W3.CSS (`<title>MIeL Histórico</title>`) con bloques agrupados por encabezado `<h3>` y tarjetas clicables `<a href="https://mielhistorico.unlam.edu.ar/{TERM}/">`:
  - **Cursos regulares por año (grado y posgrado):** `<h3><b>Cursos regulares 2026</b> (grado y posgrado)</h3>`, `2025`, `2024`, `2023`, `2022`, `2021`, con enlaces por cuatrimestre (`1C2026`, `1C2025`, `2C2025`, `3C2025`, ..., `3C2021`) y etiqueta `<h5>Primer cuatrimestre</h5>`, `<h5>Segundo cuatrimestre</h5>`, `<h5>Tercer cuatrimestre</h5>`.
  - **Cursos de Ingreso anteriores:** `<h3>Cursos de Ingreso anteriores</h3>` con enlaces `INGRESO2026`, `INGRESO2025`, ..., `INGRESO2021`.
- **Decisión de diseño:** la lista de períodos disponibles **no debe hardcodearse**; LibreMIeL debe obtenerla dinámicamente parseando `GET https://mielhistorico.unlam.edu.ar/` y cachearla localmente (con TTL configurable, p. ej. 24 h) para tolerar caídas temporales o nuevos cuatrimestres archivados al cierre de cada ciclo lectivo.

### 1.2 Arquitectura por prefijo de ruta (`/{TERM}/`)
Cada período histórico funciona como una instancia completa de MIeL montada bajo el sub-path `/{TERM}/`:

| Operación | Endpoint en `mielhistorico.unlam.edu.ar` | Compatibilidad con `miel.unlam.edu.ar` |
| :--- | :--- | :--- |
| Pantalla de login | `GET /{TERM}/` (`<title>MIeL \| Histórico</title>`) | Idéntica (mismos inputs `usuario`, `clave`, `recordar`) |
| Autenticación AJAX | `POST /{TERM}/principal/event/login/` | Idéntica (`application/x-www-form-urlencoded`, `X-Requested-With: XMLHttpRequest`, JSON `{"estado": 0\|1\|2\|3}`) |
| Verificación de sesión | `GET /{TERM}/principal/event/isLogged/` | Idéntica |
| Keep-alive | `GET /{TERM}/principal/event/recargarSesion/` | Idéntica |
| Panel principal | `GET /{TERM}/principal/interno/` | Idéntica (`.materia-bloque[data-id]`, `.materia-titulo`, `.w3-small`, `.materia-herramientas`) |
| Detalle de curso (`⋮`) | `GET /{TERM}/principal/cursoDetalles/id/{id}` | Idéntica (`.w3-modal-content`, docentes `.w3-rest`) |
| Contenidos | `GET /{TERM}/contenido/archivos/comision/{id}` | Idéntica (`.desplegarModulo`, enlaces `descargarElemento`) |
| Portafolio | `GET /{TERM}/portafolio/practicas/comision/{id}` | Idéntica |
| Mensajería | `GET /{TERM}/mensajeria/entrada/comision/{id}` | Idéntica |
| Foros | `GET /{TERM}/forov2/temas/comision/{id}` | Idéntica en períodos recientes (`forov2`); contemplar degradación elegante si un cuatrimestre antiguo (p. ej. 2021) utilizara rutas heredadas `/foro/` |

### 1.3 Hallazgo crítico sobre cookies (`path=/`)
- Al visitar `GET https://mielhistorico.unlam.edu.ar/{TERM}/`, el servidor emite:
  - `Set-Cookie: PHPSESSID=...; path=/`
  - `Set-Cookie: SESSID=...; path=/`
- El atributo `path=/` significa que **todas las instancias históricas comparten el mismo dominio y path de cookies**. Si se reutilizara un único `CookieJar` sin limpieza al cambiar de `1C2026` a `2C2025`, la cookie de sesión de un cuatrimestre colisionaría con el siguiente.
- **Solución obligatoria:**
  1. Mantener un cliente HTTP y un `CookieJar` (en memoria, o aislado por `{TERM}`) completamente **separados** de la sesión principal de `miel.unlam.edu.ar`.
  2. Al cambiar de período histórico en el selector, usar la instancia de `CookieJar` propia de ese `{TERM}` (o limpiar cookies del host histórico antes de autenticar `/{TERM}/principal/event/login/`).

### 1.4 Hallazgo crítico sobre contraseñas históricas e invariante anti-bloqueo
- Cada snapshot histórico conserva el estado de la base de usuarios vigente al momento del archivado. Si un estudiante cambió su contraseña de MIeL después de un cuatrimestre antiguo, las credenciales actuales pueden funcionar en `1C2026` pero devolver `estado: 1` o `2` en un período anterior (ej. `2C2023`).
- **Regla estricta (Invariante #5 de `AGENTS.md`):**
  - El login automático contra un período histórico usa las credenciales de la sesión actual **una sola vez**.
  - Si responde `estado: 1`, `2` o `3`, **detener inmediatamente cualquier reintento** (para evitar bloqueos) y mostrar un diálogo dedicado preguntando si desea ingresar la contraseña que utilizaba en ese cuatrimestre (guardada solo en memoria durante esa consulta o de forma opcional separada, **nunca** sobrescribiendo las credenciales principales de `miel.unlam.edu.ar`).

---

## 2. Arquitectura Propuesta en LibreMIeL

### 2.1 Parametrización de `baseUrl` en red y parsers
Actualmente `kMielBaseUrl = 'https://miel.unlam.edu.ar'` está fijado en `DioMielClient`, `resolveMielUrl()` y algunos helpers de avatares/descargas.

1. **`MielHistoricalTerm` (`app/lib/core/models/miel_models.dart`):**
   - `termId` (`'1C2026'`, `'2C2025'`, `'INGRESO2025'`), `label` (`'1C 2026 — Primer cuatrimestre'`), `groupTitle` (`'Cursos regulares 2026'`), `baseUrl` (`'https://mielhistorico.unlam.edu.ar/1C2026'`), `isIngreso` (`bool`).
2. **Parser del índice (`app/lib/core/parsers/historico_index_parser.dart`):**
   - Función pura `List<MielHistoricalTerm> parseMielHistoricoIndexHtml(String rawHtml)` con tests unitarios y fixture anonimizado.
3. **Soporte de `baseUrl` configurable en `DioMielClient` y `resolveMielUrl`:**
   - Permitir instanciar `DioMielClient(baseUrl: term.baseUrl, cookieJar: isolatedJar)` sin romper el default (`kMielBaseUrl`).
   - Actualizar `resolveMielUrl(String? rawHref, {String baseUrl = kMielBaseUrl})` para que las rutas relativas de un cuatrimestre histórico (descargas, imágenes, avatares, `cursoDetalles`) se resuelvan siempre contra `https://mielhistorico.unlam.edu.ar/{TERM}`.
4. **Proveedores aislados (`historico_providers.dart`):**
   - `historicoTermsProvider`: descarga y cachea el catálogo de períodos de `https://mielhistorico.unlam.edu.ar/`.
   - `selectedHistoricoTermProvider`: período histórico actualmente consultado (`null` cuando se está en MIeL actual).
   - `historicoReaderProvider(String termId)`: instancia `MielInteractiveReader` en modo **solo lectura** (sin `MielWriter`) y `CookieJar` dedicado para ese `{TERM}`.
   - `historicoSubjectsProvider(String termId)`: obtiene y parsea `/{TERM}/principal/interno/` reutilizando `parseInternoHtml` sin escribir en la tabla `Subjects` de SQLite.

### 2.2 Aislamiento total respecto a `SyncEngine`, SQLite y Widgets
- **Cero impacto en la cursada actual:**
  - `SyncEngine` (Ciclo 1 y Ciclo 2), `WorkManager` (Android), notificaciones locales y App Widgets Android **jamás** consultan `mielhistorico.unlam.edu.ar`.
  - Las materias de cuatrimestres pasados **no se insertan** en la tabla `Subjects` (evitando contaminar `Materias activas`, alertas o `pruneSubjectsNotIn`).
  - El caché opcional de páginas históricas (si se habilita en SQLite `OfflinePageCache`) se guarda bajo claves prefijadas `historico:{termId}:...`, y se purga automáticamente en `clearAccountData()` / `logout()` (Invariante #11).

### 2.3 Modo estrictamente solo lectura
- Aunque los HTML archivados en `mielhistorico.unlam.edu.ar` puedan seguir mostrando enlaces legacy como `/redactar`, **LibreMIeL debe forzar `readOnly: true`** en todas las vistas cuando navega un período histórico:
  - **Contenidos:** lectura completa de carpetas, apertura directa de PDFs (visor nativo del SO) y descarga de apuntes.
  - **Mensajería:** lectura de bandejas (`Entrada`, `Salida`, `Favoritos`), lectura de mensajes y descarga/apertura de adjuntos; ocultar botones de *Nuevo mensaje*, *Responder*, *Reenviar* y mutaciones de estado.
  - **Foros (`forov2`):** lectura de temas, hilos, menciones, imágenes y adjuntos; ocultar formulario de respuesta/nuevo tema y *Me gusta*.
  - **Portafolio:** lectura de prácticas, consignas, entregas realizadas, devoluciones docentes, notas y certificados; ocultar formulario de nueva entrega.
  - **Respaldo offline (`BulkDownloadScreen`):** permitir respaldar materias del cuatrimestre histórico seleccionado hacia una subcarpeta dedicada (`Respaldos/Historico/{TERM}/...`) sin colisionar con la cursada vigente.

---

## 3. Diseño de Interfaz (UI/UX) en la Barra Lateral

### 3.1 Botón con selector de cuatrimestre en `_MielSidebar`
Dentro de la sección **Funcionalidades** (siempre visible en la barra lateral izquierda junto a *Ajustes*, *Notificaciones* y *Respaldo offline*):
- Agregar el acceso **MIeL Histórico** (`Icons.history_edu_outlined`) acompañado de un **selector de cuatrimestre** integrado:
  - Al tocarlo o desplegarlo, muestra los períodos disponibles agrupados por año (ej. `2026`, `2025`, `2024`, ..., `2021`) y `Cursos de Ingreso`, obtenidos dinámicamente del índice público.
  - Permite cambiar rápidamente entre cuatrimestres pasados o volver en un clic a **MIeL actual** (también accesible desde la casita superior).
  - En pantallas móviles (drawer), funciona de forma idéntica con un desplegable compacto o selector en hoja inferior.

### 3.2 Indicador visual de contexto histórico
Mientras el usuario navega un cuatrimestre de MIeL Histórico (`BrowserShellSection.historico` o estado de contexto histórico en `NavigationHistoryEntry`):
- Mostrar una barra/banner sutil bajo el encabezado verde con el período activo, etiqueta **`Solo lectura`** y un selector rápido de cuatrimestre + botón **`Volver a MIeL actual`**, evitando cualquier confusión entre una materia cursada en el pasado y una materia activa actual.
- Integrar el contexto histórico en `NavigationHistoryEntry` para que **Atrás / Adelante (`Mouse 4/5`, `Alt+←/→`, Android Back)** y **`F5` / `Ctrl+R`** funcionen con la misma fluidez que en el resto de la app.

---

## 4. Plan de Implementación por Pasos

1. **Modelos y parser del índice:** crear `MielHistoricalTerm` y `parseMielHistoricoIndexHtml` + tests unitarios con fixture anonimizado.
2. **Parametrización de red:** habilitar `baseUrl` configurable en `DioMielClient`, `resolveMielUrl` y descarga de archivos/avatares autenticados; verificar aislamiento de `CookieJar`.
3. **Capa de estado y sesión histórica:** crear `historico_providers.dart` con manejo de `estado != 0` (diálogo de clave histórica sin reintentos automáticos ni modificación de credenciales principales) y limpieza en `logout()`.
4. **Modo `readOnly` en lectores nativos:** agregar `bool readOnly = false` en `ContenidosView`, `MensajeriaView`, `ForoView`, `PortafolioView` y `MielHomeView` (ocultando acciones de escritura y alertas/muting cuando `readOnly == true`).
5. **UI en barra lateral y navegación:** agregar botón **MIeL Histórico** con selector de cuatrimestre en `_MielSidebar`, banner de contexto histórico en `HomeShell` y soporte en `NavigationHistoryEntry`.
6. **Integración con Respaldo offline y PDFs:** permitir descargar apuntes, abrir PDFs y ejecutar respaldos masivos de materias históricas en `Respaldos/Historico/{TERM}/`.
7. **Verificación y tests:** tests unitarios de parser/aislamiento de cookies/anti-bloqueo y widget tests del selector en barra lateral y modo solo lectura.
