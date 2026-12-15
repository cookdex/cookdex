import 'src/rust/api.dart' as core;

int _nextEditorId = 0;
String editorId() =>
    'e${DateTime.now().microsecondsSinceEpoch}-${_nextEditorId++}';

/// Raw form text is deliberately separate from canonical recipe quantities.
class EditableIngredient {
  EditableIngredient({
    String? id,
    this.amount = '',
    this.unit = '',
    this.name = '',
    this.prepNote = '',
    this.optional = false,
    this.originalAmount,
    this.originalText,
    this.originalUnit,
    this.originalName,
    this.showNote = false,
    this.aiGuessedAmount = false,
  }) : id = id ?? editorId();
  final String id;
  String amount, unit, name, prepNote;
  bool optional, showNote, aiGuessedAmount;
  final core.Amount? originalAmount;
  final String? originalText;
  final String? originalUnit;
  final String? originalName;
  String? get amountInput =>
      originalAmount != null && amount == originalText ? null : amount;
  bool get blank =>
      amount.trim().isEmpty &&
      unit.trim().isEmpty &&
      name.trim().isEmpty &&
      prepNote.trim().isEmpty &&
      !optional;
  core.Ingredient canonical(String section) => core.Ingredient(
    amount: originalAmount ?? const core.Amount.unspecified(),
    unit: unit,
    name: name,
    prepNote: prepNote,
    optional: optional,
    section: section,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'amount': amount,
    'unit': unit,
    'name': name,
    'prepNote': prepNote,
    'optional': optional,
    'originalAmount': originalAmount == null
        ? null
        : amountToJson(originalAmount!),
    'originalText': originalText,
    'originalUnit': originalUnit,
    'originalName': originalName,
    'showNote': showNote,
    if (aiGuessedAmount) 'aiGuessedAmount': true,
  };
  factory EditableIngredient.fromJson(Map<String, dynamic> j) =>
      EditableIngredient(
        id: j['id'] as String,
        amount: j['amount'] as String,
        unit: j['unit'] as String,
        name: j['name'] as String,
        prepNote: j['prepNote'] as String,
        optional: j['optional'] as bool,
        showNote: j['showNote'] == true,
        aiGuessedAmount: j['aiGuessedAmount'] == true,
        originalText: j['originalText'] as String?,
        originalName: j['originalName'] as String?,
        originalUnit:
            j['originalUnit'] as String? ??
            (j['originalAmount'] != null ? j['unit'] as String : null),
        originalAmount: j['originalAmount'] == null
            ? null
            : amountFromJson(j['originalAmount'] as Map<String, dynamic>),
      );
}

class EditableSection {
  EditableSection({String? id, this.name = '', List<EditableIngredient>? rows})
    : id = id ?? editorId(),
      rows = rows ?? [];
  final String id;
  String name;
  final List<EditableIngredient> rows;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'rows': rows.map((r) => r.toJson()).toList(),
  };
  factory EditableSection.fromJson(Map<String, dynamic> j) => EditableSection(
    id: j['id'] as String,
    name: j['name'] as String,
    rows: (j['rows'] as List)
        .map((r) => EditableIngredient.fromJson(r as Map<String, dynamic>))
        .toList(),
  );
}

class EditableStep {
  EditableStep(this.text, {String? id, this.aiGuess = false})
    : id = id ?? editorId();
  final String id;
  String text;
  bool aiGuess;
  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'aiGuess': aiGuess};
}

/// Unrounded text entered by the cook. Null values have never been edited and
/// must not be reconstructed from a rounded or repeating display projection.
class EditableNutrition {
  EditableNutrition({
    this.perServing = true,
    List<String?>? values,
    this.servingCount,
    this.remove = false,
    this.confirm = false,
    this.inputSections,
    this.inputMakes,
    this.inputServingCount,
    this.inputServingOverride,
  }) : values = List.of(values ?? List<String?>.filled(6, null));

  bool perServing, remove, confirm;
  final List<String?> values;
  String? servingCount;
  List<EditableSection>? inputSections;
  String? inputMakes, inputServingCount, inputServingOverride;

  /// Keep the ingredient basis at the actual nutrient edit/confirmation. Later
  /// ingredient changes must make these numbers stale, including in one edit.
  void captureInputs(EditorDraft draft, {String? displayedServings}) {
    inputSections = draft.sections
        .map((section) => EditableSection.fromJson(section.toJson()))
        .toList();
    inputMakes = draft.servings;
    // The displayed denominator interprets raw input once. It is independent
    // of an explicit override entered in the Servings for nutrition field.
    inputServingCount = displayedServings ?? servingCount;
    inputServingOverride = servingCount;
  }

  Map<String, dynamic> toJson() => {
    'perServing': perServing,
    'values': values,
    'servingCount': servingCount,
    'remove': remove,
    'confirm': confirm,
    if (inputSections != null)
      'inputSections': inputSections!.map((s) => s.toJson()).toList(),
    if (inputMakes != null) 'inputMakes': inputMakes,
    if (inputSections != null) 'inputServingCount': inputServingCount,
    if (inputSections != null) 'inputServingOverride': inputServingOverride,
  };

  factory EditableNutrition.fromJson(Map<String, dynamic> value) {
    final values = (value['values'] as List).cast<String?>();
    if (values.length != 6) {
      throw const FormatException('Invalid nutrition draft.');
    }
    if (value['inputSections'] != null && value['inputMakes'] is! String) {
      throw const FormatException('Invalid nutrition input snapshot.');
    }
    return EditableNutrition(
      perServing: value['perServing'] as bool,
      values: values,
      servingCount: value['servingCount'] as String?,
      remove: value['remove'] == true,
      confirm: value['confirm'] == true,
      inputSections: (value['inputSections'] as List?)
          ?.map(
            (section) =>
                EditableSection.fromJson(section as Map<String, dynamic>),
          )
          .toList(),
      inputMakes: value['inputMakes'] as String?,
      inputServingCount: value['inputServingCount'] as String?,
      inputServingOverride: value.containsKey('inputServingOverride')
          ? value['inputServingOverride'] as String?
          : value['inputServingCount'] as String?,
    );
  }
}

class EditorDraft {
  EditorDraft({
    this.base,
    this.title = '',
    this.description = '',
    this.servings = '',
    this.prepTime = '',
    this.cookTime = '',
    this.totalTime = '',
    this.source = '',
    this.notes = '',
    this.nutrition,
    this.nutritionEdit,
    List<String>? tags,
    List<EditableSection>? sections,
    List<EditableStep>? steps,
    this.tagInput = '',
    this.error,
    this.pasteText = '',
    this.pasteSectionId,
    this.pasteKind,
    this.stale = false,
    this.imported = false,
    this.importSourceLine = '',
    this.smartCreated = false,
    this.exactTextImport = false,
    this.aiRewrittenSteps = false,
    List<String>? importWarnings,
    Set<String>? aiGuessedFields,
  }) : aiGuessedFields = Set.of(aiGuessedFields ?? {}),
       importWarnings = List.of(importWarnings ?? []),
       tags = List.of(tags ?? []),
       sections =
           sections ??
           [
             EditableSection(rows: [EditableIngredient()]),
           ],
       steps = steps ?? [EditableStep('')];
  bool exactTextImport;
  bool aiRewrittenSteps;
  core.Recipe? base;
  core.Nutrition? nutrition;
  EditableNutrition? nutritionEdit;
  String title,
      description,
      servings,
      prepTime,
      cookTime,
      totalTime,
      source,
      notes,
      tagInput;
  final List<String> tags;
  final List<EditableSection> sections;
  final List<EditableStep> steps;
  String? error, pasteKind, pasteSectionId;
  String pasteText;
  bool stale;
  bool imported;
  String importSourceLine;
  bool smartCreated;
  String? createWarning;
  final List<String> importWarnings;
  final Set<String> aiGuessedFields;
  bool get unappliedPaste => pasteKind != null && pasteText.trim().isNotEmpty;
  Iterable<(EditableSection, EditableIngredient)> get ingredients sync* {
    for (final section in sections) {
      for (final row in section.rows) {
        if (!row.blank) yield (section, row);
      }
    }
  }

  core.RecipeFields fields() => core.RecipeFields(
    title: title,
    description: description,
    servings: servings,
    prepTime: prepTime,
    cookTime: cookTime,
    totalTime: totalTime,
    source: source,
    tags: tags,
    notes: notes,
    ingredients: ingredients.map((r) => r.$2.canonical(r.$1.name)).toList(),
    steps: steps.map((s) => s.text).toList(),
    nutrition: nutrition,
  );
  List<String?> amountInputs() =>
      ingredients.map((r) => r.$2.amountInput).toList();
  Map<String, dynamic> toJson() => {
    'version': 1,
    'base': base == null ? null : recipeToJson(base!),
    'title': title,
    'description': description,
    'servings': servings,
    'prepTime': prepTime,
    'cookTime': cookTime,
    'totalTime': totalTime,
    'source': source,
    'notes': notes,
    if (nutrition != null) 'nutrition': nutritionToJson(nutrition!),
    if (nutritionEdit != null) 'nutritionEdit': nutritionEdit!.toJson(),
    'tags': tags,
    'tagInput': tagInput,
    'sections': sections.map((s) => s.toJson()).toList(),
    'steps': steps.map((s) => s.toJson()).toList(),
    'error': error,
    'pasteText': pasteText,
    'pasteSectionId': pasteSectionId,
    'pasteKind': pasteKind,
    'stale': stale,
    'imported': imported,
    if (importSourceLine.isNotEmpty) 'importSourceLine': importSourceLine,
    if (smartCreated) 'smartCreated': true,
    if (createWarning != null) 'createWarning': createWarning,
    'exactTextImport': exactTextImport,
    'importWarnings': importWarnings,
    'aiGuessedFields': aiGuessedFields.toList(),
    'aiRewrittenSteps': aiRewrittenSteps,
  };
  factory EditorDraft.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) {
      throw const FormatException('Unsupported editor draft.');
    }
    return EditorDraft(
      base: j['base'] == null
          ? null
          : recipeFromJson(j['base'] as Map<String, dynamic>),
      title: j['title'] as String,
      description: j['description'] as String,
      servings: j['servings'] as String,
      prepTime: j['prepTime'] as String,
      cookTime: j['cookTime'] as String,
      totalTime: j['totalTime'] as String,
      source: j['source'] as String,
      notes: j['notes'] as String,
      nutrition: j['nutrition'] == null
          ? null
          : nutritionFromJson(j['nutrition'] as Map<String, dynamic>),
      nutritionEdit: j['nutritionEdit'] == null
          ? null
          : EditableNutrition.fromJson(
              j['nutritionEdit'] as Map<String, dynamic>,
            ),
      tags: (j['tags'] as List).cast<String>().toList(),
      tagInput: j['tagInput'] as String,
      sections: (j['sections'] as List)
          .map((s) => EditableSection.fromJson(s as Map<String, dynamic>))
          .toList(),
      steps: (j['steps'] as List)
          .map(
            (s) => EditableStep(
              s['text'] as String,
              id: s['id'] as String,
              aiGuess: s['aiGuess'] == true,
            ),
          )
          .toList(),
      error: j['error'] as String?,
      pasteKind: j['pasteKind'] as String?,
      pasteSectionId: j['pasteSectionId'] as String?,
      pasteText: j['pasteText'] as String,
      stale: j['stale'] == true,
      imported: j['imported'] == true,
      importSourceLine: j['importSourceLine'] as String? ?? '',
      smartCreated: j['smartCreated'] == true,
      exactTextImport: j['exactTextImport'] == true,
      aiRewrittenSteps: j['aiRewrittenSteps'] == true,
      importWarnings: (j['importWarnings'] as List? ?? []).cast<String>(),
      aiGuessedFields: (j['aiGuessedFields'] as List? ?? [])
          .cast<String>()
          .toSet(),
    )..createWarning = j['createWarning'] as String?;
  }
  factory EditorDraft.fromRecipe(
    core.Recipe recipe,
    List<String> amounts, {
    List<String>? originalAmounts,
  }) {
    final f = recipe.fields;
    final sections = <EditableSection>[];
    for (var i = 0; i < f.ingredients.length; i++) {
      final ingredient = f.ingredients[i];
      if (sections.isEmpty || sections.last.name != ingredient.section) {
        sections.add(EditableSection(name: ingredient.section));
      }
      sections.last.rows.add(
        EditableIngredient(
          amount: amounts[i],
          unit: ingredient.unit,
          name: ingredient.name,
          prepNote: ingredient.prepNote,
          optional: ingredient.optional,
          originalAmount: ingredient.amount,
          originalText: originalAmounts?[i] ?? amounts[i],
          originalUnit: ingredient.unit,
          originalName: ingredient.name,
          showNote: ingredient.prepNote.isNotEmpty,
        ),
      );
    }
    return EditorDraft(
      base: recipe,
      title: f.title,
      description: f.description,
      servings: f.servings,
      prepTime: f.prepTime,
      cookTime: f.cookTime,
      totalTime: f.totalTime,
      source: f.source,
      notes: f.notes,
      nutrition: f.nutrition,
      tags: List.of(f.tags),
      sections: sections.isEmpty ? null : sections,
      steps: f.steps.isEmpty ? null : f.steps.map(EditableStep.new).toList(),
    );
  }
}

Map<String, dynamic> amountToJson(core.Amount a) => switch (a) {
  core.Amount_Rational(:final numerator, :final denominator) => {
    'kind': 'rational',
    'numerator': numerator,
    'denominator': denominator,
  },
  core.Amount_Range(
    :final lowerNumerator,
    :final lowerDenominator,
    :final upperNumerator,
    :final upperDenominator,
  ) =>
    {
      'kind': 'range',
      'lowerNumerator': lowerNumerator,
      'lowerDenominator': lowerDenominator,
      'upperNumerator': upperNumerator,
      'upperDenominator': upperDenominator,
    },
  core.Amount_ToTaste() => {'kind': 'toTaste'},
  core.Amount_Unspecified() => {'kind': 'unspecified'},
};
core.Amount amountFromJson(Map<String, dynamic> j) => switch (j['kind']) {
  'rational' => core.Amount.rational(
    numerator: j['numerator'] as int,
    denominator: j['denominator'] as int,
  ),
  'toTaste' => const core.Amount.toTaste(),
  'range' => core.Amount.range(
    lowerNumerator: j['lowerNumerator'] as int,
    lowerDenominator: j['lowerDenominator'] as int,
    upperNumerator: j['upperNumerator'] as int,
    upperDenominator: j['upperDenominator'] as int,
  ),
  'unspecified' => const core.Amount.unspecified(),
  _ => throw const FormatException('Invalid draft quantity.'),
};
Map<String, dynamic> recipeToJson(core.Recipe r) => {
  'id': r.id,
  'favorite': r.favorite,
  'createdAt': r.createdAt,
  'updatedAt': r.updatedAt,
  'revision': r.revision,
  'fields': recipeFieldsToJson(r.fields),
};

Map<String, dynamic> recipeFieldsToJson(core.RecipeFields fields) => {
  'title': fields.title,
  'description': fields.description,
  'servings': fields.servings,
  'prepTime': fields.prepTime,
  'cookTime': fields.cookTime,
  'totalTime': fields.totalTime,
  'source': fields.source,
  'tags': fields.tags,
  'notes': fields.notes,
  if (fields.nutrition != null) 'nutrition': nutritionToJson(fields.nutrition!),
  'steps': fields.steps,
  'ingredients': fields.ingredients
      .map(
        (i) => {
          'amount': amountToJson(i.amount),
          'unit': i.unit,
          'name': i.name,
          'prepNote': i.prepNote,
          'optional': i.optional,
          'section': i.section,
        },
      )
      .toList(),
};
core.Recipe recipeFromJson(Map<String, dynamic> j) {
  final f = j['fields'] as Map<String, dynamic>;
  return core.Recipe(
    id: j['id'] as String,
    favorite: j['favorite'] as bool,
    createdAt: j['createdAt'] as String,
    updatedAt: j['updatedAt'] as String,
    revision: j['revision'] as int,
    fields: core.RecipeFields(
      title: f['title'] as String,
      description: f['description'] as String,
      servings: f['servings'] as String,
      prepTime: f['prepTime'] as String,
      cookTime: f['cookTime'] as String,
      totalTime: f['totalTime'] as String,
      source: f['source'] as String,
      tags: (f['tags'] as List).cast<String>(),
      notes: f['notes'] as String,
      nutrition: f['nutrition'] == null
          ? null
          : nutritionFromJson(f['nutrition'] as Map<String, dynamic>),
      steps: (f['steps'] as List).cast<String>(),
      ingredients: (f['ingredients'] as List)
          .map(
            (i) => core.Ingredient(
              amount: amountFromJson(i['amount'] as Map<String, dynamic>),
              unit: i['unit'] as String,
              name: i['name'] as String,
              prepNote: i['prepNote'] as String,
              optional: i['optional'] as bool,
              section: i['section'] as String,
            ),
          )
          .toList(),
    ),
  );
}

/// Local draft encoding preserves the typed block without display rounding.
Map<String, dynamic> nutritionToJson(core.Nutrition nutrition) => {
  'version': nutrition.version,
  'source': nutrition.source,
  'basis': nutrition.basis,
  'servings': nutrition.servings,
  'kcal': nutrition.kcal,
  'proteinG': nutrition.proteinG,
  'carbsG': nutrition.carbsG,
  'fatG': nutrition.fatG,
  'fiberG': nutrition.fiberG,
  'sodiumMg': nutrition.sodiumMg,
  'portionLabel': nutrition.portionLabel,
  'inputDigest': nutrition.inputDigest,
  'model': nutrition.model,
  'thinking': nutrition.thinking,
  'estimatedAt': nutrition.estimatedAt,
};

core.Nutrition nutritionFromJson(Map<String, dynamic> value) => core.Nutrition(
  version: value['version'] as int,
  source: value['source'] as String,
  basis: value['basis'] as String,
  servings: value['servings'] as String?,
  kcal: value['kcal'] as int?,
  proteinG: value['proteinG'] as int?,
  carbsG: value['carbsG'] as int?,
  fatG: value['fatG'] as int?,
  fiberG: value['fiberG'] as int?,
  sodiumMg: value['sodiumMg'] as int?,
  portionLabel: value['portionLabel'] as String?,
  inputDigest: value['inputDigest'] as String,
  model: value['model'] as String?,
  thinking: value['thinking'] as String?,
  estimatedAt: value['estimatedAt'] as String?,
);

/// Splits numbered/bulleted lines, blank-line paragraphs, or plain lines.
List<String> splitPastedSteps(String text) {
  final normalized = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .trim();
  if (normalized.isEmpty) return [];
  final marker = RegExp(r'^\s*(?:\d+[.)]|[-*•])\s+', multiLine: true);
  if (marker.hasMatch(normalized)) {
    final pieces = normalized.split(RegExp(r'\n(?=\s*(?:\d+[.)]|[-*•])\s+)'));
    return pieces
        .map((s) => s.replaceFirst(marker, '').trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
  final separator = normalized.contains(RegExp(r'\n\s*\n'))
      ? RegExp(r'\n\s*\n')
      : RegExp(r'\n');
  return normalized
      .split(separator)
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}
