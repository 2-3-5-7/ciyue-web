import "dart:convert";
import "dart:io";

import "package:ciyue/core/app_initialization.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/models/dictionary_lookup.dart";
import "package:ciyue/repositories/dictionary.dart";
import "package:ciyue/repositories/dictionary_files.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:drift/drift.dart" show driftRuntimeOptions;
import "package:drift/native.dart";
import "package:flutter_test/flutter_test.dart";

/// A Dictionariez export as people share it: two static dictionaries and
/// one AI dictionary that fills a chat box.
const _dictionariezExport = """
[
  {
    "dictName": "Longman English",
    "windowUrl": "https://www.ldoceonline.com/dictionary/<word>",
    "fixSpaceInWords": "-",
    "css": "body .header { display: none !important; }"
  },
  {
    "dictName": "Collins",
    "windowUrl": "https://www.collinsdictionary.com/dictionary/english/<word>",
    "fixSpaceInWords": "+",
    "noAdBlocker": true,
    "noAutoDarkMode": true
  },
  {
    "dictName": "DeepSeek",
    "windowUrl": "https://chat.deepseek.com/",
    "inputSelector": "textarea",
    "prompt": "Explain <word>"
  }
]
""";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group("WebDictionaryConfig.urlFor", () {
    test("puts the encoded word where <word> is", () {
      const config = WebDictionaryConfig(
        urlTemplate: "https://www.dwds.de/wb/<word>",
      );
      expect(config.urlFor("Straße"), "https://www.dwds.de/wb/Stra%C3%9Fe");
    });

    test("trims the word and keeps spaces as %20 by default", () {
      const config = WebDictionaryConfig(
        urlTemplate: "https://example.com/?q=<word>",
      );
      expect(
        config.urlFor("  take   off "),
        "https://example.com/?q=take%20off",
      );
    });

    test("joins phrase parts with the space replacement literally", () {
      const dash = WebDictionaryConfig(
        urlTemplate: "https://example.com/<word>",
        spaceReplacement: "-",
      );
      const plus = WebDictionaryConfig(
        urlTemplate: "https://example.com/<word>",
        spaceReplacement: "+",
      );
      expect(dash.urlFor("look up"), "https://example.com/look-up");
      expect(plus.urlFor("look up"), "https://example.com/look+up");
    });

    test("encodes characters that would break the URL", () {
      const config = WebDictionaryConfig(
        urlTemplate: "https://example.com/?q=<word>&lang=de",
      );
      expect(
        config.urlFor("a&b#c/d?"),
        "https://example.com/?q=a%26b%23c%2Fd%3F&lang=de",
      );
    });

    test("replaces every placeholder", () {
      const config = WebDictionaryConfig(
        urlTemplate: "https://example.com/<word>/<word>",
      );
      expect(config.urlFor("x"), "https://example.com/x/x");
    });

    test("survives a JSON round trip", () {
      const config = WebDictionaryConfig(
        urlTemplate: "https://example.com/<word>",
        css: "a{}",
        spaceReplacement: "+",
        adBlock: false,
        autoDarkMode: false,
      );
      expect(
        WebDictionaryConfig.fromJson(
          jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>,
        ),
        config,
      );
    });
  });

  group("validateWebDictionaryUrl", () {
    test("accepts http and https templates with the placeholder", () {
      expect(validateWebDictionaryUrl("https://a.com/<word>"), isNull);
      expect(validateWebDictionaryUrl(" http://a.com/?q=<word> "), isNull);
    });

    test("rejects other schemes and missing hosts", () {
      expect(
        validateWebDictionaryUrl("javascript:alert(<word>)"),
        WebDictionaryUrlProblem.notHttp,
      );
      expect(
        validateWebDictionaryUrl("file:///<word>"),
        WebDictionaryUrlProblem.notHttp,
      );
      expect(
        validateWebDictionaryUrl("https://"),
        WebDictionaryUrlProblem.notHttp,
      );
    });

    test("needs the placeholder", () {
      expect(
        validateWebDictionaryUrl("https://a.com/"),
        WebDictionaryUrlProblem.noPlaceholder,
      );
    });
  });

  group("parseDictionariezJson", () {
    test("reads static dictionaries and skips AI ones", () {
      final result = parseDictionariezJson(_dictionariezExport);
      expect(result.dictionaries.map((d) => d.name), [
        "Longman English",
        "Collins",
      ]);
      expect(result.skippedDynamic, 1);
      expect(result.skippedInvalid, 0);

      final longman = result.dictionaries[0].config;
      expect(longman.spaceReplacement, "-");
      expect(longman.css, contains("display: none"));
      expect(longman.adBlock, isTrue);
      expect(longman.autoDarkMode, isTrue);

      final collins = result.dictionaries[1].config;
      expect(collins.adBlock, isFalse);
      expect(collins.autoDarkMode, isFalse);
      expect(collins.urlFor("give up"), endsWith("/give+up"));
    });

    test("reads a single object", () {
      final result = parseDictionariezJson(
        '{"dictName": "DWDS", "windowUrl": "https://www.dwds.de/wb/<word>"}',
      );
      expect(result.dictionaries.single.name, "DWDS");
    });

    test("reads a list nested under dicts", () {
      final result = parseDictionariezJson(
        '{"dicts": [{"dictName": "A", "windowUrl": "https://a.com/<word>"}]}',
      );
      expect(result.dictionaries.single.name, "A");
    });

    test("counts entries it cannot use", () {
      final result = parseDictionariezJson("""
[
  {"dictName": "", "windowUrl": "https://a.com/<word>"},
  {"dictName": "No word", "windowUrl": "https://a.com/"},
  {"dictName": "Bad scheme", "windowUrl": "ftp://a.com/<word>"},
  "not an object"
]
""");
      expect(result.dictionaries, isEmpty);
      expect(result.skippedInvalid, 4);
    });

    test("throws FormatException on text that is not JSON", () {
      expect(() => parseDictionariezJson("dictName: x"), throwsFormatException);
      expect(() => parseDictionariezJson('"text"'), throwsFormatException);
    });

    test("export reads back to the same dictionaries", () {
      final first = parseDictionariezJson(_dictionariezExport);
      final again = parseDictionariezJson(
        exportDictionariezJson(first.dictionaries),
      );
      expect(again.dictionaries.length, first.dictionaries.length);
      for (var i = 0; i < first.dictionaries.length; i++) {
        expect(again.dictionaries[i].name, first.dictionaries[i].name);
        expect(again.dictionaries[i].config, first.dictionaries[i].config);
      }
    });
  });

  group("WebDictionaryStore", () {
    test("puts, reads and removes configs by id", () async {
      final store = WebDictionaryStore.memory();
      const config = WebDictionaryConfig(urlTemplate: "https://a.com/<word>");
      await store.put(3, config);
      await store.put(5, config.copyWith(css: "x"));
      expect(store.get(3), config);
      expect(store.all().keys, unorderedEquals([3, 5]));
      await store.remove(3);
      expect(store.get(3), isNull);
      expect(store.get(5)!.css, "x");
    });

    test("unreadable data reads as empty instead of throwing", () {
      final store = WebDictionaryStore(() => "{not json", (_) async {});
      expect(store.all(), isEmpty);
    });
  });

  group("WebDictionaryService and WebDictionary", () {
    late AppDatabase db;
    late WebDictionaryStore store;
    late WebDictionaryService service;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = WebDictionaryStore.memory();
      service = WebDictionaryService(db, store);
    });

    tearDown(() => db.close());

    const longman = WebDictionaryConfig(
      urlTemplate: "https://www.ldoceonline.com/dictionary/<word>",
      spaceReplacement: "-",
    );

    test(
      "create writes a web row with a sentinel path and the config",
      () async {
        final id = await service.create(" Longman ", longman);
        final row = await DictionaryListDao(db).getById(id);
        expect(row!.type, DictionaryType.web);
        expect(row.path, "web:$id");
        expect(row.title, "Longman");
        expect(store.get(id), longman);
        expect(webDictionaryIdFromPath(row.path), id);
      },
    );

    test("create refuses an empty name or an unusable URL", () async {
      expect(() => service.create(" ", longman), throwsArgumentError);
      expect(
        () => service.create(
          "x",
          const WebDictionaryConfig(urlTemplate: "https://a.com/"),
        ),
        throwsArgumentError,
      );
      expect(await DictionaryListDao(db).all(), isEmpty);
    });

    test("update changes the title and the config", () async {
      final id = await service.create("Longman", longman);
      await service.update(id, "LDOCE", longman.copyWith(adBlock: false));
      expect((await DictionaryListDao(db).getById(id))!.title, "LDOCE");
      expect(store.get(id)!.adBlock, isFalse);
      final list = await service.list();
      expect(list.single.name, "LDOCE");
    });

    test(
      "delete removes the row, its config and its group membership",
      () async {
        final id = await service.create("Longman", longman);
        final groupId = await DictGroupDao(db).addGroup("g", [id]);
        await service.delete(id);
        expect(await DictionaryListDao(db).getById(id), isNull);
        expect(store.get(id), isNull);
        expect(await DictGroupDao(db).getDictIds(groupId), isNot(contains(id)));
      },
    );

    test("loads and answers every word with one entry", () async {
      final id = await service.create("Longman", longman);
      final dict = WebDictionary(path: "web:$id", database: db, store: store);
      await dict.init();
      expect(dict.isReady, isTrue);
      expect(dict.id, id);
      expect(dict.type, DictionaryType.web);
      expect(dict.title, "Longman");
      expect(dict.config, longman);

      expect(await dict.resolveExactKey(" give up "), "give up");
      expect(await dict.resolveExactKey("  "), isNull);
      expect(await dict.search("giv"), isEmpty);
      expect(await dict.headwordCount(), 0);

      final entries = await dict.readExactEntries(["give up,", "Give up"]);
      expect(entries.single.headword, "give up");
      expect(
        entries.single.content,
        contains("https://www.ldoceonline.com/dictionary/give-up"),
      );
    });

    test("a missing config is a load error", () async {
      final id = await service.create("Longman", longman);
      await store.remove(id);
      final dict = WebDictionary(path: "web:$id", database: db, store: store);
      await expectLater(dict.init(), throwsStateError);
      expect(dict.isReady, isFalse);
    });

    test("removeDictionary deletes it like the service", () async {
      final id = await service.create("Longman", longman);
      final dict = WebDictionary(path: "web:$id", database: db, store: store);
      await dict.init();
      await dict.removeDictionary();
      expect(await DictionaryListDao(db).getById(id), isNull);
      expect(store.get(id), isNull);
    });
  });

  test("the factory makes a WebDictionary for the web type", () {
    expect(
      createLoadedDictionary(path: "web:1", type: DictionaryType.web),
      isA<WebDictionary>(),
    );
  });

  test("a web dictionary never has missing files", () async {
    expect(await missingDictionaryFile("web:1", DictionaryType.web), isNull);
  });

  test("web and personal dictionaries are fileless, files are not", () {
    expect(DictionaryType.isFileless(DictionaryType.web), isTrue);
    expect(DictionaryType.isFileless(DictionaryType.personal), isTrue);
    expect(DictionaryType.isFileless(DictionaryType.stardict), isFalse);
    expect(DictionaryType.isFileless(1), isFalse);
  });

  test("both web dictionary preferences are on the allow list", () {
    expect(
      preferencesAllowList,
      containsAll([webDictionariesPrefsKey, webDictionaryPreloadAllPrefsKey]),
    );
  });

  group("Dictionariez Trove configs from pnl.dev", () {
    // Copied as posted on pnl.dev (Dictionariez Trove, Sept 2026). The
    // DeepSeek entry keeps only the shape of an AI dictionary.
    final text = File("test/fixtures/web_dictionaries/pnl_trove_sample.json")
        .readAsStringSync();

    test("imports the static ones with their CSS untouched", () {
      final result = parseDictionariezJson(text);
      expect(result.dictionaries.map((d) => d.name), [
        "Reverso (DE-EN)",
        "Eudic German [Lemma] (zh-CN)",
        "Cambridge [Lemma] (DE-EN)",
      ]);
      expect(result.skippedDynamic, 1);
      expect(result.skippedInvalid, 0);

      final raw = (jsonDecode(text) as List).cast<Map<String, dynamic>>();
      for (var i = 0; i < 3; i++) {
        expect(result.dictionaries[i].config.css, raw[i]["css"]);
      }
      final eudic = result.dictionaries[1].config;
      expect(eudic.css, contains('[id^="aswift_"]'));
      expect(eudic.css.split("\n").length, greaterThan(10));
      expect(result.dictionaries[0].config.adBlock, isFalse);
      expect(result.dictionaries[1].config.adBlock, isTrue);
    });

    test("builds the lookup addresses", () {
      final dicts = parseDictionariezJson(text).dictionaries;
      expect(
        dicts[0].config.urlFor("Häuser"),
        "https://dictionary.reverso.net/german-english/H%C3%A4user",
      );
      expect(
        dicts[1].config.urlFor("ging"),
        "https://dict.w0w.qzz.io/?w=ging&d=eudic",
      );
      expect(
        dicts[2].config.urlFor(" besser "),
        "https://dict.w0w.qzz.io/?w=besser&d=cambridge",
      );
      expect(
        dicts[0].config.urlFor("zu Hause"),
        "https://dictionary.reverso.net/german-english/zu%20Hause",
      );
    });

    test("imports one config pasted from a single post", () {
      final raw = (jsonDecode(text) as List).first;
      final result = parseDictionariezJson(jsonEncode(raw));
      expect(result.dictionaries.single.name, "Reverso (DE-EN)");
    });

    test("survives export and import again", () {
      final first = parseDictionariezJson(text).dictionaries;
      final again = parseDictionariezJson(exportDictionariezJson(first))
          .dictionaries;
      expect(again.map((d) => d.name), first.map((d) => d.name));
      for (var i = 0; i < first.length; i++) {
        expect(again[i].config, first[i].config);
      }
    });
  });
}
