import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/api.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// Sign in, or create an account.
class SignInScreen extends StatefulWidget {
  const SignInScreen(this.app, {super.key});

  final App app;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final session = widget.app.session;
    if (_creating) {
      session.signUp(_name.text.trim(), _email.text.trim(), _password.text);
    } else {
      session.signIn(_email.text.trim(), _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.app.session;
    final text = Theme.of(context).textTheme;
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Entrance(child: _Logo()),
                      const SizedBox(height: 28),
                      Entrance(
                        index: 1,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...previous, ?current],
                          ),
                          transitionBuilder: (child, a) => FadeTransition(
                            opacity: a,
                            child: SlideTransition(
                              position: Tween(
                                begin: const Offset(0, 0.2),
                                end: Offset.zero,
                              ).animate(a),
                              child: child,
                            ),
                          ),
                          child: Text(
                            _creating ? 'Create your account' : 'Welcome back',
                            key: ValueKey(_creating),
                            style: text.displaySmall,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Entrance(
                        index: 2,
                        child: Text(
                          'Plan the work, move the cards, keep focus.',
                          style: text.bodyLarge?.copyWith(color: Palette.muted),
                        ),
                      ),
                      const SizedBox(height: 28),
                      Entrance(
                        index: 3,
                        child: Panel(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AnimatedSize(
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOutCubic,
                                child: _creating
                                    ? Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 14,
                                        ),
                                        child: TextFormField(
                                          key: const Key('name'),
                                          controller: _name,
                                          textInputAction: TextInputAction.next,
                                          decoration: const InputDecoration(
                                            labelText: 'Name',
                                          ),
                                          validator: (v) =>
                                              (v ?? '').trim().isEmpty
                                              ? 'Enter your name'
                                              : null,
                                        ),
                                      )
                                    : const SizedBox(width: double.infinity),
                              ),
                              TextFormField(
                                key: const Key('email'),
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  labelText: 'Email',
                                ),
                                validator: (v) => (v ?? '').contains('@')
                                    ? null
                                    : 'Enter a valid email',
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                key: const Key('password'),
                                controller: _password,
                                obscureText: true,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _submit(),
                                decoration: const InputDecoration(
                                  labelText: 'Password',
                                ),
                                validator: (v) => (v ?? '').length < 8
                                    ? 'At least 8 characters'
                                    : null,
                              ),
                              Watch((_) {
                                final failed = _creating
                                    ? session.signingUp.state
                                    : session.signingIn.state;
                                return AnimatedSize(
                                  duration: const Duration(milliseconds: 200),
                                  child: failed is AsyncError<void>
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 14,
                                          ),
                                          child: Text(
                                            describe(failed.error),
                                            key: const Key('auth-error'),
                                            style: const TextStyle(
                                              color: Palette.danger,
                                            ),
                                          ),
                                        )
                                      : const SizedBox(width: double.infinity),
                                );
                              }),
                              const SizedBox(height: 20),
                              Watch(
                                (_) => GradientButton(
                                  key: const Key('submit'),
                                  label: _creating
                                      ? 'Create account'
                                      : 'Sign in',
                                  busy:
                                      session.signingIn.isRunning ||
                                      session.signingUp.isRunning,
                                  onPressed: _submit,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextButton(
                        key: const Key('switch-mode'),
                        onPressed: () => setState(() {
                          _creating = !_creating;
                          session.signingIn.reset();
                          session.signingUp.reset();
                        }),
                        child: Text(
                          _creating
                              ? 'I have an account'
                              : 'New here? Create an account',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          gradient: Palette.gradient,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.view_kanban_rounded, color: Palette.background),
      ),
      const SizedBox(width: 12),
      const Text(
        'Flowboard',
        style: TextStyle(
          fontFamily: heading,
          fontWeight: FontWeight.w800,
          fontSize: 22,
        ),
      ),
    ],
  );
}
