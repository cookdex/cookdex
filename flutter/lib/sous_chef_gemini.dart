import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'gemini_error_messages.dart';
import 'sous_chef_protocol.dart';

/// One foreground response. Injected transports never need access to a key.
typedef SousChefRawTransport = Stream<Map<String, dynamic>> Function(
  Uint8List body,
  SousChefCancel cancellation,
);

/// Optional measurements only: no prompts, replies, photos or replay steps.
class SousChefRequestMetrics {
  const SousChefRequestMetrics({
    required this.operation,
    required this.terminal,
    required this.firstText,
    required this.total,
    required this.usage,
    this.failure,
  });

  final String operation, terminal;
  final Duration? firstText;
  final Duration total;
  final Map<String, dynamic>? usage;
  final SousChefErrorCause? failure;
}

typedef SousChefMetricsObserver = void Function(SousChefRequestMetrics metrics);

/// Uses the existing request bodies and leaves recipe validation to the caller.
class GeminiSousChefModel implements SousChefModel {
  GeminiSousChefModel({SousChefRawTransport? transport, this.observe})
    : _transport = transport ?? NativeSousChefTransport.shared.send;

  final SousChefRawTransport _transport;
  final SousChefMetricsObserver? observe;

  // Match the established native Gemini response bound.
  static const maxResponseBytes = 2 * 1024 * 1024;

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) => _chat(request, cancellation);

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) => _build(request, cancellation);

  Stream<SousChefEvent> _chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) async* {
    final measured = _Measurements('chat', observe);
    final decoder = _ChatDecoder(measured);
    try {
      if (cancellation.cancelled) return;
      await for (final bytes in _responseBody(request.body, cancellation)) {
        if (cancellation.cancelled) return;
        for (final event in decoder.add(bytes)) {
          if (cancellation.cancelled) return;
          if (event is SousChefDelta && event.text.isNotEmpty) {
            measured.text();
          } else if (event is SousChefCompleted) {
            measured.finish('completed');
          } else if (event is SousChefCutoff) {
            measured.finish('cutoff');
          }
          yield event;
          if (event is SousChefCompleted || event is SousChefCutoff) return;
        }
        if (decoder.failure case final failure?) throw failure;
      }
      if (cancellation.cancelled) return;
      // Closing validates a split UTF-8 code point. It never dispatches an
      // unfinished SSE frame, nor promotes EOF into successful completion.
      decoder.close();
      measured.finish('cutoff');
      yield const SousChefCutoff();
    } catch (error) {
      if (!cancellation.cancelled) {
        Object reason = error;
        if (error is _PrematureEnd) {
          try {
            decoder.close();
            measured.finish('cutoff');
            yield const SousChefCutoff();
            return;
          } catch (decodeError) {
            reason = decodeError;
          }
        }
        final failure = _failure(reason);
        measured.finish('failed', failure: failure.cause);
        throw failure;
      }
    } finally {
      // A consumer cancelling its subscription also ends the operation, even
      // when it did not separately cancel the shared token.
      measured.finish('cancelled');
      measured.report();
    }
  }

  Future<Map<String, dynamic>> _build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) async {
    final measured = _Measurements('build', observe);
    try {
      if (cancellation.cancelled) throw const _Cancelled();
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in _responseBody(request.body, cancellation)) {
        if (cancellation.cancelled) throw const _Cancelled();
        bytes.add(chunk);
      }
      if (cancellation.cancelled) throw const _Cancelled();
      final value = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (value is! Map<String, dynamic>) _invalid();
      measured.readUsage(value);
      if (value['error'] != null) throw _providerFailure(value['error']);
      if (value['status'] != 'completed') _invalid();
      final steps = value['steps'];
      if (steps is! List) _invalid();
      final text = StringBuffer();
      for (final step in steps) {
        if (step is! Map<String, dynamic>) _invalid();
        switch (step['type']) {
          case 'thought':
            // Build does not reuse provider history or display thought text.
            continue;
          case 'model_output':
            final content = step['content'];
            if (content is! List) _invalid();
            for (final part in content) {
              if (part is! Map<String, dynamic> ||
                  part['type'] != 'text' ||
                  part['text'] is! String) {
                _invalid();
              }
              text.write(part['text']);
            }
          default:
            _invalid();
        }
      }
      if (text.isEmpty) _invalid();
      measured.text();
      final output = jsonDecode(text.toString());
      if (output is! Map<String, dynamic>) _invalid();
      measured.finish('completed');
      return output;
    } catch (error) {
      if (cancellation.cancelled || error is _Cancelled) {
        measured.finish('cancelled');
      } else {
        measured.finish('failed', failure: _failure(error).cause);
      }
      throw _failure(error);
    } finally {
      measured.report();
    }
  }

  Stream<Uint8List> _responseBody(
    Map<String, dynamic> body,
    SousChefCancel cancellation,
  ) async* {
    int? status;
    var received = 0;
    final errorBody = BytesBuilder(copy: false);
    final encoded = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    if (cancellation.cancelled) return;
    await for (final event in _transport(encoded, cancellation)) {
      if (cancellation.cancelled) return;
      switch (event['type']) {
        case 'headers':
          final code = event['status'];
          if (status != null || code is! int || code < 100 || code > 599) {
            _invalid();
          }
          status = code;
        case 'data':
          if (status == null) _invalid();
          final data = event['bytes'];
          if (data is! List<int> || data.any((b) => b < 0 || b > 255)) {
            _invalid();
          }
          received += data.length;
          if (received > maxResponseBytes) _invalid();
          final bytes = data is Uint8List ? data : Uint8List.fromList(data);
          if (status >= 200 && status < 300) {
            yield bytes;
          } else {
            errorBody.add(bytes);
          }
        case 'end':
          if (status == null) _invalid();
          if (status < 200 || status >= 300) {
            throw _httpFailure(status, errorBody.takeBytes());
          }
          return;
        case 'error':
          if (status != null && (status < 200 || status >= 300)) {
            throw _httpFailure(status, errorBody.takeBytes());
          }
          throw SousChefFailure(_nativeCause(event['cause']));
        default:
          _invalid();
      }
    }
    if (cancellation.cancelled) return;
    if (status != null && (status < 200 || status >= 300)) {
      throw _httpFailure(status, errorBody.takeBytes());
    }
    throw const _PrematureEnd();
  }
}

/// Native credentials stay behind this dedicated, operation-scoped channel.
class NativeSousChefTransport {
  NativeSousChefTransport({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_event);
  }

  static const channelName = 'com.sylph.cookdex.dev/sous-chef';
  static final shared = NativeSousChefTransport();
  static int _nextId = 0;
  final MethodChannel _channel;
  final _pending = <String, _NativeRequest>{};
  bool _disposed = false;

  Stream<Map<String, dynamic>> send(
    Uint8List body,
    SousChefCancel cancellation,
  ) {
    final request = _NativeRequest('sous-chef-${++_nextId}');
    request.events.onListen = () {
      if (_disposed || cancellation.cancelled) {
        request.terminal = true;
        if (_disposed && !cancellation.cancelled) {
          request.events.add({'type': 'error', 'cause': 'other'});
        }
        unawaited(request.events.close());
        return;
      }
      _pending[request.id] = request;
      cancellation.onCancel(() => unawaited(_cancel(request)));
      if (!request.terminal) unawaited(_start(request, body));
    };
    request.events.onCancel = () => _cancel(request);
    return request.events.stream;
  }

  Future<void> _start(_NativeRequest request, Uint8List body) async {
    request.started = true;
    try {
      await _channel.invokeMethod<void>('start', {
        'id': request.id,
        'body': body,
      });
    } catch (error) {
      if (!request.terminal) {
        _deliver(request, {
          'type': 'error',
          'cause': error is PlatformException && error.code == 'key'
              ? 'key'
              : 'other',
        });
      }
    }
  }

  Future<void> _event(MethodCall call) async {
    if (call.method != 'event' || call.arguments is! Map) return;
    final raw = call.arguments as Map;
    final request = _pending[raw['id']];
    if (request == null || request.terminal) return;
    try {
      _deliver(request, Map<String, dynamic>.from(raw));
    } catch (_) {
      _deliver(request, {'type': 'error', 'cause': 'other'});
    }
  }

  void _deliver(_NativeRequest request, Map<String, dynamic> event) {
    if (request.terminal) return;
    final terminal = event['type'] == 'end' || event['type'] == 'error';
    if (terminal) {
      request.terminal = true;
      _pending.remove(request.id);
    }
    request.events.add(event);
    if (terminal) unawaited(request.events.close());
  }

  Future<void> _cancel(_NativeRequest request) async {
    if (request.terminal) return;
    request.terminal = true;
    _pending.remove(request.id);
    unawaited(request.events.close());
    if (request.started) {
      try {
        await _channel.invokeMethod<void>('cancel', {'id': request.id});
      } catch (_) {
        // Local cancellation is final even when native teardown has finished.
      }
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await Future.wait(_pending.values.toList().map(_cancel));
    _channel.setMethodCallHandler(null);
  }
}

class _NativeRequest {
  _NativeRequest(this.id);
  final String id;
  final events = StreamController<Map<String, dynamic>>();
  bool started = false, terminal = false;
}

class _Measurements {
  _Measurements(this.operation, this.observer);
  final String operation;
  final SousChefMetricsObserver? observer;
  final clock = Stopwatch()..start();
  Duration? firstText, total;
  String? terminal;
  Map<String, dynamic>? usage;
  SousChefErrorCause? failure;
  bool reported = false;

  void text() => firstText ??= clock.elapsed;
  void readUsage(Map<String, dynamic> interaction) {
    final value = interaction['usage'];
    if (value is Map<String, dynamic>) usage = _copy(value);
  }

  void finish(String result, {SousChefErrorCause? failure}) {
    if (terminal != null) return;
    terminal = result;
    total = clock.elapsed;
    this.failure = failure;
  }

  void report() {
    if (reported) return;
    reported = true;
    clock.stop();
    final callback = observer;
    if (callback == null) return;
    try {
      callback(
        SousChefRequestMetrics(
          operation: operation,
          terminal: terminal ?? 'failed',
          firstText: firstText,
          total: total ?? clock.elapsed,
          usage: usage == null ? null : _copy(usage!),
          failure: failure,
        ),
      );
    } catch (_) {
      // An optional measurement consumer cannot change the request outcome.
    }
  }
}

class _LineSink implements Sink<String> {
  _LineSink(this.line);
  final void Function(String) line;
  @override
  void add(String data) => line(data);
  @override
  void close() {}
}

class _ChatDecoder {
  _ChatDecoder(this.measured) {
    _utf8 = utf8.decoder.startChunkedConversion(
      const LineSplitter().startChunkedConversion(_LineSink(_line)),
    );
  }

  final _Measurements measured;
  late final ByteConversionSink _utf8;
  final _steps = <int, _Step>{};
  final _data = <String>[];
  final _events = <SousChefEvent>[];
  String? _event;
  bool _firstLine = true, _terminal = false, _closed = false;
  SousChefFailure? failure;

  List<SousChefEvent> add(Uint8List bytes) {
    _events.clear();
    try {
      _utf8.add(bytes);
    } catch (error) {
      // Deliver preceding text even if a later frame in this same network
      // chunk fails. Chunk boundaries must not decide which partial text stays.
      failure = _failure(error);
    }
    return List.of(_events);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _utf8.close();
  }

  void _line(String line) {
    if (_terminal) return;
    if (_firstLine) {
      _firstLine = false;
      if (line.startsWith('\uFEFF')) line = line.substring(1);
    }
    if (line.isEmpty) {
      if (_data.isNotEmpty) _frame(_data.join('\n'), _event);
      _data.clear();
      _event = null;
      return;
    }
    if (line.startsWith(':')) return;
    final split = line.indexOf(':');
    final field = split < 0 ? line : line.substring(0, split);
    var value = split < 0 ? '' : line.substring(split + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'data') _data.add(value);
    if (field == 'event') _event = value;
  }

  void _frame(String data, String? eventName) {
    if (data == '[DONE]') {
      _terminal = true;
      _events.add(const SousChefCutoff());
      return;
    }
    final event = jsonDecode(data);
    if (event is! Map<String, dynamic>) _invalid();
    final type = event['event_type'];
    if (type is! String ||
        (eventName != null && eventName.isNotEmpty && eventName != type)) {
      _invalid();
    }
    switch (type) {
      case 'step.start':
        final index = _index(event);
        final raw = event['step'];
        if (raw is! Map<String, dynamic> || _steps.containsKey(index)) {
          _invalid();
        }
        final step = _Step(_copy(raw));
        _steps[index] = step;
        if (step.value['type'] == 'model_output') {
          final content = step.value['content'];
          if (content != null) {
            if (content is! List) _invalid();
            for (final part in content) {
              if (part is! Map<String, dynamic> ||
                  part['type'] != 'text' ||
                  part['text'] is! String) {
                _invalid();
              }
              if ((part['text'] as String).isNotEmpty) measured.text();
              _events.add(SousChefDelta(part['text'] as String));
            }
          }
        } else if (step.value['type'] == 'thought') {
          final signature = step.value['signature'];
          final summary = step.value['summary'];
          if ((signature != null && signature is! String) ||
              (summary != null && summary is! List)) {
            _invalid();
          }
          if (summary is List &&
              summary.any(
                (part) =>
                    part is! Map<String, dynamic> || part['type'] is! String,
              )) {
            _invalid();
          }
        } else {
          _invalid();
        }
      case 'step.delta':
        final step = _active(event);
        final delta = event['delta'];
        if (delta is! Map<String, dynamic>) _invalid();
        switch (delta['type']) {
          case 'text':
            final text = delta['text'];
            if (step.value['type'] != 'model_output' || text is! String) {
              _invalid();
            }
            step.appendText(text);
            if (text.isNotEmpty) measured.text();
            _events.add(SousChefDelta(text));
          case 'thought_signature':
            final signature = delta['signature'];
            if (step.value['type'] != 'thought' ||
                signature is! String ||
                signature.isEmpty ||
                (step.value['signature'] != null &&
                    step.value['signature'] != '')) {
              _invalid();
            }
            step.value['signature'] = signature;
          case 'thought_summary':
            final content = delta['content'];
            if (step.value['type'] != 'thought' ||
                content is! Map<String, dynamic> ||
                content['type'] is! String) {
              _invalid();
            }
            final summary = step.value.putIfAbsent(
              'summary',
              () => <Map<String, dynamic>>[],
            );
            if (summary is! List) _invalid();
            summary.add(_copy(content));
          default:
            _invalid();
        }
      case 'step.stop':
        final step = _active(event);
        if (step.value['type'] == 'thought' &&
            (step.value['signature'] is! String ||
                (step.value['signature'] as String).isEmpty)) {
          _invalid();
        }
        step.stop();
      case 'interaction.completed':
        final interaction = event['interaction'];
        if (interaction is! Map<String, dynamic>) _invalid();
        measured.readUsage(interaction);
        if (interaction['error'] != null) {
          throw _providerFailure(interaction['error']);
        }
        final status = interaction['status'];
        if (status == 'failed') _invalid();
        if (const {
          'incomplete',
          'cancelled',
          'requires_action',
          'requires_continuation',
        }.contains(status)) {
          _terminal = true;
          _events.add(const SousChefCutoff());
          return;
        }
        if (status != 'completed' || _steps.isEmpty) _invalid();
        final indices = _steps.keys.toList()..sort();
        for (var i = 0; i < indices.length; i++) {
          if (indices[i] != i || !_steps[i]!.stopped) _invalid();
        }
        final replay = [
          for (final index in indices) _copy(_steps[index]!.value),
        ];
        final hasText = replay.any(
          (step) =>
              step['type'] == 'model_output' &&
              (step['content'] as List? ?? const []).any(
                (part) => (part['text'] as String).isNotEmpty,
              ),
        );
        if (!hasText) _invalid();
        _terminal = true;
        _events.add(SousChefCompleted(providerSteps: replay));
      case 'error':
        throw _providerFailure(event['error']);
      default:
        // New metadata events do not affect text, completion or replay.
        break;
    }
  }

  int _index(Map<String, dynamic> event) {
    final index = event['index'];
    if (index is! int || index < 0) _invalid();
    return index;
  }

  _Step _active(Map<String, dynamic> event) {
    final step = _steps[_index(event)];
    if (step == null || step.stopped) _invalid();
    return step;
  }
}

class _Step {
  _Step(this.value);
  final Map<String, dynamic> value;
  bool stopped = false;
  StringBuffer? _text;

  void appendText(String text) {
    final content =
        value.putIfAbsent('content', () => <Map<String, dynamic>>[]) as List;
    if (content.isEmpty) content.add({'type': 'text', 'text': ''});
    _text ??= StringBuffer((content.last as Map)['text'] as String);
    _text!.write(text);
  }

  void stop() {
    if (_text != null) {
      ((value['content'] as List).last as Map)['text'] = _text.toString();
      _text = null;
    }
    stopped = true;
  }
}

class _PrematureEnd implements Exception {
  const _PrematureEnd();
}

class _Cancelled implements Exception {
  const _Cancelled();
}

Map<String, dynamic> _copy(Map<String, dynamic> value) =>
    jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

Never _invalid() => throw const SousChefFailure(SousChefErrorCause.other);

SousChefFailure _failure(Object error) => error is SousChefFailure
    ? error
    : const SousChefFailure(SousChefErrorCause.other);

SousChefErrorCause _nativeCause(Object? cause) => switch (cause) {
  'offline' => SousChefErrorCause.offline,
  'key' => SousChefErrorCause.key,
  'rateLimit' || 'rate_limit' => SousChefErrorCause.rateLimit,
  _ => SousChefErrorCause.other,
};

SousChefFailure _providerFailure(Object? value) {
  if (value is! Map) return const SousChefFailure(SousChefErrorCause.other);
  final code = value['code'];
  if (const {
    'rate_limit_exceeded',
    'quota_exceeded',
    'too_many_requests',
    'resource_exhausted',
    429,
  }.contains(code)) {
    return const SousChefFailure(SousChefErrorCause.rateLimit);
  }
  if (const {'authentication', 'permission_denied', 401, 403}.contains(code)) {
    return const SousChefFailure(SousChefErrorCause.key);
  }
  if ((code == 'invalid_request' || code == 400) &&
      geminiInvalidKeyError(value)) {
    return const SousChefFailure(SousChefErrorCause.key);
  }
  return const SousChefFailure(SousChefErrorCause.other);
}

SousChefFailure _httpFailure(int status, Uint8List bytes) {
  if (status == 429) return const SousChefFailure(SousChefErrorCause.rateLimit);
  if (status == 401 ||
      status == 403 ||
      geminiInvalidKeyResponse(status, bytes)) {
    return const SousChefFailure(SousChefErrorCause.key);
  }
  try {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is Map) return _providerFailure(value['error']);
  } catch (_) {
    // Raw provider payloads never become application errors or diagnostics.
  }
  return const SousChefFailure(SousChefErrorCause.other);
}
