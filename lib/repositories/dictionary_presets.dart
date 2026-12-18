// ciyue-web: rules that turn Ciyue's dictionary groups into presets.
//
// A preset is an ordinary dictionary group (any mix of local, web page,
// AI chat and API dictionaries) plus a rule saying when it fits: for single
// words, for sentences or for both, and for which study language. With
// automatic switching on, each lookup moves to the first preset whose rule
// fits, unless the current one already fits. The study language is chosen
// by hand, since guessing it from a word is unreliable.
//
// Rules live here, never in a dictionary entry, so one entry can sit in
// several presets. They are kept in the app preferences by group id, which
// leaves the database schema as upstream has it.

import "dart:convert";

import "package:ciyue/repositories/web_dictionary.dart";

/// Which lookups a preset is for.
enum PresetTextKind {
  any,
  word,
  sentence;

  static PresetTextKind fromName(String? name) => PresetTextKind.values
      .firstWhere((kind) => kind.name == name, orElse: () => any);

  bool fits(String text) => switch (this) {
    any => true,
    word => !isWebDictionarySentence(text),
    sentence => isWebDictionarySentence(text),
  };
}

/// When a dictionary group is picked automatically.
class PresetRule {
  /// Takes part in automatic switching.
  final bool auto;

  final PresetTextKind kind;

  /// Study language code (`en`, `de`, …). Empty fits every language.
  final String language;

  const PresetRule({
    this.auto = false,
    this.kind = PresetTextKind.any,
    this.language = "",
  });

  factory PresetRule.fromJson(Map<String, dynamic> json) => PresetRule(
    auto: json["auto"] as bool? ?? false,
    kind: PresetTextKind.fromName(json["kind"] as String?),
    language: json["language"] as String? ?? "",
  );

  Map<String, dynamic> toJson() => {
    "auto": auto,
    "kind": kind.name,
    "language": language,
  };

  PresetRule copyWith({bool? auto, PresetTextKind? kind, String? language}) {
    return PresetRule(
      auto: auto ?? this.auto,
      kind: kind ?? this.kind,
      language: language ?? this.language,
    );
  }

  /// Whether this preset fits [text] while studying [studyLanguage].
  bool fits(String text, String studyLanguage) =>
      auto &&
      kind.fits(text) &&
      (language.isEmpty || language == studyLanguage);

  @override
  bool operator ==(Object other) =>
      other is PresetRule &&
      other.auto == auto &&
      other.kind == kind &&
      other.language == language;

  @override
  int get hashCode => Object.hash(auto, kind, language);
}

/// Study languages offered in the settings, by code, with their own names.
const presetLanguages = <String, String>{
  "en": "English",
  "de": "Deutsch",
  "fr": "Français",
  "es": "Español",
  "ja": "日本語",
};

/// The group to switch to for [text], or null to stay on [currentGroupId].
///
/// [groupIds] is the group list in display order. The current group is
/// kept when it fits, so picking a fitting preset by hand sticks; otherwise
/// the first fitting group wins. Nothing fits: stay.
int? pickPresetGroup({
  required String text,
  required List<int> groupIds,
  required int currentGroupId,
  required Map<int, PresetRule> rules,
  required String studyLanguage,
}) {
  if (text.trim().isEmpty) return null;
  bool fits(int id) => rules[id]?.fits(text, studyLanguage) ?? false;
  if (fits(currentGroupId)) return null;
  for (final id in groupIds) {
    if (fits(id)) return id;
  }
  return null;
}

/// Preference keys, all on the app's preferences allow list.
const presetRulesPrefsKey = "dictionaryPresetRules";
const presetAutoSwitchPrefsKey = "dictionaryPresetAutoSwitch";
const presetStudyLanguagePrefsKey = "dictionaryPresetLanguage";

/// How many web pages (web and AI chat dictionaries) may load at once on
/// this device. 0 means no limit. Meant to stay per device when sync
/// arrives: a phone wants fewer than a desktop.
const webDictionaryMaxLivePrefsKey = "webDictionaryMaxLive";

/// Preset rules by group id, as stored in the preferences. Damaged JSON
/// reads as no rules.
Map<int, PresetRule> decodePresetRules(String? text) {
  if (text == null || text.isEmpty) return {};
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map) return {};
    return {
      for (final entry in decoded.entries)
        if (int.tryParse(entry.key.toString()) case final id?)
          if (entry.value is Map)
            id: PresetRule.fromJson(
              (entry.value as Map).cast<String, dynamic>(),
            ),
    };
  } on FormatException {
    return {};
  }
}

String encodePresetRules(Map<int, PresetRule> rules) => jsonEncode({
  for (final entry in rules.entries) entry.key.toString(): entry.value.toJson(),
});
