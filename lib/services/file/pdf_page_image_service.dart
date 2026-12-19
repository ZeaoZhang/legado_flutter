import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';

class PdfPageImageService {
  static const MethodChannel _channel = MethodChannel('legado/pdf_renderer');

  static bool isPdfPageUri(String url) => PdfParser.isPdfPageUri(url);

  Future<File> renderPageToFile(
    String pdfPageUri, {
    int maxWidth = 1600,
  }) async {
    final pageRef = PdfParser.parsePageUri(pdfPageUri);
    if (pageRef == null) {
      throw ArgumentError.value(pdfPageUri, 'pdfPageUri', '不是有效的 PDF 页地址');
    }

    final outputFile = await _cacheFileFor(pageRef);
    if (await outputFile.exists() && await outputFile.length() > 0) {
      return outputFile;
    }

    await outputFile.parent.create(recursive: true);
    final renderedPath = await _channel.invokeMethod<String>('renderPage', {
      'filePath': pageRef.filePath,
      'pageIndex': pageRef.pageIndex,
      'outputPath': outputFile.path,
      'maxWidth': maxWidth,
    });

    final file = File(renderedPath ?? outputFile.path);
    if (!await file.exists() || await file.length() == 0) {
      throw StateError('PDF页面渲染失败: $pdfPageUri');
    }
    return file;
  }

  Future<File> _cacheFileFor(PdfPageRef pageRef) async {
    final appDir = await getApplicationSupportDirectory();
    final keyBytes = utf8.encode('${pageRef.filePath}#${pageRef.pageIndex}');
    final key = sha1.convert(keyBytes).toString();
    return File(
      path.join(
        appDir.path,
        'cache',
        'pdf_pages',
        '${key}_${pageRef.pageIndex}.png',
      ),
    );
  }
}
