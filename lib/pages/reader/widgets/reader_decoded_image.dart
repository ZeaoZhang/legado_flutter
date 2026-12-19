import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/image_decode_future_cache.dart';

class ReaderDecodedImage<K> extends StatefulWidget {
  ReaderDecodedImage({
    required this.requestKey,
    required this.cache,
    required this.load,
    required this.placeholderBuilder,
    required this.errorBuilder,
    required this.fit,
  }) : super(key: ValueKey<K>(requestKey));

  final K requestKey;
  final ImageDecodeFutureCache<K, Uint8List> cache;
  final Future<Uint8List> Function() load;
  final WidgetBuilder placeholderBuilder;
  final Widget Function(VoidCallback retry) errorBuilder;
  final BoxFit fit;

  @override
  State<ReaderDecodedImage<K>> createState() => _ReaderDecodedImageState<K>();
}

class _ReaderDecodedImageState<K> extends State<ReaderDecodedImage<K>> {
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Uint8List> _load() =>
      widget.cache.getOrLoad(widget.requestKey, widget.load);

  void _retry() {
    widget.cache.remove(widget.requestKey);
    final request = _load();
    setState(() {
      _future = request;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return widget.placeholderBuilder(context);
        }
        final bytes = snapshot.data;
        if (snapshot.hasError || bytes == null || bytes.isEmpty) {
          return widget.errorBuilder(_retry);
        }
        return Image.memory(
          bytes,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) =>
              widget.errorBuilder(_retry),
        );
      },
    );
  }
}
