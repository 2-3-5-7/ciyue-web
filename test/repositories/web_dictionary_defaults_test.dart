import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/repositories/web_dictionary_defaults.dart";
import "package:drift/drift.dart" show driftRuntimeOptions;
import "package:drift/native.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group("built-in dictionaries", () {
    test("all 21 entries from pnl.dev import, none skipped", () {
      final result = parseDictionariezJson(pnlDefaultDictionariesJson);
      expect(result.skippedInvalid, 0);
      expect(result.dictionaries, hasLength(21));
      expect(result.chatCount, 6);
      final names = result.dictionaries.map((d) => d.name).toSet();
      expect(names, hasLength(21), reason: "names must be unique");
    });

    test("AI pages fill the prompt but never send by themselves", () {
      for (final dict in pnlDefaultDictionaries()) {
        final chat = dict.config.chat;
        if (chat == null) continue;
        expect(chat.autoSend, isFalse, reason: dict.name);
        expect(chat.prompt, contains("<word>"), reason: dict.name);
        expect(chat.translationPrompt, contains("<word>"), reason: dict.name);
      }
    });

    test("static pages have CSS and a lookup address", () {
      for (final dict in pnlDefaultDictionaries()) {
        if (dict.config.isChat) continue;
        expect(dict.config.css, isNotEmpty, reason: dict.name);
        expect(dict.config.problem, isNull, reason: dict.name);
      }
      final pons = pnlDefaultDictionaries().firstWhere(
        (d) => d.name == "PONS (DE-EN)",
      );
      expect(
        pons.config.urlFor("Häuser").toString(),
        "https://en.pons.com/translate/german-english/H%C3%A4user",
      );
    });

    test("no entry goes through the lemma redirect service", () {
      for (final dict in pnlDefaultDictionaries()) {
        expect(dict.name, isNot(contains("[Lemma]")));
        expect(dict.config.urlTemplate, isNot(contains("w0w.qzz.io")));
      }
    });

    test("English-German entries keep the word as selected", () {
      for (final dict in pnlDefaultDictionaries()) {
        expect(
          dict.config.lemma,
          !dict.name.contains("(EN-DE)"),
          reason: dict.name,
        );
      }
    });

    test("every preset names built-in dictionaries only", () {
      final names = {for (final d in pnlDefaultDictionaries()) d.name};
      for (final preset in pnlDefaultPresets) {
        expect(preset.dictionaries, isNotEmpty, reason: preset.name);
        for (final name in preset.dictionaries) {
          expect(names, contains(name), reason: preset.name);
        }
      }
    });
  });

  group("addPnlDefaults", () {
    late AppDatabase db;
    late WebDictionaryService service;
    late DictGroupDao groups;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      service = WebDictionaryService(db, WebDictionaryStore.memory());
      groups = DictGroupDao(db);
    });

    tearDown(() => db.close());

    test("adds the dictionaries and the three presets", () async {
      final result = await addPnlDefaults(service, groups);
      expect(result.added, 21);
      expect(result.presets, hasLength(3));

      final ids = {for (final d in await service.list()) d.name: d.id};
      final stored = await groups.getAllGroups();
      for (final preset in pnlDefaultPresets) {
        final group = stored.firstWhere((g) => g.name == preset.name);
        expect(group.dictIds.split(",").map(int.parse), [
          for (final name in preset.dictionaries) ids[name],
        ]);
        expect(result.presets[group.id], preset.rule);
      }
    });

    test("running it again adds nothing", () async {
      await addPnlDefaults(service, groups);
      final again = await addPnlDefaults(service, groups);
      expect(again.added, 0);
      expect(again.presets, isEmpty);
      expect(await service.list(), hasLength(21));
    });

    test("keeps a dictionary that already has the name", () async {
      final mine = await service.create(
        "DeepSeek Definition (zh-CN)",
        const WebDictionaryConfig(
          urlTemplate: "https://chat.deepseek.com/",
          chat: WebDictionaryChat(inputSelector: "textarea"),
        ),
      );
      final result = await addPnlDefaults(service, groups);
      expect(result.added, 20);
      expect(service.store.get(mine)!.chat!.prompt, isEmpty);
    });
  });
}
