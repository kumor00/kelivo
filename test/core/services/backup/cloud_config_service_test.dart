import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Kelivo/core/services/backup/cloud_config_service.dart';
import 'package:Kelivo/core/services/cloud/kelivo_cloud.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Captured = ({
  String method,
  Uri uri,
  HttpHeaders headers,
  List<int> body,
});

Future<_Captured> _capture(HttpRequest request) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in request) {
    builder.add(chunk);
  }
  return (
    method: request.method,
    uri: request.requestedUri,
    headers: request.headers,
    body: builder.takeBytes(),
  );
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('kelivo_cloud_'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('upload sends Access headers and exact bytes', () async {
    final payload = List<int>.generate(2048, (i) => i % 251);
    final file = File('${directory.path}/config.zip')
      ..writeAsBytesSync(payload);
    _Captured? captured;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      await for (final request in server) {
        captured = await _capture(request);
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'size': payload.length,
              'updatedAt': '2026-12-27T13:00:00.000Z',
            }),
          );
        await request.response.close();
      }
    }());
    final endpoint = Uri.parse(
      'http://127.0.0.1:${server.port}$kelivoConfigApiPath',
    );
    final meta = await CloudConfigService(endpoint: endpoint).upload(
      clientId: 'client-id.access',
      clientSecret: 'client-secret',
      file: file,
    );
    expect(meta.size, payload.length);
    expect(meta.updatedAt, DateTime.parse('2026-12-27T13:00:00.000Z'));
    expect(captured!.method, 'PUT');
    expect(captured!.uri.path, kelivoConfigApiPath);
    expect(
      captured!.headers.value('authorization'),
      kelivoTelebotkitEdgeAuthorization,
    );
    expect(captured!.headers.value('cf-access-client-id'), 'client-id.access');
    expect(captured!.headers.value('cf-access-client-secret'), 'client-secret');
    expect(captured!.headers.value('content-length'), '${payload.length}');
    expect(captured!.body, payload);
  });

  test('download writes bytes and validates response metadata', () async {
    final payload = utf8.encode('cloud-config-payload');
    final destination = File('${directory.path}/downloaded.zip');
    HttpHeaders? requestHeaders;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      await for (final request in server) {
        requestHeaders = request.headers;
        request.response
          ..statusCode = 200
          ..headers.set('content-type', 'application/octet-stream')
          ..headers.contentLength = payload.length
          ..headers.set('x-kelivo-updated-at', '2026-12-27T13:00:00.000Z')
          ..add(payload);
        await request.response.close();
      }
    }());
    final meta =
        await CloudConfigService(
          endpoint: Uri.parse(
            'http://127.0.0.1:${server.port}$kelivoConfigApiPath',
          ),
        ).download(
          clientId: 'client-id.access',
          clientSecret: 'client-secret',
          destination: destination,
        );
    expect(meta.size, payload.length);
    expect(meta.updatedAt, DateTime.parse('2026-12-27T13:00:00.000Z'));
    expect(destination.readAsBytesSync(), payload);
    expect(requestHeaders!.value('cf-access-client-id'), 'client-id.access');
    expect(requestHeaders!.value('cf-access-client-secret'), 'client-secret');
    expect(
      requestHeaders!.value('authorization'),
      kelivoTelebotkitEdgeAuthorization,
    );
  });

  test('server error codes surface as CloudConfigException', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      await for (final request in server) {
        await request.drain<void>();
        request.response
          ..statusCode = 401
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'unauthorized'}));
        await request.response.close();
      }
    }());
    final service = CloudConfigService(
      endpoint: Uri.parse(
        'http://127.0.0.1:${server.port}$kelivoConfigApiPath',
      ),
    );
    await expectLater(
      service.download(
        clientId: 'bad',
        clientSecret: 'bad',
        destination: File('${directory.path}/nope.zip'),
      ),
      throwsA(
        isA<CloudConfigException>()
            .having((e) => e.code, 'code', 'unauthorized')
            .having((e) => e.statusCode, 'statusCode', 401),
      ),
    );
    await expectLater(
      service.upload(
        clientId: 'bad',
        clientSecret: 'bad',
        file: File('${directory.path}/config.zip')..writeAsBytesSync([1, 2, 3]),
      ),
      throwsA(
        isA<CloudConfigException>()
            .having((e) => e.code, 'code', 'unauthorized')
            .having((e) => e.statusCode, 'statusCode', 401),
      ),
    );
  });
}
