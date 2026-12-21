import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/api.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'frame.dart';

/// Name, accent colour, focus length and sign-out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen(this.app, {super.key});

  final App app;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _name = TextEditingController(
    text: widget.app.session.user?.name ?? '',
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _rename() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    await widget.app.session.rename(name);
    final result = widget.app.session.renaming.state;
    widget.app.nav.snack(
      result is AsyncError<void> ? describe(result.error) : 'Name saved',
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TabHeader(app: app, title: 'Profile'),
        Expanded(
          child: ContentWidth(
            child: ListView(
              key: const Key('profile-list'),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Entrance(
                  child: Watch((_) {
                    final user = app.session.user;
                    final initial = (user?.name.isNotEmpty ?? false)
                        ? user!.name[0].toUpperCase()
                        : '?';
                    return Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            gradient: Palette.gradient,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            initial,
                            style: const TextStyle(
                              fontFamily: heading,
                              fontWeight: FontWeight.w800,
                              fontSize: 24,
                              color: Palette.background,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user?.name ?? '',
                                key: const Key('profile-name'),
                                style: text.titleLarge,
                              ),
                              Text(user?.email ?? '', style: text.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    );
                  }),
                ),
                const SizedBox(height: 24),
                Entrance(
                  index: 1,
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Display name', style: text.titleMedium),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('rename-field'),
                                controller: _name,
                                onSubmitted: (_) => _rename(),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Watch(
                              (_) => FilledButton(
                                key: const Key('rename'),
                                onPressed: app.session.renaming.isRunning
                                    ? null
                                    : _rename,
                                child: const Text('Save'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Entrance(
                  index: 2,
                  child: Panel(
                    child: Watch((_) {
                      final settings = app.settings.state;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Accent', style: text.titleMedium),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              for (final accent in Accent.values) ...[
                                _Swatch(
                                  accent: accent,
                                  selected: settings.accent == accent,
                                  onTap: () => app.settings.setAccent(accent),
                                ),
                                const SizedBox(width: 14),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Divider(color: Palette.line),
                          SwitchListTile(
                            key: const Key('quick-focus'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Quick focus'),
                            subtitle: const Text(
                              '5-minute sessions instead of 25',
                            ),
                            value: settings.quickFocus,
                            onChanged: app.settings.setQuickFocus,
                          ),
                        ],
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 24),
                Entrance(
                  index: 3,
                  child: OutlinedButton.icon(
                    key: const Key('sign-out'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Palette.danger,
                      side: const BorderSide(color: Palette.line),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: app.session.signOut,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final Accent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = accent == Accent.teal ? Palette.teal : Palette.violet;
    return Pressable(
      key: Key('accent-${accent.name}'),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        width: selected ? 48 : 40,
        height: selected ? 48 : 40,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? Palette.text : Colors.transparent,
            width: 3,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 18),
          ],
        ),
      ),
    );
  }
}
