import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/models/miel_models.dart';
import '../../core/network/miel_client.dart';
import '../../core/network/miel_server_status_classifier.dart';
import '../../core/parsers/miel_parsers.dart';
import '../historico/historico_providers.dart';
import '../navigation/navigation_history_entry.dart';

/// Tipo de bandeja de Mensajería en MIeL.
enum MensajeriaBoxKind { entrada, salida, borradores, favoritos }

// --- Bfcache de sesión en memoria (Fase 12) ---
const Duration _kSessionHtmlCacheTtl = Duration(minutes: 2);

int _sessionBfCacheGeneration = -1;
final LinkedHashMap<String, ({String html, DateTime cachedAt})>
_sessionBfHtmlCache =
    LinkedHashMap<String, ({String html, DateTime cachedAt})>();
final Set<String> _forceLiveCacheKeys = <String>{};
final Set<String> _bfCacheExpectedKeys = <String>{};

/// Pre-carga una página HTML segura en el caché en memoria de la sesión
/// (por ejemplo tras una consulta de solo lectura realizada por `SyncEngine`).
void seedSessionHtmlCache(String cacheKey, String html) {
  if (cacheKey.isEmpty || html.isEmpty) return;
  _sessionBfHtmlCache.remove(cacheKey);
  _sessionBfHtmlCache[cacheKey] = (html: html, cachedAt: DateTime.now());
  while (_sessionBfHtmlCache.length > 40) {
    _sessionBfHtmlCache.remove(_sessionBfHtmlCache.keys.first);
  }
}

/// Limpia el caché HTML en memoria de la sesión (por ejemplo tras una escritura
/// o cuando la sincronización detecta novedades nuevas).
void clearSessionHtmlCache() {
  _sessionBfHtmlCache.clear();
}

/// Marca una o más claves para restauración garantizada desde el bfcache en memoria
/// al retroceder o avanzar en el historial de navegación (Fase 12).
void markBfCacheRestoreKeys(Iterable<String> keys) {
  _bfCacheExpectedKeys.addAll(keys);
}

/// Marca una o más claves para forzar consulta en vivo en la red ignorando el caché
/// pasivo (Ctrl + Shift + R / Ctrl + F5).
void markForceLiveCacheKeys(Iterable<String> keys) {
  _forceLiveCacheKeys.addAll(keys);
}

/// Resultado estructurado de una consulta HTML interactiva indicando si provino
/// de red en vivo o del caché local offline (Fase 9), y el contexto baseUrl (Fase 13).
class InteractiveHtmlFetchResult {
  const InteractiveHtmlFetchResult({
    required this.html,
    required this.fromCache,
    this.baseUrl = kMielBaseUrl,
    this.historicoTermId,
  });

  final String html;
  final bool fromCache;
  final String baseUrl;
  final String? historicoTermId;

  bool get isHistorical =>
      historicoTermId != null && historicoTermId!.isNotEmpty;
}

/// Ejecuta una consulta HTML interactiva con recuperación automática silenciosa
/// de sesión (Fase 5), aislamiento de MIeL Histórico (Fase 13) y contingencia/fallback
/// al caché local si MIeL está caído o no hay conexión a internet (Fase 9).
Future<InteractiveHtmlFetchResult> fetchInteractiveHtmlResultWithAuth(
  Ref ref,
  Future<String> Function(MielInteractiveReader reader) fetcher, {
  String? cacheKey,
  String idComision = '',
  String module = '',
}) async {
  MielHistoricalTerm? historicoTerm;
  try {
    historicoTerm = ref.watch(activeHistoricoTermProvider);
  } catch (_) {}
  final isHistorical = historicoTerm != null;
  final effectiveBaseUrl = historicoTerm?.baseUrl ?? kMielBaseUrl;
  final effectiveCacheKey = (cacheKey != null && isHistorical)
      ? 'historico:${historicoTerm.termId}:$cacheKey'
      : cacheKey;
  final effectiveDbComision = isHistorical
      ? 'historico:${historicoTerm.termId}:$idComision'
      : idComision;

  var offlineEnabled = false;
  var isAuthenticated = false;
  var maxCacheMb = 100;
  var serverStatus = MielServerStatus.online;
  try {
    final session = ref.read(appSessionProvider);
    offlineEnabled = session.offlineModeEnabled;
    isAuthenticated = session.isAuthenticated;
    maxCacheMb = session.offlineCacheMaxMb;
    serverStatus = session.serverStatus;
  } catch (_) {}

  final canUseOfflineCache = offlineEnabled && isAuthenticated;

  int sessionGen = 0;
  try {
    sessionGen = ref.watch(sessionGenerationProvider);
  } catch (_) {}
  if (_sessionBfCacheGeneration != sessionGen) {
    _sessionBfHtmlCache.clear();
    _forceLiveCacheKeys.clear();
    _bfCacheExpectedKeys.clear();
    _sessionBfCacheGeneration = sessionGen;
  }

  final isForceLive =
      effectiveCacheKey != null &&
      _forceLiveCacheKeys.remove(effectiveCacheKey);
  final now = DateTime.now();

  if (effectiveCacheKey != null && !isForceLive) {
    final isExpectedBf = _bfCacheExpectedKeys.remove(effectiveCacheKey);
    final inMemoryEntry = _sessionBfHtmlCache[effectiveCacheKey];
    final isFreshInMemory =
        inMemoryEntry != null &&
        now.difference(inMemoryEntry.cachedAt) < _kSessionHtmlCacheTtl;
    final isServerUnavailable =
        !isHistorical && serverStatus != MielServerStatus.online;
    if (inMemoryEntry != null &&
        (isExpectedBf ||
            isFreshInMemory ||
            (canUseOfflineCache && isServerUnavailable))) {
      _sessionBfHtmlCache.remove(effectiveCacheKey);
      _sessionBfHtmlCache[effectiveCacheKey] = inMemoryEntry;
      return InteractiveHtmlFetchResult(
        html: inMemoryEntry.html,
        fromCache: true,
        baseUrl: effectiveBaseUrl,
        historicoTermId: historicoTerm?.termId,
      );
    }
  }

  void tryReportStatus(MielServerStatus status) {
    if (isHistorical) return;
    try {
      ref.read(appSessionProvider.notifier).reportServerStatus(status);
    } catch (_) {}
  }

  Future<InteractiveHtmlFetchResult?> tryReadOfflineCache() async {
    if (!canUseOfflineCache || effectiveCacheKey == null) return null;
    final db = ref.read(databaseProvider);
    final cached = await db.getOfflinePage(effectiveCacheKey);
    if (cached != null && cached.htmlContent.isNotEmpty) {
      _sessionBfHtmlCache.remove(effectiveCacheKey);
      _sessionBfHtmlCache[effectiveCacheKey] = (
        html: cached.htmlContent,
        cachedAt: DateTime.now(),
      );
      return InteractiveHtmlFetchResult(
        html: cached.htmlContent,
        fromCache: true,
        baseUrl: effectiveBaseUrl,
        historicoTermId: historicoTerm?.termId,
      );
    }
    return null;
  }

  // Si ya sabemos que MIeL o el dispositivo está sin conexión y no es forceLive,
  // servir inmediatamente desde SQLite en lugar de esperar el timeout de red.
  if (!isHistorical &&
      !isForceLive &&
      canUseOfflineCache &&
      serverStatus != MielServerStatus.online) {
    final cached = await tryReadOfflineCache();
    if (cached != null) return cached;
  }

  try {
    final MielInteractiveReader reader = isHistorical
        ? ref
              .read(historicoSessionsProvider.notifier)
              .readerForTerm(historicoTerm)
        : await ref.read(mielInteractiveReaderProvider.future);
    var html = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => fetcher(reader),
    );

    if (isLikelyLoginRedirectHtml(html)) {
      final recovered = await runWithMielRequestPriority(
        MielRequestPriority.high,
        () => isHistorical
            ? ref
                  .read(historicoSessionsProvider.notifier)
                  .recoverSessionIfNeeded(historicoTerm!)
            : _recoverInteractiveSession(ref, reader),
      );
      if (recovered) {
        html = await runWithMielRequestPriority(
          MielRequestPriority.high,
          () => fetcher(reader),
        );
      }
      if (isLikelyLoginRedirectHtml(html)) {
        throw const MielSessionExpiredException();
      }
    }

    if (isLikelyMielMaintenanceHtml(html)) {
      throw const HttpException(
        'MIeL devolvió página de mantenimiento o error HTTP',
      );
    }

    tryReportStatus(MielServerStatus.online);

    if (effectiveCacheKey != null &&
        html.isNotEmpty &&
        !isLikelyLoginRedirectHtml(html)) {
      _sessionBfHtmlCache.remove(effectiveCacheKey);
      _sessionBfHtmlCache[effectiveCacheKey] = (
        html: html,
        cachedAt: DateTime.now(),
      );
      while (_sessionBfHtmlCache.length > 40) {
        _sessionBfHtmlCache.remove(_sessionBfHtmlCache.keys.first);
      }
    }

    // Si el modo offline está activo con sesión autenticada y hay cacheKey, persistir copia local
    if (canUseOfflineCache &&
        effectiveCacheKey != null &&
        html.isNotEmpty &&
        !isLikelyLoginRedirectHtml(html)) {
      try {
        final db = ref.read(databaseProvider);
        final mediaService = ref.read(offlineMediaServiceProvider);
        unawaited(() async {
          try {
            final mediaBytes = await mediaService.getTotalCachedMediaBytes();
            await db.putOfflinePage(
              cacheKey: effectiveCacheKey,
              idComision: effectiveDbComision,
              module: module,
              htmlContent: html,
              maxCacheMb: maxCacheMb,
              reservedBytes: mediaBytes,
            );
          } catch (_) {}
        }());
      } catch (_) {}
    }

    return InteractiveHtmlFetchResult(
      html: html,
      fromCache: false,
      baseUrl: effectiveBaseUrl,
      historicoTermId: historicoTerm?.termId,
    );
  } on MielSessionExpiredException {
    // Si la recuperación falló porque MIeL se cayó o no hay internet, degradar al caché local
    var isOfflineNow = false;
    if (!isHistorical) {
      try {
        isOfflineNow =
            ref.read(appSessionProvider).serverStatus !=
            MielServerStatus.online;
      } catch (_) {}
    }

    if (isOfflineNow) {
      final cached = await tryReadOfflineCache();
      if (cached != null) return cached;
    }
    rethrow;
  } catch (error) {
    final status = classifyMielNetworkError(error);
    tryReportStatus(status);

    final cached = await tryReadOfflineCache();
    if (cached != null) return cached;
    rethrow;
  }
}

/// Wrapper compatible que devuelve directamente el HTML de [fetchInteractiveHtmlResultWithAuth].
Future<String> fetchInteractiveHtmlWithAuth(
  Ref ref,
  Future<String> Function(MielInteractiveReader reader) fetcher, {
  String? cacheKey,
  String idComision = '',
  String module = '',
}) async {
  final result = await fetchInteractiveHtmlResultWithAuth(
    ref,
    fetcher,
    cacheKey: cacheKey,
    idComision: idComision,
    module: module,
  );
  return result.html;
}

/// Recupera la sesión silenciosamente priorizando `AppSessionController.ensureActiveSession`
/// (y con fallback limpio si un test de widget aislado no inicializa el controlador).
Future<bool> _recoverInteractiveSession(
  Ref ref,
  MielInteractiveReader reader,
) async {
  try {
    if (await reader.isLogged()) return true;
  } catch (_) {}

  try {
    final ok = await ref
        .read(appSessionProvider.notifier)
        .ensureActiveSession(forceRelogin: true);
    if (ok) return true;
  } catch (_) {}

  try {
    final creds = await ref
        .read(appSessionProvider.notifier)
        .loadActiveCredentials();
    if (creds != null) {
      final loginRes = await reader.login(
        creds.username,
        creds.password,
        remember: true,
      );
      return loginRes.isSuccess;
    }
  } catch (_) {}
  return false;
}

/// Ejecuta una operación de escritura de **Fase 3** (`MielWriter`) con reconexión
/// automática silenciosa (Fase 5) si la sesión expiró en MIeL.
///
/// Si MIeL está caído o el dispositivo está desconectado (Fase 9), interrumpe
/// el envío de inmediato con un mensaje informativo para no colgarse en timeouts.
Future<T> runMielWriteWithAuth<T>(
  WidgetRef ref,
  Future<T> Function(MielWriter writer) action,
) async {
  try {
    final session = ref.read(appSessionProvider);
    if (session.serverStatus != MielServerStatus.online) {
      throw const HttpException(
        'No se puede enviar en este momento: los servidores de MIeL no responden o no hay conexión a internet.',
      );
    }
  } catch (e) {
    if (e is HttpException) rethrow;
  }

  final writer = await ref.read(mielWriterProvider.future);
  try {
    final result = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => action(writer),
    );
    clearSessionHtmlCache();
    return result;
  } on MielSessionExpiredException {
    final ok = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => ref
          .read(appSessionProvider.notifier)
          .ensureActiveSession(forceRelogin: true),
    );
    if (!ok) rethrow;
    final result = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => action(writer),
    );
    clearSessionHtmlCache();
    return result;
  } catch (e) {
    if (e is DioException ||
        e is SocketException ||
        e is TimeoutException ||
        e is HandshakeException ||
        e is TlsException ||
        e is HttpException) {
      try {
        ref
            .read(appSessionProvider.notifier)
            .reportServerStatus(classifyMielNetworkError(e));
      } catch (_) {}
    }
    rethrow;
  }
}

/// Obtiene el formulario de redacción (`/mensajeria/redactar/comision/{id}`)
/// con la lista real de destinatarios (`tutores`, `tutor`, `alumno`, `grupo`).
final mensajeriaRedactarFormProvider = FutureProvider.autoDispose
    .family<ComposeMessageFormData, String>((ref, idComision) async {
      final cacheKey = 'mensajeria:redactar:$idComision';
      final isForceLive = _forceLiveCacheKeys.remove(cacheKey);
      final cachedEntry = _sessionBfHtmlCache[cacheKey];
      if (!isForceLive &&
          cachedEntry != null &&
          DateTime.now().difference(cachedEntry.cachedAt) <
              const Duration(minutes: 5)) {
        return parseMensajeriaRedactarHtml(cachedEntry.html, idComision);
      }

      final writer = await ref.read(mielWriterProvider.future);
      try {
        var html = await runWithMielRequestPriority(
          MielRequestPriority.high,
          () => writer.fetchMensajeriaRedactarHtml(idComision),
        );
        if (isLikelyLoginRedirectHtml(html)) {
          final reader = await ref.read(mielInteractiveReaderProvider.future);
          final recovered = await runWithMielRequestPriority(
            MielRequestPriority.high,
            () => _recoverInteractiveSession(ref, reader),
          );
          if (recovered) {
            html = await runWithMielRequestPriority(
              MielRequestPriority.high,
              () => writer.fetchMensajeriaRedactarHtml(idComision),
            );
          }
        }
        if (isLikelyMielMaintenanceHtml(html)) {
          throw const HttpException(
            'MIeL devolvió página de mantenimiento o error HTTP',
          );
        }
        if (html.isNotEmpty && !isLikelyLoginRedirectHtml(html)) {
          _sessionBfHtmlCache.remove(cacheKey);
          _sessionBfHtmlCache[cacheKey] = (
            html: html,
            cachedAt: DateTime.now(),
          );
        }
        return parseMensajeriaRedactarHtml(html, idComision);
      } catch (e) {
        try {
          ref
              .read(appSessionProvider.notifier)
              .reportServerStatus(classifyMielNetworkError(e));
        } catch (_) {}
        rethrow;
      }
    });

// --- Contenidos Providers ---

final contenidosPageProvider = FutureProvider.autoDispose
    .family<ContentPageData, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchContenidosHtml(idComision),
        cacheKey: 'contenidos:$idComision',
        idComision: idComision,
        module: 'contenidos',
      );
      final page = parseContenidosPageHtml(
        result.html,
        idComision,
        baseUrl: result.baseUrl,
      );
      // Solo limpiar el badge local si la consulta llegó efectivamente al servidor de MIeL actual
      if (!result.fromCache && !result.isHistorical) {
        await ref.read(databaseProvider).clearContenidosBadge(idComision);
      }
      return page;
    });

final contenidosGlosarioProvider = FutureProvider.autoDispose
    .family<GlossaryPageData, ({String idComision, String? letra})>((
      ref,
      arg,
    ) async {
      final html = await fetchInteractiveHtmlWithAuth(
        ref,
        (r) => r.fetchContenidosGlosarioHtml(arg.idComision, letra: arg.letra),
        cacheKey: 'contenidos:glosario:${arg.idComision}:${arg.letra ?? 'all'}',
        idComision: arg.idComision,
        module: 'contenidos',
      );
      return parseContenidosGlosarioHtml(html);
    });

final contenidosFaqProvider = FutureProvider.autoDispose
    .family<List<FaqItem>, String>((ref, idComision) async {
      final html = await fetchInteractiveHtmlWithAuth(
        ref,
        (r) => r.fetchContenidosFaqHtml(idComision),
        cacheKey: 'contenidos:faq:$idComision',
        idComision: idComision,
        module: 'contenidos',
      );
      return parseContenidosFaqHtml(html);
    });

// --- Portafolio Providers ---

final portafolioPracticasProvider = FutureProvider.autoDispose
    .family<List<PortfolioPractice>, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchPortafolioPracticasHtml(idComision),
        cacheKey: 'portafolio:practicas:$idComision',
        idComision: idComision,
        module: 'portafolio',
      );
      return parsePortafolioPracticasHtml(
        result.html,
        idComision,
        baseUrl: result.baseUrl,
      );
    });

final portafolioEntregasDetalleProvider = FutureProvider.autoDispose
    .family<PortfolioPracticeDetail, ({String idComision, String idPractica})>((
      ref,
      arg,
    ) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchPortafolioEntregasHtml(arg.idComision, arg.idPractica),
        cacheKey: 'portafolio:entregas:${arg.idComision}:${arg.idPractica}',
        idComision: arg.idComision,
        module: 'portafolio',
      );
      return parsePortafolioEntregasDetalleHtml(
        result.html,
        arg.idComision,
        arg.idPractica,
        baseUrl: result.baseUrl,
      );
    });

final portafolioArchivosEnviadosProvider = FutureProvider.autoDispose
    .family<List<PortfolioSentFile>, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchPortafolioArchivosEnviadosHtml(idComision),
        cacheKey: 'portafolio:archivos:$idComision',
        idComision: idComision,
        module: 'portafolio',
      );
      return parsePortafolioArchivosEnviadosHtml(
        result.html,
        baseUrl: result.baseUrl,
      );
    });

final portafolioGruposProvider = FutureProvider.autoDispose
    .family<List<PortfolioGroup>, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchPortafolioGruposHtml(idComision),
        cacheKey: 'portafolio:grupos:$idComision',
        idComision: idComision,
        module: 'portafolio',
      );
      return parsePortafolioGruposHtml(result.html, baseUrl: result.baseUrl);
    });

final portafolioNotasProvider = FutureProvider.autoDispose
    .family<PortfolioGradesData, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchPortafolioNotasHtml(idComision),
        cacheKey: 'portafolio:notas:$idComision',
        idComision: idComision,
        module: 'portafolio',
      );
      return parsePortafolioNotasHtml(result.html, baseUrl: result.baseUrl);
    });

final portafolioCompetenciasProvider = FutureProvider.autoDispose
    .family<PortfolioCompetenciesData, String>((ref, idComision) async {
      final html = await fetchInteractiveHtmlWithAuth(
        ref,
        (r) => r.fetchPortafolioCompetenciasHtml(idComision),
        cacheKey: 'portafolio:competencias:$idComision',
        idComision: idComision,
        module: 'portafolio',
      );
      return parsePortafolioCompetenciasHtml(html);
    });

// --- Mensajería Providers ---

final mensajeriaBandejaProvider = FutureProvider.autoDispose
    .family<
      MessageBoxPageData,
      ({String idComision, MensajeriaBoxKind box, int page})
    >((ref, arg) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) {
          switch (arg.box) {
            case MensajeriaBoxKind.entrada:
              return r.fetchMensajeriaEntradaPageHtml(
                arg.idComision,
                page: arg.page,
              );
            case MensajeriaBoxKind.salida:
              return r.fetchMensajeriaSalidaHtml(
                arg.idComision,
                page: arg.page,
              );
            case MensajeriaBoxKind.borradores:
              return r.fetchMensajeriaBorradoresHtml(
                arg.idComision,
                page: arg.page,
              );
            case MensajeriaBoxKind.favoritos:
              return r.fetchMensajeriaFavoritosHtml(
                arg.idComision,
                page: arg.page,
              );
          }
        },
        cacheKey: 'mensajeria:${arg.box.name}:${arg.idComision}:p${arg.page}',
        idComision: arg.idComision,
        module: 'mensajeria',
      );
      return parseMensajeriaBandejaHtml(
        result.html,
        arg.idComision,
        isOutbox: arg.box == MensajeriaBoxKind.salida,
        baseUrl: result.baseUrl,
      );
    });

/// Bandeja de entrada unificada (modo solo lectura: solo lee `/mensajeria/entrada/comision/{id}`,
/// jamás llama a `/verEntrada/`).
final mensajeriaUnifiedInboxProvider =
    FutureProvider.autoDispose<List<InboxMessageSummary>>((ref) async {
      final db = ref.read(databaseProvider);
      final allSubjects = await db.getAllSubjects();
      final activeSubjects = allSubjects
          .where(
            (s) =>
                s.hasMensajeria &&
                (s.localVisibilityOverride == 1 ||
                    (s.localVisibilityOverride != -1 && !s.isHiddenInMiel)),
          )
          .toList();

      final combined = <InboxMessageSummary>[];
      for (final subject in activeSubjects) {
        try {
          final html = await fetchInteractiveHtmlWithAuth(
            ref,
            (r) => r.fetchMensajeriaEntradaPageHtml(subject.idComision),
            cacheKey: 'mensajeria:entrada:${subject.idComision}:p1',
            idComision: subject.idComision,
            module: 'mensajeria',
          );
          final page = parseMensajeriaBandejaHtml(html, subject.idComision);
          for (final msg in page.messages) {
            combined.add(msg.copyWith(subjectNameLabel: subject.name));
          }
        } catch (_) {
          // Si una comisión falla puntualmente, continuar con las demás.
        }
      }
      return combined;
    });

final mensajeriaDetalleProvider = FutureProvider.autoDispose
    .family<
      MessageDetail,
      ({String idComision, String idMensaje, String detailUrl, bool wasUnread})
    >((ref, arg) async {
      final url = arg.detailUrl.isNotEmpty
          ? arg.detailUrl
          : '/mensajeria/verEntrada/comision/${arg.idComision}/pag/1/from/entrada/id/${arg.idMensaje}';
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchMensajeriaDetalleHtml(url),
        cacheKey: 'mensajeria:detalle:${arg.idComision}:${arg.idMensaje}',
        idComision: arg.idComision,
        module: 'mensajeria',
      );
      final detail = parseMensajeriaDetalleHtml(
        result.html,
        arg.idComision,
        arg.idMensaje,
        baseUrl: result.baseUrl,
      );
      if (arg.wasUnread && !result.fromCache && !result.isHistorical) {
        await ref.read(databaseProvider).decrementMensajesBadge(arg.idComision);
      }
      return detail;
    });

final mensajeriaDestinatariosProvider = FutureProvider.autoDispose
    .family<List<MessageRecipient>, String>((ref, url) async {
      if (url.isEmpty) return const [];
      final extractedComision =
          RegExp(r'/comision/(\d+)').firstMatch(url)?.group(1) ?? '';
      final html = await fetchInteractiveHtmlWithAuth(
        ref,
        (r) => r.fetchMensajeriaDestinatariosHtml(url),
        cacheKey: 'mensajeria:destinatarios:$url',
        idComision: extractedComision,
        module: 'mensajeria',
      );
      return parseMensajeriaDestinatariosHtml(html);
    });

// --- Foros Providers ---

final foroTemasProvider = FutureProvider.autoDispose
    .family<List<ForumTopicSummary>, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchForoTemasHtml(idComision),
        cacheKey: 'foro:temas:$idComision',
        idComision: idComision,
        module: 'forov2',
      );
      return parseForoTemasHtml(
        result.html,
        idComision,
        baseUrl: result.baseUrl,
      );
    });

final foroMensajesProvider = FutureProvider.autoDispose
    .family<
      ForumThreadData,
      ({String idComision, String idTema, int unreadBadge})
    >((ref, arg) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchForoMensajesHtml(arg.idComision, arg.idTema),
        cacheKey: 'foro:mensajes:${arg.idComision}:${arg.idTema}',
        idComision: arg.idComision,
        module: 'forov2',
      );
      final thread = parseForoMensajesHtml(
        result.html,
        arg.idComision,
        arg.idTema,
        baseUrl: result.baseUrl,
      );
      if (arg.unreadBadge > 0 && !result.fromCache && !result.isHistorical) {
        await ref
            .read(databaseProvider)
            .decrementForoBadge(arg.idComision, arg.unreadBadge);
      }
      return thread;
    });

// --- Módulos Secundarios Providers ---

final evaluacionesListProvider = FutureProvider.autoDispose
    .family<List<EvaluationItem>, String>((ref, idComision) async {
      final html = await fetchInteractiveHtmlWithAuth(
        ref,
        (r) => r.fetchEvaluacionesHtml(idComision),
        cacheKey: 'evaluaciones:$idComision',
        idComision: idComision,
        module: 'evaluacion',
      );
      return parseEvaluacionesHtml(html, idComision);
    });

final encuestasListProvider = FutureProvider.autoDispose
    .family<List<SurveyItem>, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchEncuestasHtml(idComision),
        cacheKey: 'encuestas:$idComision',
        idComision: idComision,
        module: 'encuestas',
      );
      return parseEncuestasHtml(
        result.html,
        idComision,
        baseUrl: result.baseUrl,
      );
    });

final autoguiaListProvider = FutureProvider.autoDispose
    .family<List<AutoguiaModule>, String>((ref, idComision) async {
      final result = await fetchInteractiveHtmlResultWithAuth(
        ref,
        (r) => r.fetchAutoguiaHtml(idComision),
        cacheKey: 'autoguia:$idComision',
        idComision: idComision,
        module: 'autoguia',
      );
      return parseAutoguiaHtml(
        result.html,
        idComision,
        baseUrl: result.baseUrl,
      );
    });

// --- Caché en memoria y disco para imágenes autenticadas de Foros y perfiles ---

int _authenticatedImageCacheGeneration = -1;
final Map<String, Uint8List> _authenticatedImageMemoryCache =
    <String, Uint8List>{};

final authenticatedImageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, url) async {
      final sessionGen = ref.watch(sessionGenerationProvider);
      if (_authenticatedImageCacheGeneration != sessionGen) {
        _authenticatedImageMemoryCache.clear();
        _authenticatedImageCacheGeneration = sessionGen;
      }

      final cached = _authenticatedImageMemoryCache[url];
      if (cached != null) return cached;

      var canUseDiskCache = false;
      var maxCacheMb = 100;
      try {
        final session = ref.read(appSessionProvider);
        canUseDiskCache = session.offlineModeEnabled && session.isAuthenticated;
        maxCacheMb = session.offlineCacheMaxMb;
      } catch (_) {}

      if (canUseDiskCache) {
        final mediaService = ref.read(offlineMediaServiceProvider);
        final diskCached = await mediaService.getCachedImageBytes(url);
        if (diskCached != null) {
          _authenticatedImageMemoryCache[url] = diskCached;
          return diskCached;
        }
      }

      try {
        final urlUri = Uri.tryParse(url);
        final isHistoricoHost =
            urlUri?.host.toLowerCase() == 'mielhistorico.unlam.edu.ar';
        String? historicoTermId = extractHistoricoTermIdFromUrl(url);
        if (historicoTermId == null && isHistoricoHost) {
          try {
            historicoTermId = ref.read(activeHistoricoTermIdProvider);
          } catch (_) {}
        }
        final MielInteractiveReader reader = historicoTermId != null
            ? ref
                  .read(historicoSessionsProvider.notifier)
                  .readerForTermId(historicoTermId)
            : await ref.read(mielInteractiveReaderProvider.future);
        final bytes = await reader.downloadAuthenticatedBytes(url);
        if (_authenticatedImageCacheGeneration != sessionGen) {
          return bytes;
        }
        if (_authenticatedImageMemoryCache.length >= 64) {
          _authenticatedImageMemoryCache.remove(
            _authenticatedImageMemoryCache.keys.first,
          );
        }
        _authenticatedImageMemoryCache[url] = bytes;

        if (canUseDiskCache) {
          final mediaService = ref.read(offlineMediaServiceProvider);
          final maxMediaBytes = (maxCacheMb * 1024 * 1024 * 0.6).round();
          unawaited(
            mediaService.saveCachedImageBytes(
              url,
              bytes,
              maxTotalBytes: maxMediaBytes,
            ),
          );
        }

        return bytes;
      } catch (e) {
        if (canUseDiskCache) {
          final mediaService = ref.read(offlineMediaServiceProvider);
          final diskFallback = await mediaService.getCachedImageBytes(url);
          if (diskFallback != null) {
            return diskFallback;
          }
        }
        rethrow;
      }
    });

/// Invalida únicamente los providers correspondientes a la ruta activa ante recargas
/// de usuario (F5 / Ctrl + R / Ctrl + Shift + R) evitando peticiones redundantes (Fase 12).
void invalidateRouteProviders(
  WidgetRef ref,
  NavigationHistoryEntry entry, {
  bool forceLive = false,
}) {
  if (entry.section == BrowserShellSection.home ||
      entry.section == BrowserShellSection.novedades) {
    ref.read(appSessionProvider.notifier).syncNow(includeCycle2: true);
    return;
  }

  if (entry.section == BrowserShellSection.historico) {
    final term = ref.read(activeHistoricoTermProvider);
    if (term != null) {
      unawaited(
        ref
            .read(historicoSessionsProvider.notifier)
            .loadTerm(term, forceRefresh: true),
      );
    }
    return;
  }

  if (entry.section == BrowserShellSection.ajustes ||
      entry.section == BrowserShellSection.respaldo ||
      entry.subjectId == null ||
      entry.subjectId!.isEmpty) {
    return;
  }

  final sId = entry.subjectId!;
  final keyPrefix = entry.isHistorical
      ? 'historico:${entry.historicoTermId!}:'
      : '';

  void evict(String key) {
    final fullKey = '$keyPrefix$key';
    _sessionBfHtmlCache.remove(fullKey);
    if (forceLive) {
      markForceLiveCacheKeys([fullKey]);
    }
  }

  switch (entry.tool) {
    case MielToolKind.contenidos:
      evict('contenidos:$sId');
      ref.invalidate(contenidosPageProvider(sId));
      break;

    case MielToolKind.portafolio:
      if (entry.portafolioPractice != null) {
        evict(
          'portafolio:entregas:$sId:${entry.portafolioPractice!.idPractica}',
        );
        ref.invalidate(
          portafolioEntregasDetalleProvider((
            idComision: sId,
            idPractica: entry.portafolioPractice!.idPractica,
          )),
        );
      } else {
        switch (entry.moduleSectionIndex) {
          case 1:
            evict('portafolio:archivos:$sId');
            ref.invalidate(portafolioArchivosEnviadosProvider(sId));
            break;
          case 2:
            evict('portafolio:grupos:$sId');
            ref.invalidate(portafolioGruposProvider(sId));
            break;
          case 3:
            evict('portafolio:notas:$sId');
            evict('portafolio:competencias:$sId');
            ref.invalidate(portafolioNotasProvider(sId));
            ref.invalidate(portafolioCompetenciasProvider(sId));
            break;
          default:
            evict('portafolio:practicas:$sId');
            ref.invalidate(portafolioPracticasProvider(sId));
            break;
        }
      }
      break;

    case MielToolKind.mensajeria:
      if (entry.mensajeriaState.selectedMessage != null) {
        final msg = entry.mensajeriaState.selectedMessage!;
        evict('mensajeria:detalle:${msg.idComision}:${msg.idMensaje}');
        ref.invalidate(
          mensajeriaDetalleProvider((
            idComision: msg.idComision,
            idMensaje: msg.idMensaje,
            detailUrl: msg.detailUrl,
            wasUnread: false,
          )),
        );
      } else if (entry.mensajeriaState.inlineComposeMode ||
          entry.moduleSectionIndex == 0) {
        evict('mensajeria:redactar:$sId');
        ref.invalidate(mensajeriaRedactarFormProvider(sId));
      } else if (entry.mensajeriaState.unifiedCrossSubjectMode) {
        clearSessionHtmlCache();
        ref.invalidate(mensajeriaUnifiedInboxProvider);
      } else {
        final boxKind = switch (entry.moduleSectionIndex) {
          2 => MensajeriaBoxKind.salida,
          3 => MensajeriaBoxKind.borradores,
          4 => MensajeriaBoxKind.favoritos,
          _ => MensajeriaBoxKind.entrada,
        };
        evict('mensajeria:${boxKind.name}:$sId:p${entry.mensajeriaState.page}');
        ref.invalidate(
          mensajeriaBandejaProvider((
            idComision: sId,
            box: boxKind,
            page: entry.mensajeriaState.page,
          )),
        );
      }
      break;

    case MielToolKind.foro:
      if (entry.foroTopicId != null) {
        evict('foro:mensajes:$sId:${entry.foroTopicId}');
        ref.invalidate(
          foroMensajesProvider((
            idComision: sId,
            idTema: entry.foroTopicId!,
            unreadBadge: 0,
          )),
        );
      } else {
        evict('foro:temas:$sId');
        ref.invalidate(foroTemasProvider(sId));
      }
      break;

    case MielToolKind.evaluacion:
      evict('evaluaciones:$sId');
      ref.invalidate(evaluacionesListProvider(sId));
      break;

    case MielToolKind.encuestas:
      evict('encuestas:$sId');
      ref.invalidate(encuestasListProvider(sId));
      break;

    case MielToolKind.autoguia:
    case MielToolKind.chat:
      evict('autoguia:$sId');
      ref.invalidate(autoguiaListProvider(sId));
      break;
  }
}
