import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

Future<void> changeChatPassword(BuildContext context, WidgetRef ref) async {
  final values = ['', '', ''];
  String? error;
  var saving = false;
  final api = ref.read(apiClientProvider);
  final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
            Future<void> save() async {
              if (values[0].isEmpty ||
                  values[1].length < 4 ||
                  values[1] != values[2]) {
                update(() => error = values[1] != values[2]
                    ? 'New passwords do not match.'
                    : 'Enter your current password and at least four characters for the new one.');
                return;
              }
              update(() {
                saving = true;
                error = null;
              });
              try {
                await api.patch('/auth/chat-password',
                    body: {'current': values[0], 'password': values[1]});
                if (ctx.mounted) Navigator.pop(ctx, true);
              } on ApiException catch (e) {
                if (ctx.mounted)
                  update(() {
                    saving = false;
                    error = e.message;
                  });
              }
            }

            return AlertDialog(
                scrollable: true,
                title: const Text('Change chat password'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 3; i++)
                    TextField(
                      enabled: !saving,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      maxLength: 64,
                      decoration: InputDecoration(
                          labelText: const [
                            'Current password',
                            'New password',
                            'Confirm new password'
                          ][i],
                          counterText: ''),
                      onChanged: (s) => values[i] = s,
                    ),
                  if (error != null)
                    Text(error!,
                        style:
                            TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ]),
                actions: [
                  TextButton(
                      onPressed: saving ? null : () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: saving ? null : save,
                      child: Text(saving ? 'Saving…' : 'Save'))
                ]);
          }));
  if (done == true && context.mounted)
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Chat password updated')));
}
