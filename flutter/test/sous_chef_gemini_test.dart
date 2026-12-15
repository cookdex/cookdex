import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookdex/sous_chef_gemini.dart';
import 'package:cookdex/sous_chef_preferences.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show recipe;

const _answer = 'Use ½ cup crème fraîche. 🍞\n';
const _marker = '[[cookdex {"make":"update","changes":["Use orange zest"]}]]';
const _signature = 'opaque-AIzaSyntheticOpaqueBytes+/=_unchanged';
const _usage = {'total_input_tokens': 23, 'total_output_tokens': 17};

SousChefChatRequest _chatRequest({Map<String, dynamic>? body}) =>
    SousChefChatRequest(
      body: body ?? {'store': false, 'stream': true, 'model': 'synthetic'},
      recipe: recipe('synthetic'),
      messageId: 'synthetic-message',
    );

SousChefBuildRequest _buildRequest({Map<String, dynamic>? body}) =>
    SousChefBuildRequest(
      body: body ?? {'store': false, 'stream': false, 'model': 'synthetic'},
      original: recipe('synthetic'),
      make: SousChefMake.update,
    );

Map<String, dynamic> _start(int index, String type) => {
  'event_type': 'step.start',
  'index': index,
  'step': <String, dynamic>{'type': type},
};
Map<String, dynamic> _delta(int index, Map<String, dynamic> delta) => {
  'event_type': 'step.delta',
  'index': index,
  'delta': delta,
};
Map<String, dynamic> _stop(int index) => {
  'event_type': 'step.stop',
  'index': index,
};
Map<String, dynamic> _complete([String status = 'completed']) => {
  'event_type': 'interaction.completed',
  'interaction': {'status': status, 'usage': _usage},
};
List<Map<String, dynamic>> _reply({
  String text = _answer,
  String status = 'completed',
}) => [
  _start(0, 'thought'),
  _delta(0, {'type': 'thought_signature', 'signature': _signature}),
  _stop(0),
  _start(1, 'model_output'),
  _delta(1, {'type': 'text', 'text': text}),
  _stop(1),
  _complete(status),
];

String _frame(Map<String, dynamic> event, {String ending = '\n'}) =>
    'event: ${event['event_type']}$ending'
    'data: ${jsonEncode(event)}$ending$ending';
Uint8List _frames(List<Map<String, dynamic>> events, {String ending = '\n'}) =>
    Uint8List.fromList(
      utf8.encode(events.map((e) => _frame(e, ending: ending)).join()),
    );

Stream<Map<String, dynamic>> _wire(
  List<List<int>> chunks, {
  int status = 200,
  bool end = true,
}) async* {
  yield {'type': 'headers', 'status': status};
  for (final bytes in chunks) {
    yield {'type': 'data', 'bytes': Uint8List.fromList(bytes)};
  }
  if (end) yield {'type': 'end'};
}

GeminiSousChefModel _model(
  List<List<int>> chunks, {
  int status = 200,
  bool end = true,
  SousChefMetricsObserver? observe,
}) => GeminiSousChefModel(
  transport: (_, _) => _wire(chunks, status: status, end: end),
  observe: observe,
);

Future<({List<SousChefEvent> events, Object? error})> _collect(
  GeminiSousChefModel model, {
  SousChefCancel? cancellation,
}) async {
  final events = <SousChefEvent>[];
  Object? error;
  try {
    await for (final event in model.chat(
      _chatRequest(),
      cancellation ?? SousChefCancel(),
    )) {
      events.add(event);
    }
  } catch (caught) {
    error = caught;
  }
  return (events: events, error: error);
}

Matcher _failure(SousChefErrorCause cause) =>
    isA<SousChefFailure>().having((failure) => failure.cause, 'cause', cause);

Map<String, dynamic> _buildResponse({
  Object? output = const {'recipe': {}, 'summary': 'Synthetic'},
  String status = 'completed',
}) => {
  'status': status,
  'usage': _usage,
  'steps': [
    {'type': 'thought', 'signature': _signature},
    {
      'type': 'model_output',
      'content': [
        {'type': 'text', 'text': jsonEncode(output)},
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'completed stream preserves exact thought and model output for replay',
    () async {
      final metrics = <SousChefRequestMetrics>[];
      final result = await _collect(
        _model([
          _frames(_reply(text: '$_answer$_marker')),
        ], observe: metrics.add),
      );
      expect(result.error, isNull);
      expect(
        result.events.whereType<SousChefDelta>().single.text,
        '$_answer$_marker',
      );
      expect(
        result.events.whereType<SousChefCompleted>().single.providerSteps,
        [
          {'type': 'thought', 'signature': _signature},
          {
            'type': 'model_output',
            'content': [
              {'type': 'text', 'text': '$_answer$_marker'},
            ],
          },
        ],
      );
      expect(metrics, hasLength(1));
      expect(metrics.single.operation, 'chat');
      expect(metrics.single.terminal, 'completed');
      expect(metrics.single.firstText, isNotNull);
      expect(
        metrics.single.total,
        greaterThanOrEqualTo(metrics.single.firstText!),
      );
      expect(metrics.single.usage, _usage);
      expect(metrics.single.failure, isNull);
    },
  );

  test(
    'UTF-8 and SSE framing work across every byte split and one-byte chunks',
    () async {
      final bytes = _frames(_reply(), ending: '\r\n');
      for (var split = 0; split <= bytes.length; split++) {
        final result = await _collect(
          _model([bytes.sublist(0, split), bytes.sublist(split)]),
        );
        expect(result.error, isNull, reason: 'byte $split');
        expect(
          result.events.whereType<SousChefDelta>().map((e) => e.text).join(),
          _answer,
          reason: 'byte $split',
        );
        expect(
          result.events.last,
          isA<SousChefCompleted>(),
          reason: 'byte $split',
        );
      }
      final tiny = await _collect(
        _model([
          for (final byte in bytes) [byte],
        ]),
      );
      expect(tiny.error, isNull);
      expect(tiny.events.last, isA<SousChefCompleted>());
    },
  );

  test(
    'BOM comments multi-data frames and all SSE line endings are accepted',
    () async {
      for (final ending in ['\n', '\r', '\r\n']) {
        final events = _reply();
        final multi =
            '\uFEFF: heartbeat$ending'
            'id: ignored$ending'
            'retry: 123$ending'
            'event: step.start$ending'
            'data: {"event_type":"step.start",$ending'
            'data: "index":0,"step":{"type":"thought"}}$ending$ending'
            '${events.skip(1).map((e) => _frame(e, ending: ending)).join()}';
        final result = await _collect(_model([utf8.encode(multi)]));
        expect(result.error, isNull, reason: jsonEncode(ending));
        expect(result.events.last, isA<SousChefCompleted>());
      }
    },
  );

  test(
    'thought summaries remain replay data and never become visible text',
    () async {
      final events = _reply();
      events.insert(
        1,
        _delta(0, {
          'type': 'thought_summary',
          'content': {'type': 'text', 'text': 'Synthetic hidden summary'},
        }),
      );
      final result = await _collect(_model([_frames(events)]));
      expect(result.error, isNull);
      expect(result.events.whereType<SousChefDelta>().single.text, _answer);
      expect(
        result.events.whereType<SousChefCompleted>().single.providerSteps.first,
        {
          'type': 'thought',
          'signature': _signature,
          'summary': [
            {'type': 'text', 'text': 'Synthetic hidden summary'},
          ],
        },
      );
    },
  );

  test(
    'multiple text deltas and initial text preserve exact whitespace',
    () async {
      final start = _start(0, 'model_output');
      (start['step'] as Map)['content'] = [
        {'type': 'text', 'text': '  Initial\r\n'},
      ];
      final result = await _collect(
        _model([
          _frames([
            start,
            _delta(0, {'type': 'text', 'text': 'next '}),
            _delta(0, {'type': 'text', 'text': '½\n\n'}),
            _stop(0),
            _complete(),
          ]),
        ]),
      );
      expect(result.error, isNull);
      expect(
        result.events.whereType<SousChefDelta>().map((e) => e.text).join(),
        '  Initial\r\nnext ½\n\n',
      );
      expect(
        result.events
            .whereType<SousChefCompleted>()
            .single
            .providerSteps
            .single['content'],
        [
          {'type': 'text', 'text': '  Initial\r\nnext ½\n\n'},
        ],
      );
    },
  );

  test(
    'EOF and DONE never complete a reply without the explicit event',
    () async {
      final partial = _frames(_reply()..removeLast());
      for (final suffix in ['', 'event: done\ndata: [DONE]\n\n']) {
        for (final end in [false, true]) {
          final result = await _collect(
            _model([partial, utf8.encode(suffix)], end: end),
          );
          expect(result.error, isNull);
          expect(result.events.last, isA<SousChefCutoff>());
          expect(result.events.whereType<SousChefCompleted>(), isEmpty);
        }
      }
    },
  );

  test('unterminated final completion frame is not dispatched', () async {
    final partial = _reply()..removeLast();
    final bytes = utf8.encode(
      '${partial.map(_frame).join()}'
      'data: ${jsonEncode(_complete())}\n',
    );
    final result = await _collect(_model([bytes]));
    expect(result.error, isNull);
    expect(result.events.last, isA<SousChefCutoff>());
  });

  test(
    'noncompleted terminal statuses retain partial text but no replay',
    () async {
      for (final status in [
        'incomplete',
        'cancelled',
        'requires_action',
        'requires_continuation',
      ]) {
        final metrics = <SousChefRequestMetrics>[];
        final result = await _collect(
          _model([_frames(_reply(status: status))], observe: metrics.add),
        );
        expect(result.error, isNull, reason: status);
        expect(result.events.last, isA<SousChefCutoff>());
        expect(result.events.whereType<SousChefCompleted>(), isEmpty);
        expect(metrics.single.terminal, 'cutoff');
        expect(metrics.single.usage, _usage);
      }
    },
  );

  test(
    'failed or missing terminal status is an error with no replay',
    () async {
      for (final status in ['failed', 'in_progress', '']) {
        final result = await _collect(
          _model([_frames(_reply(status: status))]),
        );
        expect(result.error, _failure(SousChefErrorCause.other));
        expect(result.events.whereType<SousChefCompleted>(), isEmpty);
      }
    },
  );

  test('empty completed response cannot silently succeed', () async {
    final result = await _collect(_model([_frames(_reply(text: ''))]));
    expect(result.error, _failure(SousChefErrorCause.other));
  });

  test('invalid step sequences cannot create successful replay', () async {
    final cases = <List<Map<String, dynamic>>>[
      [
        _delta(0, {'type': 'text', 'text': 'No start'}),
      ],
      [_start(0, 'model_output'), _start(0, 'model_output')],
      [_start(0, 'model_output'), _stop(0), _stop(0)],
      [
        _start(0, 'model_output'),
        _stop(0),
        _delta(0, {'type': 'text', 'text': 'Late'}),
      ],
      [_start(0, 'thought'), _stop(0)],
      [
        _start(0, 'thought'),
        _delta(0, {'type': 'text', 'text': 'Wrong step'}),
      ],
      [_start(0, 'function_call')],
      [
        _start(0, 'model_output'),
        _delta(0, {'type': 'image', 'data': 'Synthetic'}),
      ],
      [_start(-1, 'model_output')],
      [
        _start(0, 'model_output'),
        _delta(0, {'type': 'text', 'text': 'Unclosed'}),
        _complete(),
      ],
      [
        _start(1, 'model_output'),
        _delta(1, {'type': 'text', 'text': 'Missing zero'}),
        _stop(1),
        _complete(),
      ],
    ];
    for (var i = 0; i < cases.length; i++) {
      final result = await _collect(_model([_frames(cases[i])]));
      expect(
        result.error,
        _failure(SousChefErrorCause.other),
        reason: 'case $i',
      );
      expect(result.events.whereType<SousChefCompleted>(), isEmpty);
    }
  });

  test('signature is opaque and duplicate signature does not silently overwrite it', () async {
    final events = _reply();
    events.insert(
      2,
      _delta(0, {'type': 'thought_signature', 'signature': 'replacement'}),
    );
    final result = await _collect(_model([_frames(events)]));
    expect(result.error, _failure(SousChefErrorCause.other));
  });

  test(
    'malformed frames UTF-8 and mismatched event names fail safely',
    () async {
      final cases = <List<int>>[
        utf8.encode('data: not-json\n\n'),
        utf8.encode('data: []\n\n'),
        utf8.encode(
          'event: step.stop\ndata: ${jsonEncode(_start(0, 'thought'))}\n\n',
        ),
        [0xff],
        [0xf0, 0x9f],
      ];
      for (final bytes in cases) {
        final result = await _collect(_model([bytes]));
        expect(result.error, _failure(SousChefErrorCause.other));
      }
    },
  );

  test(
    'text before an error survives whether frames share a network chunk',
    () async {
      final prefix = _frames(_reply()..removeLast());
      final error = _frames([
        {
          'event_type': 'error',
          'error': {'code': 'quota_exceeded', 'message': 'Synthetic'},
        },
      ]);
      for (final chunks in <List<List<int>>>[
        [prefix, error],
        [
          [...prefix, ...error],
        ],
      ]) {
        final metrics = <SousChefRequestMetrics>[];
        final result = await _collect(_model(chunks, observe: metrics.add));
        expect(result.error, _failure(SousChefErrorCause.rateLimit));
        expect(result.events.whereType<SousChefDelta>().single.text, _answer);
        expect(metrics.single.firstText, isNotNull);
        expect(metrics.single.terminal, 'failed');
        expect(metrics.single.failure, SousChefErrorCause.rateLimit);
      }
    },
  );

  test('HTTP and SSE failures map to the existing cause vocabulary', () async {
    final cases = [
      (status: 401, code: 'authentication', cause: SousChefErrorCause.key),
      (status: 403, code: 'permission_denied', cause: SousChefErrorCause.key),
      (
        status: 429,
        code: 'rate_limit_exceeded',
        cause: SousChefErrorCause.rateLimit,
      ),
      (
        status: 429,
        code: 'quota_exceeded',
        cause: SousChefErrorCause.rateLimit,
      ),
      (
        status: 503,
        code: 'service_unavailable',
        cause: SousChefErrorCause.other,
      ),
      (status: 400, code: 'invalid_request', cause: SousChefErrorCause.other),
    ];
    for (final entry in cases) {
      final error = {
        'code': entry.code,
        'message': 'Synthetic private provider message',
      };
      final http = await _collect(
        _model([
          utf8.encode(jsonEncode({'error': error})),
        ], status: entry.status),
      );
      final sse = await _collect(
        _model([
          _frames([
            {'event_type': 'error', 'error': error},
          ]),
        ]),
      );
      expect(http.error, _failure(entry.cause));
      expect(sse.error, _failure(entry.cause));
      expect(http.error.toString(), isNot(contains('Synthetic private')));
      expect(sse.error.toString(), isNot(contains('Synthetic private')));
    }
  });

  test(
    'legacy invalid-key reply and malformed error payload are handled safely',
    () async {
      final key = await _collect(
        _model([
          utf8.encode(
            jsonEncode({
              'error': {'code': 400, 'message': 'API key not valid'},
            }),
          ),
        ], status: 400),
      );
      expect(key.error, _failure(SousChefErrorCause.key));
      final malformed = await _collect(
        _model([utf8.encode('private malformed')], status: 500),
      );
      expect(malformed.error, _failure(SousChefErrorCause.other));
    },
  );

  test(
    'recorded HTTP 400 identifies a rejected key in Chat and Build',
    () async {
      final recorded = await File('test/fixtures/gemini_invalid_key_400.json')
          .readAsBytes();
      for (final (body, expected) in [
        (recorded, SousChefErrorCause.key),
        (
          utf8.encode(
            '{"error":{"code":400,"message":"Unknown credential field in input schema"}}',
          ),
          SousChefErrorCause.other,
        ),
        (utf8.encode('API_KEY_INVALID {'), SousChefErrorCause.other),
      ]) {
        final result = await _collect(_model([body], status: 400));
        expect(result.error, _failure(expected));
        await expectLater(
          _model([body], status: 400).build(_buildRequest(), SousChefCancel()),
          throwsA(_failure(expected)),
        );
      }
    },
  );

  test('known HTTP causes survive an interrupted error body', () async {
    for (final status in [401, 403, 429, 500, 200]) {
      final cause = switch (status) {
        401 || 403 => SousChefErrorCause.key,
        429 => SousChefErrorCause.rateLimit,
        500 => SousChefErrorCause.other,
        _ => SousChefErrorCause.offline,
      };
      final model = GeminiSousChefModel(
        transport: (_, _) => Stream.fromIterable([
          <String, dynamic>{'type': 'headers', 'status': status},
          <String, dynamic>{'type': 'error', 'cause': 'offline'},
        ]),
      );
      expect((await _collect(model)).error, _failure(cause));
      await expectLater(
        model.build(_buildRequest(), SousChefCancel()),
        throwsA(_failure(cause)),
      );
    }
  });

  test(
    'native causes and malformed wire sequencing never leak raw details',
    () async {
      for (final cause in ['offline', 'key', 'other']) {
        final result = await _collect(
          GeminiSousChefModel(
            transport: (_, _) =>
                Stream.value({'type': 'error', 'cause': cause}),
          ),
        );
        expect(result.error, _failure(SousChefErrorCause.values.byName(cause)));
      }
      for (final events in [
        <Map<String, dynamic>>[
          {'type': 'data', 'bytes': Uint8List(0)},
        ],
        <Map<String, dynamic>>[
          {'type': 'headers', 'status': 200},
          {'type': 'headers', 'status': 200},
        ],
        <Map<String, dynamic>>[
          {'type': 'end'},
        ],
      ]) {
        final result = await _collect(
          GeminiSousChefModel(transport: (_, _) => Stream.fromIterable(events)),
        );
        expect(result.error, _failure(SousChefErrorCause.other));
      }
    },
  );

  test(
    'response bound applies to unterminated frames and nonstream builds',
    () async {
      final huge = Uint8List(GeminiSousChefModel.maxResponseBytes + 1);
      final result = await _collect(_model([huge]));
      expect(result.error, _failure(SousChefErrorCause.other));
      await expectLater(
        _model([huge]).build(_buildRequest(), SousChefCancel()),
        throwsA(_failure(SousChefErrorCause.other)),
      );
    },
  );

  test(
    'unknown metadata and trailing events do not change a completed reply',
    () async {
      final events = _reply();
      events.insert(0, {'event_type': 'future.metadata', 'extra': 'ignored'});
      events.add({
        'event_type': 'error',
        'error': {'code': 'quota_exceeded'},
      });
      final result = await _collect(_model([_frames(events)]));
      expect(result.error, isNull);
      expect(result.events.whereType<SousChefCompleted>(), hasLength(1));
    },
  );

  test(
    'request encoding preserves supplied body and transports never modify it',
    () async {
      final body = {
        'store': false,
        'stream': true,
        'input': [
          {'type': 'thought', 'signature': _signature},
          {
            'type': 'user_input',
            'content': [
              {'type': 'text', 'text': '  Exact\r\n½  '},
            ],
          },
        ],
      };
      final before = jsonEncode(body);
      Uint8List? sent;
      final model = GeminiSousChefModel(
        transport: (bytes, _) {
          sent = bytes;
          return _wire([_frames(_reply())]);
        },
      );
      await model
          .chat(_chatRequest(body: body), SousChefCancel())
          .drain<void>();
      expect(utf8.decode(sent!), before);
      expect(jsonEncode(body), before);
    },
  );

  test('pre-cancelled calls never invoke transport and report once', () async {
    var starts = 0;
    final metrics = <SousChefRequestMetrics>[];
    final model = GeminiSousChefModel(
      transport: (_, _) {
        starts++;
        return const Stream.empty();
      },
      observe: metrics.add,
    );
    final cancelled = SousChefCancel()..cancel();
    expect((await _collect(model, cancellation: cancelled)).events, isEmpty);
    await expectLater(
      model.build(_buildRequest(), cancelled),
      throwsA(isA<SousChefFailure>()),
    );
    expect(starts, 0);
    expect(metrics.map((m) => m.terminal), ['cancelled', 'cancelled']);
    expect(metrics.every((m) => m.firstText == null), isTrue);
  });

  test('observer exceptions do not change a successful reply', () async {
    final result = await _collect(
      _model([_frames(_reply())], observe: (_) => throw StateError('observer')),
    );
    expect(result.error, isNull);
    expect(result.events.last, isA<SousChefCompleted>());
  });

  test(
    'Build extracts exact JSON from text parts with usage and timing',
    () async {
      const output = {
        'recipe': {'notes': '  Exact\r\n½  '},
        'summary': 'Synthetic',
      };
      final response = _buildResponse(output: output);
      final json = jsonEncode(output);
      ((response['steps'] as List).last as Map)['content'] = [
        {'type': 'text', 'text': json.substring(0, 12)},
        {'type': 'text', 'text': json.substring(12)},
      ];
      final bytes = utf8.encode(jsonEncode(response));
      final metrics = <SousChefRequestMetrics>[];
      final result = await _model([
        for (final byte in bytes) [byte],
      ], observe: metrics.add).build(_buildRequest(), SousChefCancel());
      expect(result, output);
      expect(metrics.single.operation, 'build');
      expect(metrics.single.terminal, 'completed');
      expect(metrics.single.firstText, isNotNull);
      expect(metrics.single.usage, _usage);
    },
  );

  test('Build rejects incomplete nonobject malformed and fenced output without repair', () async {
    final malformed = _buildResponse();
    ((malformed['steps'] as List).last as Map)['content'] = [
      {'type': 'text', 'text': '```json\n{}\n```'},
    ];
    for (final response in [
      _buildResponse(status: 'incomplete'),
      _buildResponse(output: []),
      malformed,
      {
        'status': 'completed',
        'steps': [
          {'type': 'function_call'},
        ],
      },
      {
        'status': 'completed',
        'steps': [
          {
            'type': 'model_output',
            'content': [
              {'type': 'image', 'data': 'Synthetic'},
            ],
          },
        ],
      },
    ]) {
      final metrics = <SousChefRequestMetrics>[];
      await expectLater(
        _model([
          utf8.encode(jsonEncode(response)),
        ], observe: metrics.add).build(_buildRequest(), SousChefCancel()),
        throwsA(_failure(SousChefErrorCause.other)),
      );
      expect(metrics.single.terminal, 'failed');
    }
  });

  test('Build requires native end and does not accept an interrupted complete-looking body', () async {
    await expectLater(
      _model([
        utf8.encode(jsonEncode(_buildResponse())),
      ], end: false).build(_buildRequest(), SousChefCancel()),
      throwsA(_failure(SousChefErrorCause.other)),
    );
  });

  test(
    'Build sends the existing structured request without photographs',
    () async {
      final original = recipe('synthetic');
      final body = sousChefBuildBody(
        prompts: const SousChefPrompts(chat: 'chat', build: 'build'),
        preferences: const SousChefPreferences(),
        originalRecipe: sousChefWrittenRecipe(original.fields),
        make: SousChefMake.update,
        messages: [
          SousChefMessage(
            id: 'one',
            role: SousChefRole.cook,
            text: 'Use orange',
            photos: [
              SousChefPhoto(id: 'photo', bytes: Uint8List.fromList([1, 2, 3])),
            ],
          ),
        ],
      );
      Uint8List? sent;
      final model = GeminiSousChefModel(
        transport: (bytes, _) {
          sent = bytes;
          return _wire([utf8.encode(jsonEncode(_buildResponse()))]);
        },
      );
      await model.build(_buildRequest(body: body), SousChefCancel());
      expect(jsonDecode(utf8.decode(sent!)), body);
      expect(utf8.decode(sent!), isNot(contains('AQID')));
      expect(body['response_format'], {
        'type': 'text',
        'mime_type': 'application/json',
        'schema': sousChefBuildSchema,
      });
    },
  );

  group('native channel isolation', () {
    const channel = MethodChannel('test/sous-chef-transport');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late NativeSousChefTransport transport;
    late List<MethodCall> calls;
    late Completer<void>? startGate;

    Future<void> event(String id, Map<String, dynamic> value) async {
      final replied = Completer<void>();
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('event', {'id': id, ...value}),
        ),
        (_) => replied.complete(),
      );
      await replied.future;
    }

    Future<void> tick() => Future<void>.delayed(Duration.zero);

    setUp(() {
      calls = [];
      startGate = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'start') await startGate?.future;
        return null;
      });
      transport = NativeSousChefTransport(channel: channel);
    });

    tearDown(() async {
      if (startGate != null && !startGate!.isCompleted) startGate!.complete();
      await transport.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('pre-cancellation skips start and cancellation while start awaits is scoped', () async {
      final cancelled = SousChefCancel()..cancel();
      await transport.send(Uint8List(0), cancelled).drain<void>();
      expect(calls, isEmpty);
      startGate = Completer<void>();
      final token = SousChefCancel();
      final done = transport.send(Uint8List.fromList([7]), token).toList();
      await tick();
      final id = (calls.single.arguments as Map)['id'] as String;
      token.cancel();
      await done;
      await tick();
      expect(calls.map((c) => c.method), ['start', 'cancel']);
      expect(calls.last.arguments, {'id': id});
      startGate!.complete();
      await event(id, {'type': 'headers', 'status': 200});
      expect(calls.where((c) => c.method == 'cancel'), hasLength(1));
    });

    test('two requests route independently and cancelling one leaves the other alive', () async {
      final firstToken = SousChefCancel();
      final first = transport
          .send(Uint8List.fromList([1]), firstToken)
          .toList();
      final second = transport
          .send(Uint8List.fromList([2]), SousChefCancel())
          .toList();
      await tick();
      final starts = calls.where((c) => c.method == 'start').toList();
      final one = (starts[0].arguments as Map)['id'] as String;
      final two = (starts[1].arguments as Map)['id'] as String;
      expect(one, isNot(two));
      firstToken.cancel();
      await event(one, {
        'type': 'data',
        'bytes': Uint8List.fromList([99]),
      });
      await event(two, {'type': 'headers', 'status': 200});
      await event(two, {
        'type': 'data',
        'bytes': Uint8List.fromList([5]),
      });
      await event(two, {'type': 'end'});
      expect(await first, isEmpty);
      expect((await second).map((e) => e['type']), ['headers', 'data', 'end']);
      expect(calls.where((c) => c.method == 'cancel').single.arguments, {
        'id': one,
      });
    });

    test('events arriving before start acknowledgement are not lost', () async {
      startGate = Completer<void>();
      final result = transport.send(Uint8List(0), SousChefCancel()).toList();
      await tick();
      final id = (calls.single.arguments as Map)['id'] as String;
      await event(id, {'type': 'headers', 'status': 200});
      await event(id, {'type': 'end'});
      expect((await result).map((e) => e['type']), ['headers', 'end']);
      startGate!.complete();
      expect(calls.where((c) => c.method == 'cancel'), isEmpty);
    });

    test(
      'model cancellation keeps partial text but never replay and reports once',
      () async {
        final metrics = <SousChefRequestMetrics>[];
        final model = GeminiSousChefModel(
          transport: transport.send,
          observe: metrics.add,
        );
        final token = SousChefCancel();
        final result = _collect(model, cancellation: token);
        await tick();
        final id = (calls.single.arguments as Map)['id'] as String;
        await event(id, {'type': 'headers', 'status': 200});
        await event(id, {
          'type': 'data',
          'bytes': _frames([
            _start(0, 'model_output'),
            _delta(0, {'type': 'text', 'text': _answer}),
          ]),
        });
        await tick();
        token.cancel();
        final received = await result;
        expect(received.error, isNull);
        expect(received.events.whereType<SousChefDelta>().single.text, _answer);
        expect(received.events.whereType<SousChefCompleted>(), isEmpty);
        expect(metrics, hasLength(1));
        expect(metrics.single.terminal, 'cancelled');
        expect(metrics.single.firstText, isNotNull);
        await event(id, {
          'type': 'data',
          'bytes': _frames([_stop(0), _complete()]),
        });
        expect(metrics, hasLength(1));
      },
    );

    test(
      'Build cancellation releases the native request and records cancellation',
      () async {
        final metrics = <SousChefRequestMetrics>[];
        final model = GeminiSousChefModel(
          transport: transport.send,
          observe: metrics.add,
        );
        final token = SousChefCancel();
        final checked = expectLater(
          model.build(_buildRequest(), token),
          throwsA(isA<SousChefFailure>()),
        );
        await tick();
        final id = (calls.single.arguments as Map)['id'] as String;
        await event(id, {'type': 'headers', 'status': 200});
        token.cancel();
        await checked;
        expect(metrics.single.terminal, 'cancelled');
        expect(metrics.single.firstText, isNull);
        expect(calls.last.arguments, {'id': id});
        expect(calls.last.method, 'cancel');
      },
    );

    test(
      'subscription cancellation closes exactly its native operation',
      () async {
        final subscription = transport
            .send(Uint8List(0), SousChefCancel())
            .listen((_) {});
        await tick();
        final id = (calls.single.arguments as Map)['id'] as String;
        await subscription.cancel();
        expect(calls.last.method, 'cancel');
        expect(calls.last.arguments, {'id': id});
        await event(id, {'type': 'error', 'cause': 'offline'});
        expect(calls, hasLength(2));
      },
    );

    test(
      'start failures return only a safe cause and release the request',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'start') {
            throw PlatformException(
              code: 'key',
              message: 'Synthetic private native detail',
            );
          }
          return null;
        });
        final result = await transport
            .send(Uint8List(0), SousChefCancel())
            .toList();
        expect(result, [
          {'type': 'error', 'cause': 'key'},
        ]);
        expect(jsonEncode(result), isNot(contains('private')));
      },
    );
  });
}
