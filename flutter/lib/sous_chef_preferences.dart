import 'package:flutter/widgets.dart' show StringCharacters;

import 'model_preferences.dart';

/// Device settings only; never part of a recipe, export or backup allowlist.
class SousChefPreferences {
  const SousChefPreferences({
    this.show = true,
    this.kitchenNotes = '',
    this.chatModel = recommendedModel,
    this.buildModel = recommendedModel,
    this.chatThinking = recommendedThinking,
    this.buildThinking = recommendedThinking,
    this.chatRecommended = true,
    this.buildRecommended = true,
  });

  static const recommendedModel = 'gemini-3.5-flash-lite';
  static const recommendedThinking = 'high';
  final bool show, chatRecommended, buildRecommended;
  final String kitchenNotes, chatModel, buildModel, chatThinking, buildThinking;

  SousChefPreferences copyWith({
    bool? show,
    String? kitchenNotes,
    String? chatModel,
    String? buildModel,
    String? chatThinking,
    String? buildThinking,
    bool? chatRecommended,
    bool? buildRecommended,
  }) => SousChefPreferences(
    show: show ?? this.show,
    kitchenNotes: (kitchenNotes ?? this.kitchenNotes).characters
        .take(500)
        .toString(),
    chatModel: chatModel ?? this.chatModel,
    buildModel: buildModel ?? this.buildModel,
    chatThinking: chatThinking ?? this.chatThinking,
    buildThinking: buildThinking ?? this.buildThinking,
    chatRecommended: chatRecommended ?? this.chatRecommended,
    buildRecommended: buildRecommended ?? this.buildRecommended,
  );

  Map<String, Object> toJson() => {
    'show': show,
    'kitchenNotes': kitchenNotes,
    'chatModel': modelForStorage(chatModel),
    'buildModel': modelForStorage(buildModel),
    'chatThinking': chatThinking,
    'buildThinking': buildThinking,
    'chatRecommended': chatRecommended,
    'buildRecommended': buildRecommended,
  };

  factory SousChefPreferences.fromJson(Object? value) {
    if (value is! Map) return const SousChefPreferences();
    String text(String key, String fallback) =>
        value[key] is String ? value[key] as String : fallback;
    bool flag(String key, bool fallback) =>
        value[key] is bool ? value[key] as bool : fallback;
    final chat = restoreModel(
      text('chatModel', recommendedModel),
      text('chatThinking', recommendedThinking),
    );
    final build = restoreModel(
      text('buildModel', recommendedModel),
      text('buildThinking', recommendedThinking),
    );
    return const SousChefPreferences().copyWith(
      show: flag('show', true),
      kitchenNotes: text('kitchenNotes', ''),
      chatModel: chat.model,
      buildModel: build.model,
      chatThinking: chat.thinking,
      buildThinking: build.thinking,
      chatRecommended: flag('chatRecommended', chat.model == recommendedModel),
      buildRecommended: flag(
        'buildRecommended',
        build.model == recommendedModel,
      ),
    );
  }
}
