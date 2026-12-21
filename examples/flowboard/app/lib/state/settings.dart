import 'package:flutter_lucia/flutter_lucia.dart';

import '../ui/theme.dart';

typedef SettingsData = ({Accent accent, bool quickFocus});

/// Device settings, kept across restarts.
final class Settings extends Store<SettingsData> with Persist<SettingsData> {
  Settings() : super((accent: Accent.teal, quickFocus: false));

  void setAccent(Accent accent) =>
      set((accent: accent, quickFocus: state.quickFocus));

  void setQuickFocus(bool on) => set((accent: state.accent, quickFocus: on));

  @override
  String get persistKey => 'flowboard.settings';

  @override
  Object? toJson(SettingsData state) => {
    'accent': state.accent.name,
    'quickFocus': state.quickFocus,
  };

  @override
  SettingsData fromJson(Object? json) {
    final map = json! as Map<String, dynamic>;
    return (
      accent: Accent.values.byName(map['accent'] as String),
      quickFocus: map['quickFocus'] as bool,
    );
  }
}
