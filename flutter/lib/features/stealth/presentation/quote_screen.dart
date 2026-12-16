import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/application/auth_controller.dart';

import '../data/quotes.dart';

/// The hidden door. Nothing here hints that a chat exists.
/// Tap the lock icon -> quote card -> double tap -> password.
class QuoteScreen extends ConsumerStatefulWidget {
  const QuoteScreen({super.key});

  @override
  ConsumerState<QuoteScreen> createState() => _QuoteScreenState();
}

class _QuoteScreenState extends ConsumerState<QuoteScreen> {
  bool _asking = false;
  final TextEditingController _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _openPasswordSheet() async {
    final DateTime lastTap = _lastTap;
    if (DateTime.now().difference(lastTap).inMilliseconds > 400) {
      _lastTap = DateTime.now();
      return;
    }
    setState(() {
      _asking = true;
      _error = null;
    });
  }

  DateTime _lastTap = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _submit() async {
    final String password = _password.text;
    if (password.isEmpty) return;
    final String? mode = await ref
        .read(authControllerProvider.notifier)
        .verifyChatPassword(password);
    if (!mounted) return;
    if (mode == null) {
      // Wrong password: stay on the quote. No hint, no shake.
      setState(() => _error = ' ');
      _password.clear();
      return;
    }
    _password.clear();
    // ChatController checks the pair lock before it opens history.
    setState(() => _asking = false);
    await ref
        .read(secureStoreProvider)
        .markChatUnlocked(decoy: mode == 'decoy');
    if (!mounted) return;
    context.push('/chat');
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String quote = Quotes.ofDay(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('Focus'),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: AppTheme.motion,
          child: _asking ? _passwordView(theme) : _quoteView(theme, quote),
        ),
      ),
    );
  }

  Widget _quoteView(ThemeData theme, String quote) {
    return GestureDetector(
      key: const ValueKey<String>('quote'),
      onTap: _openPasswordSheet,
      behavior: HitTestBehavior.opaque,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text('“',
                  style: TextStyle(
                      fontSize: 72,
                      height: 1,
                      color: theme.colorScheme.secondary)),
              const SizedBox(height: 8),
              Text(
                quote,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium
                    ?.copyWith(fontSize: 26, height: 1.35),
              ),
              const SizedBox(height: 40),
              Text('DAILY FOCUS', style: theme.textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }

  Widget _passwordView(ThemeData theme) {
    return Padding(
      key: const ValueKey<String>('password'),
      padding: const EdgeInsets.symmetric(horizontal: 30),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text('Enter password', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 20),
          TextField(
            controller: _password,
            autofocus: true,
            obscureText: true,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 20,
            child: _error == null || _error!.isEmpty
                ? null
                : Text(
                    _error == ' ' ? ' ' : _error!,
                    style: theme.textTheme.bodyMedium,
                  ),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _submit, child: const Text('Open')),
          TextButton(
            onPressed: () => setState(() => _asking = false),
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }
}
