import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/reader/widgets/reader_decoded_image.dart';
import 'package:legado_ios/services/reading/image_decode_future_cache.dart';

void main() {
  testWidgets('two visible comic images survive cache eviction and rebuilds', (
    tester,
  ) async {
    final first = _bitmap(0xff);
    final second = _bitmap(0x88);
    final cache = ImageDecodeFutureCache<String, Uint8List>(
      maxBytes: first.lengthInBytes,
      sizeOf: (bytes) => bytes.lengthInBytes,
    );
    final loads = <String>[];

    Future<void> rebuild(String firstRequest) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final (request, bytes) in [
                  (firstRequest, first),
                  ('second', second),
                ])
                  SizedBox(
                    height: 64,
                    width: 64,
                    child: _image(cache, request, () async {
                      loads.add(request);
                      return bytes;
                    }),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await rebuild('first');
    expect(find.byType(Image).hitTestable(), findsNWidgets(2));
    expect(cache.containsKey('first'), isFalse);
    expect(cache.containsKey('second'), isTrue);

    await rebuild('first');
    await rebuild('first');
    expect(find.byType(Image).hitTestable(), findsNWidgets(2));
    expect(loads, ['first', 'second']);

    await rebuild('changed first request');
    expect(find.byType(Image).hitTestable(), findsNWidgets(2));
    expect(loads, ['first', 'second', 'changed first request']);
  });

  testWidgets('retry replaces a mounted comic image’s failed future', (
    tester,
  ) async {
    final cache = ImageDecodeFutureCache<String, Uint8List>();
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _image(cache, 'first', () async {
            if (++attempts == 1) throw StateError('download failed');
            return _bitmap(0xff);
          }),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(attempts, 2);
  });
}

Widget _image(
  ImageDecodeFutureCache<String, Uint8List> cache,
  String request,
  Future<Uint8List> Function() load,
) {
  return ReaderDecodedImage(
    requestKey: request,
    cache: cache,
    load: load,
    placeholderBuilder: (_) => const SizedBox.shrink(),
    errorBuilder: (retry) =>
        TextButton(onPressed: retry, child: const Text('Retry')),
    fit: BoxFit.contain,
  );
}

// A 64×64 uncompressed 24-bit BMP, with rows already aligned to four bytes.
Uint8List _bitmap(int blue) {
  const offset = 54;
  const dimension = 64;
  const pixelBytes = dimension * dimension * 3;
  const length = offset + pixelBytes;
  final header = ByteData(length)
    ..setUint16(0, 0x4d42, Endian.little)
    ..setUint32(2, length, Endian.little)
    ..setUint32(10, offset, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setUint32(18, dimension, Endian.little)
    ..setUint32(22, dimension, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little)
    ..setUint32(34, pixelBytes, Endian.little);
  final bytes = header.buffer.asUint8List();
  for (var pixel = offset; pixel < length; pixel += 3) {
    bytes[pixel] = blue;
  }
  return bytes;
}
