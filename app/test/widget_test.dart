import 'dart:ui';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/app/app_providers.dart';
import 'package:libremiel/core/models/miel_models.dart';
import 'package:libremiel/core/storage/app_database.dart';
import 'package:libremiel/core/theme/libremiel_brand.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/auth/login_screen.dart';
import 'package:libremiel/features/home/home_shell.dart';
import 'package:libremiel/features/modules/module_providers.dart';
import 'package:material_ui/material_ui.dart';

class _TestSessionController extends AppSessionController {
  _TestSessionController(this._initial);

  final AppSessionState _initial;

  @override
  AppSessionState build() => _initial;

  @override
  Future<void> toggleThemeMode(Brightness currentBrightness) async {
    state = state.copyWith(
      themeMode: currentBrightness == Brightness.dark
          ? ThemeMode.light
          : ThemeMode.dark,
    );
  }

  @override
  Future<void> updateLaunchAtStartup(bool enabled) async {
    state = state.copyWith(launchAtStartup: enabled);
  }
}

void main() {
  testWidgets(
    'LoginScreen replica estética MIeL con fondo animado y aviso de privacidad local',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildMielLightTheme(),
            home: const LoginScreen(),
          ),
        ),
      );

      // Avanzar la animación del fondo sin errores
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('LibreMIeL'), findsOneWidget);
      expect(find.text('Usuario:'), findsOneWidget);
      expect(find.text('Contraseña:'), findsOneWidget);
      expect(find.text('Olvidé mi contraseña'), findsOneWidget);
      expect(find.text('Sesión permanente activa.'), findsOneWidget);
      expect(find.text('Ingresar'), findsOneWidget);
      expect(find.textContaining('miel.unlam.edu.ar'), findsWidgets);
    },
  );

  testWidgets(
    'HomeShell aplica estructura personalizada (sidebar, sin Sincronizar arriba, campana + ⋮ MIeL, organizar vertical, autostart y borrador Fase 2)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertSubjectFromInterno(
        const MielSubjectBadgeSummary(
          idComision: '117967',
          name: 'Fundamentos de Sistemas Embebidos',
          subjectCode: '3631',
          commissionCode: '01-1300',
          roleLabel: 'Alumno/a',
          isHidden: false,
          contenidosBadge: 2,
          mensajesBadge: 1,
          foroBadge: 0,
          hasContenidos: true,
          hasPortafolio: true,
          hasMensajeria: true,
          hasForo: true,
          hasChat: true,
          hasEvaluacion: true,
        ),
        DateTime(2026, 11, 20),
      );

      await db.replaceTeachersForSubject('117967', const [
        CourseTeacher(
          name: 'DOCENTE, UNO',
          normalizedName: 'docente, uno',
          role: 'Tutor/a',
        ),
      ], DateTime(2026, 11, 20));

      await db.insertNotificationIfNew(
        DetectedNotification(
          dedupeKey: 'test:1',
          idComision: '117967',
          subjectName: 'Fundamentos de Sistemas Embebidos',
          module: MielModuleType.contenidos,
          title: 'Nuevo archivo en Contenidos',
          body: 'Se publicó Guía TP 2',
          targetUrl:
              'https://miel.unlam.edu.ar/contenido/archivos/comision/117967',
          detectedAt: DateTime(2026, 11, 20, 14, 30),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            courseDetailsProvider('117967').overrideWith(
              (ref) async => const CourseDetails(
                idComision: '117967',
                term: '2C 2026',
                modality: 'Presencial',
                classroom: 'Lab 2',
                teachers: [
                  CourseTeacher(
                    name: 'DOCENTE, UNO',
                    normalizedName: 'docente, uno',
                    role: 'Tutor/a',
                  ),
                ],
              ),
            ),
            contenidosPageProvider('117967').overrideWith(
              (ref) async => const ContentPageData(
                idComision: '117967',
                sections: [],
                allItems: [],
              ),
            ),
            appSessionProvider.overrideWith(
              () => _TestSessionController(
                const AppSessionState(
                  isChecking: false,
                  isAuthenticated: true,
                  studentName: 'ESTUDIANTE, DEMO',
                  autostartSupported: true,
                ),
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final session = ref.watch(appSessionProvider);
              return MaterialApp(
                themeMode: session.themeMode,
                theme: buildMielLightTheme(),
                darkTheme: buildMielDarkTheme(),
                home: const HomeShell(),
              );
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Barra superior: Mi perfil · Cerrar sesión; sin botones redundantes de Sincronizar ni Configuración arriba a la derecha
      expect(find.text('Mi perfil'), findsOneWidget);
      expect(find.text('Sincronizar'), findsNothing);
      expect(find.byTooltip('Sincronizar ahora'), findsNothing);
      expect(find.byTooltip('Ajustes y perfil'), findsNothing);
      expect(find.byIcon(Icons.brightness_4), findsOneWidget);

      // Barra lateral sin "Materias Activas" (la casita del breadcrumb cumple esa función):
      // Funcionalidades (Ajustes, Notificaciones, Respaldo offline), Abrir MIeL web, Sitio web, Repositorio GitHub, Reportar Bug
      expect(find.text('Utilidades'), findsNothing);
      expect(find.text('Materias Activas'), findsNothing);
      expect(find.text('Funcionalidades'), findsOneWidget);
      expect(find.text('Ajustes'), findsOneWidget);
      expect(find.text('Notificaciones'), findsOneWidget);
      expect(find.text('Abrir MIeL web'), findsOneWidget);
      expect(find.text('Sitio web'), findsOneWidget);
      expect(find.text('Repositorio GitHub'), findsOneWidget);
      expect(find.text('Reportar Bug'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Abrir MIeL web')).dy,
        lessThan(tester.getTopLeft(find.text('Sitio web')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Sitio web')).dy,
        lessThan(tester.getTopLeft(find.text('Repositorio GitHub')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Repositorio GitHub')).dy,
        lessThan(tester.getTopLeft(find.text('Reportar Bug')).dy),
      );

      // Verificar que los 4 enlaces de la barra lateral reciben hover de puntero mouse
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      for (final label in [
        'Abrir MIeL web',
        'Sitio web',
        'Repositorio GitHub',
        'Reportar Bug',
      ]) {
        await gesture.moveTo(tester.getCenter(find.text(label)));
        await tester.pumpAndSettle();
      }

      expect(find.text('Calendario'), findsNothing);
      expect(find.text('Biblioteca BiDi'), findsNothing);

      // Tarjeta sin botón Chat, con campana al lado de los 3 puntitos y columna de título ampliada en escritorio
      final subjectTitleFinder = find.text('Fundamentos de Sistemas Embebidos');
      expect(subjectTitleFinder, findsOneWidget);
      expect(
        tester.getSize(subjectTitleFinder).width,
        greaterThanOrEqualTo(280),
      );
      expect(find.text('Chat'), findsNothing);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);

      // Los 3 puntitos (⋮) abren el detalle oficial de MIeL (cursoDetalles)
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Código de curso:'), findsOneWidget);
      expect(find.text('Comisión:'), findsOneWidget);
      expect(find.text('Docentes asignados:'), findsOneWidget);
      expect(find.text('DOCENTE, UNO'), findsOneWidget);
      expect(find.text('Tutor/a'), findsWidgets);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // La campana al lado de los 3 puntitos abre la configuración de notificaciones de la materia
      await tester.tap(find.byTooltip('Notificaciones de esta materia'));
      await tester.pumpAndSettle();
      expect(find.text('Notificaciones de esta materia'), findsOneWidget);
      expect(find.text('Recibir alertas de esta materia'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      // Organizar materias mantiene el texto "Organizar materias" y muestra drag_handle + close en vertical
      await tester.tap(find.text('Organizar materias'));
      await tester.pumpAndSettle();
      expect(find.text('Organizar materias'), findsOneWidget);
      expect(find.byIcon(Icons.drag_handle), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);

      // Ocultar materia, ver materias ocultas junto al botón y restaurarla
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Ver materias ocultas'), findsOneWidget);

      await tester.tap(find.text('Ver materias ocultas'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.visibility));
      await tester.pumpAndSettle();

      // Salir de modo organizar con el mismo botón "Organizar materias"
      await tester.tap(find.text('Organizar materias'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.more_vert), findsOneWidget);

      // Abrir vista nativa Fase 2 (Contenidos)
      await tester.tap(find.text('Contenidos'));
      await tester.pumpAndSettle();
      expect(find.text('Archivos'), findsWidgets);
      expect(find.text('Tipo de archivo:'), findsOneWidget);
      expect(find.text('Palabra clave:'), findsOneWidget);

      // Abrir Notificaciones desde Funcionalidades en el sidebar
      await tester.tap(find.byIcon(Icons.home).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notificaciones'));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo archivo en Contenidos'), findsOneWidget);

      // Abrir Ajustes desde Funcionalidades en el sidebar y verificar estructura ordenada,
      // sin sección de Sincronización ni Apariencia, y con Modo sin conexión habilitado por defecto
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      expect(find.text('Apariencia'), findsNothing);
      expect(find.text('Sincronización'), findsNothing);
      expect(find.text('Frecuencia de comprobación (Ciclo 1)'), findsNothing);
      expect(find.text('Monitorear Evaluaciones abiertas'), findsNothing);
      expect(find.text('Navegación y lectura'), findsOneWidget);
      expect(find.text('Notificaciones en foros'), findsOneWidget);
      expect(find.text('Modo sin conexión y almacenamiento'), findsOneWidget);
      expect(find.text('Sistema y actualizaciones'), findsOneWidget);
      expect(find.text('Cuenta y sesión'), findsOneWidget);
      expect(
        find.text('Ejecutar LibreMIeL al iniciar el sistema'),
        findsOneWidget,
      );
      // Modo sin conexión activado por defecto muestra las opciones de almacenamiento
      expect(find.text('Límite de almacenamiento del caché'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Navegación y lectura')).dy,
        lessThan(tester.getTopLeft(find.text('Notificaciones en foros')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Notificaciones en foros')).dy,
        lessThan(
          tester.getTopLeft(find.text('Modo sin conexión y almacenamiento')).dy,
        ),
      );
      expect(
        tester.getTopLeft(find.text('Modo sin conexión y almacenamiento')).dy,
        lessThan(tester.getTopLeft(find.text('Sistema y actualizaciones')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Sistema y actualizaciones')).dy,
        lessThan(tester.getTopLeft(find.text('Cuenta y sesión')).dy),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'HomeShell se renderiza sin desbordes en viewport móvil (390×844) con botón de usuario',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertSubjectFromInterno(
        const MielSubjectBadgeSummary(
          idComision: '117968',
          name: 'Análisis Matemático I',
          subjectCode: '3622',
          commissionCode: '12-6300',
          roleLabel: 'Alumno/a',
          isHidden: false,
          hasContenidos: true,
          hasAutoguia: true,
          hasPortafolio: true,
          hasMensajeria: true,
          hasForo: true,
          hasChat: true,
          hasEvaluacion: true,
        ),
        DateTime(2026, 11, 20),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            appSessionProvider.overrideWith(
              () => _TestSessionController(
                const AppSessionState(
                  isChecking: false,
                  isAuthenticated: true,
                  studentName: 'ESTUDIANTE, DEMO',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: buildMielDarkTheme(),
            home: const HomeShell(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Materias activas'), findsOneWidget);
      expect(find.text('Análisis Matemático I'), findsOneWidget);
      expect(find.text('Chat'), findsNothing);
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'HomeShell renderiza barra de novedades estética en móvil y respeta SafeArea inferior (barra de 3 botones)',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      // Simular barra de navegación de 3 botones de 48dp (144px físicos)
      tester.view.padding = const FakeViewPadding(bottom: 144);
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertSubjectFromInterno(
        const MielSubjectBadgeSummary(
          idComision: '117968',
          name: 'Análisis Matemático I',
          subjectCode: '3622',
          commissionCode: '12-6300',
          roleLabel: 'Alumno/a',
          isHidden: false,
          hasContenidos: true,
          hasAutoguia: false,
          hasPortafolio: false,
          hasMensajeria: false,
          hasForo: false,
          hasChat: false,
          hasEvaluacion: false,
        ),
        DateTime(2026, 11, 20),
      );

      await db.insertNotificationIfNew(
        DetectedNotification(
          dedupeKey: 'notif:1',
          idComision: '117968',
          subjectName: 'Análisis Matemático I',
          module: MielModuleType.contenidos,
          title: 'Nueva actividad',
          body: 'Se subió la guía 1',
          targetUrl: 'https://miel.unlam.edu.ar',
          detectedAt: DateTime(2026, 11, 20),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            appSessionProvider.overrideWith(
              () => _TestSessionController(
                const AppSessionState(
                  isChecking: false,
                  isAuthenticated: true,
                  studentName: 'ESTUDIANTE, DEMO',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: buildMielDarkTheme(),
            home: const HomeShell(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Barra de novedades estilizada en móvil (un solo renglón, icono badge, texto, Limpiar y chevron)
      expect(find.text('Tenés 1 actividad nueva'), findsOneWidget);
      expect(find.text('Limpiar'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_active), findsWidgets);
      expect(find.byIcon(Icons.chevron_right), findsWidgets);
      expect(
        find.text('Ver notificaciones'),
        findsNothing,
      ); // En móvil no sobrecarga con texto redundante

      // 2. Encuadre SafeArea inferior:
      // El contenido scrollable / body de HomeShell no invade los 48dp inferiores (844 - 48 = 796dp)
      final scrollableFinder = find.byType(SingleChildScrollView);
      expect(scrollableFinder, findsOneWidget);
      final scrollableBottom = tester.getBottomLeft(scrollableFinder).dy;
      expect(scrollableBottom, lessThanOrEqualTo(844 - 48));

      // 3. Tocar "Limpiar" limpia la notificación y el aviso desaparece
      await tester.tap(find.text('Limpiar'));
      await tester.pumpAndSettle();
      expect(find.text('Tenés 1 actividad nueva'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'HomeShell en móvil angosto (360×800) dentro de un módulo separa breadcrumbs sin desbordar botones',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.upsertSubjectFromInterno(
        const MielSubjectBadgeSummary(
          idComision: '117968',
          name: 'Gestión Aplicada al Desarrollo de Software',
          subjectCode: '3655',
          commissionCode: '01-2900',
          roleLabel: 'Alumno/a',
          isHidden: false,
          hasContenidos: true,
          hasAutoguia: false,
          hasPortafolio: true,
          hasMensajeria: true,
          hasForo: true,
          hasChat: false,
          hasEvaluacion: false,
        ),
        DateTime(2026, 12, 16),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            contenidosPageProvider.overrideWith(
              (ref, id) async => ContentPageData(
                idComision: id,
                sections: const [],
                allItems: const [],
              ),
            ),
            appSessionProvider.overrideWith(
              () => _TestSessionController(
                const AppSessionState(
                  isChecking: false,
                  isAuthenticated: true,
                  showBrowserNavControls: true,
                  studentName: 'ESTUDIANTE, DEMO',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: buildMielDarkTheme(),
            home: const HomeShell(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Abrir el módulo Contenidos de la materia con nombre largo.
      await tester.tap(find.text('Contenidos').first);
      await tester.pumpAndSettle();

      // Los breadcrumbs de materia y herramienta deben quedar completamente dentro del ancho (360px).
      final subjectCrumb = find.text(
        'Gestión Aplicada al Desarrollo de Software (01-2900)',
      );
      final toolCrumb = find.text('Contenidos');
      expect(subjectCrumb, findsOneWidget);
      expect(toolCrumb, findsOneWidget);
      expect(tester.getTopRight(toolCrumb).dx, lessThanOrEqualTo(360.0));

      // Y la sub-barra de breadcrumbs debe estar debajo de los botones de navegación,
      // manteniendo visibles los botones de tema, perfil y cerrar sesión dentro de 360px.
      final homeIcon = find.byIcon(Icons.home);
      final logoutIcon = find.byIcon(Icons.logout);
      expect(homeIcon, findsOneWidget);
      expect(logoutIcon, findsOneWidget);
      expect(tester.getTopRight(logoutIcon).dx, lessThanOrEqualTo(360.0));
      expect(
        tester.getTopLeft(subjectCrumb).dy,
        greaterThan(tester.getBottomLeft(homeIcon).dy),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'LibreMielMark renderiza el logo de UNLaM a la izquierda del logo de LibreMIeL',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMielDarkTheme(),
          home: const Scaffold(body: Center(child: LibreMielMark(size: 34))),
        ),
      );

      // Debe encontrar ambas imágenes: logo de la UNLaM y logo de LibreMIeL
      final unlamFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/images/logo-unlam-blanco-34.png',
      );
      final libremielFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/icons/libremiel.png',
      );

      expect(unlamFinder, findsOneWidget);
      expect(libremielFinder, findsOneWidget);
      expect(find.text('LibreMIeL'), findsOneWidget);

      // Verificar que el logo de la UNLaM está posicionado a la izquierda del logo de LibreMIeL
      final unlamTopLeft = tester.getTopLeft(unlamFinder);
      final libremielTopLeft = tester.getTopLeft(libremielFinder);
      expect(unlamTopLeft.dx, lessThan(libremielTopLeft.dx));
    },
  );
}
