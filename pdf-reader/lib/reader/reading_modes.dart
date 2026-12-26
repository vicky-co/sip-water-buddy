import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The warm page of an e-reader: cream paper and soft brown-black ink.
const paperColor = Color(0xFFF6EEDB);
const inkColor = Color(0xFF3A2F24);

/// Redraws white as [paperColor] and black as [inkColor], and everything
/// between in proportion.
final paperFilter = () {
  List<double> row(int i, double ink, double paper) => [
    for (var c = 0; c < 3; c++) c == i ? paper - ink : 0,
    0,
    ink * 255,
  ];
  return ColorFilter.matrix([
    ...row(0, inkColor.r, paperColor.r),
    ...row(1, inkColor.g, paperColor.g),
    ...row(2, inkColor.b, paperColor.b),
    0, 0, 0, 1, 0, //
  ]);
}();

/// Keeps the screen on and, with the reader's permission, notifications
/// quiet. Both end when the app is left.
class FocusMode {
  const FocusMode();

  static const _channel = MethodChannel('pagely/focus');

  /// False if notifications could not be silenced for want of permission.
  Future<bool> set(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('set', on) ?? true;
    } on MissingPluginException {
      return true; // Android only
    }
  }

  /// Opens the phone's screen for allowing that.
  Future<void> askAccess() => _channel.invokeMethod('askAccess');
}
