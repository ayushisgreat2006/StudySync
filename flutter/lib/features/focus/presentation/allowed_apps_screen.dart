import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/platform/app_blocker.dart';

class AllowedAppsScreen extends StatefulWidget {
  const AllowedAppsScreen({super.key});

  @override
  State<AllowedAppsScreen> createState() => _AllowedAppsScreenState();
}

class _AllowedAppsScreenState extends State<AllowedAppsScreen> {
  static const MethodChannel _ch = MethodChannel('studysync/apps');
  List<Map<String, String>> _apps = <Map<String, String>>[];
  Set<String> _allowed = <String>{};
  bool _loading = true;
  bool _hasPermission = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final List<dynamic> raw = await _ch.invokeMethod<List<dynamic>>('getInstalledApps') ?? <dynamic>[];
      final List<Map<String, String>> apps =
          raw.map((dynamic e) => Map<String, String>.from(e as Map)).toList();
      final List<dynamic> allowedRaw = await _ch.invokeMethod<List<dynamic>>('getAllowed') ?? <dynamic>[];
      final Set<String> allowed = allowedRaw.map((dynamic e) => e.toString()).toSet();
      final bool perm = await _ch.invokeMethod<bool>('hasUsagePermission') ?? false;
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _allowed = allowed;
        _hasPermission = perm;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _toggle(String pkg, bool value) async {
    setState(() {
      if (value) {
        _allowed.add(pkg);
      } else {
        _allowed.remove(pkg);
      }
    });
    await _ch.invokeMethod('setAllowed', <String, dynamic>{'packages': _allowed.toList()});
  }

  Future<void> _requestPermission() async {
    await _ch.invokeMethod('requestUsagePermission');
    await Future<void>.delayed(const Duration(seconds: 1));
    final bool perm = await _ch.invokeMethod<bool>('hasUsagePermission') ?? false;
    if (mounted) setState(() => _hasPermission = perm);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Allowed apps')),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            if (!_hasPermission)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Card(
                  color: Colors.orange.shade100,
                  child: ListTile(
                    title: const Text('Usage access needed'),
                    subtitle: const Text('Grant usage access so StudySync can detect the foreground app.'),
                    trailing: FilledButton(
                      onPressed: _requestPermission,
                      child: const Text('Grant'),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        final bool ok = await AppBlocker.start();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(ok ? 'Focus mode started' : 'Could not start focus mode')),
                          );
                        }
                      },
                      child: const Text('Start focus'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final bool ok = await AppBlocker.stop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(ok ? 'Focus mode stopped' : 'Could not stop focus mode')),
                          );
                        }
                      },
                      child: const Text('Stop focus'),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'While the timer runs, only the apps below stay usable. StudySync itself is always allowed.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _apps.length,
                itemBuilder: (BuildContext context, int i) {
                  final Map<String, String> app = _apps[i];
                  final String pkg = app['package']!;
                  return CheckboxListTile(
                    value: _allowed.contains(pkg),
                    title: Text(app['name']!),
                    subtitle: Text(pkg, style: const TextStyle(fontSize: 11)),
                    onChanged: (bool? v) => _toggle(pkg, v ?? false),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
