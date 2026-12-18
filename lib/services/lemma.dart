// ciyue-web: base forms of German words from a lemma service, so web
// dictionaries can open the entry for "Haus" when "Häuser" was selected.
//
// The service is one address for the whole app, with <word> where the
// word goes, and answers with the base form as plain text. Zack's Cloudflare
// Worker does this with d=raw (see docs-web/lemma.md). Anything unexpected
// falls back to the word as selected, so a lookup never fails because of it.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
import "package:http/http.dart" as http;

/// Preference key of the lemma service address. Empty turns lemmas off.
const lemmaServicePrefsKey = "webDictionaryLemmaService";

/// Zack's service, offered in settings as a one-tap fill.
const suggestedLemmaService = "https://dict.308611.xyz/?w=<word>&d=raw";

/// Whether [template] can be used: http(s) and containing `<word>`.
bool isValidLemmaService(String template) {
  final trimmed = template.trim();
  if (!trimmed.contains("<word>")) return false;
  final uri = Uri.tryParse(trimmed.replaceAll("<word>", "x"));
  return uri != null &&
      (uri.scheme == "http" || uri.scheme == "https") &&
      uri.host.isNotEmpty;
}

/// Whether [text] should be sent to the service: one word, no spaces.
bool canLemmatize(String text) {
  final trimmed = text.trim();
  // The words the lemma router accepts: one German word, at most 80
  // characters. Anything else (a phrase, punctuation) is looked up as is.
  return trimmed.length <= 80 &&
      RegExp(r"^[a-zA-ZäöüÄÖÜß0-9\-]+$").hasMatch(trimmed);
}

/// The base form in a service answer, or null when the answer is not one
/// plain word (an error page, HTML, an empty body).
String? parseLemmaResponse(int statusCode, String body) {
  if (statusCode != 200) return null;
  final lemma = body.trim();
  if (!canLemmatize(lemma) || lemma.contains(RegExp(r"[<>{}]"))) {
    return null;
  }
  return lemma;
}

class LemmaService {
  LemmaService({
    http.Client? client,
    String Function()? template,
    this.timeout = const Duration(seconds: 5),
  }) : _client = client ?? http.Client(),
       _template =
           template ?? (() => prefs.getString(lemmaServicePrefsKey) ?? "");

  final http.Client _client;
  final String Function() _template;
  final Duration timeout;
  final _cache = <String, String>{};
  final _pending = <String, Future<String>>{};

  bool get enabled => isValidLemmaService(_template());

  /// The base form already known for [word], if any.
  String? cached(String word) => _cache[word.trim()];

  /// The base form of [word], or [word] itself when the service is off,
  /// unreachable or gives no usable answer.
  Future<String> lemmaOf(String word) {
    final key = word.trim();
    final template = _template().trim();
    if (!isValidLemmaService(template) || !canLemmatize(key)) {
      return Future.value(key);
    }
    final known = _cache[key];
    if (known != null) return Future.value(known);
    final pending = _pending[key];
    if (pending != null) return pending;
    final fetch = _fetch(template, key);
    _pending[key] = fetch;
    // Clears the entry once done. A whenComplete callback that returned
    // the removed future would wait for itself and never finish.
    unawaited(fetch.then((_) => _pending.remove(key)));
    return fetch;
  }

  Future<String> _fetch(String template, String word) async {
    try {
      final url = template.replaceAll("<word>", Uri.encodeComponent(word));
      final response = await _client.get(Uri.parse(url)).timeout(timeout);
      final lemma = parseLemmaResponse(response.statusCode, response.body);
      if (lemma == null) return word;
      _cache[word] = lemma;
      return lemma;
    } on Object catch (e) {
      talker.warning("Lemma lookup failed for $word: $e");
      return word;
    }
  }
}

final lemmaService = LemmaService();
