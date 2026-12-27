import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CloudConfigCredentials {
  const CloudConfigCredentials({
    required this.clientId,
    required this.clientSecret,
  });

  final String clientId;
  final String clientSecret;
}

class CloudConfigTokenStore {
  const CloudConfigTokenStore();

  static const _clientIdKey = 'kelivo.cloud_access_client_id';
  static const _clientSecretKey = 'kelivo.cloud_access_client_secret';
  static const _storage = FlutterSecureStorage();

  Future<CloudConfigCredentials?> read() async {
    try {
      final clientId = await _storage.read(key: _clientIdKey);
      final clientSecret = await _storage.read(key: _clientSecretKey);
      if (clientId == null ||
          clientId.isEmpty ||
          clientSecret == null ||
          clientSecret.isEmpty) {
        return null;
      }
      return CloudConfigCredentials(
        clientId: clientId,
        clientSecret: clientSecret,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(CloudConfigCredentials credentials) async {
    await _storage.write(key: _clientIdKey, value: credentials.clientId);
    await _storage.write(
      key: _clientSecretKey,
      value: credentials.clientSecret,
    );
  }
}
