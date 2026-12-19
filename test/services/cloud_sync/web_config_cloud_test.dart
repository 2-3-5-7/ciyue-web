import "dart:io";
import "dart:typed_data";

import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/repositories/web_dictionary_defaults.dart";
import "package:ciyue/services/cloud_sync/file_store.dart";
import "package:ciyue/services/cloud_sync/web_config_cloud.dart";
import "package:ciyue/services/cloud_sync/web_settings.dart";
import "package:ciyue/services/lemma.dart";
import "package:dio/dio.dart" show ProgressCallback;
import "package:drift/drift.dart" show driftRuntimeOptions;
import "package:drift/native.dart";
import "package:flutter_test/flutter_test.dart";

class _Device {
  final String name;
  final AppDatabase db = AppDatabase(NativeDatabase.memory());
  final WebDictionaryStore store = WebDictionaryStore.memory();
  final WebSyncPrefs prefs = WebSyncPrefs.memory();
  var minutes = 0;

  _Device(this.name);

  WebDictionaryService get service => WebDictionaryService(db, store);

  WebSettingsSource get source => AppWebSettingsSource(
    db: db,
    store: store,
    preferences: prefs,
    currentGroupId: () => -1,
  );

  WebConfigCloud cloud(CloudFileStore files) => WebConfigCloud(
    fileStore: files,
    remoteRoot: "/ciyue",
    source: source,
    device: name,
    clock: () => DateTime.utc(2026, 12, 19, 8, minutes++),
  );

  Future<List<String>> names() async => [
    for (final d in await service.list()) d.name,
  ];
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late _MemoryCloudFileStore files;
  late _Device phone;
  late _Device desktop;

  setUp(() {
    files = _MemoryCloudFileStore();
    phone = _Device("小米 14");
    desktop = _Device("DESKTOP-ZACK");
  });

  tearDown(() async {
    await phone.db.close();
    await desktop.db.close();
  });

  test("upload then download copies everything", () async {
    final added = await addPnlDefaults(
      desktop.service,
      DictGroupDao(desktop.db),
    );
    await desktop.prefs.set(
      presetRulesPrefsKey,
      encodePresetRules(added.presets),
    );
    await desktop.prefs.set(lemmaServicePrefsKey, suggestedLemmaService);
    await desktop.prefs.set(webDictionaryMaxLivePrefsKey, 4);
    await desktop.cloud(files).upload();

    final pons = parseDictionariezJson(pnlDefaultDictionariesJson)
        .dictionaries
        .first;
    await phone.service.create("Mine", pons.config);

    final cloud = phone.cloud(files);
    final versions = await cloud.versions();
    expect(versions, hasLength(1));
    expect(versions.single.device, "DESKTOP-ZACK");
    final snapshot = await cloud.read(versions.single);
    expect(await cloud.removedBy(snapshot), ["dict:Mine"]);
    expect(await cloud.apply(snapshot), isTrue);

    expect(await phone.names(), await desktop.names());
    expect(phone.prefs.get(lemmaServicePrefsKey), suggestedLemmaService);
    // How many pages load at once stays per device.
    expect(phone.prefs.get(webDictionaryMaxLivePrefsKey), isNull);
    final groups = await DictGroupDao(phone.db).getAllGroups();
    expect(
      groups.map((g) => g.name),
      containsAll(pnlDefaultPresets.map((p) => p.name)),
    );

    // The phone now matches: downloading again changes nothing.
    expect(exactWebSettingsTarget(snapshot, await phone.source.read()), {});
  });

  test("keeps the latest upload and three older ones", () async {
    final cloud = phone.cloud(files);
    for (var i = 0; i < 6; i++) {
      await phone.prefs.set(lemmaServicePrefsKey, "https://x$i/?w=<word>");
      await cloud.upload();
    }
    final versions = await cloud.versions();
    expect(versions, hasLength(keptWebConfigVersions));
    expect(versions.first.time.isAfter(versions.last.time), isTrue);
    expect(versions.every((v) => v.device == "小米 14"), isTrue);

    // An older version brings back what was set then.
    final older = await cloud.read(versions[2]);
    await desktop.cloud(files).apply(older);
    expect(desktop.prefs.get(lemmaServicePrefsKey), "https://x3/?w=<word>");
  });

  test("ignores other files in the folder", () async {
    await phone.cloud(files).upload();
    files.files["/ciyue/sync/web-config/notes.txt"] = Uint8List(1);
    expect(await phone.cloud(files).versions(), hasLength(1));
  });
}

class _MemoryCloudFileStore implements CloudFileStore {
  final Map<String, Uint8List> files = {};

  @override
  Future<void> ensureDirectory(String remotePath) async {}

  @override
  Future<List<CloudFileEntry>> listDirectory(String remotePath) async {
    final prefix = remotePath.endsWith("/") ? remotePath : "$remotePath/";
    return [
      for (final path in files.keys)
        if (path.startsWith(prefix) &&
            !path.substring(prefix.length).contains("/"))
          CloudFileEntry(
            name: path.substring(prefix.length),
            path: path,
            isDirectory: false,
            sizeBytes: files[path]!.length,
          ),
    ];
  }

  @override
  Future<void> downloadFile(
    String remotePath,
    File destination, {
    ProgressCallback? onReceiveProgress,
  }) async {
    final bytes = files[remotePath];
    if (bytes == null) {
      throw FileSystemException("Remote file not found", remotePath);
    }
    await destination.writeAsBytes(bytes);
  }

  @override
  Future<void> uploadFile(
    String remotePath,
    File source, {
    ProgressCallback? onSendProgress,
  }) async {
    files[remotePath] = await source.readAsBytes();
  }

  @override
  Future<void> deleteFile(String remotePath) async {
    files.remove(remotePath);
  }

  @override
  Future<void> close() async {}
}
