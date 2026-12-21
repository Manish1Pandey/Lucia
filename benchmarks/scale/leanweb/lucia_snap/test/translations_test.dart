import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  late Translations t;
  setUp(() {
    Lucia.locale.value = 'en';
    t = Translations({
      'en': {
        'hello': 'Hello {name}',
        'bye': 'Bye',
        'items.one': '{n} item',
        'items.other': '{n} items',
        'items.zero': 'No items',
      },
      'hi': {'hello': 'नमस्ते {name}', 'items.other': '{n} चीज़ें'},
      'pt-BR': {'bye': 'Tchau'},
    });
  });

  test('looks up the current language and replaces placeholders', () {
    expect(t('hello', {'name': 'Asha'}), 'Hello Asha');
    Lucia.locale.value = 'hi';
    expect(t('hello', {'name': 'Asha'}), 'नमस्ते Asha');
  });

  test('falls back to base language, fallback language, then the key', () {
    Lucia.locale.value = 'hi';
    expect(t('bye'), 'Bye');
    Lucia.locale.value = 'pt_BR';
    expect(t('bye'), 'Tchau');
    expect(t('hello', {'name': 'X'}), 'Hello X');
    Lucia.locale.value = 'pt';
    expect(t('bye'), 'Bye');
    expect(t('missing.key'), 'missing.key');
    expect(t.has('missing.key'), isFalse);
  });

  test('missing placeholder value stays as written', () {
    expect(t('hello'), 'Hello {name}');
    expect(t('hello', {'other': 1}), 'Hello {name}');
  });

  test('plural zero, one, other and fallback', () {
    expect(t.plural('items', 0), 'No items');
    expect(t.plural('items', 1), '1 item');
    expect(t.plural('items', 5), '5 items');
    Lucia.locale.value = 'hi';
    expect(t.plural('items', 5), '5 चीज़ें');
    expect(t.plural('items', 1), '1 item'); // falls back to en
  });

  test('a Derived reading translations updates on locale change', () {
    final d = Derived(() => t('hello', {'name': 'A'}));
    var calls = 0;
    d.addListener(() => calls++);
    expect(d.state, 'Hello A');
    Lucia.locale.value = 'hi';
    expect(d.state, 'नमस्ते A');
    expect(calls, 1);
    d.dispose();
  });

  test('own locale cell is followed instead of Lucia.locale', () {
    final mine = Cell('hi');
    final u = Translations({
      'en': {'x': 'X'},
      'hi': {'x': 'ह'},
    }, locale: mine);
    expect(u('x'), 'ह');
    expect(u.locales, ['en', 'hi']);
  });
}
