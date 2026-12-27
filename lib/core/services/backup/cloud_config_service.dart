import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../cloud/kelivo_cloud.dart';
import 'backup_cancel_token.dart';
import 'backup_task_progress.dart';

class CloudConfigException implements Exception {
  const CloudConfigException(this.code, {this.statusCode});

  final String code;
  final int? statusCode;

  @override
  String toString() => 'CloudConfigException($code)';
}

class CloudConfigMetadata {
  const CloudConfigMetadata({required this.size, required this.updatedAt});

  final int size;
  final DateTime updatedAt;

  static CloudConfigMetadata fromJson(Object? value) {
    if (value is! Map) {
      throw const CloudConfigException('invalid_response');
    }
    final size = value['size'];
    final updatedAt = value['updatedAt'];
    if (size is! int ||
        size <= 0 ||
        updatedAt is! String ||
        DateTime.tryParse(updatedAt) == null) {
      throw const CloudConfigException('invalid_response');
    }
    return CloudConfigMetadata(
      size: size,
      updatedAt: DateTime.parse(updatedAt),
    );
  }
}

class CloudConfigService {
  CloudConfigService({Dio? dio, Uri? endpoint})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(minutes: 5),
              sendTimeout: const Duration(minutes: 5),
            ),
          ),
      _endpoint = endpoint ?? kelivoCloudUri(kelivoConfigApiPath);

  final Dio _dio;
  final Uri _endpoint;

  Map<String, String> _headers(
    String clientId,
    String clientSecret, {
    Map<String, String>? extra,
  }) => kelivoCloudHeaders(
    extra: {
      'cf-access-client-id': clientId,
      'cf-access-client-secret': clientSecret,
      ...?extra,
    },
  );

  Future<CloudConfigMetadata> upload({
    required String clientId,
    required String clientSecret,
    required File file,
    BackupProgressSink? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    final length = await file.length();
    if (length <= 0) throw const CloudConfigException('empty_file');
    final cancel = _linkCancel(cancelToken);
    final progress = BackupByteProgress(
      phase: BackupPhase.uploading,
      total: length,
      onProgress: onProgress,
      checkCancelled: () => cancelToken?.throwIfCancelled(),
    );
    final stream = file.openRead().transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          cancelToken?.throwIfCancelled();
          progress.add(chunk.length);
          sink.add(chunk);
        },
      ),
    );
    try {
      progress.report();
      final response = await _dio.putUri<Object?>(
        _endpoint,
        data: stream,
        options: Options(
          headers: _headers(
            clientId,
            clientSecret,
            extra: {
              'content-type': 'application/octet-stream',
              'content-length': '$length',
            },
          ),
          contentType: 'application/octet-stream',
          responseType: ResponseType.json,
          validateStatus: (_) => true,
        ),
        cancelToken: cancel,
      );
      if (response.statusCode != 200) {
        throw _errorFromJsonResponse(response);
      }
      return CloudConfigMetadata.fromJson(response.data);
    } on DioException catch (error) {
      if (cancelToken?.isCancelled == true) {
        throw const BackupCancelledException();
      }
      throw CloudConfigException(
        'network_error',
        statusCode: error.response?.statusCode,
      );
    } on IOException {
      if (cancelToken?.isCancelled == true) {
        throw const BackupCancelledException();
      }
      throw const CloudConfigException('network_error');
    }
  }

  Future<CloudConfigMetadata> download({
    required String clientId,
    required String clientSecret,
    required File destination,
    BackupProgressSink? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    final cancel = _linkCancel(cancelToken);
    try {
      final response = await _dio.getUri<ResponseBody>(
        _endpoint,
        options: Options(
          headers: _headers(
            clientId,
            clientSecret,
            extra: {'accept': 'application/octet-stream'},
          ),
          responseType: ResponseType.stream,
          validateStatus: (_) => true,
        ),
        cancelToken: cancel,
      );
      if (response.statusCode != 200) {
        throw await _errorFromStreamResponse(response);
      }
      final rawTotal = response.headers.value('content-length');
      final total = rawTotal == null ? null : int.tryParse(rawTotal);
      if (rawTotal != null && (total == null || total <= 0)) {
        await response.data?.stream.listen(null).cancel();
        throw const CloudConfigException('invalid_response');
      }
      final updatedAtRaw = response.headers.value('x-kelivo-updated-at');
      final updatedAt = updatedAtRaw == null
          ? null
          : DateTime.tryParse(updatedAtRaw);
      final sink = destination.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.data!.stream) {
          cancelToken?.throwIfCancelled();
          received += chunk.length;
          if (total != null && received > total) {
            throw const CloudConfigException('invalid_response');
          }
          sink.add(chunk);
          onProgress?.call(
            BackupProgress(
              phase: BackupPhase.downloading,
              processed: received,
              total: total,
              unit: BackupProgressUnit.bytes,
            ),
          );
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received <= 0) {
        throw const CloudConfigException('invalid_response');
      }
      if (total != null && received != total) {
        throw const CloudConfigException('incomplete_download');
      }
      if (updatedAt == null) {
        throw const CloudConfigException('invalid_response');
      }
      return CloudConfigMetadata(size: received, updatedAt: updatedAt);
    } on DioException catch (error) {
      if (cancelToken?.isCancelled == true) {
        throw const BackupCancelledException();
      }
      throw CloudConfigException(
        'network_error',
        statusCode: error.response?.statusCode,
      );
    } on IOException {
      if (cancelToken?.isCancelled == true) {
        throw const BackupCancelledException();
      }
      throw const CloudConfigException('network_error');
    }
  }

  CancelToken _linkCancel(BackupCancelToken? cancelToken) {
    final cancel = CancelToken();
    cancelToken?.whenCancelled.then((_) {
      if (!cancel.isCancelled) cancel.cancel();
    });
    return cancel;
  }

  CloudConfigException _errorFromJsonResponse(Response<Object?> response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      return CloudConfigException(
        'unauthorized',
        statusCode: response.statusCode,
      );
    }
    final data = response.data;
    if (data is Map && data['error'] is String) {
      return CloudConfigException(
        data['error'] as String,
        statusCode: response.statusCode,
      );
    }
    return CloudConfigException(
      'http_${response.statusCode ?? 0}',
      statusCode: response.statusCode,
    );
  }

  Future<CloudConfigException> _errorFromStreamResponse(
    Response<ResponseBody> response,
  ) async {
    var code = 'http_${response.statusCode ?? 0}';
    try {
      final text = await utf8.decoder.bind(response.data!.stream).join();
      final decoded = jsonDecode(text);
      if (decoded is Map && decoded['error'] is String) {
        code = decoded['error'] as String;
      }
    } catch (_) {
      // Keep the HTTP status fallback when the error body is unreadable.
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      code = 'unauthorized';
    }
    return CloudConfigException(code, statusCode: response.statusCode);
  }
}
