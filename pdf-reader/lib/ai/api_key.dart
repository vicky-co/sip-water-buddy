import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_client.dart';

/// The reader's own API keys, in the phone's encrypted storage.
class ApiKeyStore {
  const ApiKeyStore();

  static const _storage = FlutterSecureStorage();
  static String _name(AiProvider p) => '${p.name}_api_key';

  Future<String?> read(AiProvider p) => _storage.read(key: _name(p));
  Future<void> write(AiProvider p, String key) =>
      _storage.write(key: _name(p), value: key);
  Future<void> delete(AiProvider p) => _storage.delete(key: _name(p));
}
