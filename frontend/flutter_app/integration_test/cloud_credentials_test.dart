import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('desktop secure storage persists and deletes a session value', (
    _,
  ) async {
    const storage = FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    );
    const freshInstance = FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    );
    final key =
        'led-drawing.integration.${DateTime.now().microsecondsSinceEpoch}';
    try {
      await storage.write(key: key, value: 'integration-test-session');
      expect(await freshInstance.read(key: key), 'integration-test-session');
    } finally {
      await storage.delete(key: key);
    }
    expect(await freshInstance.read(key: key), isNull);
  });
}
