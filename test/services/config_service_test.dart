import 'package:bluepills/services/config_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('configListenable notifies when the language changes', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ConfigService();
    await service.init();

    final seen = <String?>[];
    void listener() => seen.add(service.configListenable.value.languageCode);
    service.configListenable.addListener(listener);
    addTearDown(() => service.configListenable.removeListener(listener));

    await service.updateLanguage('fi');

    expect(seen, ['fi']);
    expect(service.config.languageCode, 'fi');
  });
}
