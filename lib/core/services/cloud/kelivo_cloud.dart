const String kelivoCloudHost = 'updates.telebotkit.cc';
const String kelivoPublicCloudHost = 'updates.open.telebotkit.cc';
// 边缘校验统一使用最新的 X-Auth-Key 请求头。
const String kelivoTelebotkitEdgeAuthKey = '9LMzi0OWG2kuomTlRMAMd0hJcXHX9LnE';
const String kelivoAccessClientId = String.fromEnvironment(
  'KELIVO_CF_ACCESS_CLIENT_ID',
);
const String kelivoAccessClientSecret = String.fromEnvironment(
  'KELIVO_CF_ACCESS_CLIENT_SECRET',
);
const String kelivoReleaseManifestPath = '/kelivo/release.json';
const String kelivoAuthApiPath = '/kelivo/api/v1/auth';
const String kelivoConfigApiPath = '/kelivo/api/v1/config';
const String kelivoAppTokenHeader = 'x-kelivo-token';

bool isTelebotkitHost(String host) =>
    host == 'telebotkit.cc' || host.endsWith('.telebotkit.cc');

Uri kelivoCloudUri(String path, [Map<String, String>? query]) =>
    Uri.https(kelivoCloudHost, path, query);

Map<String, String> kelivoCloudHeaders({
  String? appToken,
  Map<String, String>? extra,
}) => {
  ...?extra,
  'x-auth-key': kelivoTelebotkitEdgeAuthKey,
  if (kelivoAccessClientId.isNotEmpty)
    'cf-access-client-id': kelivoAccessClientId,
  if (kelivoAccessClientSecret.isNotEmpty)
    'cf-access-client-secret': kelivoAccessClientSecret,
  if (appToken != null && appToken.isNotEmpty) kelivoAppTokenHeader: appToken,
};
