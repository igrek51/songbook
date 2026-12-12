import 'package:flutter_test/flutter_test.dart';
import 'package:songbook/core/storage/device_identity_service.dart';
import 'package:songbook/platform/secure_kv.dart';

void main() {
  test('generates stable 32-hex device ID and persists across instances', () async {
    final kv = InMemorySecureKvStore();
    final service1 = DeviceIdentityService(kv);

    final id1 = await service1.getOrCreateDeviceId();
    expect(id1.length, 32);
    expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(id1), isTrue);

    final service2 = DeviceIdentityService(kv);
    final id2 = await service2.getOrCreateDeviceId();
    expect(id2, id1);
  });

  test('imports migrated v1 device ID and rejects short invalid IDs', () async {
    final kv = InMemorySecureKvStore();
    final service = DeviceIdentityService(kv);

    expect(await service.setDeviceId('short'), isFalse);
    expect(
      await service.setDeviceId('0123456789abcdef0123456789abcdef'),
      isTrue,
    );
    expect(
      await service.getOrCreateDeviceId(),
      '0123456789abcdef0123456789abcdef',
    );
  });

  test('stores, clears, and redacts secrets safely', () async {
    final kv = InMemorySecureKvStore();
    final service = DeviceIdentityService(kv);

    expect(await service.getAdminToken(), isNull);
    await service.setAdminToken('sb_admin_secret_token_9876');
    expect(await service.getAdminToken(), 'sb_admin_secret_token_9876');

    expect(
      DeviceIdentityService.redactSecret('sb_admin_secret_token_9876'),
      '****9876',
    );
    expect(DeviceIdentityService.redactSecret(null), '<none>');

    await service.setAdminToken('');
    expect(await service.getAdminToken(), isNull);
  });
}
