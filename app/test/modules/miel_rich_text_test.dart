import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/modules/widgets/miel_rich_text.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('MielRichText — tablas y formato enriquecido (Mensajería y Foros)', () {
    testWidgets(
      'renderiza tabla HTML pegada desde planilla sin concatenar celdas',
      (tester) async {
        const html = '''
<p>Buenas!<br />Pasamos las notas de los recuperatorios del d&iacute;a de hoy!<br /><br /></p>
<table dir="ltr" style="width: 36.5854%;" cellspacing="0" cellpadding="0" data-sheets-root="1">
  <tbody>
    <tr>
      <td>Alumno</td>
      <td>Nota del recuperatorio</td>
    </tr>
    <tr>
      <td>ALUMNO, UNO</td>
      <td>7</td>
    </tr>
    <tr>
      <td>ESTUDIANTE, DOS</td>
      <td>No alcanz&oacute; para aprobar. Mantiene la nota anterior.</td>
    </tr>
  </tbody>
</table>
<p><br /><br /><br />Saludamos a todos!<br />Un abrazo!<br /><br /></p>
''';

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMielDarkTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: MielRichText(htmlContent: html),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(Table), findsOneWidget);
        expect(find.textContaining('Alumno'), findsOneWidget);
        expect(find.textContaining('Nota del recuperatorio'), findsOneWidget);
        expect(find.textContaining('ALUMNO, UNO'), findsOneWidget);
        expect(find.textContaining('7'), findsOneWidget);
        expect(
          find.textContaining(
            'No alcanzó para aprobar. Mantiene la nota anterior.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Saludamos a todos!'), findsOneWidget);
        // Jamás debe concatenar el encabezado con la fila siguiente
        expect(find.textContaining('AlumnoNota'), findsNothing);
      },
    );

    testWidgets(
      'renderiza listas ordenadas/desordenadas, bloque de código, cita, encabezado y mención',
      (tester) async {
        String? tappedUser;
        String? tappedMsg;

        const html = '''
<h3>Instrucciones</h3>
<ul>
  <li>Primer punto <strong>importante</strong></li>
  <li>Segundo punto con <s>tachado</s></li>
</ul>
<ol start="2">
  <li>Paso dos</li>
</ol>
<blockquote><p>Cita de referencia</p></blockquote>
<pre><code>int main() {\n  return 0;\n}</code></pre>
<p><strong class="tagUsuario" data-idUsuario="42" data-idMensaje="99">@Docente</strong> Gracias</p>
''';

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMielLightTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: MielRichText(
                  htmlContent: html,
                  onTapMention: (uid, msgId) {
                    tappedUser = uid;
                    tappedMsg = msgId;
                  },
                ),
              ),
            ),
          ),
        );

        expect(find.textContaining('Instrucciones'), findsOneWidget);
        expect(find.textContaining('Primer punto importante'), findsOneWidget);
        expect(
          find.textContaining('Segundo punto con tachado'),
          findsOneWidget,
        );
        expect(find.text('2.'), findsOneWidget);
        expect(find.textContaining('Paso dos'), findsOneWidget);
        expect(find.textContaining('Cita de referencia'), findsOneWidget);
        expect(find.textContaining('int main()'), findsOneWidget);
        expect(find.textContaining('@Docente'), findsOneWidget);
        expect(tappedUser, isNull);
        expect(tappedMsg, isNull);
      },
    );

    testWidgets(
      'maneja tablas con filas irregulares y colspan sin lanzar excepciones',
      (tester) async {
        const html = '''
<table>
  <thead>
    <tr><th colspan="2">Resumen</th><th>Estado</th></tr>
  </thead>
  <tbody>
    <tr><td>TP 1</td><td>Entrega</td><td>Aprobado</td></tr>
    <tr><td>TP 2</td></tr>
  </tbody>
</table>
''';

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMielLightTheme(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: MielRichText(htmlContent: html),
              ),
            ),
          ),
        );

        expect(find.byType(Table), findsOneWidget);
        expect(find.textContaining('Resumen'), findsOneWidget);
        expect(find.textContaining('Aprobado'), findsOneWidget);
        expect(find.textContaining('TP 2'), findsOneWidget);
      },
    );
  });
}
