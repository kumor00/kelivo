import 'dart:async';
import 'dart:io';

import 'package:Kelivo/core/services/access/cloud_access_service.dart';
import 'package:Kelivo/core/services/backup/cloud_config_service.dart';
import 'package:Kelivo/core/services/cloud/kelivo_cloud.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('verify sends the app token and accepts 200', () async {
    final token = '0123456789abcdef0123456789abcdef';
    String? capturedToken;
    String? capturedAuthorization;
    String? capturedAuthKey;
    String? capturedPath;
    String? capturedMethod;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      await for (final request in server) {
        capturedToken = request.headers.value(kelivoAppTokenHeader);
        capturedAuthorization = request.headers.value('authorization');
        capturedAuthKey = request.headers.value('x-auth-key');
        capturedPath = request.uri.path;
        capturedMethod = request.method;
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write('{"ok":true}');
        await request.response.close();
      }
    }());
    final valid = await CloudAccessService(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}$kelivoAuthApiPath'),
    ).verify(token);
    expect(valid, isTrue);
    expect(capturedToken, token);
    expect(capturedAuthorization, isNull);
    expect(capturedAuthKey, kelivoTelebotkitEdgeAuthKey);
    expect(capturedPath, kelivoAuthApiPath);
    expect(capturedMethod, 'POST');
  });

  test('verify treats 401 and 403 as invalid', () async {
    for (final status in [401, 403]) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      unawaited(() async {
        await for (final request in server) {
          request.response.statusCode = status;
          await request.response.close();
        }
      }());
      final valid = await CloudAccessService(
        endpoint: Uri.parse(
          'http://127.0.0.1:${server.port}$kelivoAuthApiPath',
        ),
      ).verify('bad-token');
      expect(valid, isFalse, reason: 'HTTP $status');
    }
  });

  test('unexpected server errors throw CloudConfigException', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      await for (final request in server) {
        request.response.statusCode = 500;
        await request.response.close();
      }
    }());
    await expectLater(
      CloudAccessService(
        endpoint: Uri.parse(
          'http://127.0.0.1:${server.port}$kelivoAuthApiPath',
        ),
      ).verify('token'),
      throwsA(isA<CloudConfigException>()),
    );
  });
}
