import 'package:flutter_driver/driver_extension.dart';
import 'package:legado_ios/main.dart' as app;

Future<void> main() {
  enableFlutterDriverExtension();
  return app.startLegadoApp();
}
