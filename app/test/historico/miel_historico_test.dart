import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/app/app_providers.dart';
import 'package:libremiel/core/downloads/bulk_download_manager.dart';
import 'package:libremiel/core/models/miel_models.dart';
import 'package:libremiel/core/network/miel_client.dart';
import 'package:libremiel/core/storage/app_database.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/historico/historico_providers.dart';
import 'package:libremiel/features/home/home_shell.dart';
import 'package:libremiel/features/modules/foro_view.dart';
import 'package:libremiel/features/modules/mensajeria_view.dart';
import 'package:libremiel/features/modules/module_providers.dart';
import 'package:libremiel/features/modules/portafolio_view.dart';
import 'package:libremiel/features/modules/secondary_modules_view.dart';
import 'package:libremiel/features/navigation/navigation_history_controller.dart';
import 'package:libremiel/features/navigation/navigation_history_entry.dart';
import 'package:libremiel/platform/secure_credentials_store.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/miel_fixtures.dart';

class _InMemoryCredentialsStore extends SecureCredentialsStore {
  _InMemoryCredentialsStore([this._creds]);

  MielCredentials? _creds;

  @override
  Future<MielCredentials?> read() async => _creds;

  @override
  Future<void> save(MielCredentials credentials) async {
    _creds = credentials;
  }

  @override
  Future<void> clear() async {
    _creds = null;
  }
}

class _FakeHistoricoReader implements MielInteractiveReader {
  _FakeHistoricoReader({
    required this.termId,
    this.loginHandler,
    this.internoHtml = fixtureHistoricoInterno,
  });

  final String termId;
  final Future<MielLoginResult> Function(String user, String pass)?
  loginHandler;
  final String internoHtml;

  int loginCalls = 0;
  int clearSessionCalls = 0;
  int markExternalDownloadedCalls = 0;
  bool loggedIn = false;

  @override
  Future<MielLoginResult> login(
    String username,
    String password, {
    bool remember = true,
  }) async {
    loginCalls++;
    if (loginHandler != null) {
      final res = await loginHandler!(username, password);
      loggedIn = res.isSuccess;
      return res;
    }
    loggedIn = true;
    return const MielLoginResult(status: MielAuthStatus.ok, rawCode: 0);
  }

  @override
  Future<bool> isLogged() async => loggedIn;

  @override
  Future<void> refreshSession() async {}

  @override
  Future<void> clearSession() async {
    clearSessionCalls++;
    loggedIn = false;
  }

  @override
  Future<String> fetchInternoHtml() async => internoHtml;

  @override
  Future<String> fetchCursoDetallesHtml(String idComision) async =>
      fixtureCursoDetalles;

  @override
  Future<String> fetchContenidosHtml(String idComision) async =>
      fixtureContenidosFase2Jerarquico;

  @override
  Future<String> fetchContenidosGlosarioHtml(
    String idComision, {
    String? letra,
  }) async => '';

  @override
  Future<String> fetchContenidosFaqHtml(String idComision) async => '';

  @override
  Future<void> markExternalContentDownloaded(
    String idComision,
    String idElemento,
  ) async {
    markExternalDownloadedCalls++;
  }

  @override
  Future<String> fetchPortafolioPracticasHtml(String idComision) async =>
      fixturePortafolioCorregido;

  @override
  Future<String> fetchPortafolioEntregasHtml(
    String idComision,
    String idPractica,
  ) async =>
      '''
    $fixturePortafolioEntregasCorregido
    <form id="formNuevaEntrega">
      <select name="tutorDestinatario"><option value="1">DOCENTE, UNO</option></select>
      <input type="file" name="archivo" />
    </form>
  ''';

  @override
  Future<String> fetchPortafolioArchivosEnviadosHtml(String idComision) async =>
      fixturePortafolioArchivosEnviados;

  @override
  Future<String> fetchPortafolioGruposHtml(String idComision) async =>
      '''
    <table class="w3-table">
      <tbody>
        <tr>
          <td>Grupo 1</td>
          <td>ALUMNO, UNO</td>
          <td><a href="/mensajeria/redactar/comision/$idComision/grupo/10">Enviar mensaje</a></td>
        </tr>
      </tbody>
    </table>
  ''';

  @override
  Future<String> fetchPortafolioNotasHtml(String idComision) async =>
      fixturePortafolioNotasAsistencia;

  @override
  Future<String> fetchPortafolioCompetenciasHtml(String idComision) async => '';

  @override
  Future<String> fetchMensajeriaEntradaHtml(String idComision) async =>
      fixtureMensajeriaConCorreccion;

  @override
  Future<String> fetchMensajeriaEntradaPageHtml(
    String idComision, {
    int page = 1,
  }) async => fixtureMensajeriaConCorreccion;

  @override
  Future<String> fetchMensajeriaSalidaHtml(
    String idComision, {
    int page = 1,
  }) async => fixtureMensajeriaVacia;

  @override
  Future<String> fetchMensajeriaBorradoresHtml(
    String idComision, {
    int page = 1,
  }) async => fixtureMensajeriaVacia;

  @override
  Future<String> fetchMensajeriaFavoritosHtml(
    String idComision, {
    int page = 1,
  }) async => fixtureMensajeriaVacia;

  @override
  Future<String> fetchMensajeriaDetalleHtml(String urlOrPath) async =>
      fixtureMensajeriaVerEntradaDetalle;

  @override
  Future<String> fetchMensajeriaDestinatariosHtml(String urlOrPath) async => '';

  @override
  Future<String> fetchForoTemasHtml(String idComision) async =>
      fixtureForoTemasConActividad;

  @override
  Future<String> fetchForoMensajesHtml(
    String idComision,
    String idTema,
  ) async => fixtureForoMensajesHilo;

  @override
  Future<String> fetchEvaluacionesHtml(String idComision) async =>
      fixtureEvaluaciones6Columnas;

  @override
  Future<String> fetchEncuestasHtml(String idComision) async => '';

  @override
  Future<String> fetchAutoguiaHtml(String idComision) async => '';

  @override
  Future<String> fetchPerfilHtml() async => '';

  @override
  Future<Uint8List> downloadAuthenticatedBytes(String urlOrPath) async =>
      Uint8List.fromList([1, 2, 3, 4]);

  @override
  Future<DownloadedFileResult> downloadAuthenticatedFile(
    String urlOrPath,
    String destinationDir, {
    String? fallbackFileName,
    void Function(int received, int total)? onProgress,
  }) async {
    return DownloadedFileResult(
      filePath: '$destinationDir/${fallbackFileName ?? "archivo.pdf"}',
      fileName: fallbackFileName ?? 'archivo.pdf',
      bytesWritten: 4,
    );
  }
}

class _StaticSessionController extends AppSessionController {
  _StaticSessionController(this._creds);

  final MielCredentials _creds;

  @override
  AppSessionState build() => const AppSessionState(
    isChecking: false,
    isAuthenticated: true,
    studentName: 'ALUMNO, EJEMPLO',
    offlineModeEnabled: false,
  );

  @override
  Future<MielCredentials?> loadActiveCredentials() async => _creds;
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(() {
    clearSessionHtmlCache();
  });

  group('DioMielClient aislamiento de cookies y baseUrl histórico', () {
    test(
      'cada período usa su propio CookieJar y resuelve rutas bajo /{TERM}/',
      () async {
        final adapter1 = _RecordingAdapter((options) async {
          if (options.path.contains('/principal/home/')) {
            return ResponseBody.fromString(
              '<form id="formLogin"></form>',
              200,
              headers: {
                Headers.contentTypeHeader: ['text/html'],
                HttpHeaders.setCookieHeader: ['PHPSESSID=sess_1c2026; path=/'],
              },
            );
          }
          if (options.path.contains('/principal/event/login/')) {
            return ResponseBody.fromString('{"estado": 0}', 200);
          }
          return ResponseBody.fromString('<html>1C2026</html>', 200);
        });

        final adapter2 = _RecordingAdapter((options) async {
          if (options.path.contains('/principal/home/')) {
            return ResponseBody.fromString(
              '<form id="formLogin"></form>',
              200,
              headers: {
                Headers.contentTypeHeader: ['text/html'],
                HttpHeaders.setCookieHeader: ['PHPSESSID=sess_2c2025; path=/'],
              },
            );
          }
          if (options.path.contains('/principal/event/login/')) {
            return ResponseBody.fromString('{"estado": 0}', 200);
          }
          return ResponseBody.fromString('<html>2C2025</html>', 200);
        });

        final jar1 = CookieJar();
        final jar2 = CookieJar();
        final dio1 = Dio(
          BaseOptions(baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026'),
        )..httpClientAdapter = adapter1;
        final dio2 = Dio(
          BaseOptions(baseUrl: 'https://mielhistorico.unlam.edu.ar/2C2025'),
        )..httpClientAdapter = adapter2;

        final client1 = DioMielClient(
          cookieJar: jar1,
          dio: dio1,
          baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026',
        );
        final client2 = DioMielClient(
          cookieJar: jar2,
          dio: dio2,
          baseUrl: 'https://mielhistorico.unlam.edu.ar/2C2025',
        );

        final res1 = await client1.login('12345678', 'pass');
        final res2 = await client2.login('12345678', 'pass');
        expect(res1.isSuccess, isTrue);
        expect(res2.isSuccess, isTrue);

        await client1.fetchInternoHtml();
        await client2.fetchInternoHtml();

        expect(
          adapter1.requests.last.uri.toString(),
          'https://mielhistorico.unlam.edu.ar/1C2026/principal/interno/',
        );
        expect(
          adapter2.requests.last.uri.toString(),
          'https://mielhistorico.unlam.edu.ar/2C2025/principal/interno/',
        );

        // Verificar que las cookies no colisionaron pese a compartir host y path=/
        expect(
          adapter1.requests.last.headers['cookie'],
          contains('PHPSESSID=sess_1c2026'),
        );
        expect(
          adapter1.requests.last.headers['cookie'],
          isNot(contains('sess_2c2025')),
        );
        expect(
          adapter2.requests.last.headers['cookie'],
          contains('PHPSESSID=sess_2c2025'),
        );
        expect(
          adapter2.requests.last.headers['cookie'],
          isNot(contains('sess_1c2026')),
        );
      },
    );

    test(
      'degrada de /forov2/ a /foro/ ante HTTP 404 en un período antiguo',
      () async {
        final adapter = _RecordingAdapter((options) async {
          if (options.uri.path.contains('/forov2/')) {
            return ResponseBody.fromString('Not found', 404);
          }
          return ResponseBody.fromString('<html>legacy foro</html>', 200);
        });

        final dio = Dio(
          BaseOptions(
            baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2021',
            validateStatus: (s) => s != null && s < 500,
          ),
        )..httpClientAdapter = adapter;

        final client = DioMielClient(
          cookieJar: CookieJar(),
          dio: dio,
          baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2021',
        );

        final html = await client.fetchForoTemasHtml('555');
        expect(html, '<html>legacy foro</html>');
        expect(adapter.requests.length, 2);
        expect(
          adapter.requests[0].uri.path,
          '/1C2021/forov2/temas/comision/555',
        );
        expect(adapter.requests[1].uri.path, '/1C2021/foro/temas/comision/555');
      },
    );
  });

  group('HistoricoSessionsController anti-bloqueo y aislamiento SQLite', () {
    test('estado 1/2 detiene reintentos y permite clave histórica en memoria sin alterar credenciales principales', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final mainCreds = const MielCredentials(
        username: '11111111',
        password: 'current_password',
      );
      final credsStore = _InMemoryCredentialsStore(mainCreds);
      late _FakeHistoricoReader fakeReader;

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          credentialsStoreProvider.overrideWithValue(credsStore),
          appSessionProvider.overrideWith(
            () => _StaticSessionController(mainCreds),
          ),
          historicoIndexFetcherProvider.overrideWithValue(
            () async => fixtureMielHistoricoIndex,
          ),
          historicoClientFactoryProvider.overrideWithValue((term) {
            fakeReader = _FakeHistoricoReader(
              termId: term.termId,
              loginHandler: (u, p) async {
                if (p == 'old_2023_pass') {
                  return const MielLoginResult(
                    status: MielAuthStatus.ok,
                    rawCode: 0,
                  );
                }
                return const MielLoginResult(
                  status: MielAuthStatus.invalidCredentials,
                  rawCode: 1,
                  message: 'Credenciales inválidas',
                );
              },
            );
            return fakeReader;
          }),
        ],
      );
      addTearDown(container.dispose);

      const term2023 = MielHistoricalTerm(
        termId: '2C2023',
        label: '2C 2023 — Segundo cuatrimestre',
        shortLabel: '2C 2023',
        groupTitle: 'Cursos regulares 2023',
        baseUrl: 'https://mielhistorico.unlam.edu.ar/2C2023',
        year: 2023,
      );

      final ctrl = container.read(historicoSessionsProvider.notifier);
      await ctrl.loadTerm(term2023);

      // Exactamente 1 intento automático, luego detenido (invariante anti-bloqueo)
      expect(fakeReader.loginCalls, 1);
      final failedState = container.read(historicoTermStateProvider('2C2023'));
      expect(failedState?.needsPassword, isTrue);

      // Re-invocar loadTerm NO debe volver a intentar login automáticamente
      await ctrl.loadTerm(term2023, forceRefresh: true);
      expect(fakeReader.loginCalls, 1);

      // Ingresar contraseña histórica manual desbloquea el período
      final manualRes = await ctrl.authenticateWithCustomPassword(
        term: term2023,
        historicalPassword: 'old_2023_pass',
      );
      expect(manualRes.isSuccess, isTrue);
      expect(fakeReader.loginCalls, 2);

      final okState = container.read(historicoTermStateProvider('2C2023'));
      expect(okState?.isAuthenticated, isTrue);
      expect(okState?.subjects.length, 1);
      expect(okState?.subjects.first.idComision, '20097240');

      // Las credenciales principales de MIeL actual jamás fueron modificadas
      expect((await credsStore.read())?.password, 'current_password');

      // La tabla SQLite Subjects jamás fue contaminada por materias históricas
      final sqliteSubjects = await db.getAllSubjects();
      expect(sqliteSubjects, isEmpty);

      // clearAllSessions limpia cookies, contraseñas y estado
      await ctrl.clearAllSessions();
      expect(fakeReader.clearSessionCalls, 1);
      expect(container.read(historicoTermStateProvider('2C2023')), isNull);
    });

    test('estado 3 bloquea inmediatamente sin reintentar', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      const mainCreds = MielCredentials(username: '11111111', password: 'pwd');
      late _FakeHistoricoReader fakeReader;

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appSessionProvider.overrideWith(
            () => _StaticSessionController(mainCreds),
          ),
          historicoClientFactoryProvider.overrideWithValue((term) {
            fakeReader = _FakeHistoricoReader(
              termId: term.termId,
              loginHandler: (_, _) async => const MielLoginResult(
                status: MielAuthStatus.accountBlocked,
                rawCode: 3,
              ),
            );
            return fakeReader;
          }),
        ],
      );
      addTearDown(container.dispose);

      const term = MielHistoricalTerm(
        termId: '1C2024',
        label: '1C 2024',
        shortLabel: '1C 2024',
        groupTitle: 'Cursos regulares 2024',
        baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2024',
      );

      final ctrl = container.read(historicoSessionsProvider.notifier);
      await ctrl.loadTerm(term);
      await ctrl.loadTerm(term, forceRefresh: true);

      expect(fakeReader.loginCalls, 1);
      expect(
        container.read(historicoTermStateProvider('1C2024'))?.isBlocked,
        isTrue,
      );
    });

    test('HistoricoDiscoveryController excluye períodos sin cursada o previos al ingreso y corta temprano', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      const mainCreds = MielCredentials(username: '22222222', password: 'pwd');
      final probedTerms = <String>[];

      const indexWith2021 = '''
        <h3><b>Cursos regulares 2024</b> (grado y posgrado)</h3>
        <a href="https://mielhistorico.unlam.edu.ar/1C2024/"><h5>Primer cuatrimestre</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/2C2024/"><h5>Segundo cuatrimestre</h5></a>
        <h3><b>Cursos regulares 2023</b> (grado y posgrado)</h3>
        <a href="https://mielhistorico.unlam.edu.ar/1C2023/"><h5>Primer cuatrimestre</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/2C2023/"><h5>Segundo cuatrimestre</h5></a>
        <h3><b>Cursos regulares 2022</b> (grado y posgrado)</h3>
        <a href="https://mielhistorico.unlam.edu.ar/1C2022/"><h5>Primer cuatrimestre</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/2C2022/"><h5>Segundo cuatrimestre</h5></a>
        <h3><b>Cursos regulares 2021</b> (grado y posgrado)</h3>
        <a href="https://mielhistorico.unlam.edu.ar/1C2021/"><h5>Primer cuatrimestre</h5></a>
        <h3>Cursos de Ingreso anteriores</h3>
        <a href="https://mielhistorico.unlam.edu.ar/INGRESO2024/"><h5>Ingreso 2024</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/INGRESO2023/"><h5>Ingreso 2023</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/INGRESO2022/"><h5>Ingreso 2022</h5></a>
        <a href="https://mielhistorico.unlam.edu.ar/INGRESO2021/"><h5>Ingreso 2021</h5></a>
      ''';

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appSessionProvider.overrideWith(
            () => _StaticSessionController(mainCreds),
          ),
          historicoIndexFetcherProvider.overrideWithValue(
            () async => indexWith2021,
          ),
          historicoClientFactoryProvider.overrideWithValue((term) {
            return _FakeHistoricoReader(
              termId: term.termId,
              loginHandler: (_, _) async {
                probedTerms.add(term.termId);
                // Estudiante que ingresó en 1C2023 (e hizo INGRESO2023)
                if (term.termId == '2C2024' ||
                    term.termId == '1C2024' ||
                    term.termId == '2C2023' ||
                    term.termId == '1C2023' ||
                    term.termId == 'INGRESO2024' ||
                    term.termId == 'INGRESO2023') {
                  return const MielLoginResult(
                    status: MielAuthStatus.ok,
                    rawCode: 0,
                  );
                }
                return const MielLoginResult(
                  status: MielAuthStatus.invalidCredentials,
                  rawCode: 2,
                );
              },
              internoHtml:
                  (term.termId == 'INGRESO2024' || term.termId == '2C2024')
                  ? '<html><body><div class="nombreUsuario">ALUMNO</div></body></html>'
                  : fixtureHistoricoInterno,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(historicoDiscoveryProvider.notifier)
          .ensureDiscovered();

      final discovery = container.read(historicoDiscoveryProvider);
      expect(discovery.completed, isTrue);
      // Incluye solo los períodos con materias (>0)
      expect(discovery.hasSubjects('1C2024'), isTrue);
      expect(discovery.hasSubjects('2C2023'), isTrue);
      expect(discovery.hasSubjects('1C2023'), isTrue);
      expect(discovery.hasSubjects('INGRESO2023'), isTrue);
      // Excluye períodos sin materias (0) y períodos anteriores al ingreso (estado 2)
      expect(discovery.hasSubjects('2C2024'), isFalse);
      expect(discovery.hasSubjects('INGRESO2024'), isFalse);
      expect(discovery.hasSubjects('2C2022'), isFalse);
      expect(discovery.hasSubjects('1C2022'), isFalse);
      expect(discovery.hasSubjects('1C2021'), isFalse);
      expect(discovery.hasSubjects('INGRESO2022'), isFalse);
      expect(discovery.hasSubjects('INGRESO2021'), isFalse);

      // Corte temprano: tras 2C2022 y 1C2022 con estado 2, no consulta 1C2021 ni INGRESO2021
      expect(probedTerms, isNot(contains('1C2021')));
      expect(probedTerms, isNot(contains('INGRESO2021')));

      // Segundo ensureDiscovered usa el caché en SQLite sin re-sondear la red
      final countBefore = probedTerms.length;
      await container
          .read(historicoDiscoveryProvider.notifier)
          .ensureDiscovered();
      expect(probedTerms.length, countBefore);
    });
  });

  group('BulkDownloadManager en modo histórico solo lectura', () {
    test('descarga contenidos históricos sin notificar markExternalContentDownloaded', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final tempDir = await Directory.systemTemp.createTemp('libremiel_hist_');
      addTearDown(() => tempDir.delete(recursive: true));

      final fakeReader = _FakeHistoricoReader(termId: '1C2026');
      final subject = historicalSummaryToSubject(
        const MielSubjectBadgeSummary(
          idComision: '20097240',
          name: 'Analisis Matematico I',
          commissionCode: '01-2900',
          isHidden: false,
          hasContenidos: true,
          hasForo: false,
        ),
        0,
      );

      final manager = BulkDownloadManager(client: fakeReader, database: db);
      addTearDown(manager.dispose);

      final progress = await manager.start(
        BulkDownloadOptions(
          subjects: [subject],
          baseDirectory: tempDir.path,
          includeContenidos: true,
          includeForos: false,
          delayBetweenRequests: Duration.zero,
          historicoTermId: '1C2026',
          baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026',
        ),
      );

      expect(progress.isFinished, isTrue);
      expect(progress.completedItems, greaterThan(0));
      expect(fakeReader.markExternalDownloadedCalls, 0);

      // Registro guardado bajo scope histórico sin colisionar con la cursada actual
      final currentRecord = await db.getDownloadedResource(
        idComision: '20097240',
        module: 'contenidos',
        resourceId: '7001',
      );
      expect(currentRecord, isNull);
    });
  });

  group('Widget tests: barra lateral MIeL Histórico y vistas readOnly', () {
    testWidgets(
      'botón único MIeL Histórico abre selector filtrado por cursadas y muestra banner Solo lectura',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        await db.upsertSubjectFromInterno(
          const MielSubjectBadgeSummary(
            idComision: '117967',
            name: 'Fundamentos de Sistemas Embebidos',
            commissionCode: '01-2900',
            isHidden: false,
          ),
          DateTime.now(),
        );

        const mainCreds = MielCredentials(
          username: '11111111',
          password: 'pwd',
        );
        final mainReader = _FakeHistoricoReader(
          termId: 'current',
          internoHtml: fixtureInternoSinBadges,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              mielClientProvider.overrideWith((_) async => mainReader),
              mielInteractiveReaderProvider.overrideWith(
                (_) async => mainReader,
              ),
              appSessionProvider.overrideWith(
                () => _StaticSessionController(mainCreds),
              ),
              historicoIndexFetcherProvider.overrideWithValue(
                () async => fixtureMielHistoricoIndex,
              ),
              historicoClientFactoryProvider.overrideWithValue((term) {
                // Simular estudiante que cursó en 1C2026, 2C2025 e INGRESO2025;
                // sin materias en 3C2025 / INGRESO2026 y sin cuenta en 1C2025.
                final hasAccount = term.termId != '1C2025';
                final hasSubjects =
                    term.termId == '1C2026' ||
                    term.termId == '2C2025' ||
                    term.termId == 'INGRESO2025';
                return _FakeHistoricoReader(
                  termId: term.termId,
                  loginHandler: (_, _) async => hasAccount
                      ? const MielLoginResult(
                          status: MielAuthStatus.ok,
                          rawCode: 0,
                        )
                      : const MielLoginResult(
                          status: MielAuthStatus.invalidCredentials,
                          rawCode: 2,
                        ),
                  internoHtml: hasSubjects ? fixtureHistoricoInterno : '<html><body><div class="nombreUsuario">ALUMNO</div></body></html>',
                );
              }),
            ],
            child: MaterialApp(
              theme: buildMielLightTheme(),
              home: const HomeShell(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Solo el botón MIeL Histórico (sin el selector duplicado debajo)
        expect(find.text('MIeL Histórico'), findsOneWidget);
        expect(find.text('Elegir cuatrimestre'), findsNothing);

        // Abrir selector de cuatrimestres desde el único botón MIeL Histórico
        await tester.tap(find.text('MIeL Histórico'));
        await tester.pumpAndSettle();

        // Muestra solo los períodos donde efectivamente cursó materias en formato de cajitas por año
        expect(find.text('Cursos 2026:'), findsOneWidget);
        expect(find.text('Cursos 2025:'), findsOneWidget);
        expect(find.text('Cursos de Ingreso:'), findsOneWidget);
        expect(find.text('1C 2026 (1)'), findsOneWidget);
        expect(find.text('2C 2025 (1)'), findsOneWidget);
        expect(find.text('Ingreso 2025 (1)'), findsOneWidget);
        // Excluye períodos sin materias o previos al ingreso
        expect(find.textContaining('3C 2025'), findsNothing);
        expect(find.textContaining('1C 2025'), findsNothing);
        expect(find.textContaining('Ingreso 2026'), findsNothing);

        // Elegir 1C 2026
        await tester.tap(find.text('1C 2026 (1)'));
        await tester.pumpAndSettle();

        // Banner de contexto histórico + materias históricas en solo lectura
        expect(find.text('Solo lectura'), findsOneWidget);
        expect(find.text('Volver a MIeL actual'), findsOneWidget);
        expect(find.text('Materias — 1C 2026'), findsOneWidget);
        expect(find.text('Analisis Matematico I'), findsOneWidget);
        // En solo lectura NO se muestra "Organizar materias" ni el dropdown inferior
        expect(find.text('Organizar materias'), findsNothing);
        expect(find.text('1C 2026'), findsNothing);

        // Volver a MIeL actual en un clic
        await tester.tap(find.text('Volver a MIeL actual'));
        await tester.pumpAndSettle();

        expect(find.text('Materias activas'), findsOneWidget);
        expect(find.text('Solo lectura'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'MensajeriaView, ForoView, PortafolioView y EvaluacionView ocultan acciones de escritura en readOnly',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        const mainCreds = MielCredentials(
          username: '11111111',
          password: 'pwd',
        );
        final histReader = _FakeHistoricoReader(termId: '1C2026');
        final histSubject = historicalSummaryToSubject(
          const MielSubjectBadgeSummary(
            idComision: '20097240',
            name: 'Analisis Matematico I',
            commissionCode: '01-2900',
            isHidden: false,
            hasContenidos: true,
            hasPortafolio: true,
            hasMensajeria: true,
            hasForo: true,
            hasEvaluacion: true,
          ),
          0,
        );

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            mielClientProvider.overrideWith((_) async => histReader),
            mielInteractiveReaderProvider.overrideWith((_) async => histReader),
            appSessionProvider.overrideWith(
              () => _StaticSessionController(mainCreds),
            ),
            historicoIndexFetcherProvider.overrideWithValue(
              () async => fixtureMielHistoricoIndex,
            ),
            historicoClientFactoryProvider.overrideWithValue((_) => histReader),
          ],
        );
        addTearDown(container.dispose);

        // Posicionar historial en período histórico 1C2026
        container
            .read(navigationHistoryProvider.notifier)
            .navigateTo(
              const NavigationHistoryEntry.module(
                subjectId: '20097240',
                tool: MielToolKind.mensajeria,
                moduleSectionIndex: 1,
                historicoTermId: '1C2026',
              ),
            );

        // 1. Mensajería readOnly: sin botón Redactar ni Todas las materias
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildMielLightTheme(),
              home: Scaffold(
                body: MensajeriaView(
                  subject: histSubject,
                  sectionIndex: 1,
                  readOnly: true,
                  baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Redactar'), findsNothing);
        expect(find.text('Todas las materias'), findsNothing);
        expect(find.text('Bandeja de Entrada'), findsOneWidget);

        // 2. Foro readOnly (hilo): sin botón Nuevo mensaje ni Responder
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildMielLightTheme(),
              home: Scaffold(
                body: ForoView(
                  subject: histSubject,
                  selectedTopicId: '101',
                  onSelectTopic: (_) {},
                  readOnly: true,
                  baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Nuevo mensaje'), findsNothing);
        expect(find.text('Responder'), findsNothing);

        // 3. Portafolio readOnly (detalle): sin tarjeta de nueva entrega
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildMielLightTheme(),
              home: Scaffold(
                body: PortafolioView(
                  subject: histSubject,
                  sectionIndex: 0,
                  hasControlledPractice: true,
                  controlledSelectedPractice: const PortfolioPractice(
                    idPractica: '501',
                    idComision: '20097240',
                    moduleName: 'Módulo 1',
                    title: 'TP 1',
                    deliveryType: 'obligatoria individual',
                    dueDate: '01/05/2026',
                    deliveryDate: '',
                    correctionDate: '',
                    status: 'Corregida',
                    grade: '8',
                    detailUrl: '',
                  ),
                  readOnly: true,
                  baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Enviar entrega'), findsNothing);
        expect(find.text('Realizar nueva entrega'), findsNothing);

        // 4. Evaluación readOnly: sin enlace [Ingresar]
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildMielLightTheme(),
              home: Scaffold(
                body: EvaluacionView(
                  subject: histSubject,
                  readOnly: true,
                  baseUrl: 'https://mielhistorico.unlam.edu.ar/1C2026',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('[Ingresar]'), findsNothing);
        expect(find.text('Solo lectura'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
