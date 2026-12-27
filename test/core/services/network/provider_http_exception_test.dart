import 'dart:convert';

import 'package:Kelivo/core/models/auto_retry_options.dart';
import 'package:Kelivo/core/services/api/retry_policy.dart';
import 'package:Kelivo/core/services/network/provider_http_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

ProviderHttpException _error(
  int status,
  String body, {
  Map<String, String> headers = const {},
}) => ProviderHttpException(
  http.Response.bytes(utf8.encode(body), status, headers: headers),
  body,
);

void main() {
  group('ClaudeModelRouter 本地错误', () {
    test('解析带 Unicode 转义的 Anthropic 形态 429 额度错误', () {
      const body =
          r'{"type":"error","error":{"type":"api_error","message":"[ClaudeModelRouter] Codex \u989D\u5EA6\u4FDD\u62A4\u5DF2\u89E6\u53D1\uFF1A5 \u5C0F\u65F6\u7A97\u53E3\u5DF2\u7528 100%\uFF0C\u8FBE\u5230\u9608\u503C 95%\u3002"}}';
      final error = _error(429, body, headers: {'Retry-After': '300'});
      expect(
        error.userMessage,
        '[ClaudeModelRouter] Codex 额度保护已触发：5 小时窗口已用 100%，达到阈值 95%。',
      );
      expect(error.errorType, 'api_error');
      expect(error.code, isNull);
      expect(error.retryAfterSeconds, 300);
    });

    test('解析 Anthropic 形态的 403/404/405/413/500/502/503', () {
      final cases = <(int, String, String)>[
        (403, 'permission_error', '[ClaudeModelRouter] 拒绝访问：只接受发往本机地址的请求'),
        (
          403,
          'authentication_error',
          '[ClaudeModelRouter] Claude 手机端点已关闭，请在统一页「AI 网关」该供应商的「手机端点」里打开。',
        ),
        (404, 'not_found_error', '[ClaudeModelRouter] 未定义的直连接口。'),
        (
          404,
          'invalid_request_error',
          '[ClaudeModelRouter] 模型不在 codex 的直连模型列表中（需在「手机端点」中勾选且有可用目录）。',
        ),
        (405, 'invalid_request_error', '[ClaudeModelRouter] 方法不允许。'),
        (413, 'invalid_request_error', '[ClaudeModelRouter] 请求体超过 64 MB。'),
        (500, 'api_error', '[ClaudeModelRouter] 直连入口内部错误，请求已中止。'),
        (502, 'api_error', '[ClaudeModelRouter] 上游请求失败。'),
        (503, 'authentication_error', '[ClaudeModelRouter] 账号全部已禁用。'),
      ];
      for (final (status, type, message) in cases) {
        final error = _error(
          status,
          jsonEncode({
            'type': 'error',
            'error': {'type': type, 'message': message},
          }),
        );
        expect(error.userMessage, message, reason: '$status $type');
        expect(error.errorType, type, reason: '$status');
        expect(error.code, isNull, reason: '$status');
      }
    });

    test('保留 details.error_code', () {
      final error = _error(
        404,
        jsonEncode({
          'type': 'error',
          'error': {
            'type': 'not_found_error',
            'message': '[ClaudeModelRouter] 会话未找到。',
            'details': {'error_code': 'thread_not_found'},
          },
        }),
      );
      expect(error.userMessage, '[ClaudeModelRouter] 会话未找到。');
      expect(error.detailsErrorCode, 'thread_not_found');
    });

    test('解析带 Unicode 转义的 OpenAI Responses 形态 429', () {
      const body =
          r'{"error":{"message":"[ClaudeModelRouter] Codex \u989D\u5EA6\u4E0D\u8DB3\uFF0C\u5C0F\u65F6\u7A97\u53E3\u5DF2\u8FBE\u4E0A\u9650\uFF0C\u8BF7\u7A0D\u540E\u518D\u8BD5","type":"rate_limit_error","param":null,"code":"provider_quota_exceeded"}}';
      final error = _error(429, body, headers: {'retry-after': '60'});
      expect(
        error.userMessage,
        '[ClaudeModelRouter] Codex 额度不足，小时窗口已达上限，请稍后再试',
      );
      expect(error.errorType, 'rate_limit_error');
      expect(error.code, 'provider_quota_exceeded');
      expect(error.retryAfterSeconds, 60);
    });

    test('解析 Codex 本地错误各机器码与对应 type', () {
      final cases = <(int, String, String, String)>[
        (400, 'provider_request_invalid', 'invalid_request_error', '请求体畸形'),
        (403, 'direct_disabled', 'authentication_error', '手机端点已关闭'),
        (404, 'provider_model_unavailable', 'invalid_request_error', '模型不可用'),
        (413, 'request_too_large', 'invalid_request_error', '请求体过大'),
        (500, 'provider_internal_error', 'server_error', '内部错误'),
        (502, 'provider_upstream_failed', 'server_error', '上游失败'),
        (503, 'provider_login_required', 'server_error', '需要登录'),
        (503, 'provider_credential_invalid', 'server_error', '凭据失效'),
        (503, 'provider_account_disabled', 'server_error', '账号禁用'),
        (503, 'provider_unavailable', 'server_error', '服务不可用'),
      ];
      for (final (status, code, type, message) in cases) {
        final error = _error(
          status,
          jsonEncode({
            'error': {
              'message': '[ClaudeModelRouter] $message',
              'type': type,
              'param': null,
              'code': code,
            },
          }),
        );
        expect(error.userMessage, '[ClaudeModelRouter] $message', reason: code);
        expect(error.errorType, type, reason: code);
        expect(error.code, code, reason: code);
      }
    });

    test('解析 claude-web 合成的 429 额度与限流错误', () {
      final exhausted = _error(
        429,
        jsonEncode({
          'type': 'error',
          'error': {
            'type': 'rate_limit_error',
            'message': 'Claude 网页版免费额度已用完（5 小时窗口），预计 12-28 02:00（UTC+8）恢复。',
            'claude_web_quota': 'exhausted',
            'claude_web_window': '5h',
          },
        }),
        headers: {'Retry-After': '600'},
      );
      expect(
        exhausted.userMessage,
        'Claude 网页版免费额度已用完（5 小时窗口），预计 12-28 02:00（UTC+8）恢复。',
      );
      expect(exhausted.errorType, 'rate_limit_error');
      expect(exhausted.code, isNull);
      expect(exhausted.quotaSignal, 'exhausted');
      expect(exhausted.quotaWindow, '5h');
      expect(exhausted.retryAfterSeconds, 600);

      final rateLimited = _error(
        429,
        jsonEncode({
          'type': 'error',
          'error': {
            'type': 'rate_limit_error',
            'message': 'claude.ai 暂时限流，请约 1 分钟后再试。',
            'claude_web_quota': 'rate_limited',
          },
        }),
        headers: {'Retry-After': '60'},
      );
      expect(rateLimited.userMessage, 'claude.ai 暂时限流，请约 1 分钟后再试。');
      expect(rateLimited.quotaSignal, 'rate_limited');
      expect(rateLimited.quotaWindow, isNull);
      expect(rateLimited.retryAfterSeconds, 60);
    });
  });

  group('上游透传与异常输入', () {
    test('解析 Claude、Codex 与 OpenAI 风格的上游错误消息', () {
      final claude = _error(
        429,
        jsonEncode({
          'type': 'error',
          'error': {
            'type': 'rate_limit_error',
            'message': 'Rate limit exceeded',
          },
        }),
      );
      expect(claude.userMessage, 'Rate limit exceeded');
      expect(claude.errorType, 'rate_limit_error');
      expect(claude.code, isNull);

      final codex = _error(
        429,
        jsonEncode({
          'error': {
            'type': 'usage_limit_reached',
            'message': 'The usage limit has been reached',
            'resets_in_seconds': 123,
            'resets_at': 1712345678,
          },
        }),
      );
      expect(codex.userMessage, 'The usage limit has been reached');
      expect(codex.errorType, 'usage_limit_reached');
      expect(codex.code, isNull);

      final deepseek = _error(
        402,
        jsonEncode({
          'error': {
            'message': 'Insufficient Balance',
            'type': 'invalid_request_error',
            'code': 'insufficient_quota',
          },
        }),
      );
      expect(deepseek.userMessage, 'Insufficient Balance');
      expect(deepseek.errorType, 'invalid_request_error');
      expect(deepseek.code, 'insufficient_quota');
    });

    test('非 JSON 文本回退 HTTP 状态格式，HTML 不整页进入气泡', () {
      final plain = _error(429, 'upstream gateway error');
      expect(plain.userMessage, 'HTTP 429: upstream gateway error');
      expect(plain.errorType, isNull);

      final html = _error(403, '<html><body>${'blocked ' * 100}</body></html>');
      expect(html.userMessage, startsWith('HTTP 403: '));
      expect(html.userMessage, endsWith('…'));
      expect(html.userMessage!.length, lessThan(320));

      expect(_error(503, '').userMessage, isNull);
    });

    test('截断或畸形 JSON 不抛异常', () {
      const truncated =
          r'{"type":"error","error":{"type":"api_error","message":"[ClaudeModelRouter] partial reason","extra":"';
      expect(
        _error(500, truncated).userMessage,
        '[ClaudeModelRouter] partial reason',
      );

      const cutOff = r'{"error":{"message":"[ClaudeModelRouter] cut off';
      final cutError = _error(500, cutOff);
      expect(cutError.userMessage, startsWith('HTTP 500: '));

      final rootMessage = _error(
        400,
        jsonEncode({'message': 'root level reason'}),
      );
      expect(rootMessage.userMessage, 'root level reason');

      final errorString = _error(502, jsonEncode({'error': 'bad gateway'}));
      expect(errorString.userMessage, 'bad gateway');

      final nonStringMessage = _error(
        429,
        jsonEncode({
          'error': {'message': 123, 'type': 'api_error'},
        }),
      );
      expect(nonStringMessage.errorType, 'api_error');
      expect(nonStringMessage.userMessage, startsWith('HTTP 429: '));

      final listRoot = _error(
        500,
        jsonEncode([
          {
            'error': {'message': 'inside list'},
          },
        ]),
      );
      expect(listRoot.userMessage, startsWith('HTTP 500: '));

      expect(_error(500, '{not json').userMessage, startsWith('HTTP 500: '));
    });

    test('Retry-After 只接受正整数秒', () {
      final body = jsonEncode({
        'error': {'message': '请稍后重试', 'type': 'api_error'},
      });
      expect(
        _error(429, body, headers: {'Retry-After': ' 45 '}).retryAfterSeconds,
        45,
      );
      expect(
        _error(429, body, headers: {'Retry-After': 'soon'}).retryAfterSeconds,
        isNull,
      );
      expect(
        _error(429, body, headers: {'Retry-After': '-5'}).retryAfterSeconds,
        isNull,
      );
    });
  });

  test('展示层优先显示解析后的可读消息', () {
    const body =
        r'{"error":{"message":"[ClaudeModelRouter] Codex \u989D\u5EA6\u4E0D\u8DB3\uFF0C\u5C0F\u65F6\u7A97\u53E3\u5DF2\u8FBE\u4E0A\u9650\uFF0C\u8BF7\u7A0D\u540E\u518D\u8BD5","type":"rate_limit_error","param":null,"code":"provider_quota_exceeded"}}';
    final error = _error(429, body);
    final text = providerHttpErrorDisplayText(error);
    expect(text, '[ClaudeModelRouter] Codex 额度不足，小时窗口已达上限，请稍后再试');
    expect(text, isNot(contains('HttpException:')));
    expect(text, isNot(contains(r'\u')));
    expect(error.toString(), contains('HTTP 429: '));
  });

  group('重试策略兼容', () {
    const options = AutoRetryOptions.defaults();

    test('CMR 额度类 429 经解析后仍停止自动重试', () {
      const anthropicQuota =
          r'{"type":"error","error":{"type":"api_error","message":"[ClaudeModelRouter] Codex \u989D\u5EA6\u4FDD\u62A4\u5DF2\u89E6\u53D1\uFF1A5 \u5C0F\u65F6\u7A97\u53E3\u5DF2\u7528 100%\uFF0C\u8FBE\u5230\u9608\u503C 95%\u3002"}}';
      expect(shouldRetryError(_error(429, anthropicQuota), options), isFalse);
      final codexQuota = _error(
        429,
        jsonEncode({
          'error': {
            'message': '[ClaudeModelRouter] Codex 额度保护已触发',
            'type': 'rate_limit_error',
            'param': null,
            'code': 'provider_quota_exceeded',
          },
        }),
      );
      expect(shouldRetryError(codexQuota, options), isFalse);
    });

    test('CMR 临时限流仍可重试，X-Should-Retry false 仍优先', () {
      final retryable = _error(
        429,
        jsonEncode({
          'type': 'error',
          'error': {
            'type': 'api_error',
            'message': '[ClaudeModelRouter] 所有候选都在冷却中，请稍后重试。',
          },
        }),
      );
      expect(shouldRetryError(retryable, options), isTrue);

      final noRetry = _error(
        429,
        jsonEncode({
          'error': {
            'message': '[ClaudeModelRouter] 请稍后重试',
            'type': 'rate_limit_error',
            'code': 'provider_quota_exceeded',
          },
        }),
        headers: {'X-Should-Retry': 'false'},
      );
      expect(shouldRetryError(noRetry, options), isFalse);
    });
  });
}
