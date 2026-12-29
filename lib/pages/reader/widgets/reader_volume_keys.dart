import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keyboard events cover external keyboards and Android. On iOS the system
/// volume buttons change the output level without producing Flutter key events.
class ReaderVolumeKeys extends StatefulWidget {
  const ReaderVolumeKeys({
    super.key,
    required this.enabled,
    required this.previous,
    required this.next,
    required this.child,
  });

  final bool enabled;
  final VoidCallback previous;
  final VoidCallback next;
  final Widget child;

  @override
  State<ReaderVolumeKeys> createState() => _ReaderVolumeKeysState();
}

class _ReaderVolumeKeysState extends State<ReaderVolumeKeys>
    with WidgetsBindingObserver {
  static const _volume = EventChannel('legado/reader_volume');
  StreamSubscription<dynamic>? _subscription;
  double? _level;
  bool _current = false;
  bool _foreground =
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _enabled => widget.enabled && _current && _foreground;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  // At either limit iOS cannot report another change in that direction.
  int? get _limit => switch (_level) {
    0.0 => 0,
    1.0 => 1,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _listen();
  }

  @override
  void didUpdateWidget(ReaderVolumeKeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled != oldWidget.enabled) _listen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hadLimit = _limit != null;
    _foreground = state == AppLifecycleState.resumed;
    _listen();
    if (hadLimit && _limit == null) setState(() {});
  }

  void _listen() {
    if (!_ios) return;
    if (!_enabled) {
      _subscription?.cancel();
      _subscription = null;
      _level = null;
    } else {
      _subscription ??= _volume.receiveBroadcastStream().listen(
        _onVolume,
        onError: (Object _) => _onVolume(null),
      );
    }
  }

  void _onVolume(dynamic event) {
    if (!_enabled) return;
    final previous = _level;
    final previousLimit = _limit;
    _level = event is num ? event.toDouble() : null;
    final current = _level;
    if (previousLimit != _limit) setState(() {});
    if (previous == null ||
        current == null ||
        (current - previous).abs() < 0.001) {
      return;
    }
    if (current > previous) {
      widget.previous();
    } else {
      widget.next();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_enabled || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.audioVolumeUp) {
      widget.previous();
    } else if (event.logicalKey == LogicalKeyboardKey.audioVolumeDown) {
      widget.next();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final limit = _enabled ? _limit : null;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: !_ios
          ? widget.child
          : Stack(
              fit: StackFit.passthrough,
              children: [
                widget.child,
                if (limit != null)
                  PositionedDirectional(
                    bottom: 32,
                    start: 12,
                    end: 12,
                    child: SafeArea(
                      top: false,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Tooltip(
                          message: limit == 0
                              ? '音量已到最低，点此翻到下一页'
                              : '音量已到最高，点此翻到上一页',
                          child: FilledButton.tonal(
                            onPressed: () {
                              if (!_enabled || _limit != limit) return;
                              (limit == 0 ? widget.next : widget.previous)();
                            },
                            child: Text(
                              limit == 0 ? '音量最低 · 下一页' : '音量最高 · 上一页',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
