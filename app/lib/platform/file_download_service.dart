import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/network/miel_client.dart';

/// Servicio multiplataforma para guardar y abrir archivos descargados desde MIeL.
class FileDownloadService {
  const FileDownloadService({
    MethodChannel? channel,
    this.isAndroidOverride,
    this.stagingDirectoryResolver,
  }) : _channel = channel ?? _defaultAndroidSystemChannel;

  static const MethodChannel _defaultAndroidSystemChannel = MethodChannel(
    'io.github.tiago_pujia.libremiel/android_system',
  );

  static const String androidPublicSubFolder = 'LibreMIeL';

  final MethodChannel _channel;
  @visibleForTesting
  final bool? isAndroidOverride;
  @visibleForTesting
  final Future<Directory> Function()? stagingDirectoryResolver;

  bool get _isAndroid => isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  /// Indica si el sistema operativo actual permite abrir archivos locales con
  /// una aplicación nativa del sistema.
  bool get supportsSystemFileOpen {
    if (kIsWeb) return false;
    return Platform.isLinux ||
        Platform.isWindows ||
        Platform.isMacOS ||
        Platform.isAndroid ||
        Platform.isIOS;
  }

  /// Etiqueta descriptiva del visor nativo según el sistema operativo actual.
  String get currentOsOpenDescription {
    if (kIsWeb) return 'Abrir en el navegador';
    if (Platform.isLinux) return 'Abre con el visor predeterminado de Linux';
    if (Platform.isWindows) {
      return 'Abre con el visor predeterminado de Windows';
    }
    if (Platform.isMacOS) return 'Abre con Vista Previa / visor de macOS';
    if (Platform.isAndroid) return 'Abre con el visor de PDF de Android';
    if (Platform.isIOS) return 'Abre con el visor del sistema (iOS)';
    return 'Abre con la aplicación predeterminada del sistema';
  }

  /// Determina si un recurso de MIeL corresponde a un archivo PDF a partir de
  /// su tipo declarado, nombre de archivo o URL.
  static bool isPdfFile({String? fileType, String? fileName, String? url}) {
    final normalizedType = (fileType ?? '').trim().toLowerCase();
    if (normalizedType == 'pdf' || normalizedType == 'application/pdf') {
      return true;
    }
    final normalizedName = (fileName ?? '').trim().toLowerCase();
    if (normalizedName.endsWith('.pdf')) {
      return true;
    }
    final rawUrl = (url ?? '').trim();
    if (rawUrl.isNotEmpty) {
      final parsed = Uri.tryParse(rawUrl);
      final path = (parsed?.path ?? rawUrl).toLowerCase();
      if (path.endsWith('.pdf')) {
        return true;
      }
    }
    return false;
  }

  /// Obtiene el directorio de descargas para archivos de LibreMIeL (`Downloads/LibreMIeL`
  /// en escritorio o directorio de documentos de la aplicación si no está disponible).
  Future<Directory> resolveDownloadsDirectory() async {
    Directory? baseDir;
    try {
      baseDir = await getDownloadsDirectory();
    } catch (_) {
      baseDir = null;
    }
    baseDir ??= await getApplicationDocumentsDirectory();

    final target = Directory(p.join(baseDir.path, 'LibreMIeL'));
    if (!target.existsSync()) {
      target.createSync(recursive: true);
    }
    return target;
  }

  /// Obtiene un directorio temporal dedicado para abrir vistas previas de PDFs
  /// sin ensuciar la carpeta `Descargas/LibreMIeL` del usuario.
  Future<Directory> resolveTempPreviewDirectory() async {
    final tempRoot = await getTemporaryDirectory();
    final target = Directory(p.join(tempRoot.path, 'libremiel_preview'));
    if (!target.existsSync()) {
      target.createSync(recursive: true);
    } else {
      _pruneStalePreviewFiles(target);
    }
    return target;
  }

  Future<Directory> _resolveAndroidStagingDirectory() async {
    if (stagingDirectoryResolver != null) {
      final dir = await stagingDirectoryResolver!();
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return dir;
    }
    final tempRoot = await getTemporaryDirectory();
    final target = Directory(
      p.join(tempRoot.path, 'libremiel_downloads_staging'),
    );
    if (!target.existsSync()) {
      target.createSync(recursive: true);
    } else {
      _pruneStalePreviewFiles(target);
    }
    return target;
  }

  void _pruneStalePreviewFiles(Directory dir) {
    try {
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        try {
          if (entity.lastModifiedSync().isBefore(cutoff)) {
            entity.deleteSync();
          }
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Descarga un archivo autenticado desde MIeL hacia la carpeta `Descargas/LibreMIeL`.
  ///
  /// En Android guarda el archivo en la carpeta pública `Descargas/LibreMIeL`
  /// mediante `MediaStore.Downloads` (API 29+) o almacenamiento público de
  /// Descargas (API 24–28), con respaldo seguro al directorio de la app si el
  /// sistema impide el acceso público.
  Future<DownloadedFileResult> downloadFromMiel({
    required MielInteractiveReader reader,
    required String urlOrPath,
    String? fallbackFileName,
    void Function(int received, int total)? onProgress,
  }) async {
    if (_isAndroid) {
      final stagingDir = await _resolveAndroidStagingDirectory();
      final staged = await reader.downloadAuthenticatedFile(
        urlOrPath,
        stagingDir.path,
        fallbackFileName: fallbackFileName,
        onProgress: onProgress,
      );

      try {
        final saved = await _channel.invokeMapMethod<String, dynamic>(
          'saveToPublicDownloads',
          <String, dynamic>{
            'sourcePath': staged.filePath,
            'fileName': staged.fileName,
            'mimeType': _inferMimeType(staged.fileName),
            'subFolder': androidPublicSubFolder,
          },
        );
        final savedPath = (saved?['filePath'] as String?)?.trim() ?? '';
        final savedName = (saved?['fileName'] as String?)?.trim() ?? '';
        if (savedPath.isNotEmpty) {
          return DownloadedFileResult(
            filePath: savedPath,
            fileName: savedName.isNotEmpty ? savedName : staged.fileName,
            bytesWritten: staged.bytesWritten,
          );
        }
      } catch (_) {}

      // Respaldo seguro en caso de fallo nativo o dispositivo legacy sin permiso.
      final fallbackDir = await resolveDownloadsDirectory();
      final fallbackPath = allocateUniqueFilePath(
        fallbackDir.path,
        staged.fileName,
      );
      final stagedFile = File(staged.filePath);
      if (stagedFile.existsSync()) {
        await stagedFile.copy(fallbackPath);
        try {
          await stagedFile.delete();
        } catch (_) {}
      }
      return DownloadedFileResult(
        filePath: fallbackPath,
        fileName: p.basename(fallbackPath),
        bytesWritten: staged.bytesWritten,
      );
    }

    final targetDir = await resolveDownloadsDirectory();
    return reader.downloadAuthenticatedFile(
      urlOrPath,
      targetDir.path,
      fallbackFileName: fallbackFileName,
      onProgress: onProgress,
    );
  }

  /// Descarga un archivo autenticado en caché temporal para abrirlo directamente
  /// con el visor del sistema operativo sin guardarlo en `Descargas`.
  Future<DownloadedFileResult> downloadForPreview({
    required MielInteractiveReader reader,
    required String urlOrPath,
    String? fallbackFileName,
    void Function(int received, int total)? onProgress,
  }) async {
    final targetDir = await resolveTempPreviewDirectory();
    return reader.downloadAuthenticatedFile(
      urlOrPath,
      targetDir.path,
      fallbackFileName: fallbackFileName,
      onProgress: onProgress,
    );
  }

  /// Comprueba si un archivo descargado previamente sigue existiendo en disco
  /// (soportando tanto rutas locales como URIs `content://` de MediaStore en Android).
  Future<bool> doesDownloadedFileExist(String? filePath) async {
    if (filePath == null || filePath.isEmpty) return false;
    if (_isAndroid && filePath.startsWith('content://')) {
      try {
        final exists = await _channel.invokeMethod<bool>(
          'fileExists',
          <String, dynamic>{'filePath': filePath},
        );
        return exists == true;
      } catch (_) {
        return false;
      }
    }
    return File(filePath).existsSync();
  }

  String _inferMimeType(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    return switch (ext) {
      '.pdf' => 'application/pdf',
      '.png' => 'image/png',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.txt' => 'text/plain',
      '.html' || '.htm' => 'text/html',
      '.zip' => 'application/zip',
      '.doc' => 'application/msword',
      '.docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.xls' => 'application/vnd.ms-excel',
      '.xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      '.ppt' => 'application/vnd.ms-powerpoint',
      '.pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      _ => 'application/octet-stream',
    };
  }

  /// Abre un archivo local con la aplicación predeterminada del sistema operativo.
  Future<bool> openDownloadedFile(String filePath, {String? mimeType}) async {
    if (filePath.isEmpty) return false;

    if (_isAndroid) {
      final isContentUri = filePath.startsWith('content://');
      if (!isContentUri && !File(filePath).existsSync()) {
        return false;
      }
      try {
        final opened = await _channel.invokeMethod<bool>(
          'openLocalFile',
          <String, dynamic>{
            'filePath': filePath,
            'mimeType':
                mimeType ??
                (isContentUri
                    ? 'application/octet-stream'
                    : _inferMimeType(filePath)),
          },
        );
        return opened == true;
      } catch (_) {
        return false;
      }
    }

    final file = File(filePath);
    if (!file.existsSync()) return false;

    try {
      if (Platform.isLinux) {
        // Modo detached evita quedar esperando si el visor PDF hereda stdout/stderr.
        await Process.start('xdg-open', [
          filePath,
        ], mode: ProcessStartMode.detached);
        return true;
      } else if (Platform.isMacOS) {
        final result = await Process.run('open', [filePath]);
        if (result.exitCode == 0) return true;
      } else if (Platform.isWindows) {
        final result = await Process.run('cmd', [
          '/c',
          'start',
          '',
          filePath,
        ], runInShell: true);
        if (result.exitCode == 0) return true;
      }
    } catch (_) {}

    final uri = Uri.file(filePath);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Abre la carpeta que contiene el archivo descargado en el explorador del sistema.
  Future<bool> openContainingFolder(String filePath) async {
    if (_isAndroid) {
      try {
        final opened = await _channel.invokeMethod<bool>(
          'openDownloadsFolder',
          <String, dynamic>{
            'filePath': filePath,
            'subFolder': androidPublicSubFolder,
          },
        );
        return opened == true;
      } catch (_) {
        return false;
      }
    }

    final dirPath = p.dirname(filePath);
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return false;

    try {
      if (Platform.isLinux) {
        await Process.start('xdg-open', [
          dirPath,
        ], mode: ProcessStartMode.detached);
        return true;
      } else if (Platform.isMacOS) {
        final result = await Process.run('open', ['-R', filePath]);
        if (result.exitCode == 0) return true;
      } else if (Platform.isWindows) {
        final result = await Process.run('explorer.exe', ['/select,$filePath']);
        if (result.exitCode == 0) return true;
      }
    } catch (_) {}

    final uri = Uri.directory(dirPath);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Abre una carpeta directamente en el explorador de archivos del sistema.
  Future<bool> openFolder(String folderPath) async {
    if (_isAndroid) {
      try {
        final opened = await _channel.invokeMethod<bool>(
          'openDownloadsFolder',
          <String, dynamic>{
            'filePath': folderPath,
            'subFolder': androidPublicSubFolder,
          },
        );
        return opened == true;
      } catch (_) {
        return false;
      }
    }

    if (folderPath.isEmpty) return false;
    final dir = Directory(folderPath);
    if (!dir.existsSync()) return false;

    try {
      if (Platform.isLinux) {
        await Process.start('xdg-open', [
          folderPath,
        ], mode: ProcessStartMode.detached);
        return true;
      } else if (Platform.isMacOS) {
        final result = await Process.run('open', [folderPath]);
        if (result.exitCode == 0) return true;
      } else if (Platform.isWindows) {
        final result = await Process.run('explorer.exe', [folderPath]);
        if (result.exitCode == 0) return true;
      }
    } catch (_) {}

    final uri = Uri.directory(folderPath);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
