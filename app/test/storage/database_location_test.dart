import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/core/storage/database_location.dart';
import 'package:path/path.dart' as p;

void main() {
  group('resolveLibreMielDatabaseDirectory', () {
    late Directory tempRoot;
    late Directory installDir;
    late Directory supportDir;
    late Directory docsDir;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('libremiel_db_loc_');
      installDir = Directory(p.join(tempRoot.path, 'install'))..createSync();
      supportDir = Directory(p.join(tempRoot.path, 'support'))..createSync();
      docsDir = Directory(p.join(tempRoot.path, 'documents'))..createSync();
    });

    tearDown(() {
      if (tempRoot.existsSync()) {
        tempRoot.deleteSync(recursive: true);
      }
    });

    test(
      'usa <carpeta_instalación>/db en Windows cuando la carpeta es escribible',
      () async {
        final exePath = p.join(installDir.path, 'libremiel.exe');
        final resolved = await resolveLibreMielDatabaseDirectory(
          platform: LibreMielDbPlatform.windows,
          resolvedExecutablePath: exePath,
          supportDirectoryProvider: () async => supportDir,
          documentsDirectoryProvider: () async => docsDir,
        );

        expect(resolved.path, p.join(installDir.path, 'db'));
        expect(resolved.existsSync(), isTrue);
      },
    );

    test('cae a <applicationSupport>/db (nunca Documentos) si la carpeta de instalación es de solo lectura', () async {
      final exePath = p.join(installDir.path, 'libremiel.exe');
      final resolved = await resolveLibreMielDatabaseDirectory(
        platform: LibreMielDbPlatform.windows,
        resolvedExecutablePath: exePath,
        supportDirectoryProvider: () async => supportDir,
        documentsDirectoryProvider: () async => docsDir,
        writabilityProbe: (_) => false,
      );

      expect(resolved.path, p.join(supportDir.path, 'db'));
      expect(resolved.path, isNot(docsDir.path));
      expect(resolved.existsSync(), isTrue);
    });

    test('en Linux bajo /opt/libremiel o AppImage usa <applicationSupport>/db y nunca Documentos', () async {
      final resolvedOpt = await resolveLibreMielDatabaseDirectory(
        platform: LibreMielDbPlatform.linux,
        resolvedExecutablePath: '/opt/libremiel/libremiel',
        supportDirectoryProvider: () async => supportDir,
        documentsDirectoryProvider: () async => docsDir,
        writabilityProbe: (_) => true,
      );
      expect(resolvedOpt.path, p.join(supportDir.path, 'db'));

      final resolvedAppImage = await resolveLibreMielDatabaseDirectory(
        platform: LibreMielDbPlatform.linux,
        resolvedExecutablePath: '/tmp/.mount_LibreM123/usr/bin/libremiel',
        supportDirectoryProvider: () async => supportDir,
        documentsDirectoryProvider: () async => docsDir,
        writabilityProbe: (_) => true,
      );
      expect(resolvedAppImage.path, p.join(supportDir.path, 'db'));
    });

    test('en macOS usa siempre <applicationSupport>/db', () async {
      final resolved = await resolveLibreMielDatabaseDirectory(
        platform: LibreMielDbPlatform.macos,
        resolvedExecutablePath: p.join(installDir.path, 'LibreMIeL'),
        supportDirectoryProvider: () async => supportDir,
        documentsDirectoryProvider: () async => docsDir,
        writabilityProbe: (_) => true,
      );

      expect(resolved.path, p.join(supportDir.path, 'db'));
    });

    test('en Android mantiene getApplicationDocumentsDirectory()', () async {
      final resolved = await resolveLibreMielDatabaseDirectory(
        platform: LibreMielDbPlatform.android,
        resolvedExecutablePath: '/data/app/libremiel',
        supportDirectoryProvider: () async => supportDir,
        documentsDirectoryProvider: () async => docsDir,
      );

      expect(resolved.path, docsDir.path);
    });

    test('migra los 3 archivos .sqlite heredados desde Documentos y los elimina de Documentos', () async {
      final legacyMain = File(p.join(docsDir.path, 'libremiel.sqlite'))
        ..writeAsStringSync('sqlite-main-payload');
      final legacyWal = File(p.join(docsDir.path, 'libremiel.sqlite-wal'))
        ..writeAsStringSync('sqlite-wal-payload');
      final legacyShm = File(p.join(docsDir.path, 'libremiel.sqlite-shm'))
        ..writeAsStringSync('sqlite-shm-payload');

      final exePath = p.join(installDir.path, 'libremiel.exe');
      final resolved = await resolveLibreMielDatabaseDirectory(
        platform: LibreMielDbPlatform.windows,
        resolvedExecutablePath: exePath,
        supportDirectoryProvider: () async => supportDir,
        documentsDirectoryProvider: () async => docsDir,
      );

      final targetMain = File(p.join(resolved.path, 'libremiel.sqlite'));
      final targetWal = File(p.join(resolved.path, 'libremiel.sqlite-wal'));
      final targetShm = File(p.join(resolved.path, 'libremiel.sqlite-shm'));

      expect(targetMain.existsSync(), isTrue);
      expect(targetMain.readAsStringSync(), 'sqlite-main-payload');
      expect(targetWal.existsSync(), isTrue);
      expect(targetWal.readAsStringSync(), 'sqlite-wal-payload');
      expect(targetShm.existsSync(), isTrue);
      expect(targetShm.readAsStringSync(), 'sqlite-shm-payload');

      expect(legacyMain.existsSync(), isFalse);
      expect(legacyWal.existsSync(), isFalse);
      expect(legacyShm.existsSync(), isFalse);
    });

    test(
      'no sobrescribe la base nueva si ya existe en la carpeta de destino',
      () async {
        final targetDbDir = Directory(p.join(installDir.path, 'db'))
          ..createSync(recursive: true);
        final targetMain = File(p.join(targetDbDir.path, 'libremiel.sqlite'))
          ..writeAsStringSync('new-db-content');
        final legacyMain = File(p.join(docsDir.path, 'libremiel.sqlite'))
          ..writeAsStringSync('old-db-content');

        final exePath = p.join(installDir.path, 'libremiel.exe');
        await resolveLibreMielDatabaseDirectory(
          platform: LibreMielDbPlatform.windows,
          resolvedExecutablePath: exePath,
          supportDirectoryProvider: () async => supportDir,
          documentsDirectoryProvider: () async => docsDir,
        );

        expect(targetMain.readAsStringSync(), 'new-db-content');
        expect(legacyMain.existsSync(), isTrue);
      },
    );
  });
}
