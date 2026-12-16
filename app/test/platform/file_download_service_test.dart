import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libremiel/core/network/miel_client.dart';
import 'package:libremiel/platform/file_download_service.dart';
import 'package:path/path.dart' as p;

class _FakeDownloadReader implements MielInteractiveReader {
  @override
  Future<DownloadedFileResult> downloadAuthenticatedFile(
    String urlOrPath,
    String destinationDir, {
    String? fallbackFileName,
    void Function(int received, int total)? onProgress,
  }) async {
    final name = fallbackFileName ?? 'apunte.pdf';
    final filePath = p.join(destinationDir, name);
    final file = File(filePath);
    await file.writeAsBytes(const [0x25, 0x50, 0x44, 0x46], flush: true);
    return DownloadedFileResult(
      filePath: filePath,
      fileName: name,
      bytesWritten: 4,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileDownloadService en Android', () {
    const channel = MethodChannel(
      'io.github.tiago_pujia.libremiel/android_system_downloads_test',
    );
    final calls = <MethodCall>[];
    late Directory tempStagingDir;

    setUp(() async {
      calls.clear();
      tempStagingDir = await Directory.systemTemp.createTemp(
        'libremiel_dl_test_',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'saveToPublicDownloads' => <String, dynamic>{
                'filePath': 'content://media/external/downloads/42',
                'fileName': 'Guia_TP1 (1).pdf',
                'displayFolder': 'Descargas/LibreMIeL',
                'isPublicDownload': true,
              },
              'fileExists' =>
                (call.arguments as Map)['filePath'] ==
                    'content://media/external/downloads/42',
              'openLocalFile' => true,
              'openDownloadsFolder' => true,
              _ => null,
            };
          });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (tempStagingDir.existsSync()) {
        await tempStagingDir.delete(recursive: true);
      }
    });

    test('downloadFromMiel guarda en Descargas/LibreMIeL vía MediaStore en Android', () async {
      final service = FileDownloadService(
        channel: channel,
        isAndroidOverride: true,
        stagingDirectoryResolver: () async => tempStagingDir,
      );

      final result = await service.downloadFromMiel(
        reader: _FakeDownloadReader(),
        urlOrPath: '/contenido/event/descargarElemento/99',
        fallbackFileName: 'Guia_TP1.pdf',
      );

      expect(result.filePath, 'content://media/external/downloads/42');
      expect(result.fileName, 'Guia_TP1 (1).pdf');
      expect(result.bytesWritten, 4);

      expect(calls, hasLength(1));
      expect(calls.first.method, 'saveToPublicDownloads');
      final args = Map<String, dynamic>.from(calls.first.arguments as Map);
      expect(args['fileName'], 'Guia_TP1.pdf');
      expect(args['mimeType'], 'application/pdf');
      expect(args['subFolder'], 'LibreMIeL');
      expect(
        (args['sourcePath'] as String).startsWith(tempStagingDir.path),
        isTrue,
      );
    });

    test('doesDownloadedFileExist y openDownloadedFile soportan URIs content:// de MediaStore', () async {
      final service = FileDownloadService(
        channel: channel,
        isAndroidOverride: true,
      );

      expect(
        await service.doesDownloadedFileExist(
          'content://media/external/downloads/42',
        ),
        isTrue,
      );
      expect(
        await service.doesDownloadedFileExist(
          'content://media/external/downloads/999',
        ),
        isFalse,
      );

      final opened = await service.openDownloadedFile(
        'content://media/external/downloads/42',
        mimeType: 'application/pdf',
      );
      expect(opened, isTrue);

      final openCall = calls.last;
      expect(openCall.method, 'openLocalFile');
      final openArgs = Map<String, dynamic>.from(openCall.arguments as Map);
      expect(openArgs['filePath'], 'content://media/external/downloads/42');
      expect(openArgs['mimeType'], 'application/pdf');
    });

    test('openContainingFolder y openFolder invocan openDownloadsFolder en Android', () async {
      final service = FileDownloadService(
        channel: channel,
        isAndroidOverride: true,
      );

      expect(
        await service.openContainingFolder(
          'content://media/external/downloads/42',
        ),
        isTrue,
      );
      expect(
        await service.openFolder('/storage/emulated/0/Download/LibreMIeL'),
        isTrue,
      );

      expect(calls, hasLength(2));
      for (final call in calls) {
        expect(call.method, 'openDownloadsFolder');
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['subFolder'], 'LibreMIeL');
      }
    });
  });
}
