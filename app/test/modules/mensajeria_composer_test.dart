import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/app/app_providers.dart';
import 'package:libremiel/core/models/miel_models.dart';
import 'package:libremiel/core/network/miel_client.dart';
import 'package:libremiel/core/storage/app_database.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/modules/widgets/mensajeria_composer.dart';
import 'package:libremiel/features/modules/widgets/module_state_views.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingWriter implements MielWriter {
  List<ComposeRecipientOption>? sentRecipients;
  String? sentSubject;
  String? sentBody;

  @override
  Future<String> fetchMensajeriaRedactarHtml(String idComision) async => '''
<form id="formRedactar">
  <div id="listaDestinatarios">
    <a href="javascript:void(0)" data-type="tutores" data-id="0">
      <i class="material-icons">school</i> Todos los tutores
    </a>
    <a href="javascript:void(0)" data-type="grupo" data-id="500">
      <i class="material-icons">group</i> Grupo Demo
    </a>
    <a href="javascript:void(0)" data-type="tutor" data-id="10">
      <i class="material-icons">school</i> DOCENTE, TITULAR
    </a>
    <a href="javascript:void(0)" data-type="alumno" data-id="101">
      <i class="material-icons">person</i> ALUMNO, UNO
    </a>
    <a href="javascript:void(0)" data-type="alumno" data-id="102">
      <i class="material-icons">person</i> ALUMNO, DOS
    </a>
    <a href="javascript:void(0)" data-type="alumno" data-id="103">
      <i class="material-icons">person</i> ALUMNO, TRES
    </a>
  </div>
</form>
''';

  @override
  Future<void> sendMensajeriaMessage({
    required String idComision,
    required List<ComposeRecipientOption> recipients,
    required String subject,
    required String bodyPlainText,
    bool saveAsDraft = false,
    String? attachmentPath,
  }) async {
    sentRecipients = recipients;
    sentSubject = subject;
    sentBody = bodyPlainText;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StaticSessionController extends AppSessionController {
  @override
  AppSessionState build() => const AppSessionState(
    isChecking: false,
    isAuthenticated: true,
    studentName: 'ESTUDIANTE, DEMO',
  );
}

void main() {
  testWidgets(
    'Todos los alumnos selecciona únicamente a todos los alumnos excluyendo docentes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final writer = _RecordingWriter();
      const subject = Subject(
        idComision: '117982',
        name: 'Gestión Aplicada',
        subjectCode: '4900',
        commissionCode: '01-4900',
        roleLabel: 'Alumno/a',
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
        sortOrder: 1,
        localVisibilityOverride: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mielWriterProvider.overrideWith((_) async => writer),
            appSessionProvider.overrideWith(_StaticSessionController.new),
          ],
          child: MaterialApp(
            theme: buildMielDarkTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: MensajeriaComposePanel(subject: subject),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Aparece junto a Todos los tutores con etiqueta Sin docentes (3)
      expect(find.text('Todos los tutores'), findsOneWidget);
      expect(find.text('Todos los alumnos'), findsOneWidget);
      expect(find.text('Sin docentes (3)'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Todos los alumnos')).dy,
        greaterThan(tester.getTopLeft(find.text('Todos los tutores')).dy),
      );

      // Tocar "Todos los alumnos" selecciona a los 3 alumnos y excluye docentes
      await tester.tap(find.text('Todos los alumnos'));
      await tester.pumpAndSettle();

      expect(find.text('Todos los alumnos (3, sin docentes)'), findsOneWidget);

      // Completar asunto y cuerpo y enviar
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(1), 'Consulta entre compañeros');
      await tester.enterText(fields.at(2), 'Hola a todos los compañeros!');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(MielActionButton, 'Enviar mensaje'));
      await tester.pumpAndSettle();

      expect(writer.sentRecipients, isNotNull);
      expect(writer.sentRecipients!.length, 3);
      expect(
        writer.sentRecipients!.every((r) => r.contactType == 'alumno'),
        isTrue,
      );
      expect(writer.sentRecipients!.map((r) => r.contactId).toList(), [
        '101',
        '102',
        '103',
      ]);
      expect(
        writer.sentRecipients!.any(
          (r) => r.contactType == 'tutor' || r.contactType == 'tutores',
        ),
        isFalse,
      );

      // Drenar el temporizador del toast de confirmación
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
