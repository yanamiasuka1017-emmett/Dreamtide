import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'library.dart';

class ServiceError implements Exception {
  const ServiceError(this.message, {this.statusCode, this.errorBody});
  final String message;
  final int? statusCode;
  final String? errorBody;
  @override
  String toString() => message;
}

class RequestTrace {
  RequestTrace({
    required this.time,
    required this.endpoint,
    required this.model,
    required this.mode,
    required this.rawPayload,
    this.statusCode,
    this.ttftMs,
    this.totalMs,
    this.promptTokens,
    this.completionTokens,
    this.errorBody,
    this.refusalTriggered = false,
    this.fallbackTriggered = false,
    this.usedPrefix = false,
    this.note = '',
  });
  final DateTime time;
  final String endpoint;
  final String model;
  final String mode;
  final String rawPayload;
  int? statusCode;
  int? ttftMs;
  int? totalMs;
  int? promptTokens;
  int? completionTokens;
  String? errorBody;
  bool refusalTriggered;
  bool fallbackTriggered;
  bool usedPrefix;
  String note;
}

class Gateway {
  Gateway({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  void close() => _client.close();

  Future<http.StreamedResponse> _send(
    Connection link,
    String key, {
    Json? body,
  }) async {
    if (key.trim().isEmpty) throw const ServiceError('请填写 API Key');
    final req =
        http.Request(
            body == null ? 'GET' : 'POST',
            link.endpoint(models: body == null),
          )
          ..followRedirects = false
          ..headers.addAll({
            if (link.protocol == Protocol.anthropic) ...{
              'x-api-key': key,
              'anthropic-version': '2023-06-01',
            } else
              'Authorization': 'Bearer $key',
            'content-type': 'application/json',
          });
    if (body != null) req.bodyBytes = utf8.encode(jsonEncode(body));
    final response = await _client
        .send(req)
        .timeout(const Duration(seconds: 35));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? rawError;
      try {
        final text = await response.stream.bytesToString().timeout(
          const Duration(seconds: 5),
        );
        if (text.trim().isNotEmpty) {
          rawError = text.length > 1200 ? '${text.substring(0, 1200)}…' : text;
        }
      } catch (_) {}
      throw ServiceError(
        switch (response.statusCode) {
          401 || 403 => '密钥无效或没有模型权限，请检查连接设置',
          404 => '没有找到接口，请检查供应商地址和协议',
          429 => '请求频繁或额度不足，请稍后再试',
          _ => '供应商返回 HTTP ${response.statusCode}，请检查连接或重试',
        },
        statusCode: response.statusCode,
        errorBody: rawError,
      );
    }
    return response;
  }

  Future<List<String>> models(Connection link, String key) async {
    final response = await _send(link, key);
    final json = jsonDecode(
      await response.stream.bytesToString().timeout(
        const Duration(seconds: 25),
      ),
    );
    final items = json is List
        ? json
        : object(json)['data'] ?? object(json)['models'];
    final result = <String>{
      if (items is List)
        for (final item in items)
          item is String
              ? item.trim()
              : str(object(item)['id'] ?? object(item)['name']),
    }..remove('');
    if (result.isEmpty) throw const ServiceError('没有可用的模型，请检查所选接口');
    return result.toList()..sort();
  }

  Stream<String> generate(
    Preferences prefs,
    String key,
    List<Json> history, {
    bool stream = true,
    bool includeUsage = true,
    void Function(RequestTrace trace)? onTrace,
    String? traceLabel,
  }) async* {
    final link = prefs.connection;
    final anthropic = link.protocol == Protocol.anthropic;
    final siliconflow = link.base.toLowerCase().contains('siliconflow');
    final prefillMsg =
        !anthropic &&
            siliconflow &&
            history.isNotEmpty &&
            history.last['role'] == 'assistant' &&
            history.last['prefix'] == true
        ? history.last
        : null;
    final siliconflowPrefix =
        prefillMsg != null && prefillMsg['content'] is String
        ? prefillMsg['content'] as String
        : '';
    final outgoingMessages = prefillMsg != null
        ? history.sublist(0, history.length - 1)
        : history;
    final hasMessagePrefix =
        !anthropic &&
        prefillMsg == null &&
        history.isNotEmpty &&
        history.last['prefix'] == true;
    final usingPrefix = siliconflowPrefix.isNotEmpty || hasMessagePrefix;
    final mode = traceLabel != null && traceLabel.isNotEmpty
        ? traceLabel
        : siliconflowPrefix.isNotEmpty
        ? '预填·顶层prefix'
        : hasMessagePrefix
        ? '预填·messages'
        : '普通';
    final body = {
      'model': link.model,
      'stream': stream,
      if (siliconflow && stream && includeUsage)
        'stream_options': {'include_usage': true},
      if (prefs.temperature != null) 'temperature': prefs.temperature,
      if (anthropic || prefs.maxTokens != null)
        'max_tokens': prefs.maxTokens ?? 4096,
      if (siliconflowPrefix.isNotEmpty) 'prefix': siliconflowPrefix,
      if (anthropic)
        'system': history
            .where((m) => m['role'] == 'system')
            .map((m) => m['content'])
            .join('\n\n'),
      'messages': anthropic
          ? history
                .where((m) => m['role'] != 'system')
                .map(
                  (m) => {
                    for (final e in m.entries)
                      if (e.key != 'prefix') e.key: e.value,
                  },
                )
                .toList()
          : outgoingMessages,
    };
    final watch = Stopwatch()..start();
    final trace = RequestTrace(
      time: DateTime.now(),
      endpoint: link.endpoint().toString(),
      model: link.model,
      mode: mode,
      rawPayload: const JsonEncoder.withIndent('  ').convert(body),
      usedPrefix: usingPrefix,
    );
    void captureUsage(Json row) {
      final usage = object(row['usage']);
      if (usage.isEmpty) return;
      final pt = usage['prompt_tokens'] ?? usage['input_tokens'];
      final ct = usage['completion_tokens'] ?? usage['output_tokens'];
      if (pt is num) trace.promptTokens = pt.toInt();
      if (ct is num) trace.completionTokens = ct.toInt();
    }

    var traceSent = false;
    void emitTrace() {
      if (traceSent || onTrace == null) return;
      traceSent = true;
      trace.totalMs = watch.elapsedMilliseconds;
      onTrace(trace);
    }

    try {
      final response = await _send(link, key, body: body);
      trace.statusCode = response.statusCode;
      final lines = response.stream
          .timeout(const Duration(seconds: 45))
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      final json = StringBuffer();
      final eventData = StringBuffer();
      var sawEvent = false;
      var sawFinish = false;
      var text = '';
      var last = '';

      String? processPayload(String payload) {
        if (payload.isEmpty) return null;
        if (payload == '[DONE]') {
          sawFinish = true;
          return null;
        }
        final chunk = object(jsonDecode(payload));
        captureUsage(chunk);
        final choice = records(chunk['choices']).firstOrNull;
        if (chunk['type'] == 'message_stop' ||
            choice?['finish_reason'] != null) {
          sawFinish = true;
        }
        if (chunk['type'] == 'message_stop') return null;
        final delta = _extract(chunk);
        if (delta.isEmpty) return null;
        if (choice?['delta'] == null && choice?['message'] != null) {
          text = delta;
        } else {
          text += delta;
        }
        final visible = _visible(text, preserveLeading: usingPrefix);
        if (visible.trim().isNotEmpty && visible != last) {
          trace.ttftMs ??= watch.elapsedMilliseconds;
          last = visible;
          return visible;
        }
        return null;
      }

      await for (final line in lines) {
        final trimmed = line.trimLeft();
        if (trimmed.isEmpty) {
          if (eventData.isNotEmpty) {
            final payload = eventData.toString().trim();
            eventData.clear();
            final out = processPayload(payload);
            if (out != null) yield out;
            if (sawFinish && payload == '[DONE]') break;
          }
          continue;
        }
        if (trimmed.startsWith(':') ||
            trimmed.startsWith('event:') ||
            trimmed.startsWith('id:')) {
          continue;
        }
        if (!trimmed.startsWith('data:')) {
          json.writeln(line);
          continue;
        }
        sawEvent = true;
        final piece = trimmed.substring(5).trim();
        if (piece == '[DONE]') {
          if (eventData.isNotEmpty) {
            final out = processPayload(eventData.toString().trim());
            eventData.clear();
            if (out != null) yield out;
          }
          sawFinish = true;
          break;
        }
        if (piece.isEmpty) continue;
        // Fast path: single-line complete JSON object (standard OpenAI/SiliconFlow SSE).
        if (eventData.isEmpty && piece.startsWith('{') && piece.endsWith('}')) {
          final out = processPayload(piece);
          if (out != null) yield out;
          if (sawFinish && piece.contains('"message_stop"')) break;
        } else {
          if (eventData.isNotEmpty) eventData.writeln();
          eventData.write(piece);
        }
      }
      if (eventData.isNotEmpty) {
        final out = processPayload(eventData.toString().trim());
        eventData.clear();
        if (out != null) yield out;
      }
      if (!sawEvent && json.isNotEmpty) {
        final decoded = object(jsonDecode(json.toString()));
        captureUsage(decoded);
        final visible = _visible(
          _extract(decoded),
          preserveLeading: usingPrefix,
        );
        if (visible.trim().isNotEmpty) {
          trace.ttftMs ??= watch.elapsedMilliseconds;
          emitTrace();
          yield visible;
          return;
        }
      }
      if (last.trim().isNotEmpty) {
        if (sawEvent && !sawFinish) {
          trace.note = '流连接提前结束（未收到结束标记）';
        }
        emitTrace();
        return;
      }
      if (stream) {
        trace.note = '流式无正文，已降级非流式重试';
        emitTrace();
        yield* generate(
          prefs,
          key,
          history,
          stream: false,
          includeUsage: false,
          onTrace: onTrace,
          traceLabel: '$mode·非流式',
        );
      } else {
        throw const ServiceError('模型没有返回正文，请重试或更换模型');
      }
    } on ServiceError catch (e) {
      trace.statusCode ??= e.statusCode;
      trace.errorBody ??= e.errorBody ?? e.message;
      emitTrace();
      rethrow;
    } catch (e) {
      trace.errorBody ??= e.toString();
      emitTrace();
      rethrow;
    }
  }

  String _visible(String raw, {bool preserveLeading = false}) {
    final cleaned = raw
        .replaceAll(
          RegExp(r'<think>[\s\S]*?(?:</think>|$)', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'<(?:t(?:h(?:i(?:n(?:k)?)?)?)?)?$'), '');
    return preserveLeading ? cleaned.trimRight() : cleaned.trim();
  }

  String _extract(Json row) {
    if (row['error'] != null || row['type'] == 'error') {
      throw const ServiceError('供应商拒绝了本次请求，请检查模型和额度');
    }
    final choice = records(row['choices']).firstOrNull ?? {};
    final content =
        object(choice['delta'])['content'] ??
        object(choice['message'])['content'] ??
        choice['text'] ??
        object(row['delta'])['text'] ??
        row['content'] ??
        row['output_text'];
    if (content is String) return content;
    return records(content)
        .where((c) => ['text', 'output_text', null].contains(c['type']))
        .map((c) => c['text'] is String ? c['text'] as String : '')
        .join();
  }
}

String failure(Object error) => switch (error) {
  ServiceError() => error.message,
  TimeoutException() => '连接超时，请检查网络或重试',
  FormatException() => '地址或返回格式有误，请确认接口支持所选协议',
  _ => '无法连接，请检查网络与接口地址。',
};
