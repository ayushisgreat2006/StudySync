import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initial = readTheme(await SharedPreferences.getInstance());
  runApp(ProviderScope(
      overrides: [themeModeProvider.overrideWith((ref) => initial)],
      child: const StudySyncApp()));
}
