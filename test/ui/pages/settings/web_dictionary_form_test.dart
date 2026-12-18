import "package:ciyue/core/providers.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/ui/pages/settings/manage_dictionaries/main.dart";
import "package:ciyue/ui/pages/settings/manage_dictionaries/web_dictionaries.dart";
import "package:ciyue/viewModels/dictionary.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_smart_dialog/flutter_smart_dialog.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";

class _SpyDictManagerModel extends DictManagerModel {
  final added = <({int id, String path})>[];

  @override
  Future<void> add(int id, String path) async {
    added.add((id: id, path: path));
  }

  @override
  Future<void> updateDictIds() async {}
}

/// Keeps dictionaries in memory: widget tests run on a fake clock that a
/// real database would wait on forever.
class _FakeWebDictionaryService implements WebDictionaryService {
  final created = <({int id, String name, WebDictionaryConfig config})>[];

  @override
  AppDatabase get db => throw UnimplementedError();

  @override
  WebDictionaryStore get store => throw UnimplementedError();

  @override
  Future<int> create(String name, WebDictionaryConfig config) async {
    final id = created.length + 1;
    created.add((id: id, name: name.trim(), config: config));
    return id;
  }

  @override
  Future<void> update(int id, String name, WebDictionaryConfig config) async {}

  @override
  Future<int> addEntryOnSameSite(int id, String name) async {
    final source = created.firstWhere((d) => d.id == id);
    return create(name, source.config);
  }

  @override
  Future<void> delete(int id) async {}

  @override
  Future<List<({int id, String name, WebDictionaryConfig config})>>
  list() async => created;
}

/// Implements rather than extends: the real model opens the app database
/// as soon as it is built, and tests have no database plugin.
class _SpyManageDictionariesModel extends ChangeNotifier
    implements ManageDictionariesModel {
  var updateCalls = 0;

  @override
  Future<List<DictionaryListData>> dictionaries = Future.value([]);

  @override
  void update() => updateCalls++;

  @override
  void updateWithList(List<DictionaryListData> dicts) {}
}

void main() {
  late _FakeWebDictionaryService service;
  late _SpyDictManagerModel dictModel;
  late _SpyManageDictionariesModel manageModel;

  setUp(() {
    service = _FakeWebDictionaryService();
    dictModel = _SpyDictManagerModel();
    manageModel = _SpyManageDictionariesModel();
  });

  Future<void> pump(WidgetTester tester, Widget Function() dialog) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          webDictionaryServiceProvider.overrideWithValue(service),
          dictManagerModelProvider.overrideWith((ref) => dictModel),
          manageDictionariesModelProvider.overrideWith((ref) => manageModel),
        ],
        child: MaterialApp(
          builder: FlutterSmartDialog.init(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale("en"),
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () =>
                  showDialog<void>(context: context, builder: (_) => dialog()),
              child: const Text("open"),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    // Toasts leave an auto-dismiss timer behind.
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets("the form rejects a missing name and a URL without <word>", (
    tester,
  ) async {
    await pump(tester, () => const WebDictionaryFormDialog());
    await tester.enterText(
      find.byKey(const ValueKey("webDictUrl")),
      "https://example.com/",
    );
    await tester.tap(find.text("Save"));
    await tester.pumpAndSettle();

    expect(find.text("Enter a name"), findsOneWidget);
    expect(
      find.text("The address needs <word> where the word goes"),
      findsOneWidget,
    );
    expect(service.created, isEmpty);
  });

  testWidgets("saving a new dictionary stores it and switches it on", (
    tester,
  ) async {
    await pump(tester, () => const WebDictionaryFormDialog());
    await tester.enterText(find.byKey(const ValueKey("webDictName")), "DWDS");
    await tester.enterText(
      find.byKey(const ValueKey("webDictUrl")),
      "https://www.dwds.de/wb/<word>",
    );
    await tester.enterText(find.byKey(const ValueKey("webDictSpace")), "+");
    await tester.tap(find.text("Save"));
    await settle(tester);

    final list = service.created;
    expect(list.single.name, "DWDS");
    expect(list.single.config.spaceReplacement, "+");
    expect(dictModel.added.single.path, "web:${list.single.id}");
    expect(manageModel.updateCalls, 1);
    expect(find.byType(WebDictionaryFormDialog), findsNothing);
  });

  testWidgets("import adds the page and chat dictionaries of a pasted export", (
    tester,
  ) async {
    await pump(tester, () => const WebDictionaryImportDialog());
    await tester.enterText(
      find.byKey(const ValueKey("webDictImportText")),
      '[{"dictName": "A", "windowUrl": "https://a.com/<word>"},'
      '{"dictName": "AI", "windowUrl": "https://b.com/", '
      '"inputSelector": "textarea"}]',
    );
    await tester.tap(find.text("Import"));
    await settle(tester);

    final list = service.created;
    expect(list.map((d) => d.name), ["A", "AI"]);
    expect(list.last.config.chat, isNotNull);
    expect(dictModel.added, hasLength(2));
  });

  testWidgets("import shows an error for text that is not JSON", (
    tester,
  ) async {
    await pump(tester, () => const WebDictionaryImportDialog());
    await tester.enterText(
      find.byKey(const ValueKey("webDictImportText")),
      "hello",
    );
    await tester.tap(find.text("Import"));
    await tester.pumpAndSettle();

    expect(
      find.text("This is not Dictionariez dictionary JSON"),
      findsOneWidget,
    );
  });
}
