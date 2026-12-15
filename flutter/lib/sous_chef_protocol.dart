import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'fraction_display.dart';
import 'sous_chef_preferences.dart';
import 'src/rust/api.dart' as core;

enum SousChefMake { newRecipe, update }

enum SousChefRole { cook, chef }

class SousChefPrompts {
  const SousChefPrompts({required this.chat, required this.build});
  final String chat, build;
  static Future<SousChefPrompts> load({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    return SousChefPrompts(
      chat: await assets.loadString('assets/sous_chef/chat-rules.txt'),
      build: await assets.loadString('assets/sous_chef/build-instructions.txt'),
    );
  }
}

class SousChefPhoto {
  SousChefPhoto({
    required this.id,
    required Uint8List bytes,
    this.mimeType = 'image/jpeg',
  }) : bytes = Uint8List.fromList(bytes).asUnmodifiableView();
  final String id, mimeType;
  final Uint8List bytes;
}

class SousChefProposal {
  const SousChefProposal({
    required this.make,
    this.suggestedTitle,
    required this.changes,
    this.scaleHalfSteps = 2,
  });
  final SousChefMake make;
  final String? suggestedTitle;
  final List<String> changes;
  // App-owned context, never read from the model's marker JSON.
  final int scaleHalfSteps;
  String label(String originalTitle) => make == SousChefMake.newRecipe
      ? 'Make it a recipe'
      : 'Update $originalTitle';

  static SousChefProposal? parse(String line) {
    if (!line.startsWith('[[cookdex ') || !line.endsWith(']]')) return null;
    try {
      final value = jsonDecode(line.substring(10, line.length - 2));
      if (value is! Map<String, dynamic> ||
          value.keys.any(
            (k) => !const {'make', 'title', 'changes'}.contains(k),
          ) ||
          !const {'new', 'update'}.contains(value['make']) ||
          value['changes'] is! List) {
        return null;
      }
      final changes = value['changes'] as List;
      if (changes.length > 8 ||
          changes.isEmpty ||
          changes.any(
            (c) => c is! String || c.trim().isEmpty || c.contains('\n'),
          )) {
        return null;
      }
      final title = value['title'];
      if (value['make'] == 'update' && value.containsKey('title')) return null;
      if (value.containsKey('title') &&
          (title is! String || title.trim().isEmpty || title.contains('\n'))) {
        return null;
      }
      return SousChefProposal(
        make: value['make'] == 'new'
            ? SousChefMake.newRecipe
            : SousChefMake.update,
        suggestedTitle: title as String?,
        changes: List<String>.unmodifiable(changes.cast<String>()),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Holds the last nonempty line and its trailing line breaks until completion.
/// Marker lines stay hidden wherever they occur, including after Stop.
class SousChefReplyBuffer {
  String raw = '';
  void add(String chunk) {
    raw += chunk;
  }

  String get visible {
    final text = raw.replaceFirst(RegExp(r'[\r\n]+$'), '');
    final split = text.lastIndexOf('\n');
    return split < 0
        ? ''
        : _withoutMarkerLines(text.substring(0, split))
              .replaceFirst(RegExp(r'\r$'), '');
  }

  String _withoutMarkerLines(String text) => text
      .split('\n')
      .where((line) => !line.startsWith('[[cookdex'))
      .join('\n');

  ({String text, SousChefProposal? proposal}) finish({
    required bool completed,
  }) {
    final text = raw.replaceFirst(RegExp(r'[\r\n]+$'), '');
    final split = text.lastIndexOf('\n');
    final last = text.substring(split + 1).replaceFirst(RegExp(r'\r$'), '');
    final marker =
        last.startsWith('[[cookdex') ||
        (!completed && last.length >= 2 && '[[cookdex '.startsWith(last));
    return (
      text: marker
          ? (split < 0
                ? ''
                : _withoutMarkerLines(text.substring(0, split)).trimRight())
          : _withoutMarkerLines(raw),
      proposal: completed && marker ? SousChefProposal.parse(last) : null,
    );
  }
}

class SousChefMessage {
  SousChefMessage({
    required this.id,
    required this.role,
    this.text = '',
    this.photos = const [],
    this.stopped = false,
    this.error,
    this.proposal,
    this.streaming = false,
    this.providerSteps = const [],
    this.scaleHalfSteps = 2,
    this.stepIndex,
  });
  final String id;
  final SousChefRole role;
  String text;
  final List<SousChefPhoto> photos;
  bool stopped, streaming;
  String? error;
  SousChefProposal? proposal;
  // Exact opaque model steps, including thought signatures. Memory only.
  List<Map<String, dynamic>> providerSteps;
  // Context at send time, retained only for this in-memory conversation.
  final int scaleHalfSteps;
  final int? stepIndex;
  Map<String, dynamic> get textTurn => {
    'role': role == SousChefRole.cook ? 'cook' : 'chef',
    'text': text,
    if (role == SousChefRole.cook) ...{
      'scale': scaleHalfSteps / 2,
      if (stepIndex != null) 'step': stepIndex! + 1,
    },
    if (stopped) 'stopped': true,
  };
}

class SousChefChatRequest {
  const SousChefChatRequest({
    required this.body,
    required this.recipe,
    required this.messageId,
  });
  final Map<String, dynamic> body;
  final core.Recipe recipe;
  final String messageId;
}

class SousChefBuildRequest {
  const SousChefBuildRequest({
    required this.body,
    required this.original,
    required this.make,
    this.proposal,
  });
  final Map<String, dynamic> body;
  final core.Recipe original;
  final SousChefMake make;
  final SousChefProposal? proposal;
}

Map<String, dynamic> sousChefChatBody({
  required SousChefPrompts prompts,
  required SousChefPreferences preferences,
  required String recipeText,
  required int scaleHalfSteps,
  required int? stepIndex,
  required List<String> recipeSteps,
  String? scaledIngredients,
  String nutritionContext =
      'Recipe nutrition is per serving and unchanged by scale.',
  required List<SousChefMessage> messages,
}) {
  final photoCount = messages.fold(
    0,
    (count, message) => count + message.photos.length,
  );
  final firstAttached = (photoCount - 4).clamp(0, photoCount);
  var photoIndex = 0;
  final cookMessages = messages.where((m) => m.role == SousChefRole.cook);
  final previousCook = cookMessages.length < 2
      ? null
      : cookMessages.elementAt(cookMessages.length - 2);
  final turns = <Map<String, dynamic>>[];
  for (final m in messages) {
    // Count occurrences, including an older message resent by Retry. Matching
    // IDs would otherwise reattach an older copy outside the four-photo window.
    final attached = [
      for (final photo in m.photos)
        if (photoIndex++ >= firstAttached) photo,
    ];
    if (m.role == SousChefRole.chef &&
        m.providerSteps.isNotEmpty &&
        !m.stopped) {
      // Decode a copy so transports cannot mutate session-owned history.
      turns.addAll(
        (jsonDecode(jsonEncode(m.providerSteps)) as List)
            .cast<Map<String, dynamic>>(),
      );
    } else if (m.text.isNotEmpty || m.photos.isNotEmpty) {
      turns.add({
        'type': m.role == SousChefRole.cook ? 'user_input' : 'model_output',
        'content': [
          if (m.text.isNotEmpty) {'type': 'text', 'text': m.text},
          if (m.text.isEmpty && attached.isEmpty && m.photos.isNotEmpty)
            {
              'type': 'text',
              'text': '[Earlier photos are no longer attached.]',
            },
          for (final photo in attached)
            {
              'type': 'image',
              'mime_type': photo.mimeType,
              'data': base64Encode(photo.bytes),
            },
        ],
      });
    }
  }
  return {
    'model': preferences.chatModel,
    'store': false,
    'stream': true,
    'system_instruction': prompts.chat,
    'generation_config': {
      'thinking_level': preferences.chatThinking,
      'thinking_summaries': 'none',
    },
    'input': [
      {
        'type': 'user_input',
        'content': [
          {
            'type': 'text',
            'text': [
              'Original recipe (1×):\n$recipeText',
              nutritionContext,
              'Viewing ${sousChefScaleLabel(scaleHalfSteps)}×'
                  '${previousCook != null && previousCook.scaleHalfSteps != scaleHalfSteps ? '\nEarlier messages in this chat were at ${sousChefScaleLabel(previousCook.scaleHalfSteps)}×.' : ''}',
              if (scaleHalfSteps != 2 && scaledIngredients != null)
                'Ingredients shown at ${sousChefScaleLabel(scaleHalfSteps)}×:\n$scaledIngredients',
              if (stepIndex != null &&
                  stepIndex >= 0 &&
                  stepIndex < recipeSteps.length)
                'Current step ${stepIndex + 1} of ${recipeSteps.length}:\n${recipeSteps[stepIndex]}',
              if (preferences.kitchenNotes.trim().isNotEmpty)
                'Kitchen notes:\n${preferences.kitchenNotes}',
            ].join('\n\n'),
          },
        ],
      },
      ...turns,
    ],
  };
}

Map<String, dynamic> sousChefBuildBody({
  required SousChefPrompts prompts,
  required SousChefPreferences preferences,
  required Map<String, dynamic> originalRecipe,
  required SousChefMake make,
  required List<SousChefMessage> messages,
  SousChefProposal? proposal,
}) => {
  'model': preferences.buildModel,
  'store': false,
  'stream': false,
  'system_instruction': prompts.build,
  'generation_config': {
    'thinking_level': preferences.buildThinking,
    'thinking_summaries': 'none',
  },
  'input': [
    {
      'type': 'text',
      'text': jsonEncode({
        'originalRecipe': originalRecipe,
        'choice': make == SousChefMake.newRecipe ? 'new' : 'update',
        'proposalTheCookChose': proposal == null
            ? 'None (built from the top-bar Make it a recipe icon).'
            : {
                'make': proposal.make == SousChefMake.newRecipe
                    ? 'new'
                    : 'update',
                if (proposal.suggestedTitle != null)
                  'title': proposal.suggestedTitle,
                'changes': List<String>.of(proposal.changes),
                'scale': proposal.scaleHalfSteps / 2,
              },
        'conversation': messages
            .where((m) => m.text.isNotEmpty)
            .map((m) => m.textTurn)
            .toList(),
      }),
    },
  ],
  'response_format': {
    'type': 'text',
    'mime_type': 'application/json',
    'schema': sousChefBuildSchema,
  },
};

String sousChefScaleLabel(int halfSteps) =>
    halfSteps.isEven ? '${halfSteps ~/ 2}' : '${halfSteps / 2}';

String sousChefNutritionContext(core.RecipeFields fields) {
  final nutrition = fields.nutrition;
  if (nutrition == null) return 'This recipe has no nutrition estimate.';
  if (nutrition.basis == 'recipe' && nutrition.servings == null) {
    return 'Recipe nutrition is for the original whole recipe (1×); per-serving nutrition is unavailable because the yield is unknown.';
  }
  return 'Recipe nutrition is per serving and unchanged by scale.';
}

/// Use the same native scaled quantities and display fractions as Ingredients.
String sousChefScaledIngredients(
  core.RecipeFields fields,
  List<String> quantities,
) {
  if (quantities.length != fields.ingredients.length) {
    throw const FormatException('Incomplete scaled ingredient context.');
  }
  final lines = <String>[];
  String? section;
  for (var i = 0; i < fields.ingredients.length; i++) {
    final ingredient = fields.ingredients[i];
    if (ingredient.section != section) {
      section = ingredient.section;
      if (section.isNotEmpty) lines.add(section);
    }
    final toTaste = ingredient.amount is core.Amount_ToTaste;
    final name = toTaste ? '${ingredient.name}, to taste' : ingredient.name;
    final text = [
      if (!toTaste && quantities[i].isNotEmpty) displayFractions(quantities[i]),
      '$name${ingredient.optional ? ' (optional)' : ''}'
          '${ingredient.prepNote.isEmpty ? '' : ', ${ingredient.prepNote}'}',
    ].join(' ').replaceAll(RegExp(r'[\r\n]+'), ' ');
    lines.add('- $text');
  }
  return lines.join('\n');
}

Map<String, dynamic> _object(Map<String, dynamic> properties) => {
  'type': 'object',
  'properties': properties,
  'required': properties.keys.toList(),
  'additionalProperties': false,
};
const _string = {'type': 'string'};
const _strings = {'type': 'array', 'items': _string};
final sousChefBuildSchema = _object({
  'recipe': _object({
    for (final k in [
      'status',
      'reason',
      'title',
      'description',
      'servings',
      'prepTime',
      'cookTime',
      'totalTime',
      'source',
      'notes',
    ])
      k: _string,
    'tags': _strings,
    'steps': _strings,
    'aiGuessedFields': _strings,
    'aiGuessedSteps': {
      'type': 'array',
      'items': {'type': 'integer'},
    },
    'ingredients': {
      'type': 'array',
      'items': _object({
        'amount': {
          'type': 'string',
          'description': 'Preserve ingredient quantities exactly as written, including ranges and decimal/fraction spelling: 4 -5 stays 4 -5, 0.33 stays 0.33, 0.3 stays 0.3, and 33/100 stays 33/100. Do not round, snap, convert decimals into fractions or convert quantities between units; cookdex parses them locally. Use to taste or blank where written.',
        },
        'unit': {
          'type': 'string',
          'description': 'For sized containers (can, jar, bottle, box, bag, package), put the count in amount and the package size in parentheses before the container in unit: 2 (14 oz) cans diced tomatoes => amount 2, unit (14 oz) cans, name diced tomatoes; 1 (16 oz) jar salsa => amount 1, unit (16 oz) jar, name salsa. Normalize other units to tbsp, tsp, cup, oz, lb, g, kg, ml, l, pinch, clove, can, jar, bottle, box, bag, package. T, TB, Tbs, Tbsp and tablespoon(s) mean tbsp; t, tsp and teaspoon(s) mean tsp. Ignore trailing periods in unit abbreviations. Countable items such as 2 eggs have amount 2, name eggs and an empty unit, not egg, each or piece.',
        },
        for (final k in ['name', 'prepNote', 'section']) k: _string,
        'optional': {'type': 'boolean'},
      }),
    },
  }),
  'summary': _string,
});

String sousChefAmount(core.Amount a) => switch (a) {
  core.Amount_Rational(:final numerator, :final denominator) =>
    denominator == 1 ? '$numerator' : '$numerator/$denominator',
  core.Amount_Range(
    :final lowerNumerator,
    :final lowerDenominator,
    :final upperNumerator,
    :final upperDenominator,
  ) =>
    '${lowerDenominator == 1 ? lowerNumerator : '$lowerNumerator/$lowerDenominator'}–${upperDenominator == 1 ? upperNumerator : '$upperNumerator/$upperDenominator'}',
  core.Amount_ToTaste() => 'to taste',
  core.Amount_Unspecified() => '',
};

Map<String, dynamic> sousChefWrittenRecipe(core.RecipeFields f) => {
  'status': 'ok',
  'reason': '',
  'title': f.title,
  'description': f.description,
  'servings': f.servings,
  'prepTime': f.prepTime,
  'cookTime': f.cookTime,
  'totalTime': f.totalTime,
  'source': f.source,
  'notes': f.notes,
  'tags': List<String>.of(f.tags),
  'steps': List<String>.of(f.steps),
  'aiGuessedFields': <String>[],
  'aiGuessedSteps': <int>[],
  'ingredients': [
    for (final i in f.ingredients)
      {
        'amount': sousChefAmount(i.amount),
        'unit': i.unit,
        'name': i.name,
        'prepNote': i.prepNote,
        'section': i.section,
        'optional': i.optional,
      },
  ],
};

class SousChefCancel {
  bool cancelled = false;
  final _callbacks = <void Function()>[];
  void onCancel(void Function() callback) {
    if (cancelled) {
      callback();
    } else {
      _callbacks.add(callback);
    }
  }

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    for (final callback in _callbacks) {
      callback();
    }
    _callbacks.clear();
  }
}

sealed class SousChefEvent {
  const SousChefEvent();
}

class SousChefDelta extends SousChefEvent {
  const SousChefDelta(this.text);
  final String text;
}

class SousChefCompleted extends SousChefEvent {
  const SousChefCompleted({this.providerSteps = const []});
  final List<Map<String, dynamic>> providerSteps;
}

class SousChefCutoff extends SousChefEvent {
  const SousChefCutoff();
}

enum SousChefErrorCause { offline, rateLimit, key, other }

class SousChefFailure implements Exception {
  const SousChefFailure(this.cause);
  final SousChefErrorCause cause;
}

abstract interface class SousChefModel {
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  );
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  );
}
