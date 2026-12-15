/// Compare recipe content without counting spacing or line wrapping as edits.
bool sousChefSame(Object? a, Object? b) {
  if (a is String && b is String) {
    String clean(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
    return clean(a) == clean(b);
  }
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sousChefSame(a[k], b[k]));
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        List.generate(
          a.length,
          (i) => sousChefSame(a[i], b[i]),
        ).every((v) => v);
  }
  return a == b;
}

/// An ordered alignment: exact rows anchor insertions and deletions; within an
/// edited passage, similar rows pair first and replacements remain changes.
/// This describes text differences, not whether the cook agreed to them.
List<(int?, int?)> sousChefAlign(List before, List after) {
  double similarity(Object a, Object b) {
    if (a is Map && b is Map) {
      return (sousChefSame(a['name'], b['name']) ? .6 : 0) +
          (sousChefSame(a['section'], b['section']) ? .15 : 0) +
          [
                'amount',
                'unit',
                'prepNote',
                'optional',
              ].where((k) => sousChefSame(a[k], b[k])).length *
              .0625;
    }
    Set<String> words(Object s) => RegExp(
      r'[\p{L}\p{N}]+',
      unicode: true,
    ).allMatches(s.toString().toLowerCase()).map((m) => m.group(0)!).toSet();
    final x = words(a), y = words(b);
    return x.isEmpty || y.isEmpty
        ? 0
        : 2 * x.intersection(y).length / (x.length + y.length);
  }

  final costs = List.generate(
    before.length + 1,
    (_) => List<double>.filled(after.length + 1, 0),
  );
  for (var i = before.length; i >= 0; i--) {
    for (var j = after.length; j >= 0; j--) {
      if (i == before.length) {
        costs[i][j] = (after.length - j).toDouble();
      } else if (j == after.length) {
        costs[i][j] = (before.length - i).toDouble();
      } else {
        final paired =
            costs[i + 1][j + 1] +
            (sousChefSame(before[i], after[j])
                ? 0
                : 1.7 - similarity(before[i], after[j]));
        final removed = 1 + costs[i + 1][j], added = 1 + costs[i][j + 1];
        costs[i][j] = [paired, removed, added].reduce((a, b) => a < b ? a : b);
      }
    }
  }
  final pairs = <(int?, int?)>[];
  var i = 0, j = 0;
  while (i < before.length || j < after.length) {
    if (i == before.length) {
      pairs.add((null, j++));
    } else if (j == after.length) {
      pairs.add((i++, null));
    } else {
      final paired =
          costs[i + 1][j + 1] +
          (sousChefSame(before[i], after[j])
              ? 0
              : 1.7 - similarity(before[i], after[j]));
      if ((costs[i][j] - paired).abs() < .000001) {
        pairs.add((i++, j++));
      } else if (costs[i + 1][j] <= costs[i][j + 1]) {
        pairs.add((i++, null));
      } else {
        pairs.add((null, j++));
      }
    }
  }
  return pairs;
}
