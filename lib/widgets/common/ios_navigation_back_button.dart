import 'package:flutter/cupertino.dart';

/// Keep the chevron and its action in one accessibility node.
Widget? iosNavigationBackButton(BuildContext context) {
  if (!Navigator.canPop(context)) return null;
  return CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 44),
    onPressed: () => Navigator.of(context).maybePop(),
    child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
  );
}
