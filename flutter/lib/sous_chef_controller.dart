import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'local_preferences.dart';
import 'nutrition_estimator.dart'
    show nutritionOfflineMessage, nutritionRateMessage, nutritionKeyMessage;
import 'recipe_store.dart';
import 'sous_chef_protocol.dart';
import 'src/rust/api.dart' as core;

String sousChefErrorMessage(Object error) => switch (error) {
  SousChefFailure(cause: SousChefErrorCause.offline) => nutritionOfflineMessage,
  SousChefFailure(cause: SousChefErrorCause.rateLimit) => nutritionRateMessage,
  SousChefFailure(cause: SousChefErrorCause.key) => nutritionKeyMessage,
  _ => 'Gemini could not finish this request. Try again.',
};

/// App-owned, ephemeral sessions. Closing a route does not dispose its chat.
class SousChefSessions extends ChangeNotifier {
  SousChefSessions({
    required this.store,
    required this.model,
    required this.prompts,
    Future<String> Function(core.Recipe)? exporter,
    Future<List<String>> Function(core.RecipeFields, int)? scaleQuantities,
  }) : exporter = exporter ?? ((recipe) => core.exportText(recipe: recipe)),
       scaleQuantities =
           scaleQuantities ??
           ((fields, scale) async {
             final repository = store.repository;
             return repository is ScalingRepository
                 ? (await (repository as ScalingRepository).scaleRecipe(
                     fields,
                     scale,
                   )).quantities
                 : _scaleQuantities(fields, scale);
           }) {
    store.addListener(_storeChanged);
  }
  final RecipeStore store;
  final SousChefModel model;
  final Future<SousChefPrompts> prompts;
  final Future<String> Function(core.Recipe) exporter;
  final Future<List<String>> Function(core.RecipeFields, int) scaleQuantities;
  final _sessions = <String, SousChefSession>{};
  bool hasChat(String id) => _sessions.containsKey(id);
  SousChefSession open(
    core.Recipe recipe, {
    int scaleHalfSteps = 2,
    int? stepIndex,
  }) {
    final session = _sessions.putIfAbsent(
      recipe.id,
      () => SousChefSession(
        recipeId: recipe.id,
        recipeTitle: recipe.fields.title,
        preferences: store.preferences,
        model: model,
        prompts: prompts,
        readRecipe: () => store.repository.detail(recipe.id),
        exporter: exporter,
        scaleQuantities: scaleQuantities,
      ),
    );
    session.updateContext(recipe.fields.title, scaleHalfSteps, stepIndex);
    notifyListeners();
    return session;
  }

  void _storeChanged() {
    final ids = store.summaries.map((r) => r.id).toSet();
    final missing = _sessions.keys.where((id) => !ids.contains(id)).toList();
    for (final id in missing) {
      _sessions.remove(id)?.dispose();
    }
    if (missing.isNotEmpty) notifyListeners();
  }

  @override
  void dispose() {
    store.removeListener(_storeChanged);
    for (final session in _sessions.values) {
      session.dispose();
    }
    _sessions.clear();
    super.dispose();
  }
}

class SousChefSession extends ChangeNotifier {
  SousChefSession({
    required this.recipeId,
    required this.recipeTitle,
    required this.preferences,
    required this.model,
    required this.prompts,
    required this.readRecipe,
    required this.exporter,
    Future<List<String>> Function(core.RecipeFields, int)? scaleQuantities,
  }) : scaleQuantities = scaleQuantities ?? _scaleQuantities;
  final String recipeId;
  String recipeTitle;
  int scaleHalfSteps = 2;
  int? stepIndex;
  final LocalPreferences preferences;
  final SousChefModel model;
  final Future<SousChefPrompts> prompts;
  final Future<core.Recipe?> Function() readRecipe;
  final Future<String> Function(core.Recipe) exporter;
  final Future<List<String>> Function(core.RecipeFields, int) scaleQuantities;
  final messages = <SousChefMessage>[];
  // Each send has its own context, including retries of an older visible turn.
  // Replies are shared with the visible list; cook snapshots never mutate.
  final _conversation = <SousChefMessage>[];
  final pendingPhotos = <SousChefPhoto>[];
  String composerText = '';
  bool busy = false, _disposed = false;
  bool get chatStreaming => busy;
  bool get hasReply =>
      messages.any((m) => m.role == SousChefRole.chef && m.text.isNotEmpty);
  int _sequence = 0, _epoch = 0;
  SousChefCancel? _cancel;
  StreamSubscription<SousChefEvent>? _subscription;
  SousChefReplyBuffer? _buffer;
  SousChefMessage? _reply;
  Completer<void>? _done;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  String _id() => '${++_sequence}';
  void updateContext(String title, int scale, int? step) {
    recipeTitle = title;
    scaleHalfSteps = scale;
    stepIndex = step;
    _changed();
  }

  void setComposerText(String value) {
    composerText = value;
    _changed();
  }

  bool addPhoto(SousChefPhoto photo) {
    if (_disposed || pendingPhotos.length >= 3) return false;
    pendingPhotos.add(photo);
    _changed();
    return true;
  }

  void removePhoto(String id) {
    pendingPhotos.removeWhere((p) => p.id == id);
    _changed();
  }

  Future<void> send() async {
    if (busy ||
        _disposed ||
        (composerText.trim().isEmpty && pendingPhotos.isEmpty)) {
      return;
    }
    final message = SousChefMessage(
      id: _id(),
      role: SousChefRole.cook,
      text: composerText.trim(),
      photos: List.unmodifiable(pendingPhotos),
      scaleHalfSteps: scaleHalfSteps,
      stepIndex: stepIndex,
    );
    messages.add(message);
    composerText = '';
    pendingPhotos.clear();
    await _send(message);
  }

  Future<void> retry(String id) async {
    if (busy || _disposed) return;
    final message = messages
        .where((m) => m.id == id && m.role == SousChefRole.cook)
        .firstOrNull;
    if (message == null || message.error == null) return;
    message.error = null;
    await _send(message);
  }

  Future<void> _send(SousChefMessage message) async {
    final viewedScale = scaleHalfSteps, viewedStep = stepIndex;
    final epoch = ++_epoch;
    busy = true;
    final cancellation = _cancel = SousChefCancel();
    final buffer = _buffer = SousChefReplyBuffer();
    final reply = _reply = SousChefMessage(
      id: _id(),
      role: SousChefRole.chef,
      streaming: true,
    );
    if (_conversation.isEmpty) {
      _conversation.addAll(messages.where((m) => !identical(m, message)));
    }
    // A failed send with no reply has no intervening advice to preserve.
    // Otherwise retain its exact context and append the retry at its new scale.
    if (_conversation.lastOrNull?.role == SousChefRole.cook &&
        _conversation.last.id == message.id) {
      _conversation.removeLast();
    }
    _conversation.add(
      SousChefMessage(
        id: message.id,
        role: SousChefRole.cook,
        text: message.text,
        photos: message.photos,
        scaleHalfSteps: viewedScale,
        stepIndex: viewedStep,
      ),
    );
    final conversation = List<SousChefMessage>.of(_conversation);
    _conversation.add(reply);
    messages.add(reply);
    final done = _done = Completer<void>();
    _changed();
    bool alive() => !_disposed && epoch == _epoch && !cancellation.cancelled;
    void finish({bool completed = false, Object? error}) {
      if (!alive()) return;
      final result = buffer.finish(completed: completed);
      reply.text = result.text;
      reply.streaming = false;
      reply.stopped = !completed && (error == null || reply.text.isNotEmpty);
      if (completed && result.proposal != null) {
        for (final old in messages) {
          old.proposal = null;
        }
        reply.proposal = SousChefProposal(
          make: result.proposal!.make,
          suggestedTitle: result.proposal!.suggestedTitle,
          changes: result.proposal!.changes,
          scaleHalfSteps: viewedScale,
        );
      }
      if (error != null) {
        message.error = sousChefErrorMessage(error);
        if (reply.text.isEmpty) {
          messages.remove(reply);
          _conversation.remove(reply);
        }
      }
      busy = false;
      _reply = null;
      _buffer = null;
      if (!done.isCompleted) done.complete();
      _changed();
    }

    try {
      final recipe = await readRecipe();
      if (!alive()) return;
      if (recipe == null) throw StateError('Recipe unavailable');
      final recipeText = await exporter(recipe);
      final scaledIngredients = viewedScale == 2
          ? null
          : sousChefScaledIngredients(
              recipe.fields,
              await scaleQuantities(recipe.fields, viewedScale),
            );
      final instructions = await prompts;
      if (!alive()) return;
      recipeTitle = recipe.fields.title;
      final request = SousChefChatRequest(
        recipe: recipe,
        messageId: message.id,
        body: sousChefChatBody(
          prompts: instructions,
          preferences: preferences.sousChef,
          recipeText: recipeText,
          scaleHalfSteps: viewedScale,
          stepIndex: viewedStep,
          recipeSteps: recipe.fields.steps,
          scaledIngredients: scaledIngredients,
          nutritionContext: sousChefNutritionContext(recipe.fields),
          messages: conversation,
        ),
      );
      var terminal = false;
      _subscription = model
          .chat(request, cancellation)
          .listen(
            (event) {
              if (!alive() || terminal) return;
              switch (event) {
                case SousChefDelta(:final text):
                  buffer.add(text);
                  reply.text = buffer.visible;
                  _changed();
                case SousChefCompleted(:final providerSteps):
                  terminal = true;
                  reply.providerSteps = (jsonDecode(
                    jsonEncode(providerSteps),
                  ) as List).cast<Map<String, dynamic>>();
                  finish(completed: true);
                case SousChefCutoff():
                  terminal = true;
                  finish();
              }
            },
            onError: (Object error) {
              if (!terminal) {
                terminal = true;
                finish(error: error);
              }
            },
            onDone: () {
              if (!terminal) {
                terminal = true;
                finish();
              }
            },
          );
      await done.future;
    } catch (error) {
      finish(error: error);
    } finally {
      if (epoch == _epoch) {
        await _subscription?.cancel();
        _subscription = null;
        _cancel = null;
        _done = null;
      }
    }
  }

  void stop() {
    if (!busy) return;
    ++_epoch;
    _cancel?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
    final reply = _reply, buffer = _buffer;
    if (reply != null && buffer != null) {
      reply.text = buffer.finish(completed: false).text;
      reply.streaming = false;
      reply.stopped = true;
      reply.proposal = null;
    }
    busy = false;
    _reply = null;
    _buffer = null;
    if (_done?.isCompleted == false) _done!.complete();
    _done = null;
    _cancel = null;
    _changed();
  }

  void clear() {
    stop();
    messages.clear();
    _conversation.clear();
    pendingPhotos.clear();
    composerText = '';
    _changed();
  }

  String get copyText => messages
      .where((m) => m.text.isNotEmpty)
      .map(
        (m) =>
            '${m.role == SousChefRole.cook ? 'You' : 'Sous Chef'}\n${m.text}${m.stopped ? '\nStopped' : ''}',
      )
      .join('\n\n');
  Future<SousChefBuildRequest> buildRequest(
    SousChefMake make, {
    SousChefProposal? proposal,
  }) async {
    final original = await readRecipe();
    if (_disposed || original == null) throw StateError('Recipe unavailable');
    final instructions = await prompts;
    if (_disposed) throw StateError('Chat closed');
    return SousChefBuildRequest(
      original: original,
      make: make,
      proposal: proposal,
      body: sousChefBuildBody(
        prompts: instructions,
        preferences: preferences.sousChef,
        originalRecipe: sousChefWrittenRecipe(original.fields),
        make: make,
        messages: List.of(_conversation.isEmpty ? messages : _conversation),
        proposal: proposal,
      ),
    );
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    messages.clear();
    _conversation.clear();
    pendingPhotos.clear();
    super.dispose();
  }
}

Future<List<String>> _scaleQuantities(
  core.RecipeFields fields,
  int scale,
) async =>
    (await core.scaleRecipeView(fields: fields, scale: scale)).quantities;
