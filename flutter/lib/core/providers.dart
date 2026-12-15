import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network/api_client.dart';
import 'network/socket_service.dart';
import 'storage/secure_store.dart';

final Provider<SecureStore> secureStoreProvider = Provider<SecureStore>((Ref ref) => SecureStore());

final Provider<ApiClient> apiClientProvider = Provider<ApiClient>((Ref ref) {
  return ApiClient(ref.watch(secureStoreProvider));
});

final Provider<SocketService> socketServiceProvider = Provider<SocketService>((Ref ref) {
  return SocketService(ref.watch(secureStoreProvider));
});
