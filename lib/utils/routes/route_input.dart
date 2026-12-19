import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// Route extras may be typed objects or serialized maps. A malformed map
/// must not reach the destination or be mistaken for a request to create one.
T? decodeRouteExtra<T>(Object? extra, T Function(Map<String, dynamic>) decode) {
  if (extra is T) return extra;
  if (extra is! Map<String, dynamic>) return null;
  try {
    return decode(extra);
  } on TypeError {
    return null;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

class InvalidRouteInputPage extends StatelessWidget {
  const InvalidRouteInputPage(this.title, this.message, {super.key});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final canPop = context.canPop();
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: IOSEmptyState(
        icon: Icons.link_off_outlined,
        title: message,
        subtitle: '请从应用内对应入口重新打开。',
        buttonText: canPop ? '返回上一页' : '返回首页',
        onButtonPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AppRouter.home);
          }
        },
      ),
    );
  }
}
