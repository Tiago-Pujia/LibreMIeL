import 'package:html/parser.dart' as html_parser;

import '../models/miel_models.dart';
import 'text_normalizer.dart';

/// Parser puro del panel principal `GET /principal/interno/`.
InternoOverview parseInternoHtml(
  String rawHtml, {
  String baseUrl = kMielBaseUrl,
}) {
  final doc = html_parser.parse(rawHtml);

  // Nombre del usuario desde .nombreUsuario (toma la primera línea antes de <br>)
  var studentName = 'Estudiante';
  final userEl = doc.querySelector('.nombreUsuario');
  if (userEl != null) {
    final firstLine = userEl.innerHtml
        .split(RegExp(r'<br\s*/?>', caseSensitive: false))
        .first;
    final parsed = cleanWhitespace(
      html_parser.parseFragment(firstLine).text ?? '',
    );
    if (parsed.isNotEmpty) {
      studentName = parsed;
    }
  }

  // Contador inyectado en <title> o script inline $("title").text("(N) ...")
  var unreadTitleMessages = 0;
  final titleText = doc.querySelector('title')?.text ?? '';
  final titleMatch = RegExp(r'^\((\d+)\)').firstMatch(titleText.trim());
  if (titleMatch != null) {
    unreadTitleMessages = int.tryParse(titleMatch.group(1)!) ?? 0;
  } else {
    final scriptMatch = RegExp(
      r'\$\(["'
      "'"
      r']title["'
      "'"
      r']\)\.text\(["'
      "'"
      r']\((\d+)\)\s*["'
      "'"
      r']',
    ).firstMatch(rawHtml);
    if (scriptMatch != null) {
      unreadTitleMessages = int.tryParse(scriptMatch.group(1)!) ?? 0;
    }
  }

  // Badge global de Novedades en menú lateral (<nav>)
  var globalNovedadesBadge = 0;
  for (final link in doc.querySelectorAll(
    'nav a[href*="/principal/novedades"]',
  )) {
    final badgeEl = link.querySelector('.w3-badge');
    if (badgeEl != null) {
      globalNovedadesBadge = parseBadgeCount(badgeEl.text);
      break;
    }
  }

  // Tarjetas de comisiones (.materia-bloque[data-id])
  final subjects = <MielSubjectBadgeSummary>[];
  final seenIds = <String>{};

  for (final block in doc.querySelectorAll('.materia-bloque')) {
    final idComision = block.attributes['data-id']?.trim() ?? '';
    if (idComision.isEmpty || !seenIds.add(idComision)) continue;

    final name = cleanWhitespace(
      block.querySelector('.materia-titulo')?.text ?? '',
    );
    if (name.isEmpty) continue;

    final isHidden = block.classes.contains('materia-bloque-oculta');

    // Línea descriptiva:
    // - Cursada: "3622 - Com: 12-6300 - Alumno/a" o "Com: 01-2900"
    // - Finales: "3659 - Com: MESA: 139764-B - Alumno/a" (comisión con espacios)
    var subjectCode = '';
    var commissionCode = '';
    var roleLabel = '';
    for (final small in block.querySelectorAll('.w3-small')) {
      final rawMeta = cleanWhitespace(small.text);
      final comIdx = rawMeta.indexOf('Com:');
      if (comIdx == -1) continue;

      final beforeCom = cleanWhitespace(rawMeta.substring(0, comIdx));
      if (beforeCom.isNotEmpty) {
        subjectCode = cleanWhitespace(
          beforeCom.replaceFirst(RegExp(r'\s*-\s*$'), ''),
        );
      }

      final afterCom = cleanWhitespace(rawMeta.substring(comIdx + 4));
      final sepIdx = afterCom.lastIndexOf(' - ');
      if (sepIdx != -1) {
        commissionCode = cleanWhitespace(afterCom.substring(0, sepIdx));
        roleLabel = cleanWhitespace(afterCom.substring(sepIdx + 3));
      } else {
        commissionCode = afterCom;
      }
      break;
    }

    var contenidosBadge = 0;
    var mensajesBadge = 0;
    var foroBadge = 0;
    var hasContenidos = false;
    var hasPortafolio = false;
    var hasMensajeria = false;
    var hasForo = false;
    var hasEvaluacion = false;
    var hasChat = false;
    var hasAutoguia = false;
    var hasEncuestas = false;

    for (final link in block.querySelectorAll(
      '.materia-herramientas a, a[href]',
    )) {
      final href = (link.attributes['href'] ?? '').toLowerCase();
      final badge = parseBadgeCount(link.querySelector('.w3-badge')?.text);

      if (href.contains('/contenido/')) {
        hasContenidos = true;
        if (badge > contenidosBadge) contenidosBadge = badge;
      } else if (href.contains('/portafolio/')) {
        hasPortafolio = true;
      } else if (href.contains('/mensajeria/')) {
        hasMensajeria = true;
        if (badge > mensajesBadge) mensajesBadge = badge;
      } else if (href.contains('/forov2/') || href.contains('/foro/')) {
        hasForo = true;
        if (badge > foroBadge) foroBadge = badge;
      } else if (href.contains('/evaluacion/')) {
        hasEvaluacion = true;
      } else if (href.contains('/chat/')) {
        hasChat = true;
      } else if (href.contains('/autoguia/')) {
        hasAutoguia = true;
      } else if (href.contains('/encuesta/')) {
        hasEncuestas = true;
      }
    }

    subjects.add(
      MielSubjectBadgeSummary(
        idComision: idComision,
        name: name,
        subjectCode: subjectCode,
        commissionCode: commissionCode,
        roleLabel: roleLabel,
        isHidden: isHidden,
        contenidosBadge: contenidosBadge,
        mensajesBadge: mensajesBadge,
        foroBadge: foroBadge,
        hasContenidos: hasContenidos,
        hasPortafolio: hasPortafolio,
        hasMensajeria: hasMensajeria,
        hasForo: hasForo,
        hasEvaluacion: hasEvaluacion,
        hasChat: hasChat,
        hasAutoguia: hasAutoguia,
        hasEncuestas: hasEncuestas,
      ),
    );
  }

  // Foto de perfil desde #encabezado .fotoPerfil / .fotoPerfil
  final avatarEl = doc.querySelector('#encabezado .fotoPerfil, .fotoPerfil');
  final studentAvatarUrl = extractBackgroundImageUrl(
    avatarEl?.attributes['style'],
    baseUrl: baseUrl,
  );

  return InternoOverview(
    studentName: studentName,
    studentAvatarUrl: studentAvatarUrl,
    globalNovedadesBadge: globalNovedadesBadge,
    unreadTitleMessages: unreadTitleMessages,
    subjects: subjects,
  );
}
