import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/api/settings_store.dart';

void main() {
  late Directory directory;
  late SettingsStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('settings_store_test_');
    store = SettingsStore(directoryProvider: () async => directory);
  });
  tearDown(() async => directory.delete(recursive: true));

  test('overlapping updates all persist', () async {
    await Future.wait([
      store.saveLanguage('en'),
      store.saveThemeMode('dark'),
      store.saveMap3dEnabled(false),
      store.saveVoiceGuidanceEnabled(false),
    ]);
    final loaded =
        await SettingsStore(directoryProvider: () async => directory).load();
    expect(loaded.languageCode, 'en');
    expect(loaded.themeModeName, 'dark');
    expect(loaded.map3dEnabled, isFalse);
    expect(loaded.voiceGuidanceEnabled, isFalse);
  });

  test('a write left unfinished by a killed app keeps the previous settings',
      () async {
    await store.saveThemeMode('dark');
    // A process killed while writing leaves only the temporary file behind.
    await File('${directory.path}/settings.json.tmp')
        .writeAsString('{"themeMode": "li');
    expect((await store.load()).themeModeName, 'dark');
    await store.saveLanguage('en');
    final loaded = await store.load();
    expect(loaded.themeModeName, 'dark');
    expect(loaded.languageCode, 'en');
    expect(File('${directory.path}/settings.json.tmp').existsSync(), isFalse);
  });

  test('a failing write leaves the stored settings intact and later recovers',
      () async {
    await store.saveThemeMode('dark');
    // Force the write to fail before anything reaches settings.json.
    final blocker =
        await Directory('${directory.path}/settings.json.tmp').create();
    await expectLater(store.saveThemeMode('light'), throwsA(anything));
    expect((await store.load()).themeModeName, 'dark');
    await blocker.delete();
    await store.saveThemeMode('light');
    expect((await store.load()).themeModeName, 'light');
  });

  test('legacy settings migrate into the atomic settings file', () async {
    await File('${directory.path}/map_ui_prefs.json')
        .writeAsString('{"showZoomButtons": false, "sidePanelEdge": "left"}');
    final migrated = await store.load();
    expect(migrated.showZoomButtons, isFalse);
    expect(migrated.sidePanelEdgeName, 'left');
    expect(File('${directory.path}/map_ui_prefs.json').existsSync(), isFalse);
    expect((await store.load()).sidePanelEdgeName, 'left');
  });
}
