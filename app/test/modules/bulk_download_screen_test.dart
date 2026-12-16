import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/app/app_providers.dart';
import 'package:libremiel/core/storage/app_database.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/downloads/bulk_download_sheet.dart';
import 'package:material_ui/material_ui.dart';

Subject _buildSubject({
  required String id,
  required String name,
  String code = '1001',
  String commission = '01-1900',
}) {
  return Subject(
    idComision: id,
    name: name,
    subjectCode: code,
    commissionCode: commission,
    roleLabel: 'Alumno',
    isHiddenInMiel: false,
    muted: false,
    notifyContenidos: true,
    notifyPortafolio: true,
    notifyMensajeria: true,
    notifyForos: true,
    notifyEvaluacion: true,
    hasContenidos: true,
    hasAutoguia: false,
    hasPortafolio: true,
    hasMensajeria: true,
    hasForo: true,
    hasChat: false,
    hasEncuestas: false,
    hasEvaluacion: false,
    lastContenidosBadge: 0,
    lastMensajesBadge: 0,
    lastForoBadge: 0,
    sortOrder: 0,
    localVisibilityOverride: 0,
    lastSyncedAt: null,
  );
}

void main() {
  testWidgets(
    'BulkDownloadScreen aprovecha el ancho en 2 columnas, selecciona materias y permite alternar opciones',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final subjects = [
        _buildSubject(id: '101', name: 'Análisis Matemático I', code: '1023'),
        _buildSubject(id: '102', name: 'Programación Inicial', code: '3621'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsStreamProvider.overrideWith(
              (ref) => Stream.value(subjects),
            ),
          ],
          child: MaterialApp(
            theme: buildMielDarkTheme(),
            home: const Scaffold(body: BulkDownloadScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Encabezado, 2 columnas y contador inicial (2 / 2)
      expect(find.text('Respaldo offline'), findsOneWidget);
      expect(find.text('Materias a respaldar'), findsOneWidget);
      expect(find.text('Contenido a incluir'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('2 materias'), findsOneWidget);

      // En escritorio (>= 880px), la columna de opciones queda a la derecha de Materias
      expect(
        tester.getTopLeft(find.text('Contenido a incluir')).dx,
        greaterThan(tester.getTopLeft(find.text('Materias a respaldar')).dx),
      );

      // Botón Ninguna deselecciona todas; Todas vuelve a seleccionarlas
      await tester.tap(find.text('Ninguna'));
      await tester.pumpAndSettle();
      expect(find.text('0 / 2'), findsOneWidget);

      await tester.tap(find.text('Todas'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      // Formatos de foros visibles y alternables
      expect(find.text('Markdown (.md)'), findsOneWidget);
      expect(find.text('HTML offline (.html)'), findsOneWidget);
      expect(find.text('JSON (.json)'), findsOneWidget);
    },
  );

  testWidgets(
    'BulkDownloadScreen preselecciona únicamente initialSubjectId cuando se abre desde una materia',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final subjects = [
        _buildSubject(id: '101', name: 'Análisis Matemático I'),
        _buildSubject(id: '102', name: 'Programación Inicial'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsStreamProvider.overrideWith(
              (ref) => Stream.value(subjects),
            ),
          ],
          child: MaterialApp(
            theme: buildMielLightTheme(),
            home: const Scaffold(
              body: BulkDownloadScreen(initialSubjectId: '102'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('1 materia'), findsOneWidget);
    },
  );
}
