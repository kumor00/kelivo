import 'dart:io';

import 'package:dio/dio.dart';

import '../backup/cloud_config_service.dart';
import '../cloud/kelivo_cloud.dart';

class CloudAccessService {
  CloudAccessService({Dio? dio, Uri? endpoint})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
            ),
          ),
      _endpoint = endpoint ?? kelivoCloudUri(kelivoAuthApiPath);

  final Dio _dio;
  final Uri _endpoint;

  Future<bool> verify(String token) async {
    try {
      final response = await _dio.postUri<Object?>(
        _endpoint,
        options: Options(
          headers: kelivoCloudHeaders(appToken: token),
          responseType: ResponseType.json,
          validateStatus: (_) => true,
        ),
      );
      if (response.statusCode == 200) return true;
      if (response.statusCode == 401 || response.statusCode == 403) {
        return false;
      }
      throw CloudConfigException(
        'http_${response.statusCode ?? 0}',
        statusCode: response.statusCode,
      );
    } on DioException catch (error) {
      throw CloudConfigException(
        'network_error',
        statusCode: error.response?.statusCode,
      );
    } on IOException {
      throw const CloudConfigException('network_error');
    }
  }
}
