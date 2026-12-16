/// Utilidades puras de normalización de texto y resolución de URLs de MIeL.
library;

const String kMielBaseUrl = 'https://miel.unlam.edu.ar';
const String kMielHistoricoBaseUrl = 'https://mielhistorico.unlam.edu.ar';

/// Normaliza una URL base de MIeL removiendo barras finales redundantes.
String normalizeMielBaseUrl(String baseUrl) {
  final trimmed = baseUrl.trim();
  if (trimmed.isEmpty) return kMielBaseUrl;
  return trimmed.replaceFirst(RegExp(r'/+$'), '');
}

const Set<String> _nonTermHistoricoSegments = {
  'imagenes',
  'vista',
  'data',
  'data2',
  'static',
  'assets',
  'css',
  'js',
  'principal',
  'contenido',
  'portafolio',
  'mensajeria',
  'forov2',
  'foro',
  'evaluacion',
};

/// Extrae el identificador de período histórico (`1C2026`, `INGRESO2025`, etc.)
/// si [url] pertenece a `https://mielhistorico.unlam.edu.ar/{TERM}/...`.
String? extractHistoricoTermIdFromUrl(String? url) {
  if (url == null) return null;
  final trimmed = url.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.toLowerCase() != 'mielhistorico.unlam.edu.ar') {
    return null;
  }
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty) return null;
  final first = segments.first;
  if (_nonTermHistoricoSegments.contains(first.toLowerCase())) {
    return null;
  }
  return first;
}

const Map<String, String> _diacriticMap = {
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'â': 'a',
  'é': 'e',
  'è': 'e',
  'ë': 'e',
  'ê': 'e',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'î': 'i',
  'ó': 'o',
  'ò': 'o',
  'ö': 'o',
  'ô': 'o',
  'ú': 'u',
  'ù': 'u',
  'ü': 'u',
  'û': 'u',
  'ñ': 'n',
};

/// Normaliza cadenas removiendo tildes, colapsando espacios y convirtiendo a minúsculas.
String normalizeText(String input) {
  final lower = input.trim().toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_diacriticMap[ch] ?? ch);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Limpia saltos de línea, caracteres invisibles y espacios redundantes preservando el texto legible.
String cleanWhitespace(String input) {
  return input
      .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '')
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const Set<String> _spanishMinorWords = {
  'a',
  'al',
  'con',
  'de',
  'del',
  'desde',
  'e',
  'el',
  'en',
  'entre',
  'hacia',
  'hasta',
  'la',
  'las',
  'los',
  'o',
  'para',
  'por',
  'sin',
  'sobre',
  'u',
  'un',
  'una',
  'unas',
  'unos',
  'y',
};

const Set<String> _preservedUppercaseTokens = {
  'I',
  'II',
  'III',
  'IV',
  'V',
  'VI',
  'VII',
  'VIII',
  'IX',
  'X',
  'DIIT',
  'UNLAM',
  'SQL',
  'HTML',
  'CSS',
  'API',
  'IA',
  'SO',
  'POO',
  'UML',
  'ERP',
  'TIC',
  'TICS',
  'TCP',
  'IP',
  'BD',
  'UX',
  'UI',
  'PHP',
  'XML',
  'JSON',
  'HTTP',
  'IOT',
  'PC',
  'CPU',
  'GPU',
  'RAM',
  'USB',
  'AI',
  'ML',
};

/// Normaliza títulos de materias escritos íntegramente en MAYÚSCULAS a formato
/// título en español (ej. `"VIRTUALIZACION DE HARDWARE"` → `"Virtualizacion de Hardware"`),
/// preservando números romanos, siglas conocidas y títulos ya mixtos.
String formatSubjectTitle(String input) {
  final cleaned = cleanWhitespace(input);
  if (cleaned.isEmpty) return '';

  // Solo transformar si todo el texto está en MAYÚSCULAS (sin minúsculas).
  final isAllCaps =
      cleaned == cleaned.toUpperCase() && cleaned != cleaned.toLowerCase();
  if (!isAllCaps) return cleaned;

  final words = cleaned.split(' ');
  final formatted = <String>[];
  var forceCapitalizeNext = true;

  for (var i = 0; i < words.length; i++) {
    final rawWord = words[i];
    formatted.add(
      _formatTitleToken(
        rawWord,
        forceCapitalize: forceCapitalizeNext || i == 0,
      ),
    );
    forceCapitalizeNext =
        rawWord.endsWith(':') || rawWord.endsWith('-') || rawWord.endsWith('–');
  }

  return formatted.join(' ');
}

String _formatTitleToken(String token, {required bool forceCapitalize}) {
  if (token.isEmpty) return token;

  if (token.contains('/') || token.contains('-')) {
    return token.replaceAllMapped(RegExp(r'[^/\-]+'), (m) {
      return _formatTitleToken(m.group(0)!, forceCapitalize: true);
    });
  }

  final match = RegExp(
    r'^([^\p{L}\p{N}]*)([\p{L}\p{N}]+)([^\p{L}\p{N}]*)$',
    unicode: true,
  ).firstMatch(token);
  if (match == null) return token;

  final prefix = match.group(1)!;
  final core = match.group(2)!;
  final suffix = match.group(3)!;
  final upperCore = core.toUpperCase();

  if (_preservedUppercaseTokens.contains(upperCore)) {
    return '$prefix$upperCore$suffix';
  }

  final lowerCore = core.toLowerCase();
  if (!forceCapitalize &&
      prefix.isEmpty &&
      _spanishMinorWords.contains(lowerCore)) {
    return '$prefix$lowerCore$suffix';
  }

  final capitalized = lowerCore[0].toUpperCase() + lowerCore.substring(1);
  return '$prefix$capitalized$suffix';
}

/// Resuelve una URL relativa de MIeL a URL absoluta usando [baseUrl].
String resolveMielUrl(String? rawHref, {String baseUrl = kMielBaseUrl}) {
  if (rawHref == null) return '';
  final trimmed = rawHref.trim();
  if (trimmed.isEmpty || trimmed.startsWith('javascript:')) return '';
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  final normalizedBase = normalizeMielBaseUrl(baseUrl);
  final baseUri = Uri.tryParse(normalizedBase);
  final basePath = (baseUri?.path ?? '').replaceFirst(RegExp(r'/+$'), '');
  if (trimmed.startsWith('/')) {
    if (baseUri != null &&
        basePath.isNotEmpty &&
        (trimmed == basePath || trimmed.startsWith('$basePath/'))) {
      return '${baseUri.origin}$trimmed';
    }
    return '$normalizedBase$trimmed';
  }
  return '$normalizedBase/$trimmed';
}

/// Parsea un entero positivo de un texto de badge (retorna 0 si no es numérico).
int parseBadgeCount(String? raw) {
  if (raw == null) return 0;
  final digits = RegExp(r'\d+').firstMatch(raw)?.group(0);
  return digits == null ? 0 : (int.tryParse(digits) ?? 0);
}

/// Extrae y resuelve la URL dentro de un atributo `style="background-image: url('...')"` de MIeL.
String extractBackgroundImageUrl(
  String? styleAttr, {
  String baseUrl = kMielBaseUrl,
}) {
  if (styleAttr == null || styleAttr.isEmpty) return '';
  final match = RegExp(
    r"""url\(\s*['"]?([^'")\s]+)['"]?\s*\)""",
    caseSensitive: false,
  ).firstMatch(styleAttr);
  if (match == null) return '';
  final raw = match.group(1)?.trim() ?? '';
  if (raw.isEmpty || raw.toLowerCase() == 'none') return '';
  return resolveMielUrl(raw, baseUrl: baseUrl);
}
