import 'package:html/parser.dart' as html_parser;

import '../models/miel_models.dart';
import 'text_normalizer.dart';

/// Parser puro de la bandeja `GET /mensajeria/entrada/comision/{idComision}`.
///
/// Opera exclusivamente sobre el listado (no requiere abrir `/verEntrada/...`),
/// preservando el estado "no leído" del estudiante en MIeL web.
List<InboxMessageSummary> parseMensajeriaEntradaHtml(
  String rawHtml,
  String idComision, {
  String baseUrl = kMielBaseUrl,
}) {
  return parseMensajeriaBandejaHtml(
    rawHtml,
    idComision,
    baseUrl: baseUrl,
  ).messages;
}

/// Parser puro completo de bandejas de Mensajería (`entrada`, `salida`, `borradores`, `favoritos`).
MessageBoxPageData parseMensajeriaBandejaHtml(
  String rawHtml,
  String idComision, {
  bool isOutbox = false,
  String baseUrl = kMielBaseUrl,
}) {
  final doc = html_parser.parse(rawHtml);
  final messages = <InboxMessageSummary>[];
  final seenIds = <String>{};

  final pageMatch = RegExp(
    r'P[áa]gina\s+(\d+)\s+de\s+(\d+)',
    caseSensitive: false,
  ).firstMatch(doc.body?.text ?? rawHtml);
  final currentPage = pageMatch != null
      ? (int.tryParse(pageMatch.group(1)!) ?? 1)
      : 1;
  final totalPages = pageMatch != null
      ? (int.tryParse(pageMatch.group(2)!) ?? 1)
      : 1;

  final unreadGenMatch = RegExp(
    r'cantidadMensajesGeneralesNoLeidos\s*=\s*(\d+)',
  ).firstMatch(rawHtml);
  final unreadPracMatch = RegExp(
    r'cantidadMensajesPracticasNoLeidos\s*=\s*(\d+)',
  ).firstMatch(rawHtml);
  final unreadGeneralCount = unreadGenMatch != null
      ? (int.tryParse(unreadGenMatch.group(1)!) ?? 0)
      : 0;
  final unreadPracticesCount = unreadPracMatch != null
      ? (int.tryParse(unreadPracMatch.group(1)!) ?? 0)
      : 0;

  var candidateRows = doc.querySelectorAll(
    'tr.mensaje-no-leido, tr.mensaje-leido',
  );
  if (candidateRows.isEmpty) {
    candidateRows = doc.querySelectorAll(
      'table.tabla-mensajes tbody tr, table.w3-table tbody tr',
    );
  }

  for (final row in candidateRows) {
    final cells = row.querySelectorAll('td');
    if (cells.length < 4) continue;

    final readBtn = row.querySelector('.botonLeido');
    final favBtn = row.querySelector('.botonFavorito');
    final viewLink =
        row.querySelector('a.verMensaje') ??
        row.querySelector('a[href*="verEntrada"]') ??
        row.querySelector('a[href*="verSalida"]') ??
        row.querySelector('a[href*="/mensajeria/redactar/"]');
    final detailHref = viewLink?.attributes['href'] ?? '';

    final idFromRead = readBtn?.attributes['data-id']?.trim() ?? '';
    final idFromFav = favBtn?.attributes['data-id']?.trim() ?? '';
    final idFromHref =
        RegExp(r'/(?:id|borrador|recibido)/(\d+)')
            .firstMatch(detailHref)
            ?.group(1) ??
        '';
    final idMensaje = idFromRead.isNotEmpty
        ? idFromRead
        : (idFromFav.isNotEmpty ? idFromFav : idFromHref);
    if (idMensaje.isEmpty || !seenIds.add(idMensaje)) continue;

    final isUnread =
        !isOutbox &&
        (row.classes.contains('mensaje-no-leido') ||
            readBtn?.attributes['data-estado'] == '0');
    final isPracticeMessage = readBtn?.attributes['data-practica'] == '1';

    final favIconText = cleanWhitespace(favBtn?.querySelector('i')?.text ?? '');
    final isFavorite =
        favBtn?.attributes['data-estado'] == '1' || favIconText == 'star';

    var isReplied = false;
    var readByRecipient = false;
    for (final icon in row.querySelectorAll('i.material-icons')) {
      final glyph = cleanWhitespace(icon.text);
      if (glyph == 'reply') isReplied = true;
      if (glyph == 'done' || glyph == 'done_all') readByRecipient = true;
    }

    final date = cleanWhitespace(cells[0].text);
    final senderName = cleanWhitespace(cells[1].text);
    final hasAttachment =
        cells[2].querySelector('i.material-icons') != null ||
        cells[2]
            .querySelectorAll('[title]')
            .any(
              (e) =>
                  normalizeText(e.attributes['title'] ?? '')
                      .contains('adjunto'),
            ) ||
        normalizeText(cells[2].text).contains('attachment');
    final subject = cleanWhitespace(viewLink?.text ?? cells[3].text);

    var readDate = '';
    if (cells.length >= 6) {
      final readClone = cells[5].clone(true);
      for (final hidden in readClone.querySelectorAll('.w3-hide')) {
        hidden.remove();
      }
      readDate = cleanWhitespace(readClone.text);
    }

    messages.add(
      InboxMessageSummary(
        idMensaje: idMensaje,
        idComision: idComision,
        date: date,
        senderName: senderName,
        subject: subject.isEmpty ? '(Sin asunto)' : subject,
        hasAttachment: hasAttachment,
        isUnread: isUnread,
        isPracticeMessage: isPracticeMessage,
        readDate: readDate,
        detailUrl: resolveMielUrl(detailHref, baseUrl: baseUrl),
        isFavorite: isFavorite,
        isReplied: isReplied,
        isOutbox: isOutbox || detailHref.contains('/verSalida/'),
        readByRecipient: readByRecipient || readDate.isNotEmpty,
      ),
    );
  }

  return MessageBoxPageData(
    idComision: idComision,
    currentPage: currentPage,
    totalPages: totalPages,
    unreadGeneralCount: unreadGeneralCount,
    unreadPracticesCount: unreadPracticesCount,
    messages: messages,
  );
}

/// Parser puro del detalle de un mensaje `GET /mensajeria/verEntrada/...` o `/verSalida/...`.
///
/// Solo debe invocarse cuando el usuario abre explícitamente un mensaje en Fase 2.
MessageDetail parseMensajeriaDetalleHtml(
  String rawHtml,
  String idComision,
  String idMensaje, {
  String baseUrl = kMielBaseUrl,
}) {
  final doc = html_parser.parse(rawHtml);

  final subject = cleanWhitespace(doc.querySelector('h1')?.text ?? '');

  var senderName = '';
  var senderRole = '';
  final senderSpan = doc.querySelector(
    '.w3-rest span.w3-medium, span.w3-medium',
  );
  if (senderSpan != null) {
    senderName = cleanWhitespace(senderSpan.text)
        .replaceFirst(RegExp(r'^(?:De|Para):\s*', caseSensitive: false), '')
        .trim();
    final parentDiv = senderSpan.parent;
    if (parentDiv != null) {
      final roleSpan = parentDiv.querySelector(
        'span.w3-text-grey, span.w3-text-gray',
      );
      if (roleSpan != null) {
        senderRole = cleanWhitespace(roleSpan.text)
            .replaceFirst(RegExp(r'^[·\-]\s*'), '')
            .trim();
      }
    }
  }

  final normRole = normalizeText(senderRole);
  final isTeacher = normRole.contains('tutor') || normRole.contains('docente');

  var recipientsSummary = '';
  var recipientsPopupUrl = '';
  var dateTime = '';

  final popupLink = doc.querySelector('a.popup-destinatarios');
  if (popupLink != null) {
    recipientsPopupUrl = resolveMielUrl(
      popupLink.attributes['data-mfp-src'] ?? popupLink.attributes['href'],
      baseUrl: baseUrl,
    );
  }

  for (final div in doc.querySelectorAll(
    '.w3-rest > div.w3-text-grey, .w3-rest > div.w3-text-gray, div.w3-text-grey',
  )) {
    final clone = div.clone(true);
    for (final icon in clone.querySelectorAll('i.material-icons')) {
      icon.remove();
    }
    final txt = cleanWhitespace(clone.text);
    if (txt.isEmpty) continue;
    if (recipientsSummary.isEmpty && normalizeText(txt).startsWith('para:')) {
      recipientsSummary = txt;
    } else if (dateTime.isEmpty && RegExp(r'\d{2}/\d{2}/\d{4}').hasMatch(txt)) {
      dateTime = txt;
    }
  }

  final bodyContainer =
      doc.querySelector('div.contrastify') ??
      doc.querySelector('.w3-rest > div.w3-section');
  final bodyHtml = bodyContainer?.innerHtml.trim() ?? '';
  final bodyPlainText = cleanWhitespace(bodyContainer?.text ?? '');

  final attachments = <MielAttachment>[];
  for (final link in doc.querySelectorAll(
    'a[href*="/mensajeria/event/descargar/"]',
  )) {
    final href = link.attributes['href'] ?? '';
    if (href.isEmpty) continue;
    final name = cleanWhitespace(link.text);
    var fileType = 'archivo';
    final parent = link.parent;
    if (parent != null) {
      for (final icon in parent.querySelectorAll('i')) {
        for (final cls in icon.classes) {
          if (cls.startsWith('icon-file-')) {
            fileType = cls.replaceFirst('icon-file-', '');
          }
        }
      }
    }
    attachments.add(
      MielAttachment(
        fileName: name.isEmpty ? 'Adjunto' : name,
        downloadUrl: resolveMielUrl(href, baseUrl: baseUrl),
        fileType: fileType,
      ),
    );
  }

  final senderAvatarEl = doc.querySelector('.fotoRemitente');
  final senderAvatarUrl = extractBackgroundImageUrl(
    senderAvatarEl?.attributes['style'],
    baseUrl: baseUrl,
  );

  // Metadatos del formulario de respuesta (#formResponder) en verEntrada
  final replyForm = doc.querySelector('#formResponder');
  final canReply = replyForm != null;
  final replyAvailableRecipients = _extractComposeRecipients(doc);
  ComposeRecipientOption? replyDefaultRecipient;
  if (canReply) {
    final normSender = normalizeText(senderName);
    for (final rec in replyAvailableRecipients) {
      if (rec.contactType == 'tutores' || rec.contactType == 'alumnos') {
        continue;
      }
      if (normSender.isNotEmpty &&
          normalizeText(rec.displayName) == normSender) {
        replyDefaultRecipient = rec;
        break;
      }
    }
    if (replyDefaultRecipient == null) {
      final remIdMatch = RegExp(
        r'''addChip\(\s*['"]?(\d+)['"]?\s*,\s*['"]([^'"]+)['"]\s*,\s*['"]([a-zA-Z]+)['"]''',
      ).firstMatch(rawHtml);
      if (remIdMatch != null) {
        replyDefaultRecipient = ComposeRecipientOption(
          contactId: remIdMatch.group(1)!,
          displayName: cleanWhitespace(remIdMatch.group(2)!),
          contactType: remIdMatch.group(3)!,
        );
      }
    }
  }

  return MessageDetail(
    idComision: idComision,
    idMensaje: idMensaje,
    subject: subject.isEmpty ? '(Sin asunto)' : subject,
    senderName: senderName.isEmpty ? 'Remitente' : senderName,
    senderRole: senderRole,
    senderAvatarUrl: senderAvatarUrl,
    isTeacher: isTeacher,
    recipientsSummary: recipientsSummary,
    recipientsPopupUrl: recipientsPopupUrl,
    dateTime: dateTime,
    bodyHtml: bodyHtml,
    bodyPlainText: bodyPlainText,
    attachments: attachments,
    canReply: canReply,
    replyDefaultRecipient: replyDefaultRecipient,
    replyAvailableRecipients: replyAvailableRecipients,
  );
}

List<ComposeRecipientOption> _extractComposeRecipients(dynamic doc) {
  final options = <ComposeRecipientOption>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('#listaDestinatarios a[data-type]')) {
    final type = (a.attributes['data-type'] ?? '').trim();
    final id = (a.attributes['data-id'] ?? '').trim();
    if (type.isEmpty || id.isEmpty) continue;

    final clone = a.clone(true);
    for (final icon in clone.querySelectorAll('i.material-icons')) {
      icon.remove();
    }
    final name = cleanWhitespace(clone.text);
    if (name.isEmpty) continue;

    final roleLabel = switch (type) {
      'tutores' => 'Todos los docentes',
      'tutor' => 'Tutor/a',
      'grupo' => 'Grupo',
      'alumnos' => 'Todos los alumnos',
      'alumnosPresentes' => 'Alumnos presentes',
      _ => 'Alumno/a',
    };
    final key = '$type:$id';
    if (seen.add(key)) {
      options.add(
        ComposeRecipientOption(
          contactType: type,
          contactId: id,
          displayName: name,
          roleLabel: roleLabel,
        ),
      );
    }
  }
  return options;
}

/// Parser puro del formulario `GET /mensajeria/redactar/comision/{idComision}`
/// (Fase 3 — Redacción y borradores de Mensajería).
ComposeMessageFormData parseMensajeriaRedactarHtml(
  String rawHtml,
  String idComision,
) {
  final doc = html_parser.parse(rawHtml);
  final recipients = _extractComposeRecipients(doc);
  final initialSubject =
      (doc
                  .querySelector('input#asunto, input[name="asunto"]')
                  ?.attributes['value'] ??
              '')
          .trim();
  final rawBody = doc.querySelector('textarea#texto')?.text ?? '';
  final initialBodyText = cleanWhitespace(
    html_parser.parseFragment(rawBody).text ?? rawBody,
  );

  final preselected = <ComposeRecipientOption>[];
  for (final input in doc.querySelectorAll('input.inputDestinatario')) {
    final nameAttr = (input.attributes['name'] ?? '').replaceAll('[]', '');
    final val = (input.attributes['value'] ?? '').trim();
    if (nameAttr.isEmpty || val.isEmpty) continue;
    final match = recipients.where(
      (r) => r.contactType == nameAttr && r.contactId == val,
    );
    if (match.isNotEmpty) {
      preselected.add(match.first);
    } else {
      preselected.add(
        ComposeRecipientOption(
          contactType: nameAttr,
          contactId: val,
          displayName: '#$val',
        ),
      );
    }
  }

  return ComposeMessageFormData(
    idComision: idComision,
    recipients: recipients,
    initialSubject: initialSubject,
    initialBodyText: initialBodyText,
    preselectedRecipients: preselected,
  );
}

/// Parser puro de `GET /mensajeria/verDestinatariosEntrada/...`.
List<MessageRecipient> parseMensajeriaDestinatariosHtml(String rawHtml) {
  final doc = html_parser.parse(rawHtml);
  final recipients = <MessageRecipient>[];
  final seen = <String>{};

  for (final el in doc.querySelectorAll(
    'li, tr, .w3-tag, .w3-chip, .destinatario, div',
  )) {
    // Evitar contenedores padres grandes con muchos hijos
    if (el.children.length > 3) continue;
    final clone = el.clone(true);
    var roleType = 'alumno';
    for (final icon in clone.querySelectorAll('i.material-icons')) {
      final glyph = cleanWhitespace(icon.text);
      if (glyph == 'school') roleType = 'tutor';
      if (glyph == 'group') roleType = 'grupo';
      icon.remove();
    }
    if (el.classes.contains('w3-orange')) roleType = 'tutor';
    if (el.classes.contains('w3-green')) roleType = 'grupo';
    if (el.classes.contains('w3-red')) roleType = 'alumnos';

    final name = cleanWhitespace(clone.text);
    if (name.isEmpty ||
        name.length > 100 ||
        normalizeText(name) == 'destinatarios' ||
        normalizeText(name) == 'cerrar') {
      continue;
    }
    if (seen.add(name)) {
      recipients.add(MessageRecipient(name: name, roleType: roleType));
    }
  }

  return recipients;
}

/// Determina si el remitente de un mensaje coincide con algún docente (`Tutor/a`) cacheado.
bool isSenderTeacher(
  String senderName,
  Iterable<String> normalizedTeacherNames,
) {
  final normalizedSender = normalizeText(senderName);
  if (normalizedSender.isEmpty) return false;
  for (final teacher in normalizedTeacherNames) {
    if (teacher == normalizedSender) return true;
  }
  return false;
}

/// Detecta los mensajes automáticos generados por MIeL al corregir una entrega en Portafolio.
bool isPortfolioCorrectionMessage(InboxMessageSummary message) {
  final norm = normalizeText(message.subject);
  return norm == 'correccion' || norm.startsWith('correccion ');
}
