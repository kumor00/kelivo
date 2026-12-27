import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AppAccessTokenStore {
  const AppAccessTokenStore();

  static const _key = 'kelivo.app_access_token';
  static const _storage = FlutterSecureStorage();

  Future<String?> read() async {
    try {
      final value = await _storage.read(key: _key);
      return value == null || value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String token) => _storage.write(key: _key, value: token);

  Future<void> clear() => _storage.delete(key: _key);
}
