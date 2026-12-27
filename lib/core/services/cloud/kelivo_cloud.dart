const String kelivoCloudHost = 'updates.telebotkit.cc';
const String kelivoTelebotkitEdgeAuthorization =
    'wO4fP3iM1iU0bC7uH2yF9oS6xD1yL1hK3qD7';
const String kelivoReleaseManifestPath = '/kelivo/release.json';
const String kelivoConfigApiPath = '/kelivo/api/v1/config';

bool isTelebotkitHost(String host) =>
    host == 'telebotkit.cc' || host.endsWith('.telebotkit.cc');

Uri kelivoCloudUri(String path, [Map<String, String>? query]) =>
    Uri.https(kelivoCloudHost, path, query);

Map<String, String> kelivoCloudHeaders({Map<String, String>? extra}) => {
  ...?extra,
  'authorization': kelivoTelebotkitEdgeAuthorization,
};
