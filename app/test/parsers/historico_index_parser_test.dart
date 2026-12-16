import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/core/parsers/miel_parsers.dart';

import '../fixtures/miel_fixtures.dart';

void main() {
  group('parseMielHistoricoIndexHtml', () {
    test(
      'extrae dinámicamente cuatrimestres y cursos de ingreso agrupados',
      () {
        final terms = parseMielHistoricoIndexHtml(fixtureMielHistoricoIndex);

        expect(terms.length, 6);
        expect(terms.map((t) => t.termId).toList(), [
          '1C2026',
          '1C2025',
          '2C2025',
          '3C2025',
          'INGRESO2026',
          'INGRESO2025',
        ]);

        final first = terms.first;
        expect(first.groupTitle, 'Cursos regulares 2026');
        expect(first.shortLabel, '1C 2026');
        expect(first.label, '1C 2026 — Primer cuatrimestre');
        expect(first.baseUrl, 'https://mielhistorico.unlam.edu.ar/1C2026');
        expect(first.year, 2026);
        expect(first.isIngreso, isFalse);

        final ingreso2025 = terms.last;
        expect(ingreso2025.groupTitle, 'Cursos de Ingreso anteriores');
        expect(ingreso2025.shortLabel, 'Ingreso 2025');
        expect(ingreso2025.label, 'Ingreso 2025');
        expect(
          ingreso2025.baseUrl,
          'https://mielhistorico.unlam.edu.ar/INGRESO2025',
        );
        expect(ingreso2025.year, 2025);
        expect(ingreso2025.isIngreso, isTrue);
      },
    );

    test('deduplica enlaces repetidos e ignora enlaces externos y vacíos', () {
      const html = '''
        <h3>Cursos regulares 2024</h3>
        <a href="https://mielhistorico.unlam.edu.ar/2C2024/"><h5>Segundo cuatrimestre</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/2C2024/"><h5>Duplicado</h5></a>
        <a href="https://miel.unlam.edu.ar/">MIeL actual</a>
        <a href="imagenes/logo.png">Logo</a>
        <a href="javascript:void(0)">JS</a>
      ''';
      final terms = parseMielHistoricoIndexHtml(html);
      expect(terms.length, 1);
      expect(terms.first.termId, '2C2024');
      expect(terms.first.shortLabel, '2C 2024');
    });
  });

  group('URL resolution y parsers con baseUrl histórico', () {
    test('resolveMielUrl resuelve rutas relativas sin duplicar el prefijo /{TERM}', () {
      const histBase = 'https://mielhistorico.unlam.edu.ar/1C2026';

      expect(
        resolveMielUrl(
          '/contenido/event/descargarElemento/id/1',
          baseUrl: histBase,
        ),
        'https://mielhistorico.unlam.edu.ar/1C2026/contenido/event/descargarElemento/id/1',
      );
      expect(
        resolveMielUrl(
          '/1C2026/vista/imagenes/foto_perfil.jpg',
          baseUrl: histBase,
        ),
        'https://mielhistorico.unlam.edu.ar/1C2026/vista/imagenes/foto_perfil.jpg',
      );
      expect(
        resolveMielUrl(
          'https://mielhistorico.unlam.edu.ar/1C2026/mensajeria/verEntrada/id/9',
          baseUrl: histBase,
        ),
        'https://mielhistorico.unlam.edu.ar/1C2026/mensajeria/verEntrada/id/9',
      );
      expect(
        extractHistoricoTermIdFromUrl(
          'https://mielhistorico.unlam.edu.ar/2C2025/data2/avatares/a.jpg',
        ),
        '2C2025',
      );
      expect(
        extractHistoricoTermIdFromUrl('https://miel.unlam.edu.ar/data2/a.jpg'),
        isNull,
      );
    });

    test(
      'parseInternoHtml soporta baseUrl histórico y rutas legacy /foro/',
      () {
        const histBase = 'https://mielhistorico.unlam.edu.ar/1C2026';
        final overview = parseInternoHtml(
          fixtureHistoricoInterno,
          baseUrl: histBase,
        );

        expect(overview.studentName, 'ALUMNO, HISTORICO');
        expect(
          overview.studentAvatarUrl,
          'https://mielhistorico.unlam.edu.ar/1C2026/vista/imagenes/foto_perfil.jpg',
        );
        expect(overview.subjects.length, 1);
        expect(overview.subjects.first.idComision, '20097240');
        expect(overview.subjects.first.hasForo, isTrue);

        const legacy2021Html = '''
        <div class="materia-bloque" data-id="55501">
          <div class="materia-titulo">ALGORITMOS</div>
          <div class="w3-small">Com: 01-1000</div>
          <div class="materia-herramientas">
            <a href="/1C2021/foro/temas/comision/55501">Foro</a>
          </div>
        </div>
      ''';
        final legacyOverview = parseInternoHtml(
          legacy2021Html,
          baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2021',
        );
        expect(legacyOverview.subjects.length, 1);
        expect(legacyOverview.subjects.first.hasForo, isTrue);
      },
    );
  });
}
