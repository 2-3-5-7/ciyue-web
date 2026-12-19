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

/// Placeholders a chat prompt may use, as in Dictionariez. Ciyue has no
/// sentence context or source language for a lookup, so those two become
/// empty.
const webDictionaryLanguagePlaceholder = "<language>";
const webDictionarySentencePlaceholder = "<sentence>";

/// How a web dictionary that is a chat page (an AI site) gets the word:
/// the prompt is typed into the page's input box, and sent when the user
/// presses Send, or by itself when [autoSend] is on.
class WebDictionaryChat {
  /// CSS selector of the input box.
  final String inputSelector;

  /// CSS selector of the send button. Empty presses Enter in the box.
  final String submitSelector;

  /// Prompt for a word. Empty types the word itself.
  final String prompt;

  /// Prompt for a word in a sentence. Kept for export; Ciyue lookups carry
  /// no sentence yet.
  final String promptWithContext;

  /// Prompt for a phrase or sentence. Empty uses [prompt].
  final String translationPrompt;

  /// The input box is a rich editor (contenteditable) rather than a
  /// textarea. Detected on the page as well, so this is only a hint.
  final bool richEditor;

  /// Send without waiting for a press. One send per lookup.
  final bool autoSend;

  const WebDictionaryChat({
    required this.inputSelector,
    this.submitSelector = "",
    this.prompt = "",
    this.promptWithContext = "",
    this.translationPrompt = "",
    this.richEditor = false,
    this.autoSend = false,
  });

  factory WebDictionaryChat.fromJson(Map<String, dynamic> json) {
    return WebDictionaryChat(
      inputSelector: json["input"] as String? ?? "",
      submitSelector: json["submit"] as String? ?? "",
      prompt: json["prompt"] as String? ?? "",
      promptWithContext: json["promptWithContext"] as String? ?? "",
      translationPrompt: json["translationPrompt"] as String? ?? "",
      richEditor: json["richEditor"] as bool? ?? false,
      autoSend: json["autoSend"] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    "input": inputSelector,
    "submit": submitSelector,
    "prompt": prompt,
    "promptWithContext": promptWithContext,
    "translationPrompt": translationPrompt,
    "richEditor": richEditor,
    "autoSend": autoSend,
  };

  WebDictionaryChat copyWith({
    String? inputSelector,
    String? submitSelector,
    String? prompt,
    String? promptWithContext,
    String? translationPrompt,
    bool? richEditor,
    bool? autoSend,
  }) {
    return WebDictionaryChat(
      inputSelector: inputSelector ?? this.inputSelector,
      submitSelector: submitSelector ?? this.submitSelector,
      prompt: prompt ?? this.prompt,
      promptWithContext: promptWithContext ?? this.promptWithContext,
      translationPrompt: translationPrompt ?? this.translationPrompt,
      richEditor: richEditor ?? this.richEditor,
      autoSend: autoSend ?? this.autoSend,
    );
  }

  /// The text to type for [word]. A phrase of several words, or anything
  /// ending like a sentence, uses [translationPrompt] when there is one.
  String promptFor(String word) => fillWebDictionaryPrompt(
    word,
    prompt: prompt,
    sentencePrompt: translationPrompt,
  );

  @override
  bool operator ==(Object other) =>
      other is WebDictionaryChat &&
      other.inputSelector == inputSelector &&
      other.submitSelector == submitSelector &&
      other.prompt == prompt &&
      other.promptWithContext == promptWithContext &&
      other.translationPrompt == translationPrompt &&
      other.richEditor == richEditor &&
      other.autoSend == autoSend;

  @override
  int get hashCode => Object.hash(
    inputSelector,
    submitSelector,
    prompt,
    promptWithContext,
    translationPrompt,
    richEditor,
    autoSend,
  );
}

/// The prompt for [word]: [sentencePrompt] when the text reads as a
/// sentence and there is one, else [prompt], with the placeholders filled.
/// An empty template gives the text itself.
String fillWebDictionaryPrompt(
  String word, {
  required String prompt,
  required String sentencePrompt,
}) {
  final text = word.trim().replaceAll(RegExp(r"\s+"), " ");
  final template =
      isWebDictionarySentence(text) && sentencePrompt.trim().isNotEmpty
      ? sentencePrompt
      : prompt;
  if (template.trim().isEmpty) return text;
  return template
      .replaceAll(webDictionaryWordPlaceholder, text)
      .replaceAll(webDictionaryLanguagePlaceholder, "")
      .replaceAll(webDictionarySentencePlaceholder, "");
}

/// A dictionary answered by an AI API instead of a page. The service, its
/// key and its address are set once in Ciyue's AI settings and shared by
/// every API dictionary that uses that service; a dictionary only picks
/// the service, optionally another model, and its prompts.
class WebDictionaryApi {
  /// AI settings provider id (`openai`, `deepseek`, …). Empty follows the
  /// provider chosen in AI settings.
  final String provider;

  /// Model id. Empty uses the model saved for the provider.
  final String model;

  /// Prompt for a word; `<word>` becomes the looked-up text.
  final String prompt;

  /// Prompt for a phrase or sentence. Empty uses [prompt].
  final String translationPrompt;

  /// Wait for a press before asking, instead of asking on every lookup.
  final bool manual;

  const WebDictionaryApi({
    this.provider = "",
    this.model = "",
    this.prompt = "",
    this.translationPrompt = "",
    this.manual = false,
  });

  factory WebDictionaryApi.fromJson(Map<String, dynamic> json) {
    return WebDictionaryApi(
      provider: json["provider"] as String? ?? "",
      model: json["model"] as String? ?? "",
      prompt: json["prompt"] as String? ?? "",
      translationPrompt: json["translationPrompt"] as String? ?? "",
      manual: json["manual"] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    "provider": provider,
    "model": model,
    "prompt": prompt,
    "translationPrompt": translationPrompt,
    "manual": manual,
  };

  WebDictionaryApi copyWith({
    String? provider,
    String? model,
    String? prompt,
    String? translationPrompt,
    bool? manual,
  }) {
    return WebDictionaryApi(
      provider: provider ?? this.provider,
      model: model ?? this.model,
      prompt: prompt ?? this.prompt,
      translationPrompt: translationPrompt ?? this.translationPrompt,
      manual: manual ?? this.manual,
    );
  }

  String promptFor(String word) => fillWebDictionaryPrompt(
    word,
    prompt: prompt,
    sentencePrompt: translationPrompt,
  );

  @override
  bool operator ==(Object other) =>
      other is WebDictionaryApi &&
      other.provider == provider &&
      other.model == model &&
      other.prompt == prompt &&
      other.translationPrompt == translationPrompt &&
      other.manual == manual;

  @override
  int get hashCode =>
      Object.hash(provider, model, prompt, translationPrompt, manual);
}

/// Whether [text] reads as a sentence or phrase rather than one word:
/// four or more words, or sentence punctuation at the end.
bool isWebDictionarySentence(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  if (RegExp(r"[.!?。！？]$").hasMatch(trimmed)) return true;
  return trimmed.split(RegExp(r"\s+")).length >= 4;
}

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

  /// Set when the page is a chat (an AI site) that gets the word typed
  /// into it. Its URL then needs no [webDictionaryWordPlaceholder].
  final WebDictionaryChat? chat;

  /// Set when the dictionary asks an AI API. It then has no page at all.
  final WebDictionaryApi? api;

  /// Dictionaries with the same non-empty [site] are entries on one site
  /// or service, each with its own prompts. Saving one copies the shared
  /// settings (see [withSharedFrom]) to the others.
  final String site;

  /// Look up the base form of a German word (Häuser → Haus) when a lemma
  /// service is set in the app. Only pages use it; chat and API
  /// dictionaries get the word as selected.
  final bool lemma;

  const WebDictionaryConfig({
    required this.urlTemplate,
    this.css = "",
    this.spaceReplacement = "",
    this.adBlock = true,
    this.autoDarkMode = true,
    this.chat,
    this.api,
    this.site = "",
    this.lemma = true,
  });

  bool get isChat => chat != null;

  bool get isApi => api != null;

  /// This entry with the site settings of [source] and its own prompts:
  /// the address, CSS, switches and selectors for a chat page, the
  /// service and model for an API.
  WebDictionaryConfig withSharedFrom(WebDictionaryConfig source) {
    final ownChat = chat;
    final sourceChat = source.chat;
    final ownApi = api;
    final sourceApi = source.api;
    return copyWith(
      urlTemplate: source.urlTemplate,
      css: source.css,
      spaceReplacement: source.spaceReplacement,
      adBlock: source.adBlock,
      autoDarkMode: source.autoDarkMode,
      chat: () => ownChat != null && sourceChat != null
          ? ownChat.copyWith(
              inputSelector: sourceChat.inputSelector,
              submitSelector: sourceChat.submitSelector,
              richEditor: sourceChat.richEditor,
            )
          : ownChat,
      api: () => ownApi != null && sourceApi != null
          ? ownApi.copyWith(
              provider: sourceApi.provider,
              model: sourceApi.model,
            )
          : ownApi,
    );
  }

  factory WebDictionaryConfig.fromJson(Map<String, dynamic> json) {
    return WebDictionaryConfig(
      urlTemplate: json["url"] as String? ?? "",
      css: json["css"] as String? ?? "",
      spaceReplacement: json["space"] as String? ?? "",
      adBlock: json["adBlock"] as bool? ?? true,
      autoDarkMode: json["autoDarkMode"] as bool? ?? true,
      chat: json["chat"] is Map
          ? WebDictionaryChat.fromJson(
              (json["chat"] as Map).cast<String, dynamic>(),
            )
          : null,
      api: json["api"] is Map
          ? WebDictionaryApi.fromJson(
              (json["api"] as Map).cast<String, dynamic>(),
            )
          : null,
      site: json["site"] as String? ?? "",
      lemma: json["lemma"] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    "url": urlTemplate,
    "css": css,
    "space": spaceReplacement,
    "adBlock": adBlock,
    "autoDarkMode": autoDarkMode,
    if (chat != null) "chat": chat!.toJson(),
    if (api != null) "api": api!.toJson(),
    if (site.isNotEmpty) "site": site,
    if (!lemma) "lemma": false,
  };

  WebDictionaryConfig copyWith({
    String? urlTemplate,
    String? css,
    String? spaceReplacement,
    bool? adBlock,
    bool? autoDarkMode,
    WebDictionaryChat? Function()? chat,
    WebDictionaryApi? Function()? api,
    String? site,
    bool? lemma,
  }) {
    return WebDictionaryConfig(
      urlTemplate: urlTemplate ?? this.urlTemplate,
      css: css ?? this.css,
      spaceReplacement: spaceReplacement ?? this.spaceReplacement,
      adBlock: adBlock ?? this.adBlock,
      autoDarkMode: autoDarkMode ?? this.autoDarkMode,
      chat: chat != null ? chat() : this.chat,
      api: api != null ? api() : this.api,
      site: site ?? this.site,
      lemma: lemma ?? this.lemma,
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
      other.autoDarkMode == autoDarkMode &&
      other.chat == chat &&
      other.api == api &&
      other.site == site &&
      other.lemma == lemma;

  @override
  int get hashCode => Object.hash(
    urlTemplate,
    css,
    spaceReplacement,
    adBlock,
    autoDarkMode,
    chat,
    api,
    site,
    lemma,
  );

  /// Why this config cannot be saved, or null when it can.
  WebDictionaryUrlProblem? get problem {
    // An API dictionary has no page; its service is checked in AI settings.
    if (api != null) return null;
    final chat = this.chat;
    if (chat == null) return validateWebDictionaryUrl(urlTemplate);
    final urlProblem = validateWebDictionaryUrl(
      urlTemplate,
      needsPlaceholder: false,
    );
    if (urlProblem != null) return urlProblem;
    if (chat.inputSelector.trim().isEmpty) {
      return WebDictionaryUrlProblem.noInputSelector;
    }
    return null;
  }
}

/// Why a URL template cannot be used, or null when it can.
enum WebDictionaryUrlProblem { notHttp, noPlaceholder, noInputSelector }

/// Checks a URL template. A chat page passes [needsPlaceholder] false,
/// since the word is typed into the page instead.
WebDictionaryUrlProblem? validateWebDictionaryUrl(
  String template, {
  bool needsPlaceholder = true,
}) {
  final trimmed = template.trim();
  final uri = Uri.tryParse(
    trimmed.replaceAll(webDictionaryWordPlaceholder, "word"),
  );
  if (uri == null ||
      !(uri.isScheme("http") || uri.isScheme("https")) ||
      uri.host.isEmpty) {
    return WebDictionaryUrlProblem.notHttp;
  }
  if (needsPlaceholder && !trimmed.contains(webDictionaryWordPlaceholder)) {
    return WebDictionaryUrlProblem.noPlaceholder;
  }
  return null;
}

/// One dictionary read from a Dictionariez export.
typedef ImportedWebDictionary = ({String name, WebDictionaryConfig config});

class WebDictionaryImportResult {
  final List<ImportedWebDictionary> dictionaries;

  /// Chat dictionaries read; they are in [dictionaries] too.
  final int chatCount;

  /// API dictionaries read (Ciyue's own `ciyueApi` entries); they are in
  /// [dictionaries] too.
  final int apiCount;

  /// Entries with no name or no usable URL.
  final int skippedInvalid;

  const WebDictionaryImportResult({
    required this.dictionaries,
    this.chatCount = 0,
    this.apiCount = 0,
    this.skippedInvalid = 0,
  });
}

/// Reads dictionaries in the Dictionariez format: one object or a list of
/// objects with `dictName`, `windowUrl`, `css`, `fixSpaceInWords`,
/// `noAdBlocker` and `noAutoDarkMode`. An object holding such a list under
/// `dicts` or `allDicts` works too. Entries with `inputSelector` or a
/// prompt are chat dictionaries, read with `submitButtonSelector`,
/// `prompt` (or the older `chatgptPrompt`), `promptWithContext`,
/// `translationPrompt` and `isRichEditor`.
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
  var chatCount = 0;
  var apiCount = 0;
  var skippedInvalid = 0;
  for (final item in items) {
    if (item is! Map) {
      skippedInvalid++;
      continue;
    }
    final map = item.cast<String, dynamic>();
    String text(String key) => (map[key] as Object?)?.toString() ?? "";
    final name = text("dictName").trim();
    final url = text("windowUrl").trim();
    final inputSelector = text("inputSelector").trim();
    final apiJson = map["ciyueApi"];
    if (apiJson is Map) {
      if (name.isEmpty) {
        skippedInvalid++;
        continue;
      }
      apiCount++;
      dictionaries.add((
        name: name,
        config: WebDictionaryConfig(
          urlTemplate: "",
          api: WebDictionaryApi.fromJson(apiJson.cast<String, dynamic>()),
        ),
      ));
      continue;
    }
    final isChat =
        inputSelector.isNotEmpty ||
        map["prompt"] != null ||
        map["chatgptPrompt"] != null;
    final config = WebDictionaryConfig(
      urlTemplate: url,
      css: text("css"),
      spaceReplacement: text("fixSpaceInWords"),
      adBlock: map["noAdBlocker"] != true,
      autoDarkMode: map["noAutoDarkMode"] != true,
      // Ciyue's own key; Dictionariez has no lemma service.
      lemma: map["ciyueNoLemma"] != true,
      chat: isChat
          ? WebDictionaryChat(
              inputSelector: inputSelector,
              submitSelector: text("submitButtonSelector").trim(),
              prompt: text("prompt").isNotEmpty
                  ? text("prompt")
                  : text("chatgptPrompt"),
              promptWithContext: text("promptWithContext"),
              translationPrompt: text("translationPrompt"),
              richEditor: map["isRichEditor"] == true,
              autoSend: map["autoSend"] == true,
            )
          : null,
    );
    if (name.isEmpty || config.problem != null) {
      skippedInvalid++;
      continue;
    }
    if (isChat) chatCount++;
    dictionaries.add((name: name, config: config));
  }
  return WebDictionaryImportResult(
    dictionaries: dictionaries,
    chatCount: chatCount,
    apiCount: apiCount,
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
        // API dictionaries are Ciyue's own; Dictionariez skips the entry.
        if (dict.config.api != null)
          "ciyueApi": dict.config.api!.toJson()
        else
          "windowUrl": dict.config.urlTemplate,
        if (dict.config.css.isNotEmpty) "css": dict.config.css,
        if (dict.config.spaceReplacement.isNotEmpty)
          "fixSpaceInWords": dict.config.spaceReplacement,
        if (!dict.config.adBlock) "noAdBlocker": true,
        if (!dict.config.autoDarkMode) "noAutoDarkMode": true,
        if (!dict.config.lemma) "ciyueNoLemma": true,
        ...?_chatExport(dict.config.chat),
      },
  ]);
}

Map<String, Object>? _chatExport(WebDictionaryChat? chat) {
  if (chat == null) return null;
  return {
    "inputSelector": chat.inputSelector,
    if (chat.submitSelector.isNotEmpty)
      "submitButtonSelector": chat.submitSelector,
    if (chat.prompt.isNotEmpty) "prompt": chat.prompt,
    if (chat.promptWithContext.isNotEmpty)
      "promptWithContext": chat.promptWithContext,
    if (chat.translationPrompt.isNotEmpty)
      "translationPrompt": chat.translationPrompt,
    if (chat.richEditor) "isRichEditor": true,
    if (chat.autoSend) "autoSend": true,
  };
}

/// Preference keys. All are on the app's preferences allow list.
const webDictionariesPrefsKey = "webDictionaries";
const webDictionaryPreloadAllPrefsKey = "webDictionaryPreloadAll";

/// Called after web dictionary settings change on this device, so the
/// sync can note when (see services/cloud_sync/web_settings_sync.dart).
void Function()? onWebSettingsEdited;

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

  Future<void> _save(Map<int, WebDictionaryConfig> configs) async {
    await _write(
      jsonEncode({
        for (final entry in configs.entries)
          entry.key.toString(): entry.value.toJson(),
      }),
    );
    onWebSettingsEdited?.call();
  }
}

/// A new key for [WebDictionaryConfig.site].
String newWebDictionarySiteKey() =>
    "site-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}";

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
    final problem = config.problem;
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
    final problem = config.problem;
    if (problem != null) {
      throw ArgumentError("Invalid URL template: ${problem.name}");
    }
    await _dictionaryListDao.updateTitle(id, title);
    final saved = config.copyWith(urlTemplate: config.urlTemplate.trim());
    await store.put(id, saved);
    await _shareSite(id, saved);
  }

  /// Copies the site settings of [source] to the other entries of its
  /// site, so a fixed selector or a new model reaches all of them.
  Future<void> _shareSite(int id, WebDictionaryConfig source) async {
    if (source.site.isEmpty) return;
    for (final entry in store.all().entries) {
      if (entry.key == id || entry.value.site != source.site) continue;
      final shared = entry.value.withSharedFrom(source);
      if (shared != entry.value) await store.put(entry.key, shared);
    }
  }

  /// Adds another entry on the same site as [id], named [name], with the
  /// same prompts to start from. Both entries then share their site
  /// settings. Returns the new entry's id.
  Future<int> addEntryOnSameSite(int id, String name) async {
    final original = store.get(id);
    if (original == null) {
      throw ArgumentError("No web dictionary with id $id");
    }
    var config = original;
    if (config.site.isEmpty) {
      config = config.copyWith(site: newWebDictionarySiteKey());
      await store.put(id, config);
    }
    return create(name, config);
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
