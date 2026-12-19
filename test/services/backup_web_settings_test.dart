import "dart:convert";

import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/models/backup/backup.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/repositories/web_dictionary_defaults.dart";
import "package:ciyue/services/backup.dart";
import "package:ciyue/services/cloud_sync/web_settings.dart";
import "package:ciyue/services/lemma.dart";
import "package:drift/drift.dart" show driftRuntimeOptions;
import "package:drift/native.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mockito/mockito.dart";

import "backup_test.mocks.dart";

class _CapturingBackupFileHandler implements BackupFileHandler {
  String? exported;
  String? toImport;

  @override
  bool get isAndroid => false;

  @override
  Future<void> writeAutoExportAndroid(
    String directory,
    String fileName,
    String content,
  ) async => exported = content;

  @override
  Future<void> writeAutoExportDesktop(String path, String content) async =>
      exported = content;

  @override
  Future<void> writeManualExportAndroid(String content) async =>
      exported = content;

  @override
  Future<void> writeManualExportDesktop(String content) async =>
      exported = content;

  @override
  Future<String?> readImportFile() async => toImport;
}

class _Device {
  final AppDatabase db = AppDatabase(NativeDatabase.memory());
  final WebDictionaryStore store = WebDictionaryStore.memory();
  final WebSyncPrefs prefs = WebSyncPrefs.memory();

  WebDictionaryService get service => WebDictionaryService(db, store);

  WebSettingsSource source() => AppWebSettingsSource(
    db: db,
    store: store,
    preferences: prefs,
    currentGroupId: () => -1,
  );

  BackupService backup(_CapturingBackupFileHandler handler) {
    // Only the web settings matter here; the word book and history DAOs
    // are mocks with nothing in them.
    final wordbookDao = MockWordbookDao();
    final wordbookTagsDao = MockWordbookTagsDao();
    final historyDao = MockHistoryDao();
    final writingCheckHistoryDao = MockWritingCheckHistoryDao();
    final translateHistoryDao = MockTranslateHistoryDao();
    when(wordbookDao.getAllWords()).thenAnswer((_) async => <WordbookData>[]);
    when(wordbookTagsDao.getAllTags()).thenAnswer((_) async => <WordbookTag>[]);
    when(historyDao.getAllHistory()).thenAnswer((_) async => <HistoryData>[]);
    when(writingCheckHistoryDao.getAllHistory())
        .thenAnswer((_) async => <WritingCheckHistoryData>[]);
    when(translateHistoryDao.getAllHistory())
        .thenAnswer((_) async => <TranslateHistoryData>[]);
    when(wordbookTagsDao.addAllTags(any)).thenAnswer((_) async {});
    when(historyDao.addAllHistory(any)).thenAnswer((_) async {});
    when(writingCheckHistoryDao.addAllHistory(any)).thenAnswer((_) async {});
    when(translateHistoryDao.addAllHistory(any)).thenAnswer((_) async {});
    return BackupService(
      wordbookDao: wordbookDao,
      wordbookTagsDao: wordbookTagsDao,
      historyDao: historyDao,
      writingCheckHistoryDao: writingCheckHistoryDao,
      translateHistoryDao: translateHistoryDao,
      fileHandler: handler,
      webSettingsSource: source,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group("backup file with web settings", () {
    late _Device from;
    late _Device to;

    setUp(() {
      from = _Device();
      to = _Device();
    });

    tearDown(() async {
      await from.db.close();
      await to.db.close();
    });

    test("export holds them and import restores them", () async {
      final added = await addPnlDefaults(from.service, DictGroupDao(from.db));
      await from.prefs.set(
        presetRulesPrefsKey,
        encodePresetRules(added.presets),
      );
      await from.prefs.set(lemmaServicePrefsKey, suggestedLemmaService);
      await from.prefs.set(presetStudyLanguagePrefsKey, "de");
      await from.prefs.set(webDictionaryMaxLivePrefsKey, 2);

      final handler = _CapturingBackupFileHandler();
      await from.backup(handler).export(autoExport: false, exportFileName: "t");
      final exported = jsonDecode(handler.exported!) as Map<String, dynamic>;
      final settings =
          (exported["ciyueWeb"] as Map<String, dynamic>)["settings"] as Map;
      expect(
        settings.keys.where((k) => "$k".startsWith("dict:")),
        hasLength(21),
      );
      expect(
        settings.keys.where((k) => "$k".startsWith("preset:")),
        hasLength(3),
      );

      handler.toImport = handler.exported;
      await to.backup(handler).import();

      final dicts = await to.service.list();
      expect(dicts, hasLength(21));
      expect(to.prefs.get(lemmaServicePrefsKey), suggestedLemmaService);
      expect(to.prefs.get(presetStudyLanguagePrefsKey), "de");
      // Per device, so not in the backup.
      expect(to.prefs.get(webDictionaryMaxLivePrefsKey), isNull);
      final groups = await DictGroupDao(to.db).getAllGroups();
      expect(
        groups.map((g) => g.name),
        containsAll(pnlDefaultPresets.map((p) => p.name)),
      );

      // Restoring twice adds nothing.
      await to.backup(handler).import();
      expect(await to.service.list(), hasLength(21));
    });

    group("entries the backup lacks", () {
      late _CapturingBackupFileHandler handler;

      setUp(() async {
        await addPnlDefaults(from.service, DictGroupDao(from.db));
        handler = _CapturingBackupFileHandler();
        await from
            .backup(handler)
            .export(autoExport: false, exportFileName: "t");
        handler.toImport = handler.exported;
        final pons = parseDictionariezJson(pnlDefaultDictionariesJson)
            .dictionaries
            .first;
        await to.service.create("Mine", pons.config);
        await to.prefs.set(lemmaServicePrefsKey, suggestedLemmaService);
      });

      test("restoring exactly deletes them after asking", () async {
        List<String>? asked;
        await to
            .backup(handler)
            .import(
              chooseWebRestore: (removed) async {
                asked = removed;
                return WebRestoreMode.exact;
              },
            );
        expect(asked, unorderedEquals(["dict:Mine", "setting:lemmaService"]));
        final names = [for (final d in await to.service.list()) d.name];
        expect(names, hasLength(21));
        expect(names, isNot(contains("Mine")));
        expect(to.prefs.get(lemmaServicePrefsKey), isNull);
      });

      test("merging keeps them", () async {
        await to
            .backup(handler)
            .import(chooseWebRestore: (_) async => WebRestoreMode.merge);
        final names = [for (final d in await to.service.list()) d.name];
        expect(names, hasLength(22));
        expect(names, contains("Mine"));
        expect(to.prefs.get(lemmaServicePrefsKey), suggestedLemmaService);
      });

      test("cancelling changes nothing", () async {
        await to.backup(handler).import(chooseWebRestore: (_) async => null);
        final names = [for (final d in await to.service.list()) d.name];
        expect(names, ["Mine"]);
      });
    });

    test("an old backup without them still reads", () {
      final data = BackupData.fromJson({
        "version": 2,
        "wordbookWords": <Object>[],
        "wordbookTags": <Object>[],
      });
      expect(data.webSettings, isEmpty);
      expect(jsonDecode(data.toJson()), isNot(contains("ciyueWeb")));
    });
  });
}
