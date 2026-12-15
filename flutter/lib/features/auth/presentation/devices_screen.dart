import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../application/auth_controller.dart';
import '../data/auth_models.dart';
import '../data/auth_repository.dart';

final FutureProvider<List<DeviceInfo>> devicesProvider = FutureProvider<List<DeviceInfo>>((Ref ref) {
  return ref.watch(authRepositoryProvider).devices();
});

class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<DeviceInfo>> devices = ref.watch(devicesProvider);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Devices')),
      body: devices.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace s) => Center(child: Text('$e', style: theme.textTheme.bodyMedium)),
        data: (List<DeviceInfo> rows) => ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(),
          itemBuilder: (BuildContext context, int index) {
            final DeviceInfo d = rows[index];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(d.name, style: theme.textTheme.titleLarge),
              subtitle: Text(
                '${d.platform} - ${d.current ? 'this phone' : (d.lastActiveAt?.toLocal().toString() ?? 'unknown')}',
                style: theme.textTheme.bodyMedium,
              ),
              trailing: d.current
                  ? Icon(Icons.check, color: theme.colorScheme.onSurface)
                  : TextButton(
                      onPressed: () async {
                        await ref.read(authRepositoryProvider).revokeDevice(d.deviceId);
                        ref.invalidate(devicesProvider);
                      },
                      child: const Text('Log out'),
                    ),
            );
          },
        ),
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.all(20),
        child: OutlinedButton.icon(
          onPressed: () => ref.read(authControllerProvider.notifier).logout(),
          icon: const Icon(Icons.logout),
          label: const Text('Sign out on this phone'),
        ),
      ),
      backgroundColor: theme.scaffoldBackgroundColor,
    );
  }
}
