import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AlarmSettingsScreen extends StatefulWidget {
  const AlarmSettingsScreen({super.key});

  @override
  State<AlarmSettingsScreen> createState() => _AlarmSettingsScreenState();
}

class _AlarmSettingsScreenState extends State<AlarmSettingsScreen> {
  static const MethodChannel _ch = MethodChannel('studysync/alarm');
  List<Map<String, String>> _tones = <Map<String, String>>[];
  String? _selectedUri;
  bool _loading = true;
  String _name = 'Study alarm';
  Future<void> _rename() async {
    var draft = _name;
    final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                scrollable: true,
                title: const Text('Alarm name'),
                content: TextFormField(
                    initialValue: _name,
                    autofocus: true,
                    maxLength: 40,
                    onChanged: (s) => draft = s.trim(),
                    decoration: const InputDecoration(
                        helperText: 'Shown on this phone and lock screen')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(
                          ctx, draft.isEmpty ? 'Study alarm' : draft),
                      child: const Text('Save'))
                ]));
    if (name == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('alarm_name', name);
    if (mounted) setState(() => _name = name);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? saved = prefs.getString('alarm_tone_uri');
    List<Map<String, String>> tones = <Map<String, String>>[];
    try {
      final List<dynamic> raw =
          await _ch.invokeMethod<List<dynamic>>('getRingtones') ?? <dynamic>[];
      tones =
          raw.map((dynamic e) => Map<String, String>.from(e as Map)).toList();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _name = prefs.getString('alarm_name') ?? 'Study alarm';
      _tones = tones;
      _selectedUri = saved;
      _loading = false;
    });
  }

  Future<void> _select(String? uri) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (uri == null) {
      await prefs.remove('alarm_tone_uri');
    } else {
      await prefs.setString('alarm_tone_uri', uri);
    }
    setState(() => _selectedUri = uri);
  }

  Future<void> _test() async {
    await _ch.invokeMethod('play', <String, dynamic>{'uri': _selectedUri});
    await Future<void>.delayed(const Duration(seconds: 3));
    await _ch.invokeMethod('stop');
  }

  Future<void> _spotify() async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Spotify alarm'),
        content: const Text(
          'Spotify alarm playback needs a Spotify Premium account and the Spotify app. '
          'This option is not wired yet. For now, pick a system alarm tone above.',
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set alarm tone')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  ListTile(
                      title: const Text('Alarm name'),
                      subtitle: Text(_name),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: _rename),
                  const Divider(),
                  RadioListTile<String?>(
                    value: null,
                    groupValue: _selectedUri,
                    title: const Text('Default alarm'),
                    onChanged: (String? v) => _select(v),
                  ),
                  ..._tones
                      .map((Map<String, String> t) => RadioListTile<String?>(
                            value: t['uri'],
                            groupValue: _selectedUri,
                            title: Text(t['title'] ?? 'Tone'),
                            onChanged: (String? v) => _select(v),
                          )),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.music_note),
                    title: const Text('Use Spotify'),
                    subtitle: const Text('Connect a Spotify track'),
                    onTap: _spotify,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _test,
                    child: const Text('Test alarm (3s)'),
                  ),
                ],
              ),
      ),
    );
  }
}
