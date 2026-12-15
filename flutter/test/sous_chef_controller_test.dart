import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/sous_chef_controller.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show FakeRepository, recipe;

const _prompts = SousChefPrompts(
  chat: 'Synthetic chat rules',
  build: 'Synthetic build rules',
);
const _newMarker =
    '[[cookdex {"make":"new","title":"Orange cake","changes":["Use orange zest"]}]]';
const _updateMarker =
    '[[cookdex {"make":"update","changes":["Reduce the sugar"]}]]';

class _ChatCall {
  _ChatCall(this.request, this.cancellation);
  final SousChefChatRequest request;
  final SousChefCancel cancellation;
  final events = StreamController<SousChefEvent>(sync: true);
}

class _Model implements SousChefModel {
  final calls = <_ChatCall>[];
  Completer<_ChatCall> _next = Completer<_ChatCall>();
  Future<_ChatCall> get nextCall => _next.future;

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) {
    final call = _ChatCall(request, cancellation);
    calls.add(call);
    _next.complete(call);
    _next = Completer<_ChatCall>();
    return call.events.stream;
  }

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) => throw StateError(
    'These controller tests never contact a recipe builder.',
  );

  Future<void> dispose() async {
    for (final call in calls) {
      await call.events.close();
    }
  }
}

SousChefPhoto _photo(int number) => SousChefPhoto(
  id: 'synthetic-photo-$number',
  bytes: Uint8List.fromList([number, 13, 45]),
);

Future<({Future<void> done, _ChatCall call})> _send(
  SousChefSession session,
  _Model model,
  String message,
) async {
  final next = model.nextCall;
  session.setComposerText(message);
  final done = session.send();
  return (done: done, call: await next);
}

Future<void> _answer(
  SousChefSession session,
  _Model model,
  String question,
  String reply, {
  bool completed = true,
}) async {
  final sending = await _send(session, model, question);
  sending.call.events.add(SousChefDelta(reply));
  sending.call.events.add(
    completed ? const SousChefCompleted() : const SousChefCutoff(),
  );
  await sending.done;
}

String _context(_ChatCall call) =>
    (call.request.body['input'] as List).first['content'][0]['text'] as String;

void main() {
  late LocalPreferences preferences;
  late _Model model;
  late SousChefSession session;
  late core.Recipe current;
  late int reads;
  late List<core.Recipe> exports;
  late List<(core.RecipeFields, int)> scales;

  setUp(() {
    preferences = LocalPreferences.memory();
    model = _Model();
    current = recipe('synthetic-recipe');
    reads = 0;
    exports = [];
    scales = [];
    session = SousChefSession(
      recipeId: current.id,
      recipeTitle: current.fields.title,
      preferences: preferences,
      model: model,
      prompts: Future.value(_prompts),
      readRecipe: () async {
        reads++;
        return current;
      },
      exporter: (value) async {
        exports.add(value);
        return 'Recipe Book Text v1\nTitle: ${value.fields.title}\nRevision: ${value.revision}\n';
      },
      scaleQuantities: (fields, scale) async {
        scales.add((fields, scale));
        return ['7/8 cup'];
      },
    );
  });

  tearDown(() async {
    session.dispose();
    await model.dispose();
    preferences.dispose();
  });

  test(
    'each send freshly reads recipe and notes with current scale and step',
    () async {
      final first = await _send(session, model, 'First question');
      expect(reads, 1);
      expect(exports, [current]);
      expect(first.call.request.recipe, same(current));
      expect(_context(first.call), contains('Revision: 1'));
      expect(
        _context(first.call),
        contains('This recipe has no nutrition estimate.'),
      );
      expect(_context(first.call), contains('Viewing 1×'));
      expect(_context(first.call), isNot(contains('Kitchen notes:')));
      expect(_context(first.call), isNot(contains('Current step')));
      expect(_context(first.call), isNot(contains('Ingredients shown at')));
      expect(scales, isEmpty);
      first.call.events.add(const SousChefDelta('First answer.'));
      first.call.events.add(const SousChefCompleted());
      await first.done;
      current = recipe(
        'synthetic-recipe',
        title: 'Freshly renamed cake',
        revision: 2,
      );
      current.fields.steps
        ..clear()
        ..addAll([
          'Combine the dry ingredients.',
          'Mix until smooth.',
          'Pour into the tin.',
          'Bake for 25 minutes, rotating the tin halfway through.',
        ]);
      preferences.setSousChef(
        preferences.sousChef.copyWith(kitchenNotes: 'Small oven.'),
      );
      session.updateContext('Freshly renamed cake', 5, 3);
      final second = await _send(session, model, 'Second question');
      expect(reads, 2);
      expect(exports, hasLength(2));
      expect(second.call.request.recipe, same(current));
      expect(
        _context(second.call),
        'Original recipe (1×):\nRecipe Book Text v1\nTitle: Freshly renamed cake\n'
        'Revision: 2\n\n\n'
        'This recipe has no nutrition estimate.\n\n'
        'Viewing 2.5×\n'
        'Earlier messages in this chat were at 1×.\n\n'
        'Ingredients shown at 2.5×:\n- ⅞ cup cream [fresh]\n\n'
        'Current step 4 of 4:\nBake for 25 minutes, rotating the tin halfway through.\n\n'
        'Kitchen notes:\nSmall oven.',
      );
      expect(scales, [(current.fields, 5)]);
      expect(session.recipeTitle, 'Freshly renamed cake');
      second.call.events.add(const SousChefDelta('Second answer.'));
      second.call.events.add(const SousChefCompleted());
      await second.done;
      preferences.setSousChef(preferences.sousChef.copyWith(kitchenNotes: ''));
      final third = await _send(session, model, 'Third question');
      expect(_context(third.call), isNot(contains('Kitchen notes:')));
      third.call.events.add(const SousChefCompleted());
      await third.done;
    },
  );

  test(
    'a send keeps the viewed scale and step while its recipe loads',
    () async {
      session.dispose();
      final read = Completer<core.Recipe?>();
      session = SousChefSession(
        recipeId: current.id,
        recipeTitle: current.fields.title,
        preferences: preferences,
        model: model,
        prompts: Future.value(_prompts),
        readRecipe: () => read.future,
        exporter: (_) async => 'Original base recipe',
        scaleQuantities: (fields, scale) async {
          scales.add((fields, scale));
          return ['1/2 cup'];
        },
      );
      session.updateContext(current.fields.title, 3, 1);
      final next = model.nextCall;
      session.setComposerText('What should I look for?');
      final sending = session.send();
      session.updateContext(current.fields.title, 8, 0);
      read.complete(current);
      final call = await next;
      expect(scales, [(current.fields, 3)]);
      expect(_context(call), contains('Viewing 1.5×'));
      expect(
        _context(call),
        contains('Ingredients shown at 1.5×:\n- ½ cup cream [fresh]'),
      );
      expect(_context(call), contains('Current step 2 of 2:\nBake'));
      expect(_context(call), isNot(contains('Viewing 4×')));
      call.events.add(const SousChefCompleted());
      await sending;
    },
  );

  test(
    'only newest valid completed proposal replaces the existing chip',
    () async {
      await _answer(
        session,
        model,
        'Use orange?',
        'Yes, use orange.\n$_newMarker',
      );
      final original = session.messages.last;
      expect(original.proposal!.make, SousChefMake.newRecipe);
      await _answer(session, model, 'How much?', 'A teaspoon is enough.');
      expect(original.proposal, isNotNull);
      expect(session.messages.last.proposal, isNull);
      await _answer(
        session,
        model,
        'Anything else?',
        'No.\n[[cookdex malformed]]',
      );
      expect(original.proposal, isNotNull);
      expect(session.messages.last.text, 'No.');
      await _answer(
        session,
        model,
        'Less sugar?',
        'Yes.\n$_updateMarker',
        completed: false,
      );
      expect(original.proposal, isNotNull);
      expect(session.messages.last.proposal, isNull);
      expect(session.messages.last.stopped, isTrue);
      await _answer(
        session,
        model,
        'Confirm less sugar',
        'Reduce it.\n$_updateMarker',
      );
      expect(original.proposal, isNull);
      expect(
        session.messages.where((message) => message.proposal != null),
        hasLength(1),
      );
      expect(session.messages.last.proposal!.make, SousChefMake.update);
      expect(session.copyText, isNot(contains('[[cookdex')));
      expect(session.copyText, contains('Stopped'));
    },
  );

  test('stop retains readable reply and ignores late completion', () async {
    final sending = await _send(session, model, 'Help with the cake');
    sending.call.events.add(
      const SousChefDelta('Use less sugar.\n$_updateMarker'),
    );
    session.stop();
    expect(sending.call.cancellation.cancelled, isTrue);
    expect(session.busy, isFalse);
    expect(session.messages.last.text, 'Use less sugar.');
    expect(session.messages.last.stopped, isTrue);
    expect(session.messages.last.streaming, isFalse);
    sending.call.events.add(const SousChefCompleted());
    sending.call.events.add(const SousChefDelta('Late text'));
    await sending.done;
    expect(session.messages.last.text, 'Use less sugar.');
    expect(session.messages.last.proposal, isNull);
  });

  test(
    'end of stream without explicit completion is a stopped reply',
    () async {
      final sending = await _send(session, model, 'Help');
      sending.call.events.add(const SousChefDelta('A partial answer.'));
      await sending.call.events.close();
      await sending.done;
      expect(session.messages.last.text, 'A partial answer.');
      expect(session.messages.last.stopped, isTrue);
      expect(session.messages.last.proposal, isNull);
      expect(session.busy, isFalse);
    },
  );

  test('retry keeps the original message and photo while taking fresh request context', () async {
    session.addPhoto(_photo(1));
    final first = await _send(session, model, 'What happened?');
    final cook = session.messages.first;
    first.call.events.addError(
      const SousChefFailure(SousChefErrorCause.offline),
    );
    await first.done;
    expect(session.messages, [cook]);
    expect(
      cook.error,
      sousChefErrorMessage(const SousChefFailure(SousChefErrorCause.offline)),
    );
    expect(cook.photos, hasLength(1));
    preferences.setSousChef(
      preferences.sousChef.copyWith(kitchenNotes: 'No microwave.'),
    );
    current = recipe(current.id, revision: 2);
    final ready = model.nextCall;
    final retrying = session.retry(cook.id);
    final retried = await ready;
    expect(retried.request.messageId, cook.id);
    expect(_context(retried), contains('Revision: 2'));
    expect(_context(retried), contains('Kitchen notes:\nNo microwave.'));
    expect(
      session.messages.where((message) => message.role == SousChefRole.cook),
      [cook],
    );
    retried.events.add(const SousChefDelta('Try a cooler oven.'));
    retried.events.add(const SousChefCompleted());
    await retrying;
    expect(cook.error, isNull);
    expect(session.messages.last.text, 'Try a cooler oven.');
    expect(reads, 2);
    await session.retry(cook.id);
    expect(model.calls, hasLength(2));
  });

  test(
    'completed opaque steps survive and are detached from transport ownership',
    () async {
      final opaque = <Map<String, dynamic>>[
        {
          'type': 'thought',
          'signature': 'synthetic-signature',
          'summary': <Object>[],
        },
        {
          'type': 'model_output',
          'content': [
            {'type': 'text', 'text': 'Answer.\n$_newMarker'},
          ],
        },
      ];
      final first = await _send(session, model, 'Question');
      first.call.events.add(const SousChefDelta('Answer.\n$_newMarker'));
      first.call.events.add(SousChefCompleted(providerSteps: opaque));
      await first.done;
      opaque[0]['signature'] = 'mutated by old transport';
      opaque[1]['content'][0]['text'] = 'mutated by old transport';
      final second = await _send(session, model, 'Follow up');
      final input = second.call.request.body['input'] as List;
      expect(input[2]['signature'], 'synthetic-signature');
      expect(input[3]['content'][0]['text'], 'Answer.\n$_newMarker');
      expect(session.messages[1].text, 'Answer.');
      second.call.events.add(const SousChefCompleted());
      await second.done;
    },
  );

  test('retrying an older failure sends full later history without duplicating its visible message', () async {
    final failed = await _send(session, model, 'Earlier question');
    final firstCook = session.messages.first;
    failed.call.events.addError(
      const SousChefFailure(SousChefErrorCause.rateLimit),
    );
    await failed.done;
    await _answer(session, model, 'Later question', 'Later answer.');
    final ready = model.nextCall;
    final retrying = session.retry(firstCook.id);
    final retried = await ready;
    final turns = (retried.request.body['input'] as List).skip(1).toList();
    expect(
      [for (final turn in turns) turn['content'][0]['text']],
      [
        'Earlier question',
        'Later question',
        'Later answer.',
        'Earlier question',
      ],
    );
    expect(
      session.messages.where((message) => message.role == SousChefRole.cook),
      hasLength(2),
    );
    expect(session.messages.first, same(firstCook));
    retried.events.add(const SousChefDelta('Recovered earlier answer.'));
    retried.events.add(const SousChefCompleted());
    await retrying;
    expect(firstCook.error, isNull);
  });

  test('retrying an older photo message attaches only the latest four photo occurrences', () async {
    session.addPhoto(_photo(1));
    final failed = await _send(session, model, 'Earlier photo question');
    final earlier = session.messages.first;
    failed.call.events.addError(
      const SousChefFailure(SousChefErrorCause.offline),
    );
    await failed.done;
    for (final number in [2, 3, 4]) {
      session.addPhoto(_photo(number));
    }
    await _answer(session, model, 'Later photos', 'Later answer.');
    final ready = model.nextCall;
    final retrying = session.retry(earlier.id);
    final retried = await ready;
    final turns = (retried.request.body['input'] as List).skip(1).toList();
    final images = [
      for (final turn in turns)
        for (final part in turn['content'] as List)
          if (part['type'] == 'image') part['data'],
    ];
    expect(images, [
      for (final number in [2, 3, 4, 1]) base64Encode(_photo(number).bytes),
    ]);
    expect(turns.first['content'], [
      {'type': 'text', 'text': 'Earlier photo question'},
    ]);
    expect(turns.last['content'], [
      {'type': 'text', 'text': 'Earlier photo question'},
      {
        'type': 'image',
        'mime_type': 'image/jpeg',
        'data': base64Encode(_photo(1).bytes),
      },
    ]);
    expect(
      session.messages.where((message) => message.role == SousChefRole.cook),
      hasLength(2),
    );
    expect(earlier.photos.single.id, 'synthetic-photo-1');
    retried.events.add(const SousChefCompleted());
    await retrying;
    expect(earlier.error, isNull);
  });

  test('three photos per message and one in-flight request keep the composer intact', () async {
    session.setComposerText('   ');
    await session.send();
    expect(model.calls, isEmpty);
    for (var i = 1; i <= 3; i++) {
      expect(session.addPhoto(_photo(i)), isTrue);
    }
    expect(session.addPhoto(_photo(4)), isFalse);
    session.removePhoto('synthetic-photo-2');
    expect(session.addPhoto(_photo(4)), isTrue);
    final sending = await _send(session, model, '');
    expect(session.messages.first.photos.map((photo) => photo.id), [
      'synthetic-photo-1',
      'synthetic-photo-3',
      'synthetic-photo-4',
    ]);
    expect(session.pendingPhotos, isEmpty);
    session.setComposerText('Keep this next question');
    await session.send();
    expect(model.calls, hasLength(1));
    expect(session.composerText, 'Keep this next question');
    sending.call.events.add(const SousChefCompleted());
    await sending.done;
    expect(session.composerText, 'Keep this next question');
  });

  test(
    'clear during a pending read discards all state without starting transport',
    () async {
      session.dispose();
      final read = Completer<core.Recipe?>();
      session = SousChefSession(
        recipeId: current.id,
        recipeTitle: current.fields.title,
        preferences: preferences,
        model: model,
        prompts: Future.value(_prompts),
        readRecipe: () => read.future,
        exporter: (_) async => 'Synthetic text',
      );
      session.addPhoto(_photo(1));
      session.setComposerText('Question');
      final sending = session.send();
      expect(session.busy, isTrue);
      session.addPhoto(_photo(2));
      session.setComposerText('Draft next question');
      session.clear();
      expect(session.messages, isEmpty);
      expect(session.pendingPhotos, isEmpty);
      expect(session.composerText, isEmpty);
      expect(session.busy, isFalse);
      read.complete(current);
      await sending;
      expect(model.calls, isEmpty);
      expect(session.messages, isEmpty);
    },
  );

  test(
    'disposing a streaming session releases messages and refuses later sends',
    () async {
      final sending = await _send(session, model, 'Question');
      session.dispose();
      expect(sending.call.cancellation.cancelled, isTrue);
      sending.call.events.add(const SousChefDelta('Late answer'));
      sending.call.events.add(const SousChefCompleted());
      await sending.done;
      expect(session.messages, isEmpty);
      expect(session.pendingPhotos, isEmpty);
      await session.send();
      expect(model.calls, hasLength(1));
      // Give tearDown a fresh idle session rather than disposing the same notifier twice.
      session = SousChefSession(
        recipeId: current.id,
        recipeTitle: current.fields.title,
        preferences: preferences,
        model: model,
        prompts: Future.value(_prompts),
        readRecipe: () async => current,
        exporter: (_) async => 'Synthetic text',
      );
    },
  );

  test('build request uses the fresh original base yield and only visible conversation text', () async {
    session.updateContext(current.fields.title, 6, 2);
    session.addPhoto(_photo(1));
    await _answer(session, model, 'Use orange?', 'Yes.\n$_newMarker');
    current = recipe(current.id, title: 'Updated saved cake', revision: 2);
    preferences.setSousChef(
      preferences.sousChef.copyWith(kitchenNotes: 'Small oven.'),
    );
    final proposal = session.messages.last.proposal;
    final build = await session.buildRequest(
      SousChefMake.update,
      proposal: proposal,
    );
    expect(build.original, same(current));
    expect(build.make, SousChefMake.update);
    expect(build.proposal, same(proposal));
    final data = jsonDecode(
      (build.body['input'] as List).single['text'] as String,
    );
    expect(data['originalRecipe']['title'], 'Updated saved cake');
    expect(data['originalRecipe']['servings'], '4');
    expect(data['originalRecipe']['ingredients'][0]['amount'], '33/100');
    expect(data['choice'], 'update');
    expect(data['proposalTheCookChose'], {
      'make': 'new',
      'title': 'Orange cake',
      'changes': ['Use orange zest'],
      'scale': 3,
    });
    expect(data.containsKey('kitchenNotes'), isFalse);
    expect(data['conversation'], [
      {'role': 'cook', 'text': 'Use orange?', 'scale': 3, 'step': 3},
      {'role': 'chef', 'text': 'Yes.'},
    ]);
    expect(data.containsKey('scaleHalfSteps'), isFalse);
    expect(data.containsKey('currentStep'), isFalse);
    expect(exports, hasLength(1));
    expect(reads, 2);
  });

  test(
    'proposal scale survives later views and follows a revised reply',
    () async {
      session.updateContext(current.fields.title, 4, 1);
      await _answer(
        session,
        model,
        'Add zest to the double batch',
        'Yes.\n$_newMarker',
      );
      final first = session.messages.last.proposal!;
      session.updateContext(current.fields.title, 2, null);
      await _answer(session, model, 'How long does it keep?', 'Three days.');
      var build = await session.buildRequest(first.make, proposal: first);
      var data = jsonDecode(build.body['input'][0]['text'] as String);
      expect(data['proposalTheCookChose']['scale'], 2);
      expect(first.scaleHalfSteps, 4);
      expect(data['conversation'][0]['scale'], 2);
      expect(data['conversation'][0]['step'], 2);
      expect(data['conversation'][2]['scale'], 1);
      expect(data['conversation'][2].containsKey('step'), isFalse);
      session.updateContext(current.fields.title, 1, null);
      await _answer(
        session,
        model,
        'Less sugar instead',
        'Yes.\n$_updateMarker',
      );
      final revised = session.messages.last.proposal!;
      session.updateContext(current.fields.title, 6, 0);
      build = await session.buildRequest(revised.make, proposal: revised);
      data = jsonDecode(build.body['input'][0]['text'] as String);
      expect(data['proposalTheCookChose']['scale'], 0.5);
      expect(data['conversation'][4]['scale'], 0.5);
      expect(data['conversation'][4].containsKey('step'), isFalse);
    },
  );

  test(
    'retry records its fresh scale and step in the cook turn and proposal',
    () async {
      final first = await _send(session, model, 'Use orange?');
      final cook = session.messages.first;
      first.call.events.addError(
        const SousChefFailure(SousChefErrorCause.offline),
      );
      await first.done;
      session.updateContext(current.fields.title, 1, 0);
      final ready = model.nextCall;
      final retrying = session.retry(cook.id);
      final call = await ready;
      session.updateContext(current.fields.title, 4, null);
      call.events.add(const SousChefDelta('Yes.\n$_newMarker'));
      call.events.add(const SousChefCompleted());
      await retrying;
      final chosen = session.messages.last.proposal!;
      final build = await session.buildRequest(chosen.make, proposal: chosen);
      final data = jsonDecode(build.body['input'][0]['text'] as String);
      expect(data['conversation'][0], {
        'role': 'cook',
        'text': 'Use orange?',
        'scale': 0.5,
        'step': 1,
      });
      expect(data['proposalTheCookChose']['scale'], 0.5);
      expect(_context(call), contains('Viewing 0.5×'));
      expect(_context(call), contains('Current step 1'));
    },
  );

  test(
    'partial reply keeps its original context when retried at another scale',
    () async {
      session.updateContext(current.fields.title, 4, 1);
      final first = await _send(session, model, 'Use orange?');
      final cook = session.messages.first;
      first.call.events.add(
        const SousChefDelta('For the double batch use zest.\n'),
      );
      first.call.events.addError(
        const SousChefFailure(SousChefErrorCause.offline),
      );
      await first.done;
      session.updateContext(current.fields.title, 2, 0);
      final ready = model.nextCall;
      final retrying = session.retry(cook.id);
      final call = await ready;
      expect(
        _context(call),
        contains('Viewing 1×\nEarlier messages in this chat were at 2×.'),
      );
      call.events.add(const SousChefDelta('Use less zest.\n$_newMarker'));
      call.events.add(const SousChefCompleted());
      await retrying;
      expect(session.messages.where((m) => m.role == SousChefRole.cook), [
        cook,
      ]);
      expect(cook.scaleHalfSteps, 4);
      final proposal = session.messages.last.proposal!;
      final build = await session.buildRequest(
        proposal.make,
        proposal: proposal,
      );
      final data = jsonDecode(build.body['input'][0]['text'] as String);
      expect(data['conversation'][0], {
        'role': 'cook',
        'text': 'Use orange?',
        'scale': 2,
        'step': 2,
      });
      expect(
        data['conversation'][1]['text'],
        'For the double batch use zest.\n',
      );
      expect(data['conversation'][2], {
        'role': 'cook',
        'text': 'Use orange?',
        'scale': 1,
        'step': 1,
      });
      expect(data['proposalTheCookChose']['scale'], 1);
    },
  );

  test('send after an older retry uses the latest sent scale and keeps its history', () async {
    final first = await _send(session, model, 'First question');
    final cook = session.messages.first;
    first.call.events.addError(
      const SousChefFailure(SousChefErrorCause.offline),
    );
    await first.done;
    session.updateContext(current.fields.title, 4, null);
    await _answer(session, model, 'Second question', 'Second answer.');
    session.updateContext(current.fields.title, 1, null);
    final ready = model.nextCall;
    final retrying = session.retry(cook.id);
    final call = await ready;
    call.events.add(const SousChefDelta('Retried answer.'));
    call.events.add(const SousChefCompleted());
    await retrying;
    await _answer(session, model, 'Next question', 'Next answer.');
    expect(_context(model.calls.last), isNot(contains('Earlier messages')));
    final build = await session.buildRequest(SousChefMake.update);
    final data = jsonDecode(build.body['input'][0]['text'] as String);
    final cooks = (data['conversation'] as List).where(
      (m) => m['role'] == 'cook',
    );
    expect(cooks.map((m) => m['scale']), [1, 2, 0.5, 0.5]);
    expect(cooks.map((m) => m['text']), [
      'First question',
      'Second question',
      'First question',
      'Next question',
    ]);
    expect(
      session.messages.where((m) => m.role == SousChefRole.cook),
      hasLength(3),
    );
  });

  test('build records the latest revised proposal and explicitly records no proposal', () async {
    await _answer(
      session,
      model,
      'Use orange?',
      'Use orange zest.\n$_newMarker',
    );
    await _answer(
      session,
      model,
      'Less sugar instead?',
      'Reduce the sugar.\n$_updateMarker',
    );
    await _answer(session, model, 'Which shelf?', 'Use the middle shelf.');
    final latest = session.messages
        .singleWhere((m) => m.proposal != null)
        .proposal;
    expect(latest!.make, SousChefMake.update);
    for (final make in SousChefMake.values) {
      final chosen = await session.buildRequest(make, proposal: latest);
      final data = jsonDecode(
        (chosen.body['input'] as List).single['text'] as String,
      );
      expect(data['choice'], make == SousChefMake.newRecipe ? 'new' : 'update');
      expect(data['proposalTheCookChose'], {
        'make': 'update',
        'changes': ['Reduce the sugar'],
        'scale': 1,
      });
      expect(chosen.proposal, same(latest));
    }
    session.clear();
    await _answer(
      session,
      model,
      'What does folding mean?',
      'Turn the mixture gently.',
    );
    final fromToolbar = await session.buildRequest(SousChefMake.newRecipe);
    final data = jsonDecode(
      (fromToolbar.body['input'] as List).single['text'] as String,
    );
    expect(
      data['proposalTheCookChose'],
      'None (built from the top-bar Make it a recipe icon).',
    );
    expect(fromToolbar.proposal, isNull);
  });

  test(
    'reopening a retained chat refreshes scale and step in its next request',
    () async {
      final repository = FakeRepository([current]);
      final store = RecipeStore(repository, preferences);
      await store.initialize();
      final sessions = SousChefSessions(
        store: store,
        model: model,
        prompts: Future.value(_prompts),
        exporter: (_) async => 'Original base recipe',
        scaleQuantities: (fields, scale) async {
          scales.add((fields, scale));
          return [scale == 4 ? '2/3 cup' : '1/6 cup'];
        },
      );
      try {
        final first = sessions.open(current, scaleHalfSteps: 4, stepIndex: 1);
        await _answer(first, model, 'First question', 'First answer.');
        final reopened = sessions.open(
          current,
          scaleHalfSteps: 1,
          stepIndex: 0,
        );
        expect(reopened, same(first));
        expect(reopened.messages, hasLength(2));
        expect(reopened.scaleHalfSteps, 1);
        expect(reopened.stepIndex, 0);
        await _answer(reopened, model, 'Next question', 'Next answer.');
        expect(_context(model.calls.last), contains('Viewing 0.5×'));
        expect(
          _context(model.calls.last),
          contains('Viewing 0.5×\nEarlier messages in this chat were at 2×.'),
        );
        expect(
          _context(model.calls.last),
          contains('Ingredients shown at 0.5×:\n- ⅙ cup cream [fresh]'),
        );
        expect(
          _context(model.calls.last),
          contains('Current step 1 of 2:\nMix'),
        );
        expect(_context(model.calls.last), isNot(contains('Viewing 2×')));
        final reading = sessions.open(current);
        await _answer(reading, model, 'Reading question', 'Reading answer.');
        expect(_context(model.calls.last), contains('Viewing 1×'));
        expect(
          _context(model.calls.last),
          contains('Viewing 1×\nEarlier messages in this chat were at 0.5×.'),
        );
        expect(_context(model.calls.last), isNot(contains('Current step')));
        expect(
          _context(model.calls.last),
          isNot(contains('Ingredients shown at')),
        );
        expect(scales, [(current.fields, 4), (current.fields, 1)]);
        final build = await reading.buildRequest(SousChefMake.update);
        final data = jsonDecode(build.body['input'][0]['text'] as String);
        expect(
          (data['conversation'] as List).where((m) => m['role'] == 'cook'),
          [
            {'role': 'cook', 'text': 'First question', 'scale': 2, 'step': 2},
            {'role': 'cook', 'text': 'Next question', 'scale': 0.5, 'step': 1},
            {'role': 'cook', 'text': 'Reading question', 'scale': 1},
          ],
        );
      } finally {
        sessions.dispose();
        store.dispose();
      }
    },
  );

  test(
    'disposal while build prompts load cannot return a usable request',
    () async {
      session.dispose();
      final loading = Completer<SousChefPrompts>();
      final read = Completer<void>();
      session = SousChefSession(
        recipeId: current.id,
        recipeTitle: current.fields.title,
        preferences: preferences,
        model: model,
        prompts: loading.future,
        readRecipe: () async {
          read.complete();
          return current;
        },
        exporter: (_) async => 'Synthetic text',
      );
      final building = session.buildRequest(SousChefMake.newRecipe);
      final rejected = expectLater(building, throwsStateError);
      await read.future;
      await Future<void>.delayed(Duration.zero);
      session.dispose();
      loading.complete(_prompts);
      await rejected;
      session = SousChefSession(
        recipeId: current.id,
        recipeTitle: current.fields.title,
        preferences: preferences,
        model: model,
        prompts: Future.value(_prompts),
        readRecipe: () async => current,
        exporter: (_) async => 'Synthetic text',
      );
    },
  );

  test('recipe registry retains one session per ID and disposes deleted recipe chats', () async {
    final repository = FakeRepository([
      current,
      recipe('synthetic-other', title: 'Soup'),
    ]);
    final store = RecipeStore(repository, preferences);
    await store.initialize();
    final sessions = SousChefSessions(
      store: store,
      model: model,
      prompts: Future.value(_prompts),
      exporter: (_) async => 'Synthetic recipe text',
    );
    try {
      final first = sessions.open(current, scaleHalfSteps: 4, stepIndex: 1);
      first.setComposerText('Retained draft');
      first.addPhoto(_photo(1));
      final reopened = sessions.open(current);
      expect(reopened, same(first));
      expect(reopened.composerText, 'Retained draft');
      expect(reopened.pendingPhotos, hasLength(1));
      expect(reopened.scaleHalfSteps, 2);
      expect(reopened.stepIndex, isNull);
      final other = sessions.open(repository.recipes['synthetic-other']!);
      expect(other, isNot(same(first)));
      expect(other.messages, isEmpty);
      expect(sessions.hasChat(current.id), isTrue);
      repository.recipes.remove(current.id);
      repository.generation++;
      await store.refresh();
      expect(sessions.hasChat(current.id), isFalse);
      expect(sessions.hasChat('synthetic-other'), isTrue);
      expect(first.pendingPhotos, isEmpty);
      await first.send();
      expect(model.calls, isEmpty);
    } finally {
      sessions.dispose();
      store.dispose();
    }
  });
}
