import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Plataformas contempladas para resolver la ubicación de la base SQLite.
enum LibreMielDbPlatform { android, ios, windows, linux, macos, other }

/// Detecta la plataforma actual de ejecución.
LibreMielDbPlatform currentLibreMielDbPlatform() {
  if (kIsWeb) return LibreMielDbPlatform.other;
  if (Platform.isAndroid) return LibreMielDbPlatform.android;
  if (Platform.isIOS) return LibreMielDbPlatform.ios;
  if (Platform.isWindows) return LibreMielDbPlatform.windows;
  if (Platform.isLinux) return LibreMielDbPlatform.linux;
  if (Platform.isMacOS) return LibreMielDbPlatform.macos;
  return LibreMielDbPlatform.other;
}

/// Callback sin parámetros para usar directamente en `const DriftNativeOptions`.
Future<Directory> defaultLibreMielDatabaseDirectory() =>
    resolveLibreMielDatabaseDirectory();

/// Resuelve el directorio donde Drift debe almacenar `libremiel.sqlite`
/// (y sus archivos `-wal` / `-shm`).
///
/// Reglas por plataforma:
/// - **Android / iOS**: mantiene `getApplicationDocumentsDirectory()` (carpeta
///   interna privada de la app, compatible con `WorkManager` y versiones previas).
/// - **Escritorio (Windows / Linux / macOS)**: nunca escribe en `Documentos`.
///   1. En instalaciones con carpeta escribible (p. ej. Windows instalado en
///      `D:\LibreMIeL` o `%LOCALAPPDATA%\Programs\LibreMIeL`, o Linux portable),
///      usa `<carpeta_instalación>/db`.
///   2. Si la carpeta del ejecutable es de solo lectura, de sistema (`/opt`,
///      `/usr`, `/tmp/.mount_` en AppImage, `C:\Program Files`) o un `.app` de
///      macOS, usa `<applicationSupportDirectory>/db`.
///   3. Si todavía existe una base heredada en `Documentos` y no existe en el
///      destino, migra automáticamente `libremiel.sqlite`, `-wal` y `-shm` y
///      limpia los archivos heredados de `Documentos`.
Future<Directory> resolveLibreMielDatabaseDirectory({
  LibreMielDbPlatform? platform,
  String? resolvedExecutablePath,
  Future<Directory> Function()? supportDirectoryProvider,
  Future<Directory> Function()? documentsDirectoryProvider,
  bool Function(Directory dir)? writabilityProbe,
  String databaseName = 'libremiel',
}) async {
  final effectivePlatform = platform ?? currentLibreMielDbPlatform();
  final docsProvider =
      documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  // En móviles, getApplicationDocumentsDirectory() ya apunta al sandbox privado.
  if (effectivePlatform == LibreMielDbPlatform.android ||
      effectivePlatform == LibreMielDbPlatform.ios) {
    return docsProvider();
  }

  final supportProvider =
      supportDirectoryProvider ?? getApplicationSupportDirectory;
  final probe = writabilityProbe ?? _probeDirectoryWritable;

  Directory? targetDir;

  final exePath = resolvedExecutablePath ?? Platform.resolvedExecutable;
  if (exePath.isNotEmpty) {
    final installDir = File(exePath).parent.path;
    if (!_isSystemOrEphemeralInstallDir(installDir, effectivePlatform)) {
      final candidate = Directory(p.join(installDir, 'db'));
      if (probe(candidate)) {
        targetDir = candidate;
      }
    }
  }

  if (targetDir == null) {
    final supportDir = await supportProvider();
    targetDir = Directory(p.join(supportDir.path, 'db'));
    if (!targetDir.existsSync()) {
      targetDir.createSync(recursive: true);
    }
  }

  try {
    final legacyDocsDir = await docsProvider();
    _migrateLegacyDatabaseFiles(
      legacyDir: legacyDocsDir,
      targetDir: targetDir,
      databaseName: databaseName,
    );
  } catch (e) {
    debugPrint('LibreMIeL DB: no se pudo verificar migración heredada: $e');
  }

  return targetDir;
}

bool _isSystemOrEphemeralInstallDir(
  String dirPath,
  LibreMielDbPlatform platform,
) {
  if (platform == LibreMielDbPlatform.macos) {
    // Nunca escribir dentro del bundle .app firmado de macOS.
    return true;
  }
  if (platform == LibreMielDbPlatform.linux) {
    final normalized = p.posix.normalize(dirPath);
    const blockedPrefixes = [
      '/opt',
      '/usr',
      '/bin',
      '/sbin',
      '/lib',
      '/lib64',
      '/snap',
      '/app',
      '/tmp/.mount_',
    ];
    for (final prefix in blockedPrefixes) {
      if (prefix.endsWith('_')) {
        if (normalized.startsWith(prefix)) return true;
      } else if (normalized == prefix || normalized.startsWith('$prefix/')) {
        return true;
      }
    }
  }
  return false;
}

bool _probeDirectoryWritable(Directory dir) {
  try {
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final probeFile = File(p.join(dir.path, '.libremiel_write_probe_$pid'));
    probeFile.writeAsStringSync('ok', flush: true);
    if (probeFile.existsSync()) {
      probeFile.deleteSync();
    }
    return true;
  } catch (_) {
    return false;
  }
}

void _migrateLegacyDatabaseFiles({
  required Directory legacyDir,
  required Directory targetDir,
  required String databaseName,
}) {
  if (p.equals(p.normalize(legacyDir.path), p.normalize(targetDir.path))) {
    return;
  }

  final mainName = '$databaseName.sqlite';
  final legacyMain = File(p.join(legacyDir.path, mainName));
  final targetMain = File(p.join(targetDir.path, mainName));

  if (targetMain.existsSync() || !legacyMain.existsSync()) {
    return;
  }

  if (!targetDir.existsSync()) {
    targetDir.createSync(recursive: true);
  }

  const suffixes = ['', '-wal', '-shm'];
  final migratedLegacyFiles = <File>[];

  try {
    for (final suffix in suffixes) {
      final fileName = '$mainName$suffix';
      final src = File(p.join(legacyDir.path, fileName));
      if (!src.existsSync()) continue;
      final dst = File(p.join(targetDir.path, fileName));
      src.copySync(dst.path);
      migratedLegacyFiles.add(src);
    }

    if (!targetMain.existsSync() ||
        targetMain.lengthSync() != legacyMain.lengthSync()) {
      return;
    }

    for (final legacyFile in migratedLegacyFiles) {
      try {
        if (legacyFile.existsSync()) {
          legacyFile.deleteSync();
        }
      } catch (_) {
        // Si un archivo heredado está bloqueado externamente, no abortar.
      }
    }
  } catch (e) {
    debugPrint('LibreMIeL DB: error migrando SQLite heredado: $e');
  }
}
