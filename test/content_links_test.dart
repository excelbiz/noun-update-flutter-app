import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/content_links.dart';

void main() {
  final base = Uri.parse('https://nounupdate.com/news/31?source=mobile');

  test('editor links preserve their supplied destination and text styles', () {
    final runs = articleRuns({
      'runs': [
        {'text': 'Read '},
        {
          'text': 'www.example.test',
          'href': '../guides/45?year=2026#books',
          'bold': true,
        },
        {'text': ' first.', 'italic': true},
      ],
    }, base);
    expect(
      runs[1].url.toString(),
      'https://nounupdate.com/guides/45?year=2026#books',
    );
    expect(runs[1].text, 'www.example.test');
    expect(runs[1].bold, isTrue);
    expect(runs[2].italic, isTrue);
  });

  test(
    'plain web addresses remain readable and tappable on older API builds',
    () {
      const text =
          'Related (https://example.test/doc(a)). See www.nounupdate.com.';
      final runs = articleRuns({'text': text}, base);
      expect(runs.map((run) => run.text).join(), text);
      expect(runs.map((run) => run.url).nonNulls.map((url) => url.toString()), [
        'https://example.test/doc(a)',
        'https://www.nounupdate.com',
      ]);
    },
  );

  test(
    'article and PDF handlers reject executable and private file schemes',
    () {
      for (final value in [
        'data:text/html,test',
        'javascript:example()',
        'file:///home/app/data',
        'intent://browser',
        'https://user@example.test',
        'https://',
        r'https://domain.test\@example.test',
      ]) {
        expect(contentLink(value, relativeTo: base), isNull, reason: value);
        expect(contentLink(value), isNull, reason: value);
      }
      expect(
        contentLink('#resources', relativeTo: base)?.fragment,
        'resources',
      );
      expect(contentLink('../assets/file.pdf'), isNull);
    },
  );
}
