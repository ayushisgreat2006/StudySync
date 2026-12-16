import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studysync/core/network/api_client.dart';
import 'package:studysync/core/storage/secure_store.dart';
import 'package:studysync/features/auth/data/auth_repository.dart';

class _ProfileApi extends Fake implements ApiClient {
  int? failure;
  @override
  Future<Map<String, dynamic>> get(String path,
      {Map<String, dynamic>? query}) async {
    if (failure != null) throw ApiException(failure!, 'failed', 'Failed');
    return {
      'user': {'id': 'alice', 'displayName': 'Alice'}
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'offline profile requires matching session and never overrides rejection',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final api = _ProfileApi();
    final repo = AuthRepository(api, store);
    await store.saveSession(
        access: 'access', refresh: 'refresh', userId: 'alice');
    expect((await repo.me())?.id, 'alice');
    api.failure = 0;
    expect((await repo.me())?.displayName, 'Alice');
    api.failure = 401;
    expect(await store.profile(), isNotNull);
    expect(await repo.me(), isNull);
    expect(await store.profile(), isNull);
    api.failure = null;
    await store.saveSession(
        access: 'access', refresh: 'refresh', userId: 'alice');
    await repo.me();
    api.failure = 0;
    await store.saveSession(access: 'other', refresh: 'other', userId: 'bob');
    expect(await repo.me(), isNull);
    await store.clearSession();
    expect(await store.profile(), isNull);
  });
}
