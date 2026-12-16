import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/miel_models.dart';
import 'text_normalizer.dart';

/// Parser puro del índice público `GET https://mielhistorico.unlam.edu.ar/`.
///
/// Extrae dinámicamente todos los períodos archivados (cursos regulares por año
/// y cursos de ingreso) preservando el orden publicado por UNLaM.
List<MielHistoricalTerm> parseMielHistoricoIndexHtml(String rawHtml) {
  if (rawHtml.trim().isEmpty) return const <MielHistoricalTerm>[];

  final doc = html_parser.parse(rawHtml);
  final terms = <MielHistoricalTerm>[];
  final seenIds = <String>{};

  var currentGroupTitle = 'Períodos históricos';
  int? currentGroupYear;
  var currentGroupIsIngreso = false;

  void visit(dom.Node node) {
    if (node is dom.Element) {
      final tag = node.localName?.toLowerCase() ?? '';
      if (tag == 'h3' || tag == 'h2') {
        final heading = cleanWhitespace(node.text);
        if (heading.isNotEmpty) {
          currentGroupTitle = _normalizeGroupHeading(heading);
          currentGroupYear = _extractYear(heading);
          currentGroupIsIngreso = normalizeText(heading).contains('ingreso');
        }
        return;
      }

      if (tag == 'a') {
        final href = node.attributes['href']?.trim() ?? '';
        final parsedTerm = _parseTermAnchor(
          anchor: node,
          href: href,
          groupTitle: currentGroupTitle,
          groupYear: currentGroupYear,
          groupIsIngreso: currentGroupIsIngreso,
        );
        if (parsedTerm != null &&
            seenIds.add(parsedTerm.termId.toUpperCase())) {
          terms.add(parsedTerm);
        }
        return;
      }
    }

    for (final child in node.nodes) {
      visit(child);
    }
  }

  visit(doc);
  return terms;
}

String _normalizeGroupHeading(String rawHeading) {
  final cleaned = cleanWhitespace(rawHeading)
      .replaceAll(
        RegExp(r'\s*\(grado y posgrado\)\s*', caseSensitive: false),
        '',
      )
      .trim();
  return cleaned.isNotEmpty ? cleaned : rawHeading;
}

int? _extractYear(String text) {
  final match = RegExp(r'\b(20\d{2})\b').firstMatch(text);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

MielHistoricalTerm? _parseTermAnchor({
  required dom.Element anchor,
  required String href,
  required String groupTitle,
  required int? groupYear,
  required bool groupIsIngreso,
}) {
  if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript:')) {
    return null;
  }

  Uri? uri = Uri.tryParse(href);
  if (uri == null) return null;

  if (uri.hasScheme) {
    if (uri.host.toLowerCase() != 'mielhistorico.unlam.edu.ar') {
      return null;
    }
  } else {
    uri = Uri.tryParse(
      '$kMielHistoricoBaseUrl/${href.replaceFirst(RegExp(r'^/+'), '')}',
    );
    if (uri == null) return null;
  }

  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length != 1) return null;

  final termId = segments.first.trim();
  if (termId.isEmpty ||
      termId.contains('.') ||
      termId.toLowerCase() == 'imagenes' ||
      termId.toLowerCase() == 'vista') {
    return null;
  }

  // Verificar patrón esperado (ej. 1C2026, 2C2025, INGRESO2025, VERANO2025, etc.)
  if (!RegExp(r'^[A-Za-z0-9_-]{3,24}$').hasMatch(termId)) {
    return null;
  }

  final cardTitle = cleanWhitespace(
    anchor.querySelector('h5, h4, h6')?.text ?? anchor.text,
  );
  final isIngreso =
      groupIsIngreso ||
      termId.toUpperCase().startsWith('INGRESO') ||
      normalizeText(cardTitle).startsWith('ingreso');
  final year = _extractYear(termId) ?? _extractYear(cardTitle) ?? groupYear;

  final shortLabel = _buildShortLabel(
    termId: termId,
    cardTitle: cardTitle,
    year: year,
    isIngreso: isIngreso,
  );
  final label = _buildFullLabel(
    termId: termId,
    shortLabel: shortLabel,
    cardTitle: cardTitle,
    isIngreso: isIngreso,
  );

  final effectiveGroup = groupTitle.isNotEmpty
      ? groupTitle
      : (isIngreso
            ? 'Cursos de Ingreso anteriores'
            : (year != null
                  ? 'Cursos regulares $year'
                  : 'Períodos históricos'));

  return MielHistoricalTerm(
    termId: termId,
    label: label,
    shortLabel: shortLabel,
    groupTitle: effectiveGroup,
    baseUrl: '$kMielHistoricoBaseUrl/$termId',
    year: year,
    isIngreso: isIngreso,
  );
}

String _buildShortLabel({
  required String termId,
  required String cardTitle,
  required int? year,
  required bool isIngreso,
}) {
  final cuatMatch = RegExp(
    r'^(\d)C(20\d{2})$',
    caseSensitive: false,
  ).firstMatch(termId);
  if (cuatMatch != null) {
    return '${cuatMatch.group(1)}C ${cuatMatch.group(2)}';
  }
  final ingresoMatch = RegExp(
    r'^INGRESO(20\d{2})$',
    caseSensitive: false,
  ).firstMatch(termId);
  if (ingresoMatch != null) {
    return 'Ingreso ${ingresoMatch.group(1)}';
  }
  if (isIngreso && year != null) {
    return 'Ingreso $year';
  }
  if (cardTitle.isNotEmpty) return cardTitle;
  return termId;
}

String _buildFullLabel({
  required String termId,
  required String shortLabel,
  required String cardTitle,
  required bool isIngreso,
}) {
  if (isIngreso) {
    return cardTitle.isNotEmpty ? cardTitle : shortLabel;
  }
  if (cardTitle.isNotEmpty &&
      normalizeText(cardTitle) != normalizeText(shortLabel)) {
    return '$shortLabel — $cardTitle';
  }
  return shortLabel.isNotEmpty ? shortLabel : termId;
}
