import 'package:cookdex/cook_durations.dart';
import 'package:flutter_test/flutter_test.dart';

Duration seconds(num value) =>
    Duration(microseconds: (value * Duration.microsecondsPerSecond).round());

void main() {
  // Source, exact highlighted text, lower seconds, optional upper seconds.
  const positiveCases = <(String, String, num, num?)>[
    ('Wait 1 second.', '1 second', 1, null),
    ('Wait 15 seconds.', '15 seconds', 15, null),
    ('Wait 1 sec.', '1 sec', 1, null),
    ('Wait 15 secs.', '15 secs', 15, null),
    ('Rest 1 minute.', '1 minute', 60, null),
    ('Rest 15 minutes.', '15 minutes', 900, null),
    ('Rest 1 min.', '1 min', 60, null),
    ('Rest 15 mins.', '15 mins', 900, null),
    ('Bake 1 hour.', '1 hour', 3600, null),
    ('Bake 2 hours.', '2 hours', 7200, null),
    ('Bake 1 hr.', '1 hr', 3600, null),
    ('Bake 2 hrs.', '2 hrs', 7200, null),
    ('REST FOR 10 MINUTES.', '10 MINUTES', 600, null),
    ('Rest 10minutes.', '10minutes', 600, null),
    ('Rest 10mins.', '10mins', 600, null),
    ('Rest for a 5-minute pause.', '5-minute', 300, null),
    ('Give it a five-minute rest.', 'five-minute', 300, null),
    ('Rest 1.5 minutes.', '1.5 minutes', 90, null),
    ('Rest .5 minutes.', '.5 minutes', 30, null),
    ('Wait 0.5 seconds.', '0.5 seconds', 0.5, null),
    ('Wait 0.001 sec.', '0.001 sec', 0.001, null),
    ('Rest 1/2 hour.', '1/2 hour', 1800, null),
    ('Rest 1 / 2 hour.', '1 / 2 hour', 1800, null),
    ('Rest 3/4 hour.', '3/4 hour', 2700, null),
    ('Rest 1 1/2 hours.', '1 1/2 hours', 5400, null),
    ('Rest 2 3/4 hours.', '2 3/4 hours', 9900, null),
    ('Rest ½ hour.', '½ hour', 1800, null),
    ('Rest ¼ hour.', '¼ hour', 900, null),
    ('Rest ¾ hour.', '¾ hour', 2700, null),
    ('Rest ⅓ hour.', '⅓ hour', 1200, null),
    ('Rest ⅔ hour.', '⅔ hour', 2400, null),
    ('Rest ⅛ hour.', '⅛ hour', 450, null),
    ('Rest ⅜ hour.', '⅜ hour', 1350, null),
    ('Rest ⅝ hour.', '⅝ hour', 2250, null),
    ('Rest ⅞ hour.', '⅞ hour', 3150, null),
    ('Rest ⅕ hour.', '⅕ hour', 720, null),
    ('Rest ⅖ hour.', '⅖ hour', 1440, null),
    ('Rest ⅗ hour.', '⅗ hour', 2160, null),
    ('Rest ⅘ hour.', '⅘ hour', 2880, null),
    ('Rest ⅙ hour.', '⅙ hour', 600, null),
    ('Rest ⅚ hour.', '⅚ hour', 3000, null),
    ('Rest 1½ hours.', '1½ hours', 5400, null),
    ('Rest 1 ½ hours.', '1 ½ hours', 5400, null),
    ('Rest 2¼ hours.', '2¼ hours', 8100, null),
    ('Rest a minute.', 'a minute', 60, null),
    ('Rest an hour.', 'an hour', 3600, null),
    ('Rest half an hour.', 'half an hour', 1800, null),
    ('Rest half a minute.', 'half a minute', 30, null),
    ('Rest half hour.', 'half hour', 1800, null),
    ('Rest a half hour.', 'a half hour', 1800, null),
    ('Rest a quarter hour.', 'a quarter hour', 900, null),
    ('Rest a quarter of an hour.', 'a quarter of an hour', 900, null),
    (
      'Rest three quarters of an hour.',
      'three quarters of an hour',
      2700,
      null,
    ),
    ('Rest one third of an hour.', 'one third of an hour', 1200, null),
    ('Rest two thirds of an hour.', 'two thirds of an hour', 2400, null),
    ('Rest one and a half hours.', 'one and a half hours', 5400, null),
    (
      'Rest two and three quarters hours.',
      'two and three quarters hours',
      9900,
      null,
    ),
    ('Rest an hour and a half.', 'an hour and a half', 5400, null),
    ('Rest an hour and a quarter.', 'an hour and a quarter', 4500, null),
    ('Rest one minute.', 'one minute', 60, null),
    ('Rest two minutes.', 'two minutes', 120, null),
    ('Rest three minutes.', 'three minutes', 180, null),
    ('Rest four minutes.', 'four minutes', 240, null),
    ('Rest five minutes.', 'five minutes', 300, null),
    ('Rest six minutes.', 'six minutes', 360, null),
    ('Rest seven minutes.', 'seven minutes', 420, null),
    ('Rest eight minutes.', 'eight minutes', 480, null),
    ('Rest nine minutes.', 'nine minutes', 540, null),
    ('Rest ten minutes.', 'ten minutes', 600, null),
    ('Rest eleven minutes.', 'eleven minutes', 660, null),
    ('Rest twelve minutes.', 'twelve minutes', 720, null),
    ('Rest thirteen minutes.', 'thirteen minutes', 780, null),
    ('Rest fourteen minutes.', 'fourteen minutes', 840, null),
    ('Rest fifteen minutes.', 'fifteen minutes', 900, null),
    ('Rest sixteen minutes.', 'sixteen minutes', 960, null),
    ('Rest seventeen minutes.', 'seventeen minutes', 1020, null),
    ('Rest eighteen minutes.', 'eighteen minutes', 1080, null),
    ('Rest nineteen minutes.', 'nineteen minutes', 1140, null),
    ('Rest twenty minutes.', 'twenty minutes', 1200, null),
    ('Rest thirty minutes.', 'thirty minutes', 1800, null),
    ('Rest forty minutes.', 'forty minutes', 2400, null),
    ('Rest forty-five minutes.', 'forty-five minutes', 2700, null),
    ('Rest forty five minutes.', 'forty five minutes', 2700, null),
    ('Rest sixty minutes.', 'sixty minutes', 3600, null),
    ('Rest 1 hour 15 minutes.', '1 hour 15 minutes', 4500, null),
    ('Rest 1hour15minutes.', '1hour15minutes', 4500, null),
    ('Rest 1 hour and 15 minutes.', '1 hour and 15 minutes', 4500, null),
    ('Rest 1 hour, 15 minutes.', '1 hour, 15 minutes', 4500, null),
    ('Rest 1 hour, and 15 minutes.', '1 hour, and 15 minutes', 4500, null),
    ('Wait 1 min 30 sec.', '1 min 30 sec', 90, null),
    (
      'Wait 1 hour 2 minutes 3 seconds.',
      '1 hour 2 minutes 3 seconds',
      3723,
      null,
    ),
    ('Wait 1hr2mins3secs.', '1hr2mins3secs', 3723, null),
    (
      'Wait one hour and half a minute.',
      'one hour and half a minute',
      3630,
      null,
    ),
    ('Wait 0 hours 30 minutes.', '0 hours 30 minutes', 1800, null),
    ('Wait 1 hour 0 minutes.', '1 hour 0 minutes', 3600, null),
    ('Bake 25–30 minutes.', '25–30 minutes', 1500, 1800),
    ('Bake 25-30 minutes.', '25-30 minutes', 1500, 1800),
    ('Bake 25—30 minutes.', '25—30 minutes', 1500, 1800),
    ('Bake 25 to 30 minutes.', '25 to 30 minutes', 1500, 1800),
    ('Bake 25to30minutes.', '25to30minutes', 1500, 1800),
    ('Rest 1 or 2 minutes.', '1 or 2 minutes', 60, 120),
    ('Rest 1or2minutes.', '1or2minutes', 60, 120),
    ('Rest 1 to 1½ hours.', '1 to 1½ hours', 3600, 5400),
    ('Rest 1to1½hours.', '1to1½hours', 3600, 5400),
    ('Rest a minute or two.', 'a minute or two', 60, 120),
    ('Rest a minute to two.', 'a minute to two', 60, 120),
    ('Rest one to two minutes.', 'one to two minutes', 60, 120),
    ('Rest half to one hour.', 'half to one hour', 1800, 3600),
    ('Rest ½–¾ hour.', '½–¾ hour', 1800, 2700),
    ('Rest 1/2 to 3/4 hour.', '1/2 to 3/4 hour', 1800, 2700),
    ('Rest 1.5–2 hours.', '1.5–2 hours', 5400, 7200),
    ('Rest 25 minutes to 30 minutes.', '25 minutes to 30 minutes', 1500, 1800),
    ('Rest 1 hour to 90 minutes.', '1 hour to 90 minutes', 3600, 5400),
    (
      'Rest 1 hour 15 minutes to 2 hours.',
      '1 hour 15 minutes to 2 hours',
      4500,
      7200,
    ),
    ('Rest 1 hour 15–30 minutes.', '1 hour 15–30 minutes', 4500, 5400),
    ('Rest 1–2 hours 15 minutes.', '1–2 hours 15 minutes', 4500, 8100),
    ('Rest about 5 minutes.', '5 minutes', 300, null),
    ('Rest around 5 minutes.', '5 minutes', 300, null),
    ('Rest approximately 5 minutes.', '5 minutes', 300, null),
    ('Rest roughly 5 minutes.', '5 minutes', 300, null),
    ('Rest at least 5 minutes.', '5 minutes', 300, null),
    ('Rest up to 5 minutes.', '5 minutes', 300, null),
    ('Rest another 5 minutes.', '5 minutes', 300, null),
    ('Rest an additional 5 minutes.', '5 minutes', 300, null),
    ('Rest 5 more minutes.', '5 more minutes', 300, null),
    ('Rest 5 additional minutes.', '5 additional minutes', 300, null),
    ('Rest 5 minutes more.', '5 minutes', 300, null),
    ('Cook 5 minutes per side.', '5 minutes', 300, null),
    ('Cook 5 minutes each side.', '5 minutes', 300, null),
    ('Cook about 25–30 minutes per side.', '25–30 minutes', 1500, 1800),
    ('Wait (5 minutes), then stir.', '5 minutes', 300, null),
    ('Bake at 350°F for 25 minutes.', '25 minutes', 1500, null),
    ('Bake at 180 °C for 25 minutes.', '25 minutes', 1500, null),
    ('Rest 5 minutes before serving.', '5 minutes', 300, null),
    ('Rest overnight, then bake 2 hours.', '2 hours', 7200, null),
    ('Wait 24 hours.', '24 hours', 86400, null),
    (
      'Wait 23 hours 59 minutes 59 seconds.',
      '23 hours 59 minutes 59 seconds',
      86399,
      null,
    ),
    ('Wait 23–24 hours.', '23–24 hours', 82800, 86400),
    ('Wait 1440 minutes.', '1440 minutes', 86400, null),
    ('Wait 86400 seconds.', '86400 seconds', 86400, null),
    ('Wait 1\tHOUR\n15\u00a0MINUTES.', '1\tHOUR\n15\u00a0MINUTES', 4500, null),
    ('🍳 Rest ½ hour.', '½ hour', 1800, null),
  ];

  for (final (source, matched, minimum, maximum) in positiveCases) {
    test('recognizes $source', () {
      final spans = parseCookDurations(source);
      expect(spans, hasLength(1));
      final span = spans.single;
      expect(span.text, matched);
      expect(span.start, source.indexOf(matched));
      expect(span.end, span.start + matched.length);
      expect(source.substring(span.start, span.end), matched);
      expect(span.duration, seconds(minimum));
      expect(span.maximum, maximum == null ? null : seconds(maximum));
    });
  }

  const negativeCases = <String>[
    '',
    'Stir until smooth.',
    'Rest overnight.',
    'Rest for minutes.',
    'Rest for hours.',
    'Wait for seconds.',
    'Bake until golden.',
    'Rest for a while.',
    'Rest several minutes.',
    'Rest a few minutes.',
    'Rest a couple of minutes.',
    'Bake at 350°F.',
    'Bake at 180°C.',
    'Bake at 350 degrees Fahrenheit.',
    'Bake at gas mark 5.',
    'Start at 5 pm.',
    'Start at 5 a.m.',
    'Start at 12:30.',
    'Start at 12:30 hours.',
    'Start at 12:30 minutes.',
    'At five minutes past noon.',
    'At five minutes to noon.',
    'At five minutes before noon.',
    'At five minutes after midnight.',
    'At five minutes to 12:00.',
    'At five minutes before 2 pm.',
    'Wait 5 minutes pm.',
    'Wait 5 s.',
    'Wait 5 m.',
    'Wait 5 h.',
    'Wait 5s.',
    'Wait 5m.',
    'Wait 5h.',
    'Wait 5 milliseconds.',
    'Wait 5 minutely intervals.',
    'Wait 5 hourslater.',
    'Wait abc5 minutes.',
    'Wait 1e3 minutes.',
    'Wait 1.2.3 minutes.',
    'Wait 1,500 minutes.',
    'Wait 1 500 minutes.',
    'Wait one hundred minutes.',
    'Wait one hundred and five minutes.',
    'Wait one hundred twenty-five minutes.',
    'Wait -5 minutes.',
    'Wait −5 minutes.',
    'Wait minus five minutes.',
    'Wait negative five minutes.',
    'Wait -1 hour 30 minutes.',
    'Wait -1 to 2 hours.',
    'Wait 0 seconds.',
    'Wait zero minutes.',
    'Wait 0.00000001 seconds.',
    'Wait 1/0 minutes.',
    'Wait 1 1/0 hours.',
    'Wait 1/2/3 minutes.',
    'Wait 0–5 minutes.',
    'Wait 30–25 minutes.',
    'Wait two to one hours.',
    'Wait 2 hours to 1 hour.',
    'Wait 1 to 2 to 3 minutes.',
    'Wait 25--30 minutes.',
    'Wait 25 hours.',
    'Wait 24.01 hours.',
    'Wait 24½ hours.',
    'Wait 24 hours 1 second.',
    'Wait 24 hours and 1 minute.',
    'Wait 23 hours 61 minutes.',
    'Wait 25 hours 5 minutes.',
    'Wait 1–25 hours.',
    'Wait 24–25 hours 5 minutes.',
    'Wait 1 hour to 25 hours.',
    'Wait 1441 minutes.',
    'Wait 86401 seconds.',
    'Wait 1 day.',
    'Wait 2 days.',
    'Wait 1/2 day.',
    'Wait ½ day.',
    'Wait half a day.',
    'Wait a week.',
    'Wait 2 weeks.',
    'Wait 1 month.',
    'Wait 1 year.',
    'Wait 1 day 2 hours.',
    'Wait 1 day and 2 hours.',
    'Wait 1day2hours.',
    'Wait 1d 2 hours.',
    'Wait 1 wk 2 hours.',
    'Wait 2 hours and 1 day.',
    'Wait 1 to 2 days 3 hours.',
    'Wait 1 hour to 2 days.',
    'Wait 1 hour 2 hours.',
    'Wait 1 minute and 2 hours.',
    'Wait 1 minute 2 minutes.',
  ];

  for (final source in negativeCases) {
    test('does not invent a timer for $source', () {
      expect(parseCookDurations(source), isEmpty);
    });
  }

  test('returns separate ordered spans across different cooking actions', () {
    const source = 'Boil 5 minutes, then rest 10 minutes and bake 1 hour.';
    final spans = parseCookDurations(source);
    expect(spans.map((span) => span.text), [
      '5 minutes',
      '10 minutes',
      '1 hour',
    ]);
    expect(spans.map((span) => span.duration), [
      const Duration(minutes: 5),
      const Duration(minutes: 10),
      const Duration(hours: 1),
    ]);
    for (var index = 0; index < spans.length; index++) {
      final span = spans[index];
      expect(source.substring(span.start, span.end), span.text);
      if (index > 0) {
        expect(span.start, greaterThanOrEqualTo(spans[index - 1].end));
      }
    }
  });

  test('uses distinct original offsets for repeated phrases after emoji', () {
    const source = '🥘 Wait 5 minutes; stir; wait 5 minutes.';
    final spans = parseCookDurations(source);
    expect(spans, hasLength(2));
    expect(spans.first.start, source.indexOf('5 minutes'));
    expect(spans.last.start, source.lastIndexOf('5 minutes'));
    expect(spans.first.text, '5 minutes');
    expect(spans.last.text, '5 minutes');
  });

  test(
    'rejects an invalid compound but keeps a later independent duration',
    () {
      const source = 'Rest 25 hours 10 minutes; then bake 20 minutes.';
      final spans = parseCookDurations(source);
      expect(spans, hasLength(1));
      expect(spans.single.text, '20 minutes');
      expect(spans.single.start, source.indexOf('20 minutes'));
    },
  );

  test(
    'rejects unsupported larger units without hiding later cooking actions',
    () {
      const source = 'Chill 2 days and 3 hours, then bake 10 minutes.';
      final spans = parseCookDurations(source);
      expect(spans.map((span) => span.text), ['10 minutes']);
    },
  );

  test(
    'does not parse a zero or reversed range suffix as a separate timer',
    () {
      const source =
          'Cook 0–5 minutes; rest 10–5 minutes; then cool 2 minutes.';
      final spans = parseCookDurations(source);
      expect(spans.map((span) => span.text), ['2 minutes']);
    },
  );

  test('rejects huge numeric input without overflow or a suffix timer', () {
    final source = 'Wait ${'9' * 400} hours 5 minutes; then rest 1 minute.';
    expect(parseCookDurations(source).map((span) => span.text), ['1 minute']);
  });

  test('result is immutable and parsing does not mutate or scale text', () {
    const source = 'Use 2 eggs and bake about 25–30 minutes per side.';
    final spans = parseCookDurations(source);
    expect(spans.single.text, '25–30 minutes');
    expect(spans.single.duration, const Duration(minutes: 25));
    expect(spans.single.maximum, const Duration(minutes: 30));
    expect(() => spans.clear(), throwsUnsupportedError);
    expect(source, 'Use 2 eggs and bake about 25–30 minutes per side.');
    expect(parseCookDurations(source).single.text, spans.single.text);
  });

  test('span constructor exposes the immutable duration contract', () {
    const span = CookDurationSpan(
      start: 4,
      end: 13,
      text: '5 minutes',
      duration: Duration(minutes: 5),
      maximum: Duration(minutes: 10),
    );
    expect(span.start, 4);
    expect(span.end, 13);
    expect(span.text, '5 minutes');
    expect(span.duration, const Duration(minutes: 5));
    expect(span.maximum, const Duration(minutes: 10));
  });
}
