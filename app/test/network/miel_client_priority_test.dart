import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/core/network/miel_client.dart';

class _ControlledHttpAdapter implements HttpClientAdapter {
  final List<String> startedPaths = <String>[];
  final Map<String, Completer<ResponseBody>> _pending =
      <String, Completer<ResponseBody>>{};
  final Map<String, Completer<void>> _startedSignals =
      <String, Completer<void>>{};
  int activeRequests = 0;
  int maxConcurrentRequests = 0;

  Future<void> waitForStarted(String path) {
    if (startedPaths.contains(path)) return Future<void>.value();
    return _startedSignals.putIfAbsent(path, () => Completer<void>()).future;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    activeRequests++;
    if (activeRequests > maxConcurrentRequests) {
      maxConcurrentRequests = activeRequests;
    }
    startedPaths.add(options.path);
    final signal = _startedSignals.remove(options.path);
    if (signal != null && !signal.isCompleted) {
      signal.complete();
    }
    final completer = Completer<ResponseBody>();
    _pending[options.path] = completer;
    try {
      return await completer.future;
    } finally {
      activeRequests--;
    }
  }

  void complete(String path, [String body = '<html>ok</html>']) {
    final completer = _pending.remove(path);
    if (completer == null) {
      throw StateError('No pending request for $path');
    }
    completer.complete(ResponseBody.fromString(body, 200));
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('DioMielClient prioriza navegación interactiva (high) sobre avatares (normal) y sync (low) manteniendo ejecución secuencial', () async {
    final adapter = _ControlledHttpAdapter();
    final dio = Dio(BaseOptions(baseUrl: kMielBaseUrl))
      ..httpClientAdapter = adapter;
    final client = DioMielClient(cookieJar: CookieJar(), dio: dio);

    // 1. Arranca una petición low en curso (ej. SyncEngine leyendo /principal/interno/)
    final firstLow = runWithMielRequestPriority(
      MielRequestPriority.low,
      () => client.fetchInternoHtml(),
    );
    await adapter.waitForStarted('/principal/interno/');
    expect(adapter.startedPaths, ['/principal/interno/']);

    // 2. Mientras la primera sigue en vuelo, se encolan: otro low, un avatar (normal) y un tab interactivo (high)
    final queuedLow = runWithMielRequestPriority(
      MielRequestPriority.low,
      () => client.fetchForoTemasHtml('100'),
    );
    final queuedNormal = client.downloadAuthenticatedBytes(
      '/data2/avatares/avatar1.jpg',
    );
    final queuedHigh = runWithMielRequestPriority(
      MielRequestPriority.high,
      () => client.fetchContenidosHtml('200'),
    );

    // Solo una petición activa a la vez
    expect(adapter.maxConcurrentRequests, 1);

    // 3. Completar la primera: la siguiente en iniciar debe ser HIGH, luego NORMAL, luego LOW
    adapter.complete('/principal/interno/');
    await firstLow;
    await adapter.waitForStarted('/contenido/archivos/comision/200');
    expect(adapter.startedPaths, [
      '/principal/interno/',
      '/contenido/archivos/comision/200',
    ]);

    adapter.complete('/contenido/archivos/comision/200');
    await queuedHigh;
    await adapter.waitForStarted('/data2/avatares/avatar1.jpg');
    expect(adapter.startedPaths, [
      '/principal/interno/',
      '/contenido/archivos/comision/200',
      '/data2/avatares/avatar1.jpg',
    ]);

    adapter.complete('/data2/avatares/avatar1.jpg', 'img');
    await queuedNormal;
    await adapter.waitForStarted('/forov2/temas/comision/100');
    expect(adapter.startedPaths, [
      '/principal/interno/',
      '/contenido/archivos/comision/200',
      '/data2/avatares/avatar1.jpg',
      '/forov2/temas/comision/100',
    ]);

    adapter.complete('/forov2/temas/comision/100');
    await queuedLow;

    expect(adapter.maxConcurrentRequests, 1);
  });

  test('DioMielClient reintenta rápido ante connectionTimeout o socket keep-alive cerrado y registra métricas', () async {
    var attempts = 0;
    final dio = Dio(BaseOptions(baseUrl: kMielBaseUrl))
      ..httpClientAdapter = _FlakyAdapter((options) async {
        attempts++;
        if (attempts == 1) {
          throw DioException.connectionTimeout(
            timeout: const Duration(seconds: 4),
            requestOptions: options,
          );
        }
        if (attempts == 2) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.unknown,
            error: const HttpException(
              'Connection closed before full header was received',
            ),
          );
        }
        return ResponseBody.fromString('<html>ok</html>', 200);
      });

    final client = DioMielClient(cookieJar: CookieJar(), dio: dio);
    final html = await runWithMielRequestPriority(
      MielRequestPriority.high,
      () => client.fetchContenidosHtml('300'),
    );

    expect(html, '<html>ok</html>');
    expect(attempts, 3);
    expect(DioMielClient.recentMetrics, isNotEmpty);
    expect(DioMielClient.recentMetrics.last.statusCode, 200);
  });
}

class _FlakyAdapter implements HttpClientAdapter {
  _FlakyAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}
