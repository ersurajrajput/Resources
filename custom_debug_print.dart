
import 'package:flutter/foundation.dart';

class CustomDebugPrint {
  static const bool showDebug = true;

  static void log(dynamic message) {
    if (!showDebug || !kDebugMode) return;

    debugPrint(message.toString());
  }
}
