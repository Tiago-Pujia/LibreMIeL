import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/models/miel_models.dart';
import '../../core/network/miel_client.dart';
import '../../core/network/miel_server_status_classifier.dart';
import '../../core/parsers/miel_parsers.dart';
import '../../core/storage/app_database.dart';
import '../navigation/navigation_history_controller.dart';

/// TTL del caché local del índice público `https://mielhistorico.unlam.edu.ar/`.
const Duration kHistoricoIndexCacheTtl = Duration(hours: 24);

/// TTL del caché local de períodos cursados detectados para la cuenta activa.
const Duration kHistoricoDiscoveryCacheTtl = Duration(days: 7);

/// Función inyectable para descargar el índice público de MIeL Histórico (testeable sin red).
final historicoIndexFetcherProvider = Provider<Future<String> Function()>((
  ref,
) {
  return () => fetchMielHistoricoIndexHtml();
});

/// Fábrica inyectable de clientes HTTP aislados (con `CookieJar` propio) por período histórico.
final historicoClientFactoryProvider =
    Provider<MielInteractiveReader Function(MielHistoricalTerm term)>((ref) {
      return DioMielClient.createForHistoricalTerm;
    });

/// Obtiene dinámicamente la lista de cuatrimestres y cursos de ingreso disponibles
/// en `https://mielhistorico.unlam.edu.ar/`, con caché local en SQLite (`AppSettings`)
/// de 24 h para tolerar caídas temporales o nuevos cuatrimestres archivados.
final historicoTermsProvider = FutureProvider<List<MielHistoricalTerm>>((
  ref,
) async {
  final db = ref.read(databaseProvider);
  final fetcher = ref.read(historicoIndexFetcherProvider);

  String? cachedHtml;
  DateTime? cachedAt;
  try {
    cachedHtml = await db.getSetting(SettingKeys.historicoIndexHtml);
    final rawAt = await db.getSetting(SettingKeys.historicoIndexFetchedAt);
    if (rawAt != null && rawAt.isNotEmpty) {
      cachedAt = DateTime.tryParse(rawAt);
    }
  } catch (_) {}

  final cachedTerms = (cachedHtml != null && cachedHtml.isNotEmpty)
      ? parseMielHistoricoIndexHtml(cachedHtml)
      : const <MielHistoricalTerm>[];

  final isFresh =
      cachedTerms.isNotEmpty &&
      cachedAt != null &&
      DateTime.now().difference(cachedAt) < kHistoricoIndexCacheTtl;
  if (isFresh) {
    return cachedTerms;
  }

  try {
    final html = await fetcher();
    final parsed = parseMielHistoricoIndexHtml(html);
    if (parsed.isNotEmpty) {
      try {
        await db.setSetting(SettingKeys.historicoIndexHtml, html);
        await db.setSetting(
          SettingKeys.historicoIndexFetchedAt,
          DateTime.now().toIso8601String(),
        );
      } catch (_) {}
      return parsed;
    }
  } catch (_) {
    if (cachedTerms.isNotEmpty) {
      return cachedTerms;
    }
    rethrow;
  }

  return cachedTerms;
});

/// Identificador del período histórico actualmente navegado (`null` cuando se está en MIeL actual),
/// derivado directamente de la entrada activa del historial de navegación.
final activeHistoricoTermIdProvider = Provider<String?>((ref) {
  return ref.watch(
    navigationHistoryProvider.select((s) => s.current.historicoTermId),
  );
});

/// Metadatos del período histórico actualmente navegado (`null` cuando se está en MIeL actual).
final activeHistoricoTermProvider = Provider<MielHistoricalTerm?>((ref) {
  final termId = ref.watch(activeHistoricoTermIdProvider);
  if (termId == null || termId.isEmpty) return null;

  final terms =
      ref.watch(historicoTermsProvider).value ?? const <MielHistoricalTerm>[];
  for (final t in terms) {
    if (t.termId == termId) return t;
  }
  return MielHistoricalTerm(
    termId: termId,
    label: termId,
    shortLabel: termId,
    groupTitle: 'MIeL Histórico',
    baseUrl: '$kMielHistoricoBaseUrl/$termId',
    isIngreso: termId.toUpperCase().startsWith('INGRESO'),
  );
});

/// Estado de autenticación y carga de un período específico en MIeL Histórico.
enum HistoricoTermAuthStatus {
  idle,
  loading,
  authenticated,
  needsHistoricalPassword,
  accountBlocked,
  error,
}

/// Snapshot en memoria de la consulta de un período histórico (jamás escrito en tabla `Subjects`).
@immutable
class HistoricoTermSessionState {
  const HistoricoTermSessionState({
    required this.term,
    this.status = HistoricoTermAuthStatus.idle,
    this.subjects = const <Subject>[],
    this.studentName = '',
    this.errorMessage,
    this.authErrorCode,
    this.hasCustomPassword = false,
    this.lastLoadedAt,
  });

  final MielHistoricalTerm term;
  final HistoricoTermAuthStatus status;
  final List<Subject> subjects;
  final String studentName;
  final String? errorMessage;
  final int? authErrorCode;
  final bool hasCustomPassword;
  final DateTime? lastLoadedAt;

  bool get isLoading => status == HistoricoTermAuthStatus.loading;
  bool get isAuthenticated => status == HistoricoTermAuthStatus.authenticated;
  bool get needsPassword =>
      status == HistoricoTermAuthStatus.needsHistoricalPassword;
  bool get isBlocked => status == HistoricoTermAuthStatus.accountBlocked;

  HistoricoTermSessionState copyWith({
    MielHistoricalTerm? term,
    HistoricoTermAuthStatus? status,
    List<Subject>? subjects,
    String? studentName,
    String? errorMessage,
    bool clearErrorMessage = false,
    int? authErrorCode,
    bool clearAuthErrorCode = false,
    bool? hasCustomPassword,
    DateTime? lastLoadedAt,
  }) {
    return HistoricoTermSessionState(
      term: term ?? this.term,
      status: status ?? this.status,
      subjects: subjects ?? this.subjects,
      studentName: studentName ?? this.studentName,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      authErrorCode: clearAuthErrorCode
          ? null
          : (authErrorCode ?? this.authErrorCode),
      hasCustomPassword: hasCustomPassword ?? this.hasCustomPassword,
      lastLoadedAt: lastLoadedAt ?? this.lastLoadedAt,
    );
  }
}

/// Convierte un resumen parseado de `/principal/interno/` histórico a un objeto [Subject]
/// estrictamente en memoria (sin insertarlo jamás en SQLite `Subjects`).
Subject historicalSummaryToSubject(MielSubjectBadgeSummary summary, int index) {
  return Subject(
    idComision: summary.idComision,
    name: summary.name,
    subjectCode: summary.subjectCode,
    commissionCode: summary.commissionCode,
    roleLabel: summary.roleLabel,
    isHiddenInMiel: summary.isHidden,
    muted: true,
    notifyContenidos: false,
    notifyPortafolio: false,
    notifyMensajeria: false,
    notifyForos: false,
    notifyEvaluacion: false,
    hasContenidos: summary.hasContenidos,
    hasAutoguia: summary.hasAutoguia,
    hasPortafolio: summary.hasPortafolio,
    hasMensajeria: summary.hasMensajeria,
    hasForo: summary.hasForo,
    hasChat: summary.hasChat,
    hasEncuestas: summary.hasEncuestas,
    hasEvaluacion: summary.hasEvaluacion,
    // En modo histórico solo lectura no mostramos badges rojos de novedades pendientes.
    lastContenidosBadge: 0,
    lastMensajesBadge: 0,
    lastForoBadge: 0,
    sortOrder: index,
    localVisibilityOverride: 0,
    lastSyncedAt: DateTime.now(),
  );
}

/// Gestiona clientes HTTP, `CookieJar`s aislados por `{TERM}`, contraseñas históricas
/// en memoria y estado de materias de MIeL Histórico, totalmente desacoplado de
/// `SyncEngine`, `Subjects` y las credenciales principales de `miel.unlam.edu.ar`.
class HistoricoSessionsController
    extends Notifier<Map<String, HistoricoTermSessionState>> {
  final Map<String, MielInteractiveReader> _readers =
      <String, MielInteractiveReader>{};
  final Map<String, String> _customPasswords = <String, String>{};
  final Map<String, Future<void>> _inFlightLoads = <String, Future<void>>{};
  int _generation = 0;

  @override
  Map<String, HistoricoTermSessionState> build() {
    ref.onDispose(() {
      _readers.clear();
      _customPasswords.clear();
      _inFlightLoads.clear();
    });
    return const <String, HistoricoTermSessionState>{};
  }

  /// Devuelve el cliente HTTP aislado (`CookieJar` propio) para [term].
  MielInteractiveReader readerForTerm(MielHistoricalTerm term) {
    return _readers.putIfAbsent(
      term.termId,
      () => ref.read(historicoClientFactoryProvider)(term),
    );
  }

  /// Devuelve (o crea) el cliente HTTP aislado para un [termId] dado.
  MielInteractiveReader readerForTermId(String termId) {
    final existing = _readers[termId];
    if (existing != null) return existing;
    final terms =
        ref.read(historicoTermsProvider).value ?? const <MielHistoricalTerm>[];
    final term =
        terms.where((t) => t.termId == termId).firstOrNull ??
        MielHistoricalTerm(
          termId: termId,
          label: termId,
          shortLabel: termId,
          groupTitle: 'MIeL Histórico',
          baseUrl: '$kMielHistoricoBaseUrl/$termId',
          isIngreso: termId.toUpperCase().startsWith('INGRESO'),
        );
    return readerForTerm(term);
  }

  void _setTermState(String termId, HistoricoTermSessionState next) {
    state = <String, HistoricoTermSessionState>{...state, termId: next};
  }

  /// Autentica (una sola vez, respetando la invariante anti-bloqueo) y carga las
  /// materias de `/{TERM}/principal/interno/` para [term].
  Future<void> loadTerm(
    MielHistoricalTerm term, {
    bool forceRefresh = false,
  }) async {
    final inFlight = _inFlightLoads[term.termId];
    if (inFlight != null) {
      return inFlight;
    }

    final current = state[term.termId];
    if (current != null) {
      // Invariante anti-bloqueo (AGENTS.md #4 / Plan 1.4): jamás reintentar
      // automáticamente cuando el servidor ya devolvió estado 1, 2 o 3.
      if (current.needsPassword || current.isBlocked) {
        return;
      }
      if (!forceRefresh && current.isAuthenticated) {
        return;
      }
    }

    final future = _doLoadTerm(term, forceRefresh: forceRefresh);
    _inFlightLoads[term.termId] = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightLoads[term.termId], future)) {
        _inFlightLoads.remove(term.termId);
      }
    }
  }

  Future<void> _doLoadTerm(
    MielHistoricalTerm term, {
    required bool forceRefresh,
  }) async {
    final gen = _generation;
    final previous = state[term.termId];
    final wasAuthenticated = previous?.isAuthenticated ?? false;

    _setTermState(
      term.termId,
      (previous ?? HistoricoTermSessionState(term: term)).copyWith(
        term: term,
        status: HistoricoTermAuthStatus.loading,
        clearErrorMessage: true,
        clearAuthErrorCode: true,
      ),
    );

    try {
      final reader = readerForTerm(term);
      var loggedInNow = false;

      if (wasAuthenticated) {
        try {
          loggedInNow = await reader.isLogged();
        } catch (_) {
          loggedInNow = false;
        }
      }

      if (gen != _generation) return;

      var didFreshLogin = false;
      if (!loggedInNow) {
        final creds = await ref
            .read(appSessionProvider.notifier)
            .loadActiveCredentials();
        if (gen != _generation) return;

        if (creds == null || creds.username.trim().isEmpty) {
          _setTermState(
            term.termId,
            HistoricoTermSessionState(
              term: term,
              status: HistoricoTermAuthStatus.needsHistoricalPassword,
              errorMessage:
                  'No hay credenciales activas disponibles para consultar ${term.displayShortLabel}.',
            ),
          );
          return;
        }

        final passwordToUse = _customPasswords[term.termId] ?? creds.password;
        final loginRes = await runWithMielRequestPriority(
          MielRequestPriority.high,
          () => reader.login(creds.username, passwordToUse, remember: false),
        );
        if (gen != _generation) return;

        if (!loginRes.isSuccess) {
          _applyFailedLoginState(term, loginRes);
          return;
        }
        didFreshLogin = true;
      }

      var html = await runWithMielRequestPriority(
        MielRequestPriority.high,
        () => reader.fetchInternoHtml(),
      );
      if (gen != _generation) return;

      // Si creíamos tener sesión vigente (wasAuthenticated) pero expiró, intentar UNA vez.
      if (isLikelyLoginRedirectHtml(html) && !didFreshLogin) {
        final creds = await ref
            .read(appSessionProvider.notifier)
            .loadActiveCredentials();
        if (gen != _generation) return;
        if (creds != null && creds.username.trim().isNotEmpty) {
          final passwordToUse = _customPasswords[term.termId] ?? creds.password;
          final loginRes = await runWithMielRequestPriority(
            MielRequestPriority.high,
            () => reader.login(creds.username, passwordToUse, remember: false),
          );
          if (gen != _generation) return;
          if (!loginRes.isSuccess) {
            _applyFailedLoginState(term, loginRes);
            return;
          }
          html = await runWithMielRequestPriority(
            MielRequestPriority.high,
            () => reader.fetchInternoHtml(),
          );
          if (gen != _generation) return;
        }
      }

      if (isLikelyLoginRedirectHtml(html)) {
        _setTermState(
          term.termId,
          HistoricoTermSessionState(
            term: term,
            status: HistoricoTermAuthStatus.needsHistoricalPassword,
            errorMessage:
                'No se pudo abrir la sesión en ${term.displayShortLabel}. Si cambiaste tu contraseña después de ese cuatrimestre, ingresá la clave que usabas en ese período.',
          ),
        );
        return;
      }

      if (isLikelyMielMaintenanceHtml(html)) {
        throw const HttpException(
          'MIeL Histórico devolvió una página de mantenimiento o error temporal.',
        );
      }

      final overview = parseInternoHtml(html, baseUrl: term.baseUrl);
      final subjects = <Subject>[
        for (var i = 0; i < overview.subjects.length; i++)
          historicalSummaryToSubject(overview.subjects[i], i),
      ];

      _setTermState(
        term.termId,
        HistoricoTermSessionState(
          term: term,
          status: HistoricoTermAuthStatus.authenticated,
          subjects: subjects,
          studentName: overview.studentName,
          hasCustomPassword: _customPasswords.containsKey(term.termId),
          lastLoadedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      if (gen != _generation) return;
      _setTermState(
        term.termId,
        (state[term.termId] ?? HistoricoTermSessionState(term: term)).copyWith(
          term: term,
          status: HistoricoTermAuthStatus.error,
          errorMessage:
              'No se pudo conectar con MIeL Histórico (${term.displayShortLabel}): $e',
        ),
      );
    }
  }

  void _applyFailedLoginState(
    MielHistoricalTerm term,
    MielLoginResult loginRes,
  ) {
    if (loginRes.status == MielAuthStatus.accountBlocked) {
      _setTermState(
        term.termId,
        HistoricoTermSessionState(
          term: term,
          status: HistoricoTermAuthStatus.accountBlocked,
          authErrorCode: loginRes.rawCode ?? 3,
          errorMessage:
              'Tu cuenta figura bloqueada en el snapshot histórico de ${term.displayShortLabel} (estado 3). Se detuvieron los intentos para proteger la cuenta.',
        ),
      );
      return;
    }

    if (loginRes.status == MielAuthStatus.invalidCredentials) {
      _setTermState(
        term.termId,
        HistoricoTermSessionState(
          term: term,
          status: HistoricoTermAuthStatus.needsHistoricalPassword,
          authErrorCode: loginRes.rawCode,
          errorMessage:
              'Tus credenciales actuales no fueron aceptadas en ${term.displayShortLabel} (código ${loginRes.rawCode ?? 1}). '
              'Si cambiaste tu contraseña después de ese cuatrimestre, podés ingresar la clave que utilizabas en ese período.',
        ),
      );
      return;
    }

    _setTermState(
      term.termId,
      HistoricoTermSessionState(
        term: term,
        status: HistoricoTermAuthStatus.error,
        authErrorCode: loginRes.rawCode,
        errorMessage:
            loginRes.message ??
            'No se pudo iniciar sesión en ${term.displayShortLabel}.',
      ),
    );
  }

  /// Ejecuta un único intento de login con una contraseña histórica ingresada
  /// manualmente por el usuario. La clave se guarda **solo en memoria** para ese
  /// período y jamás modifica las credenciales principales de `miel.unlam.edu.ar`.
  Future<MielLoginResult> authenticateWithCustomPassword({
    required MielHistoricalTerm term,
    required String historicalPassword,
  }) async {
    final gen = _generation;
    final creds = await ref
        .read(appSessionProvider.notifier)
        .loadActiveCredentials();
    if (creds == null || creds.username.trim().isEmpty) {
      return const MielLoginResult(
        status: MielAuthStatus.invalidCredentials,
        message: 'No se encontró el usuario activo de la sesión.',
      );
    }

    final reader = readerForTerm(term);
    final loginRes = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => reader.login(creds.username, historicalPassword, remember: false),
    );
    if (gen != _generation) {
      return const MielLoginResult(
        status: MielAuthStatus.networkError,
        message: 'La sesión fue cerrada.',
      );
    }

    if (!loginRes.isSuccess) {
      if (loginRes.status == MielAuthStatus.accountBlocked) {
        _applyFailedLoginState(term, loginRes);
      }
      return loginRes;
    }

    // Guardar clave solo en memoria para este período (nunca sobrescribir credenciales principales).
    _customPasswords[term.termId] = historicalPassword;

    try {
      final html = await runWithMielRequestPriority(
        MielRequestPriority.high,
        () => reader.fetchInternoHtml(),
      );
      if (gen != _generation) return loginRes;

      if (isLikelyLoginRedirectHtml(html)) {
        return const MielLoginResult(
          status: MielAuthStatus.invalidCredentials,
          message:
              'La sesión histórica no pudo confirmarse tras ingresar la clave.',
        );
      }

      final overview = parseInternoHtml(html, baseUrl: term.baseUrl);
      final subjects = <Subject>[
        for (var i = 0; i < overview.subjects.length; i++)
          historicalSummaryToSubject(overview.subjects[i], i),
      ];

      _setTermState(
        term.termId,
        HistoricoTermSessionState(
          term: term,
          status: HistoricoTermAuthStatus.authenticated,
          subjects: subjects,
          studentName: overview.studentName,
          hasCustomPassword: true,
          lastLoadedAt: DateTime.now(),
        ),
      );
      unawaited(
        ref
            .read(historicoDiscoveryProvider.notifier)
            .recordTermSubjects(term.termId, subjects.length),
      );
      return loginRes;
    } catch (e) {
      _setTermState(
        term.termId,
        HistoricoTermSessionState(
          term: term,
          status: HistoricoTermAuthStatus.error,
          hasCustomPassword: true,
          errorMessage:
              'Se validó la clave, pero falló la carga de materias de ${term.displayShortLabel}: $e',
        ),
      );
      return loginRes;
    }
  }

  /// Intenta recuperar una sesión histórica expirada durante la lectura de un módulo
  /// (una sola vez, sin reintentar nunca si el período está bloqueado o requiere clave).
  Future<bool> recoverSessionIfNeeded(MielHistoricalTerm term) async {
    final current = state[term.termId];
    if (current != null && (current.needsPassword || current.isBlocked)) {
      return false;
    }

    final gen = _generation;
    final reader = readerForTerm(term);
    try {
      if (await reader.isLogged()) return true;
    } catch (_) {}

    final creds = await ref
        .read(appSessionProvider.notifier)
        .loadActiveCredentials();
    if (creds == null || creds.username.trim().isEmpty || gen != _generation) {
      return false;
    }

    final passwordToUse = _customPasswords[term.termId] ?? creds.password;
    final loginRes = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => reader.login(creds.username, passwordToUse, remember: false),
    );
    if (gen != _generation) return false;

    if (loginRes.isSuccess) return true;

    _applyFailedLoginState(term, loginRes);
    return false;
  }

  /// Sondea un período (máximo 1 intento de login) para determinar si el
  /// estudiante cursó materias en él. Si autentica con éxito, deja la sesión y
  /// las materias listas en memoria para apertura instantánea.
  Future<HistoricoTermProbeOutcome> probeTermForDiscovery(
    MielHistoricalTerm term,
  ) async {
    final existing = state[term.termId];
    if (existing != null) {
      if (existing.isAuthenticated) {
        return HistoricoTermProbeOutcome.authenticated(
          existing.subjects.length,
        );
      }
      if (existing.isBlocked) {
        return const HistoricoTermProbeOutcome.blocked();
      }
      if (existing.needsPassword) {
        return const HistoricoTermProbeOutcome.unavailable();
      }
    }

    final gen = _generation;
    final creds = await ref
        .read(appSessionProvider.notifier)
        .loadActiveCredentials();
    if (creds == null || creds.username.trim().isEmpty || gen != _generation) {
      return const HistoricoTermProbeOutcome.networkError();
    }

    try {
      final reader = readerForTerm(term);
      final passwordToUse = _customPasswords[term.termId] ?? creds.password;
      final loginRes = await runWithMielRequestPriority(
        MielRequestPriority.normal,
        () => reader.login(creds.username, passwordToUse, remember: false),
      );
      if (gen != _generation) {
        return const HistoricoTermProbeOutcome.networkError();
      }

      if (loginRes.status == MielAuthStatus.accountBlocked) {
        _applyFailedLoginState(term, loginRes);
        return const HistoricoTermProbeOutcome.blocked();
      }

      if (loginRes.status == MielAuthStatus.invalidCredentials ||
          loginRes.status == MielAuthStatus.invalidResponse) {
        if (loginRes.status == MielAuthStatus.invalidCredentials) {
          _applyFailedLoginState(term, loginRes);
        }
        return const HistoricoTermProbeOutcome.unavailable();
      }

      if (!loginRes.isSuccess) {
        return const HistoricoTermProbeOutcome.networkError();
      }

      final html = await runWithMielRequestPriority(
        MielRequestPriority.normal,
        () => reader.fetchInternoHtml(),
      );
      if (gen != _generation) {
        return const HistoricoTermProbeOutcome.networkError();
      }

      if (isLikelyLoginRedirectHtml(html)) {
        return const HistoricoTermProbeOutcome.unavailable();
      }

      if (isLikelyMielMaintenanceHtml(html)) {
        return const HistoricoTermProbeOutcome.networkError();
      }

      final overview = parseInternoHtml(html, baseUrl: term.baseUrl);
      final subjects = <Subject>[
        for (var i = 0; i < overview.subjects.length; i++)
          historicalSummaryToSubject(overview.subjects[i], i),
      ];

      _setTermState(
        term.termId,
        HistoricoTermSessionState(
          term: term,
          status: HistoricoTermAuthStatus.authenticated,
          subjects: subjects,
          studentName: overview.studentName,
          hasCustomPassword: _customPasswords.containsKey(term.termId),
          lastLoadedAt: DateTime.now(),
        ),
      );

      return HistoricoTermProbeOutcome.authenticated(subjects.length);
    } catch (_) {
      return const HistoricoTermProbeOutcome.networkError();
    }
  }

  /// Limpia todas las sesiones históricas, cookies aisladas y claves en memoria.
  /// Obligatorio en `logout()` y al cambiar de cuenta (Invariante #9 y #11).
  Future<void> clearAllSessions() async {
    _generation++;
    _customPasswords.clear();
    _inFlightLoads.clear();
    final readers = List<MielInteractiveReader>.from(_readers.values);
    _readers.clear();
    state = const <String, HistoricoTermSessionState>{};
    for (final reader in readers) {
      try {
        await reader.clearSession();
      } catch (_) {}
    }
  }
}

final historicoSessionsProvider =
    NotifierProvider<
      HistoricoSessionsController,
      Map<String, HistoricoTermSessionState>
    >(HistoricoSessionsController.new);

/// Estado reactivo de un período histórico específico por `termId`.
final historicoTermStateProvider =
    Provider.family<HistoricoTermSessionState?, String>((ref, termId) {
      return ref.watch(historicoSessionsProvider.select((map) => map[termId]));
    });

enum HistoricoTermProbeKind {
  authenticated,
  unavailable,
  blocked,
  networkError,
}

class HistoricoTermProbeOutcome {
  const HistoricoTermProbeOutcome.authenticated(this.subjectCount)
    : kind = HistoricoTermProbeKind.authenticated;
  const HistoricoTermProbeOutcome.unavailable()
    : kind = HistoricoTermProbeKind.unavailable,
      subjectCount = 0;
  const HistoricoTermProbeOutcome.blocked()
    : kind = HistoricoTermProbeKind.blocked,
      subjectCount = 0;
  const HistoricoTermProbeOutcome.networkError()
    : kind = HistoricoTermProbeKind.networkError,
      subjectCount = 0;

  final HistoricoTermProbeKind kind;
  final int subjectCount;
}

/// Estado del descubrimiento automático de cuatrimestres cursados por la cuenta activa.
@immutable
class HistoricoDiscoveryState {
  const HistoricoDiscoveryState({
    this.isScanning = false,
    this.completed = false,
    this.scannedCount = 0,
    this.totalToScan = 0,
    this.subjectCountsByTermId = const <String, int>{},
    this.unavailableTermIds = const <String>{},
  });

  final bool isScanning;
  final bool completed;
  final int scannedCount;
  final int totalToScan;

  /// Mapa `termId -> cantidad de materias` para períodos donde el login fue exitoso (`estado == 0`).
  final Map<String, int> subjectCountsByTermId;

  /// Períodos donde la cuenta no existía o no aceptó las credenciales actuales (`estado != 0`).
  final Set<String> unavailableTermIds;

  bool hasSubjects(String termId) => (subjectCountsByTermId[termId] ?? 0) > 0;

  int? subjectCountFor(String termId) => subjectCountsByTermId[termId];

  HistoricoDiscoveryState copyWith({
    bool? isScanning,
    bool? completed,
    int? scannedCount,
    int? totalToScan,
    Map<String, int>? subjectCountsByTermId,
    Set<String>? unavailableTermIds,
  }) {
    return HistoricoDiscoveryState(
      isScanning: isScanning ?? this.isScanning,
      completed: completed ?? this.completed,
      scannedCount: scannedCount ?? this.scannedCount,
      totalToScan: totalToScan ?? this.totalToScan,
      subjectCountsByTermId:
          subjectCountsByTermId ?? this.subjectCountsByTermId,
      unavailableTermIds: unavailableTermIds ?? this.unavailableTermIds,
    );
  }
}

/// Ordena una lista de períodos en orden cronológico inverso estricto
/// (año más reciente primero, y dentro del mismo año `3C` → `2C` → `1C`).
List<MielHistoricalTerm> sortHistoricalTermsReverseChronological(
  List<MielHistoricalTerm> terms,
) {
  int termOrdinal(MielHistoricalTerm t) {
    final m = RegExp(
      r'^(\d)C(20\d{2})$',
      caseSensitive: false,
    ).firstMatch(t.termId);
    if (m != null) {
      final c = int.tryParse(m.group(1)!) ?? 0;
      final y = int.tryParse(m.group(2)!) ?? 0;
      return y * 10 + c;
    }
    return (t.year ?? 0) * 10;
  }

  final copy = List<MielHistoricalTerm>.from(terms);
  copy.sort((a, b) => termOrdinal(b).compareTo(termOrdinal(a)));
  return copy;
}

/// Descubre y cachea en qué períodos de MIeL Histórico estuvo inscripto el estudiante,
/// excluyendo automáticamente cuatrimestres previos al ingreso o sin materias cursadas.
class HistoricoDiscoveryController extends Notifier<HistoricoDiscoveryState> {
  Future<void>? _inFlight;
  int _generation = 0;

  @override
  HistoricoDiscoveryState build() => const HistoricoDiscoveryState();

  Future<void> ensureDiscovered({bool forceRefresh = false}) async {
    if (_inFlight != null) {
      return _inFlight;
    }
    if (!forceRefresh && state.completed) {
      return;
    }

    final future = _runDiscovery(forceRefresh: forceRefresh);
    _inFlight = future;
    try {
      await future;
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    }
  }

  Future<void> _runDiscovery({required bool forceRefresh}) async {
    final gen = _generation;
    final db = ref.read(databaseProvider);
    final creds = await ref
        .read(appSessionProvider.notifier)
        .loadActiveCredentials();
    if (gen != _generation) return;
    final normalizedUser = creds?.username.trim().toLowerCase() ?? '';

    if (!forceRefresh && normalizedUser.isNotEmpty) {
      final restored = await _tryLoadCachedDiscovery(db, normalizedUser);
      if (gen != _generation) return;
      if (restored != null) {
        state = restored;
        return;
      }
    }

    List<MielHistoricalTerm> allTerms;
    try {
      allTerms = await ref.read(historicoTermsProvider.future);
    } catch (_) {
      return;
    }
    if (gen != _generation || allTerms.isEmpty) return;

    final regularTerms = sortHistoricalTermsReverseChronological(
      allTerms.where((t) => !t.isIngreso).toList(),
    );
    final ingresoTerms = sortHistoricalTermsReverseChronological(
      allTerms.where((t) => t.isIngreso).toList(),
    );
    final total = regularTerms.length + ingresoTerms.length;

    final counts = <String, int>{};
    final unavailable = <String>{};
    var scanned = 0;
    var stoppedByBlock = false;

    state = HistoricoDiscoveryState(
      isScanning: true,
      completed: false,
      scannedCount: 0,
      totalToScan: total,
      subjectCountsByTermId: const <String, int>{},
      unavailableTermIds: const <String>{},
    );

    final sessionsCtrl = ref.read(historicoSessionsProvider.notifier);

    Future<void> scanGroup(
      List<MielHistoricalTerm> group, {
      required bool isIngreso,
    }) async {
      var consecutiveUnavailable = 0;
      var foundAnyValidSession = false;

      for (var i = 0; i < group.length; i++) {
        if (gen != _generation || stoppedByBlock) return;
        final term = group[i];
        final outcome = await sessionsCtrl.probeTermForDiscovery(term);
        if (gen != _generation) return;

        scanned++;
        switch (outcome.kind) {
          case HistoricoTermProbeKind.authenticated:
            foundAnyValidSession = true;
            consecutiveUnavailable = 0;
            counts[term.termId] = outcome.subjectCount;
            break;
          case HistoricoTermProbeKind.unavailable:
            unavailable.add(term.termId);
            consecutiveUnavailable++;
            break;
          case HistoricoTermProbeKind.blocked:
            unavailable.add(term.termId);
            stoppedByBlock = true;
            break;
          case HistoricoTermProbeKind.networkError:
            break;
        }

        // Corte temprano respetuoso: al recorrer cronológicamente de más reciente
        // a más antiguo, si ya detectamos períodos donde la cuenta existía y luego
        // el servidor devuelve reiteradamente estado != 0, el estudiante todavía no
        // estaba inscripto en años anteriores.
        final shouldStopEarlierTerms =
            !stoppedByBlock &&
            ((isIngreso &&
                    ((foundAnyValidSession && consecutiveUnavailable >= 1) ||
                        consecutiveUnavailable >= 2)) ||
                (!isIngreso &&
                    ((foundAnyValidSession && consecutiveUnavailable >= 2) ||
                        consecutiveUnavailable >= 3)));

        if (shouldStopEarlierTerms) {
          for (var j = i + 1; j < group.length; j++) {
            unavailable.add(group[j].termId);
            scanned++;
          }
          state = HistoricoDiscoveryState(
            isScanning: true,
            completed: false,
            scannedCount: scanned,
            totalToScan: total,
            subjectCountsByTermId: Map<String, int>.unmodifiable(counts),
            unavailableTermIds: Set<String>.unmodifiable(unavailable),
          );
          break;
        }

        state = HistoricoDiscoveryState(
          isScanning: true,
          completed: false,
          scannedCount: scanned,
          totalToScan: total,
          subjectCountsByTermId: Map<String, int>.unmodifiable(counts),
          unavailableTermIds: Set<String>.unmodifiable(unavailable),
        );
      }
    }

    await scanGroup(regularTerms, isIngreso: false);
    if (gen != _generation) return;
    if (!stoppedByBlock) {
      await scanGroup(ingresoTerms, isIngreso: true);
    }
    if (gen != _generation) return;

    final finalState = HistoricoDiscoveryState(
      isScanning: false,
      completed: true,
      scannedCount: total,
      totalToScan: total,
      subjectCountsByTermId: Map<String, int>.unmodifiable(counts),
      unavailableTermIds: Set<String>.unmodifiable(unavailable),
    );
    state = finalState;

    if (normalizedUser.isNotEmpty) {
      await _persistCachedDiscovery(db, normalizedUser, finalState);
    }
  }

  /// Registra un período desbloqueado manualmente (ej. mediante contraseña histórica)
  /// para que quede visible en la lista filtrada del selector.
  Future<void> recordTermSubjects(String termId, int subjectCount) async {
    final nextCounts = <String, int>{
      ...state.subjectCountsByTermId,
      termId: subjectCount,
    };
    final nextUnavailable = <String>{...state.unavailableTermIds}
      ..remove(termId);

    final updated = state.copyWith(
      subjectCountsByTermId: Map<String, int>.unmodifiable(nextCounts),
      unavailableTermIds: Set<String>.unmodifiable(nextUnavailable),
    );
    state = updated;

    try {
      final creds = await ref
          .read(appSessionProvider.notifier)
          .loadActiveCredentials();
      final normalizedUser = creds?.username.trim().toLowerCase() ?? '';
      if (normalizedUser.isNotEmpty) {
        await _persistCachedDiscovery(
          ref.read(databaseProvider),
          normalizedUser,
          updated,
        );
      }
    } catch (_) {}
  }

  Future<HistoricoDiscoveryState?> _tryLoadCachedDiscovery(
    AppDatabase db,
    String normalizedUser,
  ) async {
    try {
      final raw = await db.getSetting(SettingKeys.historicoDiscoveryJson);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if ((decoded['user'] as String?) != normalizedUser) return null;
      final fetchedAt = DateTime.tryParse(
        (decoded['fetchedAt'] as String?) ?? '',
      );
      if (fetchedAt == null ||
          DateTime.now().difference(fetchedAt) >= kHistoricoDiscoveryCacheTtl) {
        return null;
      }

      final rawCounts = decoded['counts'];
      final rawUnavailable = decoded['unavailable'];
      final counts = <String, int>{};
      if (rawCounts is Map) {
        for (final entry in rawCounts.entries) {
          final v = entry.value is int
              ? entry.value as int
              : int.tryParse('${entry.value}');
          if (v != null) counts['${entry.key}'] = v;
        }
      }
      final unavailable = <String>{};
      if (rawUnavailable is List) {
        for (final item in rawUnavailable) {
          unavailable.add('$item');
        }
      }
      final total = counts.length + unavailable.length;
      return HistoricoDiscoveryState(
        isScanning: false,
        completed: true,
        scannedCount: total,
        totalToScan: total,
        subjectCountsByTermId: Map<String, int>.unmodifiable(counts),
        unavailableTermIds: Set<String>.unmodifiable(unavailable),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistCachedDiscovery(
    AppDatabase db,
    String normalizedUser,
    HistoricoDiscoveryState discovery,
  ) async {
    try {
      final payload = jsonEncode(<String, dynamic>{
        'user': normalizedUser,
        'fetchedAt': DateTime.now().toIso8601String(),
        'counts': discovery.subjectCountsByTermId,
        'unavailable': discovery.unavailableTermIds.toList(),
      });
      await db.setSetting(SettingKeys.historicoDiscoveryJson, payload);
    } catch (_) {}
  }

  Future<void> clearDiscovery() async {
    _generation++;
    _inFlight = null;
    state = const HistoricoDiscoveryState();
    try {
      await ref
          .read(databaseProvider)
          .deleteSetting(SettingKeys.historicoDiscoveryJson);
    } catch (_) {}
  }
}

final historicoDiscoveryProvider =
    NotifierProvider<HistoricoDiscoveryController, HistoricoDiscoveryState>(
      HistoricoDiscoveryController.new,
    );
