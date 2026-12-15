import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../application/auth_controller.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _username.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final AuthController controller = ref.read(authControllerProvider.notifier);
    final String tz = DateTime.now().timeZoneName.isEmpty ? 'UTC' : _ianaGuess();
    await controller.register(
      email: _email.text,
      username: _username.text,
      displayName: _name.text,
      password: _password.text,
      timezone: tz,
    );
  }

  /// Flutter gives an abbreviation on some devices. Fall back to the offset zone.
  String _ianaGuess() {
    final Duration offset = DateTime.now().timeZoneOffset;
    if (offset == Duration.zero) return 'UTC';
    final int hours = offset.inHours;
    final int minutes = offset.inMinutes.abs() % 60;
    return 'Etc/GMT${hours >= 0 ? '-' : '+'}$hours';
    // The backend validates the zone and falls back to UTC if unknown.
  }

  @override
  Widget build(BuildContext context) {
    final AuthState state = ref.watch(authControllerProvider);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.pop()),
        title: const Text('New account'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Display name'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _username,
                decoration: const InputDecoration(labelText: 'Username', hintText: 'lowercase, no spaces'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password', hintText: 'at least 8 characters'),
                onSubmitted: (_) => _submit(),
              ),
              if (state.error != null) ...<Widget>[
                const SizedBox(height: 16),
                Text(state.error!, style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: 28),
              FilledButton(
                onPressed: state.busy ? null : _submit,
                child: state.busy
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Create account'),
              ),
              const SizedBox(height: 12),
              Text('By using StudySync you study more. That is all we ask.',
                  style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
