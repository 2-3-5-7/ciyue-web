// ciyue-web: online dictionaries shown as web pages.
//
// Kept in its own file so the fork touches upstream code only at a few
// hook points (the dictionary factory, the word view and the manage page).

import "dart:async";
import "dart:convert";
import "dart:typed_data";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/models/dictionary_lookup.dart";
import "package:ciyue/repositories/base_dictionary.dart";
import "package:ciyue/services/lookup_keys.dart";

/// Placeholder in a URL template that stands for the looked-up word.
/// Same spelling as Dictionariez, so its dictionaries import unchanged.
const webDictionaryWordPlaceholder = "<word>";

const _webPathPrefix = "web:";

/// Whether [path] is the sentinel path of a web dictionary (`web:<id>`).
bool isWebDictionaryPath(String path) => path.startsWith(_webPathPrefix);

/// The dictionary id carried by a web-dictionary sentinel path, or null.
int? webDictionaryIdFromPath(String path) {
  if (!isWebDictionaryPath(path)) return null;
  return int.tryParse(path.substring(_webPathPrefix.length));
}

String webDictionaryPath(int id) => "$_webPathPrefix$id";

/// The settings of one web dictionary. Its name is the `DictionaryList`
/// title, so renaming works like any other dictionary.
class WebDictionaryConfig {
  /// URL with [webDictionaryWordPlaceholder] where the word goes, e.g.
  /// `https://www.ldoceonline.com/dictionary/<word>`.
  final String urlTemplate;

  /// CSS injected into the page, typically to hide headers and banners.
  final String css;

  /// What runs of whitespace in the word become in the URL (`-`, `+`, …).
  /// Empty keeps the space (sent as `%20`).
  final String spaceReplacement;

  /// Hide and block common ad elements and ad networks.
  final bool adBlock;

  /// Let the WebView darken pages that have no dark theme of their own
  /// while the app is dark.
  final bool autoDarkMode;

  const WebDictionaryConfig({
    required this.urlTemplate,
    this.css = "",
    this.spaceReplacement = "",
    this.adBlock = true,
    this.autoDarkMode = true,
  });

  factory WebDictionaryConfig.fromJson(Map<String, dynamic> json) {
    return WebDictionaryConfig(
      urlTemplate: json["url"] as String? ?? "",
      css: json["css"] as String? ?? "",
      spaceReplacement: json["space"] as String? ?? "",
      adBlock: json["adBlock"] as bool? ?? true,
      autoDarkMode: json["autoDarkMode"] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    "url": urlTemplate,
    "css": css,
    "space": spaceReplacement,
    "adBlock": adBlock,
    "autoDarkMode": autoDarkMode,
  };

  WebDictionaryConfig copyWith({
    String? urlTemplate,
    String? css,
    String? spaceReplacement,
    bool? adBlock,
    bool? autoDarkMode,
  }) {
    return WebDictionaryConfig(
      urlTemplate: urlTemplate ?? this.urlTemplate,
      css: css ?? this.css,
      spaceReplacement: spaceReplacement ?? this.spaceReplacement,
      adBlock: adBlock ?? this.adBlock,
      autoDarkMode: autoDarkMode ?? this.autoDarkMode,
    );
  }

  /// The page to open for [word].
  ///
  /// Every whitespace-separated part is percent-encoded on its own and the
  /// parts are joined with [spaceReplacement], so a `+` or `-` separator
  /// stays literal while the word itself is always safely encoded.
  String urlFor(String word) {
    final parts = word
        .trim()
        .split(RegExp(r"\s+"))
        .where((part) => part.isNotEmpty)
        .map(Uri.encodeComponent);
    final separator = spaceReplacement.isEmpty ? "%20" : spaceReplacement;
    return urlTemplate.replaceAll(
      webDictionaryWordPlaceholder,
      parts.join(separator),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WebDictionaryConfig &&
      other.urlTemplate == urlTemplate &&
      other.css == css &&
      other.spaceReplacement == spaceReplacement &&
      other.adBlock == adBlock &&
      other.autoDarkMode == autoDarkMode;

  @override
  int get hashCode =>
      Object.hash(urlTemplate, css, spaceReplacement, adBlock, autoDarkMode);
}

/// Why a URL template cannot be used, or null when it can.
enum WebDictionaryUrlProblem { notHttp, noPlaceholder }

WebDictionaryUrlProblem? validateWebDictionaryUrl(String template) {
  final trimmed = template.trim();
  final uri = Uri.tryParse(
    trimmed.replaceAll(webDictionaryWordPlaceholder, "word"),
  );
  if (uri == null ||
      !(uri.isScheme("http") || uri.isScheme("https")) ||
      uri.host.isEmpty) {
    return WebDictionaryUrlProblem.notHttp;
  }
  if (!trimmed.contains(webDictionaryWordPlaceholder)) {
    return WebDictionaryUrlProblem.noPlaceholder;
  }
  return null;
}

/// One dictionary read from a Dictionariez export.
typedef ImportedWebDictionary = ({String name, WebDictionaryConfig config});

class WebDictionaryImportResult {
  final List<ImportedWebDictionary> dictionaries;

  /// Dictionaries that fill a chat box (AI pages). Not supported yet.
  final int skippedDynamic;

  /// Entries with no name or no usable URL.
  final int skippedInvalid;

  const WebDictionaryImportResult({
    required this.dictionaries,
    this.skippedDynamic = 0,
    this.skippedInvalid = 0,
  });
}

/// Reads dictionaries in the Dictionariez format: one object or a list of
/// objects with `dictName`, `windowUrl`, `css`, `fixSpaceInWords`,
/// `noAdBlocker` and `noAutoDarkMode`. An object holding such a list under
/// `dicts` or `allDicts` works too.
///
/// Throws [FormatException] when [text] is not JSON of that shape.
WebDictionaryImportResult parseDictionariezJson(String text) {
  final decoded = jsonDecode(text.trim());
  final List<dynamic> items;
  if (decoded is List) {
    items = decoded;
  } else if (decoded is Map<String, dynamic>) {
    final nested = decoded["dicts"] ?? decoded["allDicts"];
    items = nested is List ? nested : [decoded];
  } else {
    throw const FormatException("Expected a JSON object or list");
  }

  final dictionaries = <ImportedWebDictionary>[];
  var skippedDynamic = 0;
  var skippedInvalid = 0;
  for (final item in items) {
    if (item is! Map) {
      skippedInvalid++;
      continue;
    }
    final map = item.cast<String, dynamic>();
    final isDynamic =
        map["inputSelector"] != null ||
        map["prompt"] != null ||
        map["chatgptPrompt"] != null;
    if (isDynamic) {
      skippedDynamic++;
      continue;
    }
    final name = (map["dictName"] as Object?)?.toString().trim() ?? "";
    final url = (map["windowUrl"] as Object?)?.toString().trim() ?? "";
    if (name.isEmpty || validateWebDictionaryUrl(url) != null) {
      skippedInvalid++;
      continue;
    }
    dictionaries.add((
      name: name,
      config: WebDictionaryConfig(
        urlTemplate: url,
        css: (map["css"] as Object?)?.toString() ?? "",
        spaceReplacement: (map["fixSpaceInWords"] as Object?)?.toString() ?? "",
        adBlock: map["noAdBlocker"] != true,
        autoDarkMode: map["noAutoDarkMode"] != true,
      ),
    ));
  }
  return WebDictionaryImportResult(
    dictionaries: dictionaries,
    skippedDynamic: skippedDynamic,
    skippedInvalid: skippedInvalid,
  );
}

/// Turns [dictionaries] back into Dictionariez JSON, so a list can be
/// moved between devices or back into the browser extension.
String exportDictionariezJson(List<ImportedWebDictionary> dictionaries) {
  return const JsonEncoder.withIndent("  ").convert([
    for (final dict in dictionaries)
      {
        "dictName": dict.name,
        "windowUrl": dict.config.urlTemplate,
        if (dict.config.css.isNotEmpty) "css": dict.config.css,
        if (dict.config.spaceReplacement.isNotEmpty)
          "fixSpaceInWords": dict.config.spaceReplacement,
        if (!dict.config.adBlock) "noAdBlocker": true,
        if (!dict.config.autoDarkMode) "noAutoDarkMode": true,
      },
  ]);
}

/// Preference keys. Both are on the app's preferences allow list.
const webDictionariesPrefsKey = "webDictionaries";
const webDictionaryPreloadAllPrefsKey = "webDictionaryPreloadAll";

/// Web dictionary settings, kept as one JSON object in the app
/// preferences keyed by dictionary id. Living outside the drift schema
/// keeps the fork's database identical to upstream's.
class WebDictionaryStore {
  final String? Function() _read;
  final Future<void> Function(String value) _write;

  /// [read] returns the stored JSON; [write] replaces it.
  WebDictionaryStore(this._read, this._write);

  /// The store backed by the app preferences.
  factory WebDictionaryStore.prefs() => WebDictionaryStore(
    () => prefs.getString(webDictionariesPrefsKey),
    (value) => prefs.setString(webDictionariesPrefsKey, value),
  );

  /// An in-memory store, for tests.
  factory WebDictionaryStore.memory() {
    String? value;
    return WebDictionaryStore(() => value, (next) async => value = next);
  }

  Map<int, WebDictionaryConfig> all() {
    final raw = _read();
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <int, WebDictionaryConfig>{};
      decoded.forEach((key, value) {
        final id = int.tryParse(key.toString());
        if (id != null && value is Map) {
          result[id] = WebDictionaryConfig.fromJson(
            value.cast<String, dynamic>(),
          );
        }
      });
      return result;
    } catch (e) {
      talker.warning("Web dictionary settings are unreadable: $e");
      return {};
    }
  }

  WebDictionaryConfig? get(int id) => all()[id];

  Future<void> put(int id, WebDictionaryConfig config) =>
      _save({...all(), id: config});

  Future<void> remove(int id) => _save(all()..remove(id));

  Future<void> _save(Map<int, WebDictionaryConfig> configs) => _write(
    jsonEncode({
      for (final entry in configs.entries)
        entry.key.toString(): entry.value.toJson(),
    }),
  );
}

WebDictionaryStore? _defaultStore;

/// The store the app uses. Tests may replace it.
WebDictionaryStore get webDictionaryStore =>
    _defaultStore ??= WebDictionaryStore.prefs();
set webDictionaryStore(WebDictionaryStore store) => _defaultStore = store;

/// Creates, edits and deletes web dictionaries: the `DictionaryList` row
/// plus the settings in [WebDictionaryStore].
class WebDictionaryService {
  final AppDatabase db;
  final WebDictionaryStore store;

  WebDictionaryService(this.db, this.store);

  DictionaryListDao get _dictionaryListDao => DictionaryListDao(db);
  DictGroupDao get _dictGroupDao => DictGroupDao(db);

  /// Adds a dictionary and returns its id.
  Future<int> create(String name, WebDictionaryConfig config) async {
    final title = name.trim();
    if (title.isEmpty) {
      throw ArgumentError("Dictionary name must not be empty");
    }
    final problem = validateWebDictionaryUrl(config.urlTemplate);
    if (problem != null) {
      throw ArgumentError("Invalid URL template: ${problem.name}");
    }
    final id = await db.transaction(() async {
      final id = await _dictionaryListDao.add(
        "",
        title,
        type: DictionaryType.web,
      );
      await _dictionaryListDao.updatePath(id, webDictionaryPath(id));
      return id;
    });
    await store.put(
      id,
      config.copyWith(urlTemplate: config.urlTemplate.trim()),
    );
    return id;
  }

  Future<void> update(int id, String name, WebDictionaryConfig config) async {
    final title = name.trim();
    if (title.isEmpty) {
      throw ArgumentError("Dictionary name must not be empty");
    }
    final problem = validateWebDictionaryUrl(config.urlTemplate);
    if (problem != null) {
      throw ArgumentError("Invalid URL template: ${problem.name}");
    }
    await _dictionaryListDao.updateTitle(id, title);
    await store.put(
      id,
      config.copyWith(urlTemplate: config.urlTemplate.trim()),
    );
  }

  Future<void> delete(int id) async {
    await db.transaction(() async {
      await _dictionaryListDao.removeById(id);
      await _dictGroupDao.removeDictIdFromAllGroups(id);
    });
    await store.remove(id);
  }

  /// Every web dictionary with its name, in list order.
  Future<List<({int id, String name, WebDictionaryConfig config})>>
  list() async {
    final configs = store.all();
    return [
      for (final row in await _dictionaryListDao.all())
        if (DictionaryType.isWeb(row.type) && configs[row.id] != null)
          (id: row.id, name: row.title ?? "", config: configs[row.id]!),
    ];
  }
}

/// A web dictionary as the dictionary manager sees it.
///
/// It has no headword list: every looked-up word "matches", and the word
/// page opens [WebDictionaryConfig.urlFor] in a WebView instead of rendering
/// entry HTML.
class WebDictionary extends BaseLoadedDictionary {
  final AppDatabase? _databaseOverride;
  final WebDictionaryStore? _storeOverride;

  WebDictionary({
    required super.path,
    AppDatabase? database,
    WebDictionaryStore? store,
  }) : _databaseOverride = database,
       _storeOverride = store;

  AppDatabase get _db => _databaseOverride ?? mainDatabase;
  WebDictionaryStore get _store => _storeOverride ?? webDictionaryStore;

  WebDictionaryConfig _config = const WebDictionaryConfig(urlTemplate: "");
  bool _metadataLoaded = false;

  /// The settings read when the dictionary was loaded.
  WebDictionaryConfig get config => _config;

  /// Re-reads the settings, after they were edited.
  void reloadConfig() {
    final stored = _store.get(id);
    if (stored != null) _config = stored;
  }

  @override
  bool get isReady => _metadataLoaded && initializationError == null;

  @override
  Future<void> initMetadata() =>
      metadataInitialization ??= _loadMetadata(webDictionaryIdFromPath(path));

  Future<void> _loadMetadata(int? parsedId) async {
    if (parsedId == null) {
      throw StateError("Web dictionary path is not web:<id>: $path");
    }
    id = parsedId;
    type = DictionaryType.web;
    entriesTotal = 0;
    final row = await DictionaryListDao(_db).getById(id);
    if (row == null) throw StateError("No web dictionary with id $id");
    final stored = _store.get(id);
    if (stored == null) {
      throw StateError("Web dictionary $id has no settings");
    }
    _config = stored;
    title = row.title ?? path;
    _metadataLoaded = true;
    isLoading = false;
  }

  @override
  Future<void> init() => initialization ??= _initialize();

  Future<void> _initialize() async {
    beginInitialization();
    try {
      await initMetadata();
    } catch (e) {
      _metadataLoaded = false;
      initializationError = e;
      rethrow;
    } finally {
      isLoading = false;
    }
  }

  @override
  Future<void> initOnlyMetadata(int id) => _loadMetadata(id);

  @override
  Future<void> onClose() async {
    _metadataLoaded = false;
  }

  @override
  String get description => _config.urlTemplate;

  @override
  void setDefaultTitle() {}

  /// Web dictionaries add nothing to search suggestions.
  @override
  Future<List<String>> search(
    String query, {
    int limit = defaultHeadwordSearchLimit,
  }) async => const [];

  /// Any non-empty word resolves to itself, so the lookup treats the
  /// dictionary as a hit and does not start morphology for its sake.
  @override
  Future<Map<String, String>> resolveKeys(Iterable<String> words) async {
    return {
      for (final word in words)
        if (word.trim().isNotEmpty) word: word.trim(),
    };
  }

  @override
  Future<List<DictionaryEntryData>> readExactEntries(
    Iterable<String> words, {
    Map<String, String>? resolvedKeys,
  }) async {
    for (final word in words) {
      final cleaned = trimLookupWord(word);
      final headword = cleaned.isNotEmpty ? cleaned : word.trim();
      if (headword.isEmpty) continue;
      final url = const HtmlEscape(_entryEscape)
          .convert(_config.urlFor(headword));
      return [
        DictionaryEntryData(
          headword: headword,
          // Only shown where no WebView can load the page itself.
          content: '<p><a href="$url">$url</a></p>',
        ),
      ];
    }
    return const [];
  }

  @override
  Future<int> headwordCount() async => 0;

  @override
  Future<String?> headwordAt(int index) async => null;

  @override
  Future<int?> indexOf(String word) async => null;

  @override
  Future<Uint8List?> readResourceFile(String filename) async => null;

  @override
  Future<void> removeDictionary({int? dictionaryId}) =>
      WebDictionaryService(_db, _store).delete(dictionaryId ?? id);
}

/// Escapes what HTML needs but leaves `/` alone, so the link text stays a
/// readable address.
const _entryEscape = HtmlEscapeMode(
  name: "webDictionaryEntry",
  escapeLtGt: true,
  escapeQuot: true,
  escapeApos: true,
);
