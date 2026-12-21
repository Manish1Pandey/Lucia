import 'dart:js_interop';

@JS('lbReport')
external void _lbReport(JSString ev);

void report(String line) => _lbReport(_event(line).toJS);

String _event(String line) => switch (line.split(' ').first) {
      'LB_FIRST_FRAME' => 'first',
      'LB_SETTLED' => 'settled',
      'LB_STRESSED' => 'stressed',
      _ => 'stress_settled',
    };
