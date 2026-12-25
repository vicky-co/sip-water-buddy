import 'package:flutter/services.dart';

/// Why speech could not be turned into text.
class VoiceException implements Exception {
  const VoiceException(this.message);
  final String message;
}

/// Speech to text that stays on the phone. It uses only Android's on-device
/// recogniser, and says so when there is none, never an online one.
class VoiceInput {
  const VoiceInput();

  static const _channel = MethodChannel('pagely/voice');

  /// Listens for one utterance, reporting it as it is heard.
  Future<String> listen(void Function(String partial) onPartial) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'partial') onPartial(call.arguments as String);
    });
    try {
      return await _channel.invokeMethod<String>('listen') ?? '';
    } on MissingPluginException {
      throw const VoiceException('Voice input works on Android only.');
    } on PlatformException catch (e) {
      throw VoiceException(switch (e.code) {
        'unavailable' =>
          'This phone has no offline speech recognition '
              '(it needs Android 12 or later).',
        'denied' => 'Allow the microphone to speak your question.',
        'language' =>
          'Your language is not downloaded for offline speech. '
              'Add it in the phone\u2019s voice input settings.',
        'silence' => 'Did not catch that. Try again.',
        _ => 'Voice input failed. Try again.',
      });
    }
  }

  /// Stops listening and keeps what was heard.
  Future<void> stop() => _channel.invokeMethod('stop');

  Future<void> cancel() => _channel.invokeMethod('cancel');
}
