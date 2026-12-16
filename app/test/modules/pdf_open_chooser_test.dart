import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/modules/widgets/module_state_views.dart';
import 'package:libremiel/platform/file_download_service.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('FileDownloadService.isPdfFile', () {
    test('detecta PDF por fileType, extensión en nombre o URL', () {
      expect(FileDownloadService.isPdfFile(fileType: 'pdf'), isTrue);
      expect(
        FileDownloadService.isPdfFile(fileType: 'application/pdf'),
        isTrue,
      );
      expect(FileDownloadService.isPdfFile(fileName: 'Guia_TP1.PDF'), isTrue);
      expect(
        FileDownloadService.isPdfFile(
          url: 'https://miel.unlam.edu.ar/archivos/enunciado.pdf?v=2',
        ),
        isTrue,
      );
    });

    test('retorna false para archivos no PDF', () {
      expect(
        FileDownloadService.isPdfFile(
          fileType: 'zip',
          fileName: 'codigo.zip',
          url: 'https://miel.unlam.edu.ar/contenido/event/descargarElemento/1',
        ),
        isFalse,
      );
      expect(
        FileDownloadService.isPdfFile(
          fileType: 'doc',
          fileName: 'informe.docx',
        ),
        isFalse,
      );
    });
  });

  group('showMielPdfActionChooser', () {
    testWidgets(
      'muestra opciones Abrir PDF y Descargar archivo y retorna la elegida',
      (tester) async {
        MielPdfClickAction? chosen;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMielDarkTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      chosen = await showMielPdfActionChooser(
                        context,
                        fileName: 'Apunte_Unidad_1.pdf',
                        osOpenDescription:
                            'Abre con el visor predeterminado de Linux',
                      );
                    },
                    child: const Text('Abrir selector'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();

        expect(find.text('Apunte_Unidad_1.pdf'), findsOneWidget);
        expect(find.text('Abrir PDF'), findsOneWidget);
        expect(find.text('Descargar archivo'), findsOneWidget);
        expect(
          find.textContaining('Abre con el visor predeterminado de Linux'),
          findsOneWidget,
        );

        await tester.tap(find.text('Abrir PDF'));
        await tester.pumpAndSettle();

        expect(chosen, MielPdfClickAction.openNow);
      },
    );

    testWidgets(
      'permite elegir Descargar archivo en modo archivo genérico (Portafolio)',
      (tester) async {
        MielPdfClickAction? chosen;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMielLightTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      chosen = await showMielPdfActionChooser(
                        context,
                        fileName: 'Trabajo Práctico 1',
                        osOpenDescription:
                            'Abre con el visor predeterminado de Windows',
                        isPdf: false,
                      );
                    },
                    child: const Text('Abrir selector'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir selector'));
        await tester.pumpAndSettle();

        expect(find.text('Abrir archivo'), findsOneWidget);
        expect(find.text('Descargar archivo'), findsOneWidget);

        await tester.tap(find.text('Descargar archivo'));
        await tester.pumpAndSettle();

        expect(chosen, MielPdfClickAction.download);
      },
    );
  });
}
