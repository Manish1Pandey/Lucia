// Finding a function literal in source text, for hot reload of inline
// Derived formulas (lib/src/hot/lambda_source.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/src/hot/lambda_source.dart';

String? at(String src, String marker) => lambdaAt(src, src.indexOf(marker));

void main() {
  group('lambdaAt', () {
    test('an arrow literal ends at the closing bracket of the call', () {
      expect(at('final d = Derived(() => a * 2);', '()'), '() => a * 2');
    });

    test('an arrow literal ends before a named argument', () {
      expect(at('Derived(() => f(a, b), equals: eq)', '()'), '() => f(a, b)');
    });

    test('a block literal ends at its closing brace', () {
      const src = 'Derived(() {\n  final v = a;\n  return v + 1;\n});';
      expect(at(src, '()'), '() {\n  final v = a;\n  return v + 1;\n}');
    });

    test('strings, interpolation and comments do not end it early', () {
      const src =
          "Derived(() => '\${a.join(', ')}) }' + r'(' /* ) */ + \"\"\")\"\"\" // )\n  + b)";
      expect(
        at(src, '()'),
        "() => '\${a.join(', ')}) }' + r'(' /* ) */ + \"\"\")\"\"\" // )\n  + b",
      );
    });

    test('nested literals and collections stay inside', () {
      expect(
        at('Derived(() => xs.map((x) => [x, x]).toList())', '()'),
        '() => xs.map((x) => [x, x]).toList()',
      );
    });

    test('identifiers ending in r before a quote are not raw strings', () {
      expect(at("Derived(() => bar + 'x)')", '()'), "() => bar + 'x)'");
    });

    test('anything but a literal is null', () {
      expect(lambdaAt('Derived(named)', 8), isNull);
      expect(lambdaAt('Derived((a) => ', 8), isNull);
      expect(lambdaAt('x', 5), isNull);
    });
  });

  group('LambdaSite', () {
    const old =
        'final a = Derived(() => x * 2);\n'
        'final b = Derived(() => x * 3);\n';

    test('found again after lines are added above it', () {
      final start = old.indexOf('() => x * 3');
      final site = LambdaSite.of(old, start);
      final edited = '// new\n\n$old';
      expect(lambdaAt(edited, site.find(edited)!), '() => x * 3');
    });

    test('found again after its own text changes', () {
      final site = LambdaSite.of(old, old.indexOf('() => x * 2'));
      final edited = old.replaceFirst('x * 2', 'x * 20 + 1');
      expect(lambdaAt(edited, site.find(edited)!), '() => x * 20 + 1');
    });

    test('same code before it on several lines: told apart by order', () {
      const src =
          '  late final t = Derived(() => 1);\n'
          '  late final t = Derived(() => 2);\n';
      final site = LambdaSite.of(src, src.indexOf('() => 2'));
      final edited = 'class A {\n${src.replaceFirst('=> 2', '=> 5')}}';
      expect(lambdaAt(edited, site.find(edited)!), '() => 5');
    });

    test('a literal on its own line is found by the line above', () {
      const src = 'final d = Derived(\n  () => x + 1,\n);\n';
      final site = LambdaSite.of(src, src.indexOf('()'));
      expect(site.ownLine, isTrue);
      final edited = '\n${src.replaceFirst('x + 1', 'x + 2')}';
      expect(lambdaAt(edited, site.find(edited)!), '() => x + 2');
    });

    test('not found when the code before it changed', () {
      final site = LambdaSite.of(old, old.indexOf('() => x * 2'));
      expect(site.find(old.replaceFirst('final a', 'final renamed')), isNull);
    });

    test('not found when a match was added, so the order is unsure', () {
      const src = '  Derived(() => 1),\n';
      final site = LambdaSite.of(src, src.indexOf('()'));
      expect(site.find('$src  Derived(() => 2),\n'), isNull);
    });
  });
}
