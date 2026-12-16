import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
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

  bool _busy = false;
  bool _setup = false;

  Future<void> _openPasswordSheet() async {
    if (_busy) return;
    _password.clear();
    setState(() {
      _asking = true;
      _error = null;
      _setup = false;
      _busy = true;
    });
    try {
      final configured =
          await ref.read(authRepositoryProvider).hasChatPassword();
      if (mounted) _setup = !configured;
    } on ApiException {
      // Older servers still accept verification. Setup is never assumed.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final password = _password.text;
    if (password.isEmpty) return;
    if (_setup && password.length < 4) {
      setState(() => _error = 'Use at least four characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authControllerProvider.notifier);
      if (_setup) {
        await auth.setChatPassword(password);
        if (!mounted) return;
        _setup = false;
      }
      final mode = await auth.verifyChatPassword(password);
      if (!mounted) return;
      if (mode == null) {
        _password.clear();
        setState(() => _error = 'Check your password and try again.');
        return;
      }
      await ref
          .read(secureStoreProvider)
          .markChatUnlocked(decoy: mode == 'decoy');
      if (!mounted) return;
      _password.clear();
      setState(() => _asking = false);
      context.push('/chat');
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'chat_setup_required') {
        _password.clear();
        _setup = true;
      } else {
        if (e.statusCode == 409) _setup = false;
        _error = e.statusCode == 0 || e.statusCode >= 500
            ? 'Connection failed. Try again.'
            : e.message;
      }
    } catch (_) {
      if (mounted) _error = 'Could not unlock on this device. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
      onDoubleTap: _openPasswordSheet,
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
    return Center(
        child: SingleChildScrollView(
      key: const ValueKey<String>('password'),
      padding: const EdgeInsets.symmetric(horizontal: 30),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(_setup ? 'Create chat password' : 'Enter password',
              style: theme.textTheme.headlineMedium),
          const SizedBox(height: 20),
          TextField(
            controller: _password,
            enabled: !_busy,
            maxLength: 64,
            autocorrect: false,
            enableSuggestions: false,
            autofocus: true,
            obscureText: true,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          const SizedBox(height: 12),
          if (_setup)
            const Text(
                'Choose a separate password of 4–64 characters. Your sign-in password stays the same.'),
          if (_error != null) Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy
                  ? 'Please wait…'
                  : _setup
                      ? 'Create and open'
                      : 'Open')),
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    _password.clear();
                    setState(() => _asking = false);
                  },
            child: const Text('Back'),
          ),
        ],
      ),
    ));
  }
}
