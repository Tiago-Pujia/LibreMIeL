import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/app/app_providers.dart';
import 'package:libremiel/core/storage/app_database.dart';
import 'package:libremiel/core/storage/offline_media_service.dart';
import 'package:libremiel/core/theme/miel_theme.dart';
import 'package:libremiel/features/settings/settings_screen.dart';
import 'package:libremiel/platform/updater/update_models.dart';
import 'package:libremiel/platform/updater/updater_controller.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSessionController extends AppSessionController {
  _FakeSessionController(this._initial);

  final AppSessionState _initial;

  @override
  AppSessionState build() => _initial;

  @override
  Future<void> stepUiZoomScale(double delta) async {
    final next = (state.uiZoomScale + delta).clamp(0.8, 1.5);
    state = state.copyWith(uiZoomScale: next);
  }

  @override
  Future<void> resetUiZoomScale() async {
    state = state.copyWith(uiZoomScale: 1.0);
  }
}

class _FakeUpdaterNotifier extends UpdaterNotifier {
  _FakeUpdaterNotifier(this._initial);

  final UpdaterState _initial;

  @override
  UpdaterState build() => _initial;
}

class _FakeOfflineMediaService extends OfflineMediaService {
  const _FakeOfflineMediaService(Directory rootDir)
    : super(overrideDirectory: rootDir);

  @override
  Future<int> getTotalCachedMediaBytes() async => 2 * 1024 * 1024;
}

void main() {
  group('SettingsScreen layout responsivo en Android y Escritorio', () {
    late AppDatabase db;
    late Directory tempDir;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      tempDir = await Directory.systemTemp.createTemp('libremiel_settings_');
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    Widget buildApp({
      required bool isMobile,
      double zoomScale = 1.0,
      bool hasUpdate = false,
    }) {
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          offlineMediaServiceProvider.overrideWithValue(
            _FakeOfflineMediaService(tempDir),
          ),
          appSessionProvider.overrideWith(
            () => _FakeSessionController(
              AppSessionState(
                isAuthenticated: true,
                offlineModeEnabled: true,
                uiZoomScale: zoomScale,
              ),
            ),
          ),
          updaterProvider.overrideWith(
            () => _FakeUpdaterNotifier(
              UpdaterState(
                currentVersion: '0.3.0',
                status: hasUpdate
                    ? UpdateStatus.updateAvailable
                    : UpdateStatus.upToDate,
                availableRelease: hasUpdate
                    ? ReleaseInfo(
                        version: '0.4.0',
                        tagName: 'v0.4.0',
                        releaseNotes: 'Mejoras de Android.',
                        assetName: 'LibreMIeL-0.4.0-android.apk',
                        downloadUrl: 'https://example.com/app.apk',
                        assetSize: 20 * 1024 * 1024,
                        expectedSha256: 'abc',
                        publishedAt: DateTime(2026, 12, 16),
                      )
                    : null,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildMielDarkTheme(),
          home: Scaffold(
            body: SettingsScreen(
              initialTab: MielProfileTab.ajustesLibreMiel,
              isMobileOverride: isMobile,
            ),
          ),
        ),
      );
    }

    testWidgets(
      'en pantalla móvil angosta apila controles de zoom, caché y actualización sin aplastar textos ni mostrar atajos de PC',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          buildApp(isMobile: true, zoomScale: 1.2, hasUpdate: true),
        );
        await tester.pumpAndSettle();

        // No debe mostrar atajos de teclado y ratón de escritorio en móvil.
        expect(find.text('Atajos de teclado y ratón'), findsNothing);
        expect(find.textContaining('Ctrl + Rueda'), findsNothing);

        // El control de zoom (120% y Restablecer) debe ubicarse debajo del título,
        // dejando el ancho completo al texto en Android.
        final zoomTitleFinder = find.text('Zoom de lectura e interfaz');
        final zoomPctFinder = find.text('120%');
        final resetFinder = find.text('Restablecer');
        expect(zoomTitleFinder, findsOneWidget);
        expect(zoomPctFinder, findsOneWidget);
        expect(resetFinder, findsOneWidget);

        expect(
          tester.getTopLeft(zoomPctFinder).dy,
          greaterThan(tester.getBottomLeft(zoomTitleFinder).dy),
        );

        // El botón "Vaciar caché" también debe apilarse debajo de su título.
        final cacheTitleFinder = find.textContaining(
          'Espacio en disco ocupado:',
        );
        final clearCacheFinder = find.text('Vaciar caché');
        await tester.scrollUntilVisible(clearCacheFinder, 250);
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(clearCacheFinder).dy,
          greaterThan(tester.getBottomLeft(cacheTitleFinder).dy),
        );

        // El badge de nueva versión también debe apilarse debajo del título en móvil.
        final versionTitleFinder = find.text('Versión instalada: v0.3.0');
        final updateBadgeFinder = find.text('¡Nueva versión!');
        await tester.scrollUntilVisible(updateBadgeFinder, 250);
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(updateBadgeFinder).dy,
          greaterThan(tester.getBottomLeft(versionTitleFinder).dy),
        );
      },
    );

    testWidgets(
      'en pantalla de escritorio mantiene controles alineados a la derecha y muestra atajos de teclado',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(buildApp(isMobile: false, zoomScale: 1.0));
        await tester.pumpAndSettle();

        expect(find.text('Atajos de teclado y ratón'), findsOneWidget);
        expect(find.textContaining('Ctrl + Rueda'), findsOneWidget);

        final zoomTitleFinder = find.text('Zoom de lectura e interfaz');
        final zoomPctFinder = find.text('100%');
        expect(
          tester.getTopLeft(zoomPctFinder).dx,
          greaterThan(tester.getTopLeft(zoomTitleFinder).dx + 200),
        );
      },
    );
  });
}
