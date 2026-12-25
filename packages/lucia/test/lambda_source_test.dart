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

    test('commas inside type arguments do not end it', () {
      expect(
        at("Derived(() => <String, int>{'a': x.state})", '()'),
        "() => <String, int>{'a': x.state}",
      );
      expect(
        at('Derived(() => convert<A, B>(x.state))', '()'),
        '() => convert<A, B>(x.state)',
      );
      expect(
        at('Derived(() => Map<String, List<int>>.from(m), equals: eq)', '()'),
        '() => Map<String, List<int>>.from(m)',
      );
    });

    test('type arguments after is / as may be followed by anything', () {
      expect(
        at('Derived(() => raw.state as Map<String, dynamic>?)', '()'),
        '() => raw.state as Map<String, dynamic>?',
      );
      expect(
        at('Derived(() => v.state is Map<String, int> ? 1 : 0)', '()'),
        '() => v.state is Map<String, int> ? 1 : 0',
      );
      expect(
        at('Derived(() => m.state as Map<String, int>? ?? const {}, a: 1)',
            '()'),
        '() => m.state as Map<String, int>? ?? const {}',
      );
      expect(
        at('Derived(() => v.state is Map<String, int> && ok.state)', '()'),
        '() => v.state is Map<String, int> && ok.state',
      );
      expect(
        at('Derived(() => v.state is! core.Map<String, int> == true)', '()'),
        '() => v.state is! core.Map<String, int> == true',
      );
    });

    test('function and record types inside type arguments', () {
      expect(
        at('Derived(() => <Map<String, int> Function()>[f, g], a: 1)', '()'),
        '() => <Map<String, int> Function()>[f, g]',
      );
      expect(
        at('Derived(() => <(int, String)>[(1, s.state)], a: 1)', '()'),
        '() => <(int, String)>[(1, s.state)]',
      );
      expect(
        at('Derived(() => <void Function<T>(T, int)>[f], a: 1)', '()'),
        '() => <void Function<T>(T, int)>[f]',
      );
    });

    test('a comparison is not taken for type arguments', () {
      expect(
        at('Derived(() => a < b, equals: (x, y) => x > y)', '()'),
        '() => a < b',
      );
      expect(at('Derived(() => a < b && c > d)', '()'), '() => a < b && c > d');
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

  group('readsEnclosingLocal', () {
    test('a formula reading only fields, next to a captured parameter', () {
      expect(
        readsEnclosingLocal(
          '() => items.state * 10',
          'Panel(String tag) {\n  callbacks.add(() => print(tag));\n'
              '  built = Derived(;\n}',
        ),
        isFalse,
      );
    });

    test('a formula reading a parameter or a local', () {
      expect(
        readsEnclosingLocal('() => items.state', 'Shaded(Cell<int> items) {}'),
        isTrue,
      );
      expect(
        readsEnclosingLocal('() => n + 1', 'void f() { final n = 2; g(); }'),
        isTrue,
      );
      expect(
        readsEnclosingLocal('() => k * 2', 'build() { int? k; x(); }'),
        isTrue,
      );
      expect(
        readsEnclosingLocal('() => i', 'w() { list.map((i) => i); }'),
        isTrue,
      );
      expect(
        readsEnclosingLocal(r"() => '$tag!'", 'Panel(String tag) {}'),
        isTrue,
      );
      expect(
        readsEnclosingLocal("() => '\${tag.length}'", 'P(String tag) {}'),
        isTrue,
      );
      expect(
        readsEnclosingLocal('() => cb()', 'P(void Function() cb) {}'),
        isTrue,
      );
      expect(
        readsEnclosingLocal(
          '() => format(n.state)',
          'void f() { format(v) => v * 2; g(); }',
        ),
        isTrue,
      );
    });

    test('member access and the literal own locals do not count', () {
      expect(
        readsEnclosingLocal('() => other.tag', 'P(String tag) { f(tag); }'),
        isFalse,
      );
      expect(
        readsEnclosingLocal(
          '() { final v = count.state; return v; }',
          'void f() { onTap(() => count.set(1)); }',
        ),
        isFalse,
      );
      expect(
        readsEnclosingLocal(
          '() => items.state',
          'build(ctx) { return Button(onPressed: () => items.set(1)); }',
        ),
        isFalse,
      );
    });
  });
}
