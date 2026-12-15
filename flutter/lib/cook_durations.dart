/// A duration mentioned in a Cook step, with offsets into its original text.
///
/// [start] is inclusive and [end] exclusive, using Dart string (UTF-16) offsets.
/// Ranges use [duration] for the lower bound and [maximum] for the upper bound.
class CookDurationSpan {
  const CookDurationSpan({
    required this.start,
    required this.end,
    required this.text,
    required this.duration,
    this.maximum,
  });

  final int start;
  final int end;
  final String text;
  final Duration duration;
  final Duration? maximum;
}

/// Finds explicit, positive durations of at most 24 hours in Cook step text.
///
/// This reads only the supplied text. It does not rewrite recipe instructions,
/// infer times, or apply ingredient scaling. Surrounding qualifiers are left
/// outside each span. Invalid compound durations are rejected as a whole.
List<CookDurationSpan> parseCookDurations(String text) {
  final tokens = _tokenPattern
      .allMatches(text)
      .map(
        (match) =>
            _Token(match.group(0)!.toLowerCase(), match.start, match.end),
      )
      .toList(growable: false);
  final parser = _DurationParser(text, tokens);
  final spans = <CookDurationSpan>[];
  for (var index = 0; index < tokens.length;) {
    final parsed = parser.readExpression(index);
    if (parsed == null) {
      index++;
      continue;
    }
    final start = tokens[index].start;
    final end = tokens[parsed.end - 1].end;
    if (parsed.valid &&
        parser.hasStartBoundary(index) &&
        !parser.isClockExpression(index, parsed.end) &&
        parsed.minimum.isFinite &&
        parsed.maximum.isFinite &&
        parsed.minimum > 0 &&
        parsed.maximum >= parsed.minimum &&
        parsed.maximum <= const Duration(hours: 24).inSeconds) {
      final minimumMicros = (parsed.minimum * Duration.microsecondsPerSecond)
          .round();
      final maximumMicros = (parsed.maximum * Duration.microsecondsPerSecond)
          .round();
      if (minimumMicros == 0) {
        index = parsed.end;
        continue;
      }
      spans.add(
        CookDurationSpan(
          start: start,
          end: end,
          text: text.substring(start, end),
          duration: Duration(microseconds: minimumMicros),
          maximum: parsed.isRange
              ? Duration(microseconds: maximumMicros)
              : null,
        ),
      );
    }
    index = parsed.end;
  }
  return List.unmodifiable(spans);
}

final _tokenPattern = RegExp(
  r'\d+(?:\.\d+)?|\.\d+|[¼½¾⅐⅑⅒⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞]|[a-zA-Z]+|[^\s]',
);
final _digits = RegExp(r'^(?:\d+(?:\.\d+)?|\.\d+)$');
final _wordOrDigit = RegExp(r'[a-zA-Z0-9_]');

const _smallNumbers = <String, int>{
  'zero': 0,
  'a': 1,
  'an': 1,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
};
const _glyphFractions = <String, double>{
  '¼': 1 / 4,
  '½': 1 / 2,
  '¾': 3 / 4,
  '⅐': 1 / 7,
  '⅑': 1 / 9,
  '⅒': 1 / 10,
  '⅓': 1 / 3,
  '⅔': 2 / 3,
  '⅕': 1 / 5,
  '⅖': 2 / 5,
  '⅗': 3 / 5,
  '⅘': 4 / 5,
  '⅙': 1 / 6,
  '⅚': 5 / 6,
  '⅛': 1 / 8,
  '⅜': 3 / 8,
  '⅝': 5 / 8,
  '⅞': 7 / 8,
};
const _fractionDenominators = <String, int>{
  'half': 2,
  'halves': 2,
  'third': 3,
  'thirds': 3,
  'quarter': 4,
  'quarters': 4,
  'fourth': 4,
  'fourths': 4,
  'fifth': 5,
  'fifths': 5,
  'sixth': 6,
  'sixths': 6,
  'eighth': 8,
  'eighths': 8,
};
const _units = <String, _Unit>{
  'second': _Unit(1, 1),
  'seconds': _Unit(1, 1),
  'sec': _Unit(1, 1),
  'secs': _Unit(1, 1),
  'minute': _Unit(60, 2),
  'minutes': _Unit(60, 2),
  'min': _Unit(60, 2),
  'mins': _Unit(60, 2),
  'hour': _Unit(3600, 3),
  'hours': _Unit(3600, 3),
  'hr': _Unit(3600, 3),
  'hrs': _Unit(3600, 3),
  // Recognize larger units only to reject their complete compound phrase.
  'day': _Unit(0, 4),
  'days': _Unit(0, 4),
  'd': _Unit(0, 4),
  'week': _Unit(0, 5),
  'weeks': _Unit(0, 5),
  'wk': _Unit(0, 5),
  'wks': _Unit(0, 5),
  'fortnight': _Unit(0, 6),
  'fortnights': _Unit(0, 6),
  'month': _Unit(0, 7),
  'months': _Unit(0, 7),
  'year': _Unit(0, 8),
  'years': _Unit(0, 8),
};
const _rangeSeparators = {'-', '–', '—', 'to', 'or'};
const _negativeSigns = {'-', '–', '—', '−', 'minus', 'negative'};
const _internalQualifiers = {'more', 'additional', 'extra'};
const _unsupportedNumberWords = {'hundred', 'thousand', 'million', 'billion'};
const _nonTimeUnits = {
  'degree',
  'degrees',
  'c',
  'f',
  'celsius',
  'fahrenheit',
  'cup',
  'cups',
  'tbsp',
  'tsp',
  'tablespoon',
  'tablespoons',
  'teaspoon',
  'teaspoons',
  'g',
  'kg',
  'gram',
  'grams',
  'oz',
  'ounce',
  'ounces',
  'lb',
  'pound',
  'pounds',
};

class _Token {
  const _Token(this.value, this.start, this.end);
  final String value;
  final int start;
  final int end;
}

class _Unit {
  const _Unit(this.seconds, this.rank);
  final int seconds;
  final int rank;
}

class _Number {
  const _Number(this.value, this.end, {this.valid = true});
  final double value;
  final int end;
  final bool valid;
}

class _Measure {
  const _Measure({
    required this.minimum,
    required this.maximum,
    required this.end,
    required this.rank,
    required this.valid,
    this.isRange = false,
  });
  final double minimum;
  final double maximum;
  final int end;
  final int rank;
  final bool valid;
  final bool isRange;
}

class _DurationParser {
  _DurationParser(this.source, this.tokens);
  final String source;
  final List<_Token> tokens;

  String at(int index) =>
      index >= 0 && index < tokens.length ? tokens[index].value : '';

  bool hasStartBoundary(int index) {
    final start = tokens[index].start;
    if (start > 0) {
      final previous = source.substring(start - 1, start);
      if (_wordOrDigit.hasMatch(previous) ||
          _glyphFractions.containsKey(previous) ||
          '/:−'.contains(previous)) {
        return false;
      }
      // A decimal/fraction or signed quantity must not become a suffix chip.
      if (previous == '.' && index > 0 && _digits.hasMatch(at(index - 1))) {
        return false;
      }
    }
    if (_unsupportedNumberWords.contains(at(index - 1)) ||
        (at(index - 1) == 'and' &&
            _unsupportedNumberWords.contains(at(index - 2)))) {
      return false;
    }
    final previousToken = at(index - 1);
    if (_isNumberToken(previousToken) ||
        ((previousToken == ',' || _rangeSeparators.contains(previousToken)) &&
            _isNumberToken(at(index - 2)))) {
      return false;
    }
    return true;
  }

  bool _isNumberToken(String value) =>
      _digits.hasMatch(value) ||
      (_smallNumbers.containsKey(value) && value != 'a' && value != 'an') ||
      _glyphFractions.containsKey(value) ||
      _fractionDenominators.containsKey(value);

  bool isClockExpression(int start, int end) {
    if (at(start - 1) == ':' || at(end) == ':') return true;
    if (at(end) == 'am' || at(end) == 'pm') return true;
    if (at(end) == 'past') return true;
    if ({'to', 'before', 'after'}.contains(at(end))) {
      final next = at(end + 1);
      if ({'noon', 'midnight', 'am', 'pm'}.contains(next) ||
          at(end + 2) == ':' ||
          at(end + 2) == 'am' ||
          at(end + 2) == 'pm') {
        return true;
      }
    }
    return false;
  }

  _Measure? readExpression(int start) {
    var left = _readMeasure(start);
    if (left == null) return null;
    // Support ranges whose two endpoints both name their units.
    if (_rangeSeparators.contains(at(left.end))) {
      final right = _readMeasure(left.end + 1);
      if (right != null) {
        left = _Measure(
          minimum: left.minimum,
          maximum: right.maximum,
          end: right.end,
          rank: left.rank,
          valid:
              left.valid &&
              right.valid &&
              !left.isRange &&
              !right.isRange &&
              right.maximum >= left.minimum,
          isRange: true,
        );
      }
    }
    return left;
  }

  _Measure? _readMeasure(int start) {
    final first = _readComponent(start);
    if (first == null) return null;
    var minimum = first.minimum;
    var maximum = first.maximum;
    var end = first.end;
    var rank = first.rank;
    var valid = first.valid;
    var isRange = first.isRange;
    while (end < tokens.length) {
      var next = end;
      if (at(next) == ',' || at(next) == 'and') {
        next++;
        if (at(next) == 'and') next++;
      }
      final part = _readComponent(next);
      if (part == null) break;
      // All adjacent time components belong to one candidate. Reject bad
      // ordering rather than accidentally offering just its valid suffix.
      valid = valid && part.valid && part.rank < rank;
      minimum += part.minimum;
      maximum += part.maximum;
      isRange = isRange || part.isRange;
      rank = part.rank;
      end = part.end;
    }
    return _Measure(
      minimum: minimum,
      maximum: maximum,
      end: end,
      rank: first.rank,
      valid: valid,
      isRange: isRange,
    );
  }

  _Measure? _readComponent(int start) {
    final negative = _negativeSigns.contains(at(start));
    final number = _readNumber(negative ? start + 1 : start);
    if (number == null) return null;
    var minimum = number.value;
    var maximum = minimum;
    var end = number.end;
    var valid = number.valid && !negative;
    var isRange = false;
    if (_rangeSeparators.contains(at(end))) {
      final upper = _readNumber(end + 1);
      if (upper != null) {
        maximum = upper.value;
        valid = valid && upper.valid && maximum >= minimum;
        isRange = true;
        end = upper.end;
      }
    }
    // Number-unit hyphens and internal qualifiers stay in the exact substring.
    if (at(end) == '-') end++;
    while (_internalQualifiers.contains(at(end))) {
      end++;
    }
    final unit = _units[at(end)];
    if (unit == null) return null;
    end++;
    valid = valid && unit.seconds > 0;

    // "An hour and a half" carries the first unit into the trailing fraction.
    if (!isRange && at(end) == 'and') {
      final rawFraction = _readWordFraction(end + 1);
      final fraction = rawFraction == null
          ? null
          : _fractionArticle(rawFraction);
      if (fraction != null && _units[at(fraction.end)] == null) {
        minimum += fraction.value;
        maximum = minimum;
        end = fraction.end;
      }
    }
    // "A minute or two" carries its unit to a bare second endpoint.
    if (!isRange && {'or', 'to'}.contains(at(end))) {
      final upper = _readNumber(end + 1);
      if (upper != null &&
          _units[at(upper.end)] == null &&
          !_nonTimeUnits.contains(at(upper.end)) &&
          at(upper.end) != ':' &&
          at(upper.end) != 'am' &&
          at(upper.end) != 'pm') {
        maximum = upper.value;
        valid = valid && upper.valid && maximum >= minimum;
        isRange = true;
        end = upper.end;
      }
    }
    return _Measure(
      minimum: minimum * unit.seconds,
      maximum: maximum * unit.seconds,
      end: end,
      rank: unit.rank,
      valid: valid,
      isRange: isRange,
    );
  }

  _Number? _readNumber(int start) {
    final fraction = _readWordFraction(start);
    if (fraction != null) return _fractionArticle(fraction);
    final value = at(start);
    var end = start + 1;
    double? amount;
    var valid = true;
    if (_digits.hasMatch(value)) {
      amount = double.tryParse(value);
      if (amount == null || !amount.isFinite) {
        amount = 0;
        valid = false;
      }
      if (at(end) == '/') {
        final denominator = double.tryParse(at(end + 1));
        if (denominator == null) return null;
        valid = valid && denominator.isFinite && denominator > 0;
        amount = valid ? amount / denominator : 0;
        end += 2;
      } else if (_glyphFractions.containsKey(at(end))) {
        amount += _glyphFractions[at(end)]!;
        end++;
      } else if (_digits.hasMatch(at(end)) && at(end + 1) == '/') {
        final numerator = double.tryParse(at(end));
        final denominator = double.tryParse(at(end + 2));
        if (numerator == null || denominator == null) return null;
        valid =
            valid &&
            numerator.isFinite &&
            denominator.isFinite &&
            denominator > 0;
        amount = valid ? amount + numerator / denominator : 0;
        end += 3;
      }
    } else if (_glyphFractions.containsKey(value)) {
      amount = _glyphFractions[value]!;
    } else if (_smallNumbers.containsKey(value)) {
      amount = _smallNumbers[value]!.toDouble();
      if (amount >= 20 && amount % 10 == 0) {
        final onesIndex = at(end) == '-' ? end + 1 : end;
        final ones = _smallNumbers[at(onesIndex)];
        if (ones != null &&
            ones > 0 &&
            ones < 10 &&
            at(onesIndex) != 'a' &&
            at(onesIndex) != 'an') {
          amount += ones;
          end = onesIndex + 1;
        }
      }
    }
    if (amount == null) return null;
    if (at(end) == 'and') {
      final tail = _readWordFraction(end + 1);
      if (tail != null) {
        amount += tail.value;
        end = tail.end;
      }
    }
    return _Number(amount, end, valid: valid && amount.isFinite);
  }

  _Number? _readWordFraction(int start) {
    final bare = at(start);
    if (bare == 'half' || bare == 'quarter') {
      return _Number(1 / _fractionDenominators[bare]!, start + 1);
    }
    final numerator = _smallNumbers[bare];
    final denominator = _fractionDenominators[at(start + 1)];
    if (numerator != null && numerator > 0 && denominator != null) {
      return _Number(numerator / denominator, start + 2);
    }
    return null;
  }

  _Number _fractionArticle(_Number fraction) {
    var end = fraction.end;
    if (at(end) == 'of') end++;
    if (at(end) == 'a' || at(end) == 'an') end++;
    return _Number(fraction.value, end, valid: fraction.valid);
  }
}
