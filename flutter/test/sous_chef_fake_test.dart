import 'dart:convert';

import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/sous_chef_build.dart';
import 'package:cookdex/sous_chef_controller.dart';

import 'helpers/sous_chef_fake.dart';

import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show recipe;

const _newMarker =
    '[[cookdex {"make":"new","title":"Pumpkin rolls","changes":["Add pumpkin"]}]]';
const _updateMarker =
    '[[cookdex {"make":"update","changes":["Use less milk"]}]]';

core.Recipe _original() {
  final value = recipe(
    'synthetic-fake',
    title: 'Synthetic rolls',
    notes: 'Keep  these notes.',
  );
  value.fields.ingredients
    ..clear()
    ..addAll(const [
      core.Ingredient(
        amount: core.Amount.rational(numerator: 3, denominator: 2),
        unit: 'cup',
        name: 'whole milk',
        prepNote: ' warmed ',
        optional: false,
        section: 'Dough',
      ),
      core.Ingredient(
        amount: core.Amount.rational(numerator: 2, denominator: 1),
        unit: 'cups',
        name: 'Bread  flour',
        prepNote: '',
        optional: false,
        section: 'Dough',
      ),
    ]);
  return value;
}

SousChefChatRequest _chat({String question = 'Explain the next step.'}) =>
    SousChefChatRequest(
      recipe: _original(),
      messageId: 'synthetic-message',
      body: {
        'input': [
          {
            'type': 'user_input',
            'content': [
              {'type': 'text', 'text': question},
            ],
          },
        ],
      },
    );

SousChefBuildRequest _build(SousChefMake make, {String? title}) =>
    SousChefBuildRequest(
      original: _original(),
      body: const {},
      make: make,
      proposal: title == null
          ? null
          : SousChefProposal(
              make: make,
              suggestedTitle: title,
              changes: const ['Add pumpkin'],
            ),
    );

SousChefChatScript _fast(
  List<String> chunks, {
  SousChefErrorCause? error,
  bool cutoff = false,
  List<Map<String, dynamic>> providerSteps = const [],
}) => SousChefChatScript(
  chunks: chunks,
  thinkingDelay: Duration.zero,
  chunkDelay: Duration.zero,
  error: error,
  cutoff: cutoff,
  providerSteps: providerSteps,
);

List<String> _text(List<SousChefEvent> events) =>
    events.whereType<SousChefDelta>().map((event) => event.text).toList();

void main() {
  testWidgets(
    'slow script emits nothing during thinking and paces ordered chunks',
    (tester) async {
      final provider = <Map<String, dynamic>>[
        {
          'type': 'model_output',
          'content': [
            {'type': 'text', 'text': 'First second'},
          ],
        },
      ];
      final model = ScriptedSousChefModel(
        chats: [
          SousChefChatScript(
            chunks: const ['First ', 'second'],
            thinkingDelay: const Duration(milliseconds: 500),
            chunkDelay: const Duration(milliseconds: 100),
            providerSteps: provider,
          ),
        ],
      );
      final events = <SousChefEvent>[];
      var done = false;
      model
          .chat(_chat(), SousChefCancel())
          .listen(events.add, onDone: () => done = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(events, isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      expect(events, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(_text(events), ['First ']);
      expect(done, isFalse);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_text(events), ['First ', 'second']);
      expect(events.last, isA<SousChefCompleted>());
      expect((events.last as SousChefCompleted).providerSteps, provider);
      expect(events.whereType<SousChefCompleted>(), hasLength(1));
      expect(done, isTrue);
    },
  );

  test(
    'fast scripts deliver plain, malformed and valid markers verbatim in order',
    () async {
      const scripts = [
        ['Plain advice without a marker.'],
        ['Advice.\n', '[[cookdex malformed]]'],
        [
          'New recipe.\n',
          '[[cook',
          'dex {"make":"new","title":"Pumpkin rolls","changes":["Add pumpkin"]}]]',
        ],
        ['Update recipe.\n', _updateMarker],
      ];
      final model = ScriptedSousChefModel(
        chats: [for (final chunks in scripts) _fast(chunks)],
      );
      for (final chunks in scripts) {
        final events = await model.chat(_chat(), SousChefCancel()).toList();
        expect(_text(events), chunks);
        expect(events.whereType<SousChefCompleted>(), hasLength(1));
        expect(events.last, isA<SousChefCompleted>());
        expect(events.whereType<SousChefCutoff>(), isEmpty);
      }
    },
  );

  for (final cause in SousChefErrorCause.values) {
    test(
      'script exposes ${cause.name} failure after its delivered text',
      () async {
        final model = ScriptedSousChefModel(
          chats: [
            _fast(['Partial text'], error: cause),
          ],
        );
        final events = <SousChefEvent>[];
        Object? failure;
        try {
          await for (final event in model.chat(_chat(), SousChefCancel())) {
            events.add(event);
          }
        } catch (error) {
          failure = error;
        }
        expect(_text(events), ['Partial text']);
        expect(
          failure,
          isA<SousChefFailure>().having((error) => error.cause, 'cause', cause),
        );
        expect(events.whereType<SousChefCompleted>(), isEmpty);
        expect(events.whereType<SousChefCutoff>(), isEmpty);
      },
    );
  }

  test(
    'cutoff terminates after the scripted deltas without completion',
    () async {
      final model = ScriptedSousChefModel(
        chats: [
          _fast(['Partial answer\n', _newMarker], cutoff: true),
        ],
      );
      final events = await model.chat(_chat(), SousChefCancel()).toList();
      expect(_text(events), ['Partial answer\n', _newMarker]);
      expect(events.last, isA<SousChefCutoff>());
      expect(events.whereType<SousChefCutoff>(), hasLength(1));
      expect(events.whereType<SousChefCompleted>(), isEmpty);
    },
  );

  testWidgets(
    'Stop during a partial marker cancels delayed text and never creates a chip',
    (tester) async {
      final model = ScriptedSousChefModel(
        chats: const [
          SousChefChatScript(
            chunks: [
              'Visible answer.\n',
              '[[co',
              'okdex {"make":"update","changes":["Use less milk"]}]]',
            ],
            thinkingDelay: Duration(milliseconds: 100),
            chunkDelay: Duration(milliseconds: 100),
          ),
        ],
      );
      final preferences = LocalPreferences.memory();
      final original = _original();
      final session = SousChefSession(
        recipeId: original.id,
        recipeTitle: original.fields.title,
        preferences: preferences,
        model: model,
        prompts: Future.value(
          const SousChefPrompts(chat: 'Chat', build: 'Build'),
        ),
        readRecipe: () async => original,
        exporter: (_) async => 'Synthetic recipe text',
      );
      addTearDown(session.dispose);
      addTearDown(preferences.dispose);
      session.setComposerText('Use less milk.');
      final sending = session.send();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(session.busy, isTrue);
      session.stop();
      await tester.pump();
      await sending;
      expect(session.busy, isFalse);
      final reply = session.messages.last;
      expect(reply.text, 'Visible answer.');
      expect(reply.stopped, isTrue);
      expect(reply.proposal, isNull);
      final afterStop = reply.text;
      await tester.pump(const Duration(minutes: 1));
      expect(reply.text, afterStop);
      expect(reply.proposal, isNull);
    },
  );

  testWidgets(
    'cancelling during thinking closes the stream immediately without events',
    (tester) async {
      final model = ScriptedSousChefModel(
        chats: const [
          SousChefChatScript(
            chunks: ['Never delivered'],
            thinkingDelay: Duration(hours: 1),
          ),
        ],
      );
      final cancel = SousChefCancel();
      final events = <SousChefEvent>[];
      var done = false;
      model.chat(_chat(), cancel).listen(events.add, onDone: () => done = true);
      await tester.pump();
      cancel.cancel();
      await tester.pump();
      expect(done, isTrue);
      expect(events, isEmpty);
    },
  );

  test('an already cancelled request cannot emit a reply or run a build output callback', () async {
    var builds = 0;
    final model = ScriptedSousChefModel(
      chats: [
        _fast(['Never delivered']),
      ],
      builds: [
        SousChefBuildScript(
          delay: Duration.zero,
          output: (_) {
            builds++;
            return {};
          },
        ),
      ],
    );
    final cancel = SousChefCancel()..cancel();
    expect(await model.chat(_chat(), cancel).toList(), isEmpty);
    await expectLater(
      model.build(_build(SousChefMake.update), cancel),
      throwsStateError,
    );
    expect(builds, 0);
  });

  for (final make in SousChefMake.values) {
    test(
      'scripted ${make.name} build returns only recipe and summary and preserves unmodified source text',
      () async {
        final request = _build(
          make,
          title: make == SousChefMake.newRecipe ? 'Pumpkin rolls' : null,
        );
        final before = sousChefWrittenRecipe(request.original.fields);
        final originalBytes = jsonEncode(before);
        final model = ScriptedSousChefModel(
          builds: const [SousChefBuildScript(delay: Duration.zero)],
        );
        final output = await model.build(request, SousChefCancel());
        final written = output['recipe'] as Map;
        final ingredients = written['ingredients'] as List;
        expect(output.keys, unorderedEquals(['recipe', 'summary']));
        expect((ingredients.first as Map)['amount'], '3/4');
        expect(ingredients[1], (before['ingredients'] as List)[1]);
        expect(written['servings'], before['servings']);
        expect(written['notes'], before['notes']);
        expect(written['tags'], before['tags']);
        expect(
          (written['steps'] as List).skip(1),
          (before['steps'] as List).skip(1),
        );
        expect(
          output['summary'],
          isA<String>().having((value) => value.trim(), 'summary', isNotEmpty),
        );
        if (make == SousChefMake.newRecipe) {
          expect(written['title'], 'Pumpkin rolls');
          expect(ingredients, hasLength(3));
          expect((ingredients.last as Map)['name'], 'pumpkin purée');
          expect(
            (written['steps'] as List).first,
            '${request.original.fields.steps.first} Add the pumpkin purée with the wet ingredients.',
          );
        } else {
          expect(written['title'], before['title']);
          expect(ingredients, hasLength(2));
          expect(written['steps'], before['steps']);
        }
        expect(
          jsonEncode(sousChefWrittenRecipe(request.original.fields)),
          originalBytes,
        );
      },
    );
  }

  test('build scripts deliver custom output, typed failure and invalid output to the real validation gate', () async {
    final request = _build(SousChefMake.update);
    SousChefBuildRequest? received;
    final custom = {'recipe': 'synthetic sentinel'};
    final model = ScriptedSousChefModel(
      builds: [
        SousChefBuildScript(
          delay: Duration.zero,
          output: (value) {
            received = value;
            return custom;
          },
        ),
        const SousChefBuildScript(delay: Duration.zero, error: true),
        const SousChefBuildScript(delay: Duration.zero, invalid: true),
      ],
    );
    expect(await model.build(request, SousChefCancel()), custom);
    expect(identical(received, request), isTrue);
    await expectLater(
      model.build(request, SousChefCancel()),
      throwsA(
        isA<SousChefFailure>().having(
          (error) => error.cause,
          'cause',
          SousChefErrorCause.other,
        ),
      ),
    );
    final invalid = await model.build(request, SousChefCancel());
    await expectLater(
      validateSousChefBuild(invalid, request),
      throwsFormatException,
    );
  });

  testWidgets(
    'a delayed build waits until ready and cancellation wins before output',
    (tester) async {
      var callbacks = 0;
      final model = ScriptedSousChefModel(
        builds: [
          SousChefBuildScript(
            delay: const Duration(milliseconds: 500),
            output: (_) {
              callbacks++;
              return {'done': true};
            },
          ),
          SousChefBuildScript(
            delay: const Duration(hours: 1),
            output: (_) {
              callbacks++;
              return {};
            },
          ),
        ],
      );
      Map<String, dynamic>? output;
      final first = model
          .build(_build(SousChefMake.update), SousChefCancel())
          .then((value) => output = value);
      await tester.pump(const Duration(milliseconds: 499));
      expect(output, isNull);
      expect(callbacks, 0);
      await tester.pump(const Duration(milliseconds: 1));
      await first;
      expect(output, {'done': true});
      expect(callbacks, 1);
      final cancel = SousChefCancel();
      final second = expectLater(
        model.build(_build(SousChefMake.newRecipe), cancel),
        throwsStateError,
      );
      await tester.pump();
      cancel.cancel();
      await tester.pump();
      await second;
      expect(callbacks, 1);
    },
  );

  for (final record in [false, true]) {
    test(
      'request recording is ${record ? 'enabled only by explicit opt-in' : 'off by default'} for chat and build',
      () async {
        final chats = [
          _fast(['Advice']),
        ];
        const builds = [SousChefBuildScript(delay: Duration.zero)];
        final model = record
            ? ScriptedSousChefModel(
                chats: chats,
                builds: builds,
                recordRequests: true,
              )
            : ScriptedSousChefModel(chats: chats, builds: builds);
        final chat = _chat();
        final build = _build(SousChefMake.update);
        await model.chat(chat, SousChefCancel()).toList();
        await model.build(build, SousChefCancel());
        expect(model.recordRequests, record);
        expect(model.chatRequests, record ? [chat] : isEmpty);
        expect(model.buildRequests, record ? [build] : isEmpty);
      },
    );
  }
}
