import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Almacenamiento local de medios estáticos autenticados (imágenes de foros,
/// adjuntos visuales y fotos de perfil/avatares) para consulta sin conexión (Fase 9).
class OfflineMediaService {
  const OfflineMediaService({this.overrideDirectory});

  final Directory? overrideDirectory;

  static Directory? _cachedMediaDir;
  static final Map<String, int> _cachedTotalBytesByDir = <String, int>{};

  Future<Directory> _getMediaDirectory() async {
    final override = overrideDirectory;
    if (override != null) {
      if (!override.existsSync()) {
        override.createSync(recursive: true);
      }
      return override;
    }

    final cached = _cachedMediaDir;
    if (cached != null && cached.existsSync()) return cached;

    Directory dir;
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      dir = Directory(
        p.join(Directory.systemTemp.path, 'libremiel_offline_media'),
      );
    } else {
      try {
        final appSupport = await getApplicationSupportDirectory();
        dir = Directory(p.join(appSupport.path, 'offline_media'));
      } catch (_) {
        dir = Directory(
          p.join(Directory.systemTemp.path, 'libremiel_offline_media'),
        );
      }
    }
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    _cachedMediaDir = dir;
    return dir;
  }

  String _hashUrl(String url) {
    final digest = sha256.convert(utf8.encode(url.trim()));
    return digest.toString();
  }

  Future<Uint8List?> getCachedImageBytes(String url) async {
    try {
      if (url.trim().isEmpty) return null;
      final dir = await _getMediaDirectory();
      final file = File(p.join(dir.path, '${_hashUrl(url)}.bin'));
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        try {
          await file.setLastModified(DateTime.now());
        } catch (_) {}
        return bytes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveCachedImageBytes(
    String url,
    Uint8List bytes, {
    int? maxTotalBytes,
  }) async {
    try {
      if (url.trim().isEmpty || bytes.isEmpty) return;
      final dir = await _getMediaDirectory();
      final file = File(p.join(dir.path, '${_hashUrl(url)}.bin'));
      var prevSize = 0;
      if (await file.exists()) {
        try {
          prevSize = await file.length();
        } catch (_) {}
      }
      await file.writeAsBytes(bytes, flush: true);
      final cachedTotal = _cachedTotalBytesByDir[dir.path];
      if (cachedTotal != null) {
        final updated = cachedTotal - prevSize + bytes.length;
        _cachedTotalBytesByDir[dir.path] = updated < 0 ? 0 : updated;
      }
      if (maxTotalBytes != null) {
        await pruneToMaxBytes(maxTotalBytes);
      }
    } catch (_) {}
  }

  Future<int> getTotalCachedMediaBytes() async {
    try {
      final dir = await _getMediaDirectory();
      final cachedTotal = _cachedTotalBytesByDir[dir.path];
      if (cachedTotal != null) return cachedTotal;
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
      _cachedTotalBytesByDir[dir.path] = total;
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Aplica política LRU eliminando las imágenes más antiguas cuando el total
  /// en disco supera [maxBytes].
  Future<void> pruneToMaxBytes(int maxBytes) async {
    try {
      final safeMax = maxBytes < 0 ? 0 : maxBytes;
      final dir = await _getMediaDirectory();
      if (!await dir.exists()) {
        _cachedTotalBytesByDir[dir.path] = 0;
        return;
      }

      final files = <({File file, int size, DateTime modified})>[];
      var total = 0;
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            final stat = await entity.stat();
            total += stat.size;
            files.add((file: entity, size: stat.size, modified: stat.modified));
          } catch (_) {}
        }
      }

      if (total <= safeMax) {
        _cachedTotalBytesByDir[dir.path] = total;
        return;
      }

      files.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in files) {
        if (total <= safeMax) break;
        try {
          await entry.file.delete();
          total -= entry.size;
        } catch (_) {}
      }
      _cachedTotalBytesByDir[dir.path] = total < 0 ? 0 : total;
    } catch (_) {}
  }

  Future<void> clearAllCachedMedia() async {
    try {
      final dir = await _getMediaDirectory();
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
      _cachedTotalBytesByDir[dir.path] = 0;
    } catch (_) {}
  }
}
