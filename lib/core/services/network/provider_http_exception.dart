import 'dart:convert';
import 'dart:io';

import '../../../utils/utf16_safe_cut.dart';

import 'package:http/http.dart' as http;

/// Keep the provider's retry verdict when converting an HTTP error response.
class ProviderHttpException extends HttpException {
  factory ProviderHttpException(http.BaseResponse response, String body) {
    final normalizedHeaders = Map<String, String>.unmodifiable(
      response.headers,
    );
    final parsed = _parseProviderHttpError(
      response.statusCode,
      normalizedHeaders,
      body,
    );
    return ProviderHttpException._(
      response.statusCode,
      normalizedHeaders,
      body,
      null,
      parsed,
      'HTTP ${response.statusCode}: $body',
    );
  }

  ProviderHttpException._(
    this.statusCode,
    this.headers,
    this.body,
    this.bodyReadError,
    this._parsed,
    String message,
  ) : super(message);

  ProviderHttpException.bodyReadFailure(
    this.statusCode,
    Map<String, String> headers,
    Object error,
  ) : headers = Map.unmodifiable(headers),
      body = '',
      bodyReadError = error,
      _parsed = const _ParsedHttpError(),
      super('HTTP $statusCode: $error');

  final int statusCode;
  final Map<String, String> headers;
  final String body;

  /// Preserve network retry/cancellation policy when the error body itself
  /// failed, while retaining the HTTP response's explicit no-retry verdict.
  final Object? bodyReadError;
  final _ParsedHttpError _parsed;

  bool get prohibitsRetry => headers.entries.any(
    (entry) =>
        entry.key.toLowerCase() == 'x-should-retry' &&
        entry.value.trim().toLowerCase() == 'false',
  );

  /// 解析后的用户可读错误消息；无法解析时为截断后的 HTTP 错误文本。
  String? get userMessage => _parsed.userMessage;
  String? get errorType => _parsed.errorType;
  String? get code => _parsed.code;
  String? get quotaSignal => _parsed.quotaSignal;
  String? get quotaWindow => _parsed.quotaWindow;
  int? get retryAfterSeconds => _parsed.retryAfterSeconds;
  String? get detailsErrorCode => _parsed.detailsErrorCode;
}

class _ParsedHttpError {
  const _ParsedHttpError({
    this.userMessage,
    this.errorType,
    this.code,
    this.quotaSignal,
    this.quotaWindow,
    this.retryAfterSeconds,
    this.detailsErrorCode,
  });

  final String? userMessage;
  final String? errorType;
  final String? code;
  final String? quotaSignal;
  final String? quotaWindow;
  final int? retryAfterSeconds;
  final String? detailsErrorCode;
}

_ParsedHttpError _parseProviderHttpError(
  int statusCode,
  Map<String, String> headers,
  String body,
) {
  final trimmed = body.trim();
  String? message;
  String? errorType;
  String? code;
  String? quotaSignal;
  String? quotaWindow;
  String? detailsErrorCode;
  if (trimmed.isNotEmpty) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map) {
          if (error['message'] case final String text
              when text.trim().isNotEmpty) {
            message = text.trim();
          }
          if (error['type'] case final String text
              when text.trim().isNotEmpty) {
            errorType = text.trim();
          }
          if (error['code'] case final String text
              when text.trim().isNotEmpty) {
            code = text.trim();
          }
          if (error['claude_web_quota'] case final String text
              when text.trim().isNotEmpty) {
            quotaSignal = text.trim();
          }
          if (error['claude_web_window'] case final String text
              when text.trim().isNotEmpty) {
            quotaWindow = text.trim();
          }
          if (error['details'] case final Map details) {
            if (details['error_code'] case final String text
                when text.trim().isNotEmpty) {
              detailsErrorCode = text.trim();
            }
          }
        } else {
          message = providerJsonErrorReason(trimmed);
        }
      }
    } catch (_) {
      message = providerJsonErrorReason(trimmed);
    }
  }
  message ??= _fallbackHttpMessage(statusCode, trimmed);
  return _ParsedHttpError(
    userMessage: message,
    errorType: errorType,
    code: code,
    quotaSignal: quotaSignal,
    quotaWindow: quotaWindow,
    retryAfterSeconds: _parseRetryAfterSeconds(headers),
    detailsErrorCode: detailsErrorCode,
  );
}

String? _fallbackHttpMessage(int statusCode, String trimmed) {
  if (trimmed.isEmpty) return null;
  final short = trimmed.length > 300
      ? '${truncateHeadUtf16Safe(trimmed, 300)}…'
      : trimmed;
  return 'HTTP $statusCode: $short';
}

int? _parseRetryAfterSeconds(Map<String, String> headers) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() != 'retry-after') continue;
    final value = int.tryParse(entry.value.trim());
    if (value != null && value >= 0) return value;
  }
  return null;
}

// An oversized or interrupted JSON response may end in the middle of a field.
// Read a quoted scalar without requiring the rest of the document to parse.
final _partialMessage = RegExp(
  r'"(?:readableMessage|error_description|error_msg|errMsg|message|msg|detail|error)"\s*:\s*"((?:[^"\\]|\\.)*)"',
);
final _partialCode = RegExp(r'"(?:code|type)"\s*:\s*"((?:[^"\\]|\\.)*)"');

String? _errorMessage(Object? value, [int depth = 0]) {
  if (value is String) return value.trim().isEmpty ? null : value.trim();
  if (depth >= 5) return null;
  if (value is List) {
    for (final item in value.take(4)) {
      final reason = _errorMessage(item, depth + 1);
      if (reason != null) return reason;
    }
  }
  if (value is Map) {
    for (final key in const [
      'readableMessage',
      'error_description',
      'error_msg',
      'errMsg',
      'message',
      'msg',
      'detail',
      'error',
      'errors',
      'response',
      'code',
      'type',
    ]) {
      final reason = _errorMessage(value[key], depth + 1);
      if (reason != null) return reason;
    }
  }
  return null;
}

/// Returns only an explicit reason found in a provider JSON error.
String? providerJsonErrorReason(String trimmed) {
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    try {
      final reason = _errorMessage(jsonDecode(trimmed));
      if (reason != null) return reason;
    } on FormatException {
      final match =
          _partialMessage.firstMatch(trimmed) ??
          _partialCode.firstMatch(trimmed);
      if (match != null) {
        final value = match[1]!;
        try {
          return (jsonDecode('"$value"') as String).trim();
        } on FormatException {
          return value.trim();
        }
      }
    }
  }
  return null;
}

/// User-facing error text: parsed provider message when available, otherwise
/// the original exception text.
String providerHttpErrorDisplayText(Object error) =>
    error is ProviderHttpException
    ? (error.userMessage ?? error.toString())
    : error.toString();

/// Also accepts plain-text errors from page-reading endpoints.
String fetchErrorDetail(String body) {
  final trimmed = body.trim();
  final reason = providerJsonErrorReason(trimmed);
  if (reason != null) return reason;
  return trimmed.length > 300
      ? '${truncateHeadUtf16Safe(trimmed, 300)}…'
      : trimmed;
}
