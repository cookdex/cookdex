import 'dart:convert';
import 'dart:typed_data';

import 'package:cookdex/sous_chef_preferences.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show recipe;

const _prompts = SousChefPrompts(
  chat: 'Chat rules exactly.\n',
  build: 'Build rules exactly.\n',
);
const _marker =
    '[[cookdex {"make":"new","title":"Orange rolls","changes":["Use orange zest"]}]]';

SousChefPhoto _photo(int number) => SousChefPhoto(
  id: 'synthetic-photo-$number',
  bytes: Uint8List.fromList([number, 90, 12]),
  mimeType: number.isEven ? 'image/png' : 'image/jpeg',
);

void main() {
  test('marker is hidden across every chunk boundary and parsed only on completion', () {
    const answer = 'Use orange zest instead.\n$_marker\n\n';
    for (var split = 0; split <= answer.length; split++) {
      final buffer = SousChefReplyBuffer()..add(answer.substring(0, split));
      expect(
        buffer.visible,
        isNot(contains('[[cookdex')),
        reason: 'split $split',
      );
      buffer.add(answer.substring(split));
      expect(
        buffer.visible,
        'Use orange zest instead.',
        reason: 'split $split',
      );
      final result = buffer.finish(completed: true);
      expect(result.text, 'Use orange zest instead.');
      expect(result.proposal!.make, SousChefMake.newRecipe);
      expect(result.proposal!.suggestedTitle, 'Orange rolls');
      expect(result.proposal!.changes, ['Use orange zest']);
    }
    final buffer = SousChefReplyBuffer();
    for (final rune in answer.runes) {
      buffer.add(String.fromCharCode(rune));
      expect(buffer.visible, isNot(contains('[[cookdex')));
    }
    expect(buffer.finish(completed: true).proposal, isNotNull);
  });

  test(
    'Stop strips every unfinished marker prefix and never creates an action',
    () {
      for (var end = 2; end <= _marker.length; end++) {
        final buffer = SousChefReplyBuffer()
          ..add('Use orange zest instead.\n${_marker.substring(0, end)}');
        final result = buffer.finish(completed: false);
        expect(
          result.text,
          'Use orange zest instead.',
          reason: 'marker prefix $end',
        );
        expect(result.proposal, isNull);
      }
    },
  );

  test('missing and malformed markers do not produce proposals', () {
    final invalid = <String>[
      '[[cookdex not-json]]',
      '[[cookdex []]]',
      '[[cookdex {"make":"other","changes":["A"]}]]',
      '[[cookdex {"make":"update","title":"Wrong title","changes":["A"]}]]',
      '[[cookdex {"make":"new","title":3,"changes":["A"]}]]',
      '[[cookdex {"make":"new","title":" ","changes":["A"]}]]',
      '[[cookdex {"make":"update","changes":"A"}]]',
      '[[cookdex {"make":"update","changes":[3]}]]',
      '[[cookdex {"make":"update","changes":[" "]}]]',
      '[[cookdex {"make":"update","changes":["A"],"extra":true}]]',
      '[[cookdex ${jsonEncode({'make': 'update', 'changes': List.filled(9, 'A')})}]]',
      '[[cookdex ${jsonEncode({
        'make': 'update',
        'changes': ['A\nB'],
      })}]]',
    ];
    for (final marker in invalid) {
      final result = (SousChefReplyBuffer()..add('Readable reply.\n$marker'))
          .finish(completed: true);
      expect(result.proposal, isNull, reason: marker);
      expect(result.text, 'Readable reply.', reason: marker);
    }
    const plain = 'Use orange zest.\nA little goes a long way.\n';
    final missing = (SousChefReplyBuffer()..add(plain)).finish(completed: true);
    expect(missing.text, plain);
    expect(missing.proposal, isNull);
    final notFinal = (SousChefReplyBuffer()..add('$_marker\nMore prose.'))
        .finish(completed: true);
    expect(notFinal.proposal, isNull);
    expect(notFinal.text, 'More prose.');
  });

  test(
    'misplaced and malformed marker lines never leak across chunk boundaries',
    () {
      const cases = <String, String>{
        '$_marker\nMiddle.\nAfter.': 'Middle.\nAfter.',
        'Before.\n$_marker\nAfter.': 'Before.\nAfter.',
        'Before.\n[[cookdex invalid\nMiddle.\n$_marker\nAfter.\n':
            'Before.\nMiddle.\nAfter.\n',
        'Before.\r\n$_marker\r\nMiddle.\r\n[[cookdex invalid\r\nAfter.\r\n':
            'Before.\r\nMiddle.\r\nAfter.\r\n',
        '[[cookdex truncated\n$_marker\nAfter.': 'After.',
        'Before.\n$_marker\n\nAfter.': 'Before.\n\nAfter.',
      };
      for (final entry in cases.entries) {
        for (var split = 0; split <= entry.key.length; split++) {
          final buffer = SousChefReplyBuffer()
            ..add(entry.key.substring(0, split));
          expect(buffer.visible, isNot(contains('[[cookdex')));
          buffer.add(entry.key.substring(split));
          expect(buffer.visible, isNot(contains('[[cookdex')));
          expect(buffer.raw, entry.key);
          for (final completed in [false, true]) {
            final result = buffer.finish(completed: completed);
            expect(result.text, entry.value, reason: 'split $split');
            expect(result.proposal, isNull, reason: 'split $split');
          }
        }
        final buffer = SousChefReplyBuffer();
        for (final rune in entry.key.runes) {
          buffer.add(String.fromCharCode(rune));
          expect(buffer.visible, isNot(contains('[[cookdex')));
        }
        expect(buffer.finish(completed: true).text, entry.value);
      }
    },
  );

  test(
    'hiding a final malformed marker never promotes an earlier valid one',
    () {
      for (final ending in ['[[cookdex invalid', '[[cookdex-invalid]]']) {
        final answer = 'Before.\r\n$_marker\r\n$ending\r\n\r\n';
        final buffer = SousChefReplyBuffer()..add(answer);
        expect(buffer.visible, 'Before.');
        final result = buffer.finish(completed: true);
        expect(result.text, 'Before.');
        expect(result.proposal, isNull);
        expect(buffer.raw, answer);
      }
    },
  );

  test(
    'only the original final marker creates a proposal after hidden lines',
    () {
      const update =
          '[[cookdex {"make":"update","changes":["Use less zest"]}]]';
      const answer = '$_marker\r\nReadable reply.\r\n$update\r\n\r\n';
      final buffer = SousChefReplyBuffer()..add(answer);
      expect(buffer.visible, 'Readable reply.');
      final result = buffer.finish(completed: true);
      expect(result.text, 'Readable reply.');
      expect(result.proposal!.make, SousChefMake.update);
      expect(result.proposal!.changes, ['Use less zest']);
      expect(buffer.finish(completed: false).proposal, isNull);
      expect(buffer.raw, answer);
    },
  );

  test('only exact line-start marker prefixes are hidden', () {
    for (final line in [
      'Inline $_marker',
      ' $_marker',
      '\t$_marker',
      '[[Cookdex not a marker]]',
      '[[cooker not a marker]]',
    ]) {
      final buffer = SousChefReplyBuffer()..add('$line\r\nNext line.\r\n');
      expect(buffer.visible, line);
      final result = buffer.finish(completed: true);
      expect(result.text, '$line\r\nNext line.\r\n');
      expect(result.proposal, isNull);
    }
  });

  test(
    'Stop still strips a partial final prefix after earlier hidden markers',
    () {
      for (var end = 2; end < '[[cookdex'.length; end++) {
        final prefix = _marker.substring(0, end);
        final buffer = SousChefReplyBuffer()
          ..add('Before.\r\n$_marker\r\n$prefix');
        expect(buffer.visible, 'Before.');
        final stopped = buffer.finish(completed: false);
        expect(stopped.text, 'Before.');
        expect(stopped.proposal, isNull);
        final completed = buffer.finish(completed: true);
        expect(completed.text, 'Before.\r\n$prefix');
        expect(completed.proposal, isNull);
      }
    },
  );

  test(
    'update proposal needs no title and accepts eight changes with CRLF',
    () {
      final changes = List.generate(8, (index) => 'Change ${index + 1}');
      final marker =
          '[[cookdex ${jsonEncode({'make': 'update', 'changes': changes})}]]';
      final buffer = SousChefReplyBuffer()
        ..add('A revised recipe.\r\n$marker\r\n');
      expect(buffer.visible, 'A revised recipe.');
      final result = buffer.finish(completed: true);
      expect(result.text, 'A revised recipe.');
      expect(result.proposal!.suggestedTitle, isNull);
      expect(result.proposal!.changes, changes);
      expect(result.proposal!.label('Cinnamon rolls'), 'Update Cinnamon rolls');
    },
  );

  test(
    'photo bytes are detached and cannot be edited through the session photo',
    () {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final photo = SousChefPhoto(id: 'synthetic', bytes: bytes);
      bytes[0] = 9;
      expect(photo.bytes, [1, 2, 3]);
      expect(() => photo.bytes[0] = 7, throwsUnsupportedError);
    },
  );

  test('chat sends exact context and whole conversation with only the latest four photos', () {
    final opaque = <Map<String, dynamic>>[
      {
        'type': 'thought',
        'signature': 'synthetic-opaque-signature',
        'summary': <Object>[],
      },
      {
        'type': 'model_output',
        'content': [
          {'type': 'text', 'text': 'Earlier reply.\n$_marker'},
        ],
      },
    ];
    final messages = [
      SousChefMessage(
        id: '1',
        role: SousChefRole.cook,
        text: 'First question',
        photos: [_photo(1), _photo(2)],
      ),
      SousChefMessage(
        id: '2',
        role: SousChefRole.chef,
        text: 'Earlier reply.',
        providerSteps: opaque,
      ),
      SousChefMessage(
        id: '3',
        role: SousChefRole.cook,
        text: 'Second question',
        photos: [_photo(3), _photo(4)],
      ),
      SousChefMessage(
        id: '4',
        role: SousChefRole.chef,
        text: 'An unfinished answer',
        stopped: true,
      ),
      SousChefMessage(
        id: '5',
        role: SousChefRole.cook,
        text: 'Third question',
        photos: [_photo(5), _photo(6)],
      ),
    ];
    const recipeText =
        'Recipe Book Text v1\nServings: 4\nSection: Nutrition: exact synthetic nutrition\n';
    final body = sousChefChatBody(
      prompts: _prompts,
      preferences: const SousChefPreferences(
        chatModel: 'synthetic-chat',
        chatThinking: 'medium',
        kitchenNotes: '  A small oven.\nNo microwave.  ',
      ),
      recipeText: recipeText,
      scaleHalfSteps: 4,
      stepIndex: 2,
      recipeSteps: const [
        'Mix the dough.',
        'Let it rise.',
        'Bake for 25 minutes, rotating the tin halfway through.',
        'Cool before frosting.',
      ],
      scaledIngredients: 'Dough\n- 1½ cups whole milk, At room temperature',
      messages: messages,
    );
    expect(body['model'], 'synthetic-chat');
    expect(body['store'], isFalse);
    expect(body['stream'], isTrue);
    expect(body['system_instruction'], _prompts.chat);
    expect(body['generation_config'], {
      'thinking_level': 'medium',
      'thinking_summaries': 'none',
    });
    expect(body.containsKey('previous_interaction_id'), isFalse);
    expect(body.containsKey('background'), isFalse);
    final input = body['input'] as List;
    final context = input.first['content'][0]['text'] as String;
    expect(
      context,
      'Original recipe (1×):\n$recipeText\n\n'
      'Recipe nutrition is per serving and unchanged by scale.\n\n'
      'Viewing 2×\nEarlier messages in this chat were at 1×.\n\n'
      'Ingredients shown at 2×:\nDough\n- 1½ cups whole milk, At room temperature\n\n'
      'Current step 3 of 4:\nBake for 25 minutes, rotating the tin halfway through.\n\n'
      'Kitchen notes:\n  A small oven.\nNo microwave.  ',
    );
    expect(input[1], {
      'type': 'user_input',
      'content': [
        {'type': 'text', 'text': 'First question'},
      ],
    });
    expect(input[2], opaque[0]);
    expect(input[3], opaque[1]);
    final images = [
      for (final step in input)
        for (final part in (step['content'] as List?) ?? const [])
          if (part['type'] == 'image') part,
    ];
    expect(images, [
      for (var i = 3; i <= 6; i++)
        {
          'type': 'image',
          'mime_type': _photo(i).mimeType,
          'data': base64Encode(_photo(i).bytes),
        },
    ]);
    expect(input[5]['content'][0]['text'], 'An unfinished answer');
    (input[2] as Map)['signature'] = 'changed by transport';
    input[3]['content'][0]['text'] = 'changed by transport';
    expect(opaque[0]['signature'], 'synthetic-opaque-signature');
    expect(opaque[1]['content'][0]['text'], 'Earlier reply.\n$_marker');
  });

  test('an expired photo-only turn gets request-only text instead of empty content', () {
    final original = SousChefMessage(
      id: 'old-photo-only',
      role: SousChefRole.cook,
      photos: [_photo(1)],
    );
    final messages = [
      original,
      SousChefMessage(
        id: 'earlier-answer',
        role: SousChefRole.chef,
        text: 'Earlier photo advice.',
      ),
      SousChefMessage(
        id: 'later-photos',
        role: SousChefRole.cook,
        photos: [_photo(2), _photo(3)],
      ),
      SousChefMessage(
        id: 'latest-photos',
        role: SousChefRole.cook,
        photos: [_photo(4), _photo(5)],
      ),
    ];
    final body = sousChefChatBody(
      prompts: _prompts,
      preferences: const SousChefPreferences(),
      recipeText: 'Exact recipe',
      scaleHalfSteps: 2,
      stepIndex: null,
      recipeSteps: const ['Mix', 'Bake'],
      messages: messages,
    );
    final input = body['input'] as List;
    expect(input, hasLength(5));
    expect(input[1], {
      'type': 'user_input',
      'content': [
        {'type': 'text', 'text': '[Earlier photos are no longer attached.]'},
      ],
    });
    for (final turn in input) {
      expect(turn['content'], isNotEmpty);
    }
    final images = [
      for (final turn in input)
        for (final part in turn['content'] as List)
          if (part['type'] == 'image') part['data'],
    ];
    expect(images, [
      for (final number in [2, 3, 4, 5]) base64Encode(_photo(number).bytes),
    ]);
    expect(input[2]['content'], [
      {'type': 'text', 'text': 'Earlier photo advice.'},
    ]);
    expect(original.text, isEmpty);
    expect(original.photos.single.bytes, _photo(1).bytes);
    expect(
      messages
          .where((message) => message.role == SousChefRole.cook)
          .every((message) => message.text.isEmpty),
      isTrue,
    );
  });

  test(
    'blank kitchen notes are omitted and reading context has no current step',
    () {
      for (final notes in ['', '  \n ']) {
        final body = sousChefChatBody(
          prompts: _prompts,
          preferences: SousChefPreferences(kitchenNotes: notes),
          recipeText: 'Exact recipe',
          scaleHalfSteps: 2,
          stepIndex: null,
          recipeSteps: const ['Mix', 'Bake'],
          scaledIngredients: 'Must not duplicate base ingredients',
          messages: [
            SousChefMessage(id: '1', role: SousChefRole.cook, text: 'Question'),
          ],
        );
        final context =
            (body['input'] as List).first['content'][0]['text'] as String;
        expect(
          context,
          'Original recipe (1×):\nExact recipe\n\n'
          'Recipe nutrition is per serving and unchanged by scale.\n\n'
          'Viewing 1×',
        );
      }
    },
  );

  test('out-of-range Cook steps never expose a misleading step number', () {
    for (final step in [-1, 2]) {
      final body = sousChefChatBody(
        prompts: _prompts,
        preferences: const SousChefPreferences(),
        recipeText: 'Exact recipe',
        scaleHalfSteps: 1,
        stepIndex: step,
        recipeSteps: const ['Mix', 'Bake'],
        scaledIngredients: '½ cup milk',
        messages: const [],
      );
      final context =
          (body['input'] as List).first['content'][0]['text'] as String;
      expect(context, contains('Viewing 0.5×'));
      expect(context, contains('Ingredients shown at 0.5×:\n½ cup milk'));
      expect(context, isNot(contains('Current step')));
    }
  });

  test(
    'scaled context uses supplied display quantities, sections and notes',
    () {
      final fields = recipe('synthetic-scaled').fields;
      fields.ingredients
        ..clear()
        ..addAll(const [
          core.Ingredient(
            amount: core.Amount.rational(numerator: 33, denominator: 100),
            unit: 'cup',
            name: 'cream',
            prepNote: 'At room temperature',
            optional: false,
            section: 'Dough',
          ),
          core.Ingredient(
            amount: core.Amount.toTaste(),
            unit: '',
            name: 'salt',
            prepNote: '',
            optional: false,
            section: 'Dough',
          ),
          core.Ingredient(
            amount: core.Amount.unspecified(),
            unit: '',
            name: 'orange zest',
            prepNote: 'Finely\ngrated',
            optional: true,
            section: 'Topping',
          ),
        ]);
      expect(
        sousChefScaledIngredients(fields, ['1 1/2 cups', 'to taste', '']),
        'Dough\n- 1½ cups cream, At room temperature\n- salt, to taste\n'
        'Topping\n- orange zest (optional), Finely grated',
      );
      expect(
        () => sousChefScaledIngredients(fields, ['1 1/2 cups']),
        throwsFormatException,
      );
    },
  );

  test('build is a separate text-only request retaining base yield and precise quantities', () {
    final original = <String, dynamic>{
      'title': 'Cinnamon rolls',
      'servings': '4',
      'tags': ['Baking'],
      'ingredients': [
        {'amount': '33/100', 'unit': 'cup', 'name': 'cream'},
      ],
    };
    final messages = [
      SousChefMessage(
        id: '1',
        role: SousChefRole.cook,
        text: 'Use orange zest',
        photos: [_photo(1)],
      ),
      SousChefMessage(
        id: '2',
        role: SousChefRole.chef,
        text: 'Use a little zest.',
        providerSteps: [
          {'type': 'thought', 'signature': 'must-not-enter-build'},
        ],
      ),
      SousChefMessage(
        id: '3',
        role: SousChefRole.chef,
        text: 'Unfinished suggestion',
        stopped: true,
      ),
    ];
    for (final make in SousChefMake.values) {
      final body = sousChefBuildBody(
        prompts: _prompts,
        preferences: const SousChefPreferences(
          buildModel: 'synthetic-build',
          buildThinking: 'low',
          kitchenNotes: 'Small oven.',
        ),
        originalRecipe: original,
        make: make,
        messages: messages,
      );
      expect(body['model'], 'synthetic-build');
      expect(body['store'], isFalse);
      expect(body['stream'], isFalse);
      expect(body['system_instruction'], _prompts.build);
      final input = body['input'] as List;
      expect(input, hasLength(1));
      expect(input.single['type'], 'text');
      final data = jsonDecode(input.single['text'] as String);
      expect(data['originalRecipe'], original);
      expect(data['choice'], make == SousChefMake.newRecipe ? 'new' : 'update');
      expect(
        data['proposalTheCookChose'],
        'None (built from the top-bar Make it a recipe icon).',
      );
      expect(data.containsKey('kitchenNotes'), isFalse);
      expect(data['conversation'], [
        {'role': 'cook', 'text': 'Use orange zest', 'scale': 1},
        {'role': 'chef', 'text': 'Use a little zest.'},
        {'role': 'chef', 'text': 'Unfinished suggestion', 'stopped': true},
      ]);
      expect(jsonEncode(body), isNot(contains('must-not-enter-build')));
      expect(jsonEncode(body), isNot(contains(base64Encode(_photo(1).bytes))));
      expect(body['response_format']['mime_type'], 'application/json');
      expect(body['response_format']['schema']['required'], [
        'recipe',
        'summary',
      ]);
      expect(
        body['response_format']['schema']['properties'].keys,
        unorderedEquals(['recipe', 'summary']),
      );
      expect(
        body['response_format']['schema']['properties']['recipe']['properties']['ingredients']['items']['required'],
        containsAll([
          'amount',
          'unit',
          'name',
          'prepNote',
          'section',
          'optional',
        ]),
      );
      final ingredient =
          body['response_format']['schema']['properties']['recipe']['properties']['ingredients']['items']['properties'];
      expect(
        ingredient['amount']['description'],
        'Preserve ingredient quantities exactly as written, including ranges and decimal/fraction spelling: 4 -5 stays 4 -5, 0.33 stays 0.33, 0.3 stays 0.3, and 33/100 stays 33/100. Do not round, snap, convert decimals into fractions or convert quantities between units; cookdex parses them locally. Use to taste or blank where written.',
      );
      expect(
        ingredient['unit']['description'],
        'For sized containers (can, jar, bottle, box, bag, package), put the count in amount and the package size in parentheses before the container in unit: 2 (14 oz) cans diced tomatoes => amount 2, unit (14 oz) cans, name diced tomatoes; 1 (16 oz) jar salsa => amount 1, unit (16 oz) jar, name salsa. Normalize other units to tbsp, tsp, cup, oz, lb, g, kg, ml, l, pinch, clove, can, jar, bottle, box, bag, package. T, TB, Tbs, Tbsp and tablespoon(s) mean tbsp; t, tsp and teaspoon(s) mean tsp. Ignore trailing periods in unit abbreviations. Countable items such as 2 eggs have amount 2, name eggs and an empty unit, not egg, each or piece.',
      );
    }
  });

  test(
    'build keeps the chosen proposal separate from the new or update action',
    () {
      for (final proposal in const [
        SousChefProposal(
          make: SousChefMake.newRecipe,
          suggestedTitle: 'Orange rolls',
          changes: ['Add **1 tsp** orange zest', 'Fold it into the filling'],
        ),
        SousChefProposal(
          make: SousChefMake.update,
          changes: ['Use **½ cup** milk only if the dough is dry'],
        ),
      ]) {
        for (final make in SousChefMake.values) {
          final body = sousChefBuildBody(
            prompts: _prompts,
            preferences: const SousChefPreferences(),
            originalRecipe: {'title': 'Original rolls'},
            make: make,
            proposal: proposal,
            messages: const [],
          );
          final data = jsonDecode(
            (body['input'] as List).single['text'] as String,
          );
          expect(
            data['choice'],
            make == SousChefMake.newRecipe ? 'new' : 'update',
          );
          expect(data['proposalTheCookChose'], {
            'make': proposal.make == SousChefMake.newRecipe ? 'new' : 'update',
            if (proposal.suggestedTitle != null)
              'title': proposal.suggestedTitle,
            'changes': proposal.changes,
            'scale': 1,
          });
        }
      }
    },
  );

  test('written amounts preserve exact fractions and ranges without display rounding', () {
    expect(
      sousChefAmount(
        const core.Amount.rational(numerator: 33, denominator: 100),
      ),
      '33/100',
    );
    expect(
      sousChefAmount(const core.Amount.rational(numerator: 4, denominator: 1)),
      '4',
    );
    expect(
      sousChefAmount(
        const core.Amount.range(
          lowerNumerator: 1,
          lowerDenominator: 3,
          upperNumerator: 2,
          upperDenominator: 1,
        ),
      ),
      '1/3–2',
    );
    expect(sousChefAmount(const core.Amount.toTaste()), 'to taste');
    expect(sousChefAmount(const core.Amount.unspecified()), '');
  });
}
