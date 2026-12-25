import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The reader's own API key, in the phone's encrypted storage.
class ApiKeyStore {
  const ApiKeyStore();

  static const _storage = FlutterSecureStorage();
  static const _name = 'claude_api_key';

  Future<String?> read() => _storage.read(key: _name);
  Future<void> write(String key) => _storage.write(key: _name, value: key);
  Future<void> delete() => _storage.delete(key: _name);
}
