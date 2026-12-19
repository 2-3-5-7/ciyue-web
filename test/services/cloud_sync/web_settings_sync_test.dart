import "dart:io";
import "dart:typed_data";

import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/repositories/web_dictionary_defaults.dart";
import "package:ciyue/services/cloud_sync/file_store.dart";
import "package:ciyue/services/cloud_sync/web_settings_sync.dart";
import "package:ciyue/services/lemma.dart";
import "package:dio/dio.dart" show ProgressCallback;
import "package:drift/drift.dart" show driftRuntimeOptions;
import "package:drift/native.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path/path.dart" as p;

WebSyncRecord _record(Map<String, dynamic>? data, int at, String device) =>
    WebSyncRecord(data: data, at: at, device: device);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group("mergeWebSyncRecords", () {
    test("a change here gets a new record", () {
      final merged = mergeWebSyncRecords(
        local: {
          "dict:A": {"url": "new"},
        },
        base: {
          "dict:A": _record({"url": "old"}, 1, "b"),
        },
        remotes: const [],
        deviceId: "a",
        now: 5,
      );
      expect(merged["dict:A"], _record({"url": "new"}, 5, "a"));
    });

    test("no change here takes the newest record from elsewhere", () {
      final merged = mergeWebSyncRecords(
        local: {
          "dict:A": {"url": "old"},
        },
        base: {
          "dict:A": _record({"url": "old"}, 1, "b"),
        },
        remotes: [
          {
            "dict:A": _record({"url": "other"}, 3, "c"),
          },
          {
            "dict:A": _record({"url": "older"}, 2, "d"),
          },
        ],
        deviceId: "a",
        now: 5,
      );
      expect(merged["dict:A"]!.data, {"url": "other"});
    });

    test("a deletion here leaves a record without data", () {
      final merged = mergeWebSyncRecords(
        local: const {},
        base: {
          "dict:A": _record({"url": "old"}, 1, "b"),
        },
        remotes: const [],
        deviceId: "a",
        now: 5,
      );
      expect(merged["dict:A"]!.deleted, isTrue);
      expect(merged["dict:A"]!.at, 5);
    });

    test("a deletion elsewhere reaches this device", () {
      final merged = mergeWebSyncRecords(
        local: {
          "dict:A": {"url": "old"},
        },
        base: {
          "dict:A": _record({"url": "old"}, 1, "b"),
        },
        remotes: [
          {"dict:A": _record(null, 4, "b")},
        ],
        deviceId: "a",
        now: 5,
      );
      expect(merged["dict:A"]!.deleted, isTrue);
    });

    test("a change here keeps the time it was made", () {
      final merged = mergeWebSyncRecords(
        local: {
          "dict:A": {"url": "mine"},
        },
        base: {
          "dict:A": _record({"url": "old"}, 1, "b"),
        },
        remotes: [
          {
            "dict:A": _record({"url": "theirs"}, 30, "c"),
          },
        ],
        deviceId: "a",
        now: 50,
        editedAt: {"dict:A": 20},
      );
      // Edited at 20 here, at 30 there: theirs is the later edit.
      expect(merged["dict:A"]!.data, {"url": "theirs"});
    });

    test("key order does not count as a change", () {
      final merged = mergeWebSyncRecords(
        local: {
          "dict:A": {"b": 2, "a": 1},
        },
        base: {
          "dict:A": _record({"a": 1, "b": 2}, 1, "b"),
        },
        remotes: const [],
        deviceId: "a",
        now: 5,
      );
      expect(merged["dict:A"]!.at, 1);
    });
  });

  group("WebSettingsSync between two devices", () {
    late _MemoryCloudFileStore cloud;
    late Directory temp;
    late _Device a;
    late _Device b;

    setUp(() async {
      cloud = _MemoryCloudFileStore();
      temp = await Directory.systemTemp.createTemp("web-sync-test-");
      a = _Device("device-a", temp, cloud);
      b = _Device("device-b", temp, cloud);
    });

    tearDown(() async {
      await a.db.close();
      await b.db.close();
      await temp.delete(recursive: true);
    });

    test("built-in dictionaries, presets and the lemma service reach the other device", () async {
      final added = await addPnlDefaults(a.service, DictGroupDao(a.db));
      await a.prefs.set(presetRulesPrefsKey, encodePresetRules(added.presets));
      await a.prefs.set(lemmaServicePrefsKey, suggestedLemmaService);
      await a.prefs.set(webDictionaryMaxLivePrefsKey, 3);

      expect(await a.sync(), isFalse);
      expect(await b.sync(), isTrue);

      final dicts = await b.service.list();
      expect(dicts, hasLength(21));
      final pons = dicts.firstWhere((d) => d.name == "PONS (DE-EN)");
      expect(
        pons.config.urlFor("Häuser"),
        "https://en.pons.com/translate/german-english/H%C3%A4user",
      );

      final groups = DictGroupDao(b.db);
      final rules = decodePresetRules(
        b.prefs.get(presetRulesPrefsKey) as String?,
      );
      final names = {for (final d in dicts) d.id: d.name};
      for (final preset in pnlDefaultPresets) {
        final group = (await groups.getAllGroups()).firstWhere(
          (g) => g.name == preset.name,
        );
        expect(rules[group.id], preset.rule, reason: preset.name);
        final members = [
          for (final id in await groups.getDictIds(group.id)) names[id],
        ];
        expect(members, preset.dictionaries, reason: preset.name);
      }

      expect(b.prefs.get(lemmaServicePrefsKey), suggestedLemmaService);
      // How many pages load at once stays per device.
      expect(b.prefs.get(webDictionaryMaxLivePrefsKey), isNull);

      // Nothing new: a second round changes nothing anywhere.
      expect(await a.sync(), isFalse);
      expect(await b.sync(), isFalse);
    });

    test("an edit and a deletion travel back", () async {
      await addPnlDefaults(a.service, DictGroupDao(a.db));
      await a.sync();
      await b.sync();

      final onB = {for (final d in await b.service.list()) d.name: d};
      await b.service.delete(onB["Duden (DE-DE)"]!.id);
      final dwds = onB["DWDS (DE-DE)"]!;
      await b.service.update(
        dwds.id,
        dwds.name,
        dwds.config.copyWith(lemma: false),
      );
      await b.sync();
      expect(await a.sync(), isTrue);

      final onA = {for (final d in await a.service.list()) d.name: d};
      expect(onA.containsKey("Duden (DE-DE)"), isFalse);
      expect(onA["DWDS (DE-DE)"]!.config.lemma, isFalse);
    });

    test("the later edit wins, not the later sync", () async {
      await addPnlDefaults(a.service, DictGroupDao(a.db));
      await a.sync(at: 100);
      await b.sync(at: 110);
      Future<void> setCss(_Device device, String css) async {
        final dwds = (await device.service.list()).firstWhere(
          (d) => d.name == "DWDS (DE-DE)",
        );
        await device.store.put(dwds.id, dwds.config.copyWith(css: css));
      }

      await setCss(b, "/* b */");
      await b.stamp(200);
      await setCss(a, "/* a */");
      await a.stamp(300);
      // a edited last but syncs first; b syncs after it.
      await a.sync(at: 400);
      await b.sync(at: 500);
      await a.sync(at: 600);
      for (final device in [a, b]) {
        final dwds = (await device.service.list()).firstWhere(
          (d) => d.name == "DWDS (DE-DE)",
        );
        expect(dwds.config.css, "/* a */", reason: device.id);
      }
    });

    test("both devices adding the built-ins do not duplicate them", () async {
      await addPnlDefaults(a.service, DictGroupDao(a.db));
      await addPnlDefaults(b.service, DictGroupDao(b.db));
      await a.sync();
      await b.sync();
      await a.sync();
      expect(await a.service.list(), hasLength(21));
      expect(await b.service.list(), hasLength(21));
    });

    test("a preset keeps members that only another device has", () async {
      // A local (file) dictionary that exists only on device a.
      final listA = DictionaryListDao(a.db);
      final local = await listA.add("/dicts/duden.mdx", "Duden MDX");
      await addPnlDefaults(a.service, DictGroupDao(a.db));
      final ponsA = (await a.service.list()).first.id;
      final groupA = await DictGroupDao(a.db).addGroup("Mix", [local, ponsA]);
      await a.prefs.set(
        presetRulesPrefsKey,
        encodePresetRules({groupA: const PresetRule(auto: true)}),
      );
      await a.sync();
      await b.sync();

      final groupB = (await DictGroupDao(
        b.db,
      ).getAllGroups()).firstWhere((g) => g.name == "Mix");
      expect(await DictGroupDao(b.db).getDictIds(groupB.id), hasLength(1));

      // Syncing b again must not drop the MDX dictionary for a.
      await b.sync();
      await a.sync();
      expect(await DictGroupDao(a.db).getDictIds(groupA), [local, ponsA]);
    });
  });
}

class _Device {
  final String id;
  final AppDatabase db = AppDatabase(NativeDatabase.memory());
  final WebDictionaryStore store = WebDictionaryStore.memory();
  final WebSyncPrefs prefs = WebSyncPrefs.memory();
  final Directory temp;
  final CloudFileStore cloud;
  var _clock = 0;

  _Device(this.id, this.temp, this.cloud);

  WebDictionaryService get service => WebDictionaryService(db, store);

  /// Notes edits at [time], as the app does after each change.
  Future<void> stamp(int time) => stampWebSettingsEdits(
    AppWebSettingsSource(
      db: db,
      store: store,
      preferences: prefs,
      currentGroupId: () => -1,
    ),
    prefs,
    now: time,
  );

  Future<bool> sync({int? at}) => WebSettingsSync(
    fileStore: cloud,
    remoteRoot: "/ciyue",
    deviceId: id,
    baseFile: File(p.join(temp.path, "$id.json")),
    source: AppWebSettingsSource(
      db: db,
      store: store,
      preferences: prefs,
      currentGroupId: () => -1,
    ),
    preferences: prefs,
    clock: () => at ?? (_clock += 10),
  ).sync();
}

class _MemoryCloudFileStore implements CloudFileStore {
  final Map<String, Uint8List> files = {};
  final Set<String> directories = {};

  @override
  Future<void> ensureDirectory(String remotePath) async {
    directories.add(remotePath);
  }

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
    await destination.parent.create(recursive: true);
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
