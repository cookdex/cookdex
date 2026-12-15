import 'dart:async';
import 'dart:convert';

import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;

class SousChefChatScript {
  const SousChefChatScript({
    required this.chunks,
    this.thinkingDelay = const Duration(milliseconds: 650),
    this.chunkDelay = const Duration(milliseconds: 100),
    this.cutoff = false,
    this.error,
    this.providerSteps = const [],
  });
  final List<String> chunks;
  final Duration thinkingDelay, chunkDelay;
  final bool cutoff;
  final SousChefErrorCause? error;
  final List<Map<String, dynamic>> providerSteps;
}

class SousChefBuildScript {
  const SousChefBuildScript({
    this.output,
    this.error = false,
    this.invalid = false,
    this.delay = const Duration(milliseconds: 1000),
  });
  final Map<String, dynamic> Function(SousChefBuildRequest)? output;
  final bool error, invalid;
  final Duration delay;
}

/// Test-only scripted model; never imported by application code.
/// Explicit scripts cover timing, malformed markers, all errors and build paths.
class ScriptedSousChefModel implements SousChefModel {
  ScriptedSousChefModel({
    List<SousChefChatScript> chats = const [],
    List<SousChefBuildScript> builds = const [],
    this.recordRequests = false,
  }) : _chats = List.of(chats),
       _builds = List.of(builds);
  final List<SousChefChatScript> _chats;
  final List<SousChefBuildScript> _builds;
  final bool recordRequests;
  final chatRequests = <SousChefChatRequest>[];
  final buildRequests = <SousChefBuildRequest>[];

  Future<void> _pause(Duration duration, SousChefCancel cancellation) async {
    final done = Completer<void>();
    final timer = Timer(duration, () {
      if (!done.isCompleted) done.complete();
    });
    cancellation.onCancel(() {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    });
    await done.future;
  }

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) async* {
    if (recordRequests) chatRequests.add(request);
    final script = _chats.isNotEmpty
        ? _chats.removeAt(0)
        : _defaultChat(request);
    await _pause(script.thinkingDelay, cancellation);
    if (cancellation.cancelled) return;
    for (final chunk in script.chunks) {
      await _pause(script.chunkDelay, cancellation);
      if (cancellation.cancelled) return;
      yield SousChefDelta(chunk);
    }
    if (script.error case final error?) throw SousChefFailure(error);
    if (script.cutoff) {
      yield const SousChefCutoff();
    } else {
      yield SousChefCompleted(providerSteps: script.providerSteps);
    }
  }

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) async {
    if (recordRequests) buildRequests.add(request);
    final script = _builds.isNotEmpty
        ? _builds.removeAt(0)
        : const SousChefBuildScript();
    await _pause(script.delay, cancellation);
    if (cancellation.cancelled) throw StateError('Cancelled');
    if (script.error) throw const SousChefFailure(SousChefErrorCause.other);
    if (script.invalid) return {'recipe': {}, 'summary': ''};
    return script.output?.call(request) ?? defaultBuild(request);
  }

  SousChefChatScript _defaultChat(SousChefChatRequest request) {
    final input = request.body['input'] as List;
    final last = (input.last as Map)['content'] as List;
    final question = last
        .whereType<Map>()
        .where((p) => p['type'] == 'text')
        .map((p) => p['text'])
        .join(' ')
        .toLowerCase();
    if (last.any((p) => p is Map && p['type'] == 'image')) {
      return const SousChefChatScript(
        chunks: [
          'A photo can help with texture, but it cannot confirm doneness or safety.\n',
          'What is the thermometer reading, and how long has it been cooking?\n',
        ],
      );
    }
    if (question.contains('ahead') || question.contains('explain')) {
      return const SousChefChatScript(
        chunks: [
          'Yes—prepare the ingredients first, then follow this recipe’s steps.\n',
          'Tell me which step you want to plan around.\n',
        ],
      );
    }
    final update =
        question.contains('every') ||
        question.contains('less') ||
        question.contains('fix');
    final title = request.recipe.fields.title;
    final proposal = <String, dynamic>{
      'make': update ? 'update' : 'new',
      if (!update)
        'title': question.contains('pumpkin')
            ? 'Pumpkin $title'
            : '$title variation',
      'changes': update
          ? ['Reduce the milk for the texture you want.']
          : [
              'Add **¾ cup** pumpkin purée.',
              'Reduce the milk to balance the added moisture.',
            ],
    };
    return SousChefChatScript(
      chunks: [
        update
            ? 'Use less milk for a firmer dough.\n'
            : 'Yes—add **¾ cup pumpkin purée** with the eggs.\n',
        '\n',
        '- Reduce the milk to balance the moisture.\n',
        '- Let the dough rise until visibly puffy; the timing may change.\n',
        '- Check during baking and allow more time if the center needs it.\n',
        '[[cookdex ${jsonEncode(proposal)}]]',
      ],
    );
  }

  static Map<String, dynamic> defaultBuild(SousChefBuildRequest request) {
    final original = request.original.fields;
    final recipe = sousChefWrittenRecipe(original);
    final ingredients = recipe['ingredients'] as List;
    final milk = original.ingredients.indexWhere(
      (i) => i.name.toLowerCase().contains('milk'),
    );
    final amount = milk < 0 ? null : original.ingredients[milk].amount;
    if (amount case core.Amount_Rational(
      :final numerator,
      :final denominator,
    )) {
      final divisor = numerator.gcd(denominator * 2);
      (ingredients[milk] as Map)['amount'] =
          '${numerator ~/ divisor}/${denominator * 2 ~/ divisor}';
    }
    if (request.make == SousChefMake.newRecipe) {
      recipe['title'] =
          request.proposal?.suggestedTitle ?? '${original.title} variation';
      ingredients.add({
        'amount': '3/4',
        'unit': 'cup',
        'name': 'pumpkin purée',
        'prepNote': '',
        'section': original.ingredients.lastOrNull?.section ?? '',
        'optional': false,
      });
      final steps = recipe['steps'] as List;
      if (steps.isNotEmpty) {
        steps[0] =
            '${steps[0]} Add the pumpkin purée with the wet ingredients.';
      }
    }
    return {
      'recipe': recipe,
      'summary': request.make == SousChefMake.newRecipe
          ? '¾ cup pumpkin purée added${milk >= 0 ? '; milk reduced' : ''}'
          : milk >= 0
          ? 'milk reduced for a firmer dough'
          : 'recipe reviewed',
    };
  }
}
