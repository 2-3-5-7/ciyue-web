// ciyue-web: preset settings as app state, and the switch to the preset
// that fits a lookup.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/repositories/dictionary.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

@immutable
class DictionaryPresetsState {
  final Map<int, PresetRule> rules;
  final bool autoSwitch;
  final String studyLanguage;

  /// Web pages that may load at once on this device; 0 is no limit.
  final int maxLiveWebPages;

  const DictionaryPresetsState({
    this.rules = const {},
    this.autoSwitch = false,
    this.studyLanguage = "",
    this.maxLiveWebPages = 0,
  });

  PresetRule ruleFor(int groupId) => rules[groupId] ?? const PresetRule();

  DictionaryPresetsState copyWith({
    Map<int, PresetRule>? rules,
    bool? autoSwitch,
    String? studyLanguage,
    int? maxLiveWebPages,
  }) {
    return DictionaryPresetsState(
      rules: rules ?? this.rules,
      autoSwitch: autoSwitch ?? this.autoSwitch,
      studyLanguage: studyLanguage ?? this.studyLanguage,
      maxLiveWebPages: maxLiveWebPages ?? this.maxLiveWebPages,
    );
  }
}

class DictionaryPresetsNotifier extends Notifier<DictionaryPresetsState> {
  @override
  DictionaryPresetsState build() {
    try {
      final state = DictionaryPresetsState(
        rules: decodePresetRules(prefs.getString(presetRulesPrefsKey)),
        autoSwitch: prefs.getBool(presetAutoSwitchPrefsKey) ?? false,
        studyLanguage: prefs.getString(presetStudyLanguagePrefsKey) ?? "",
        maxLiveWebPages: prefs.getInt(webDictionaryMaxLivePrefsKey) ?? 0,
      );
      webDictionaryLoadGate.limit = state.maxLiveWebPages;
      return state;
    } catch (_) {
      // Preferences are not initialized in some tests.
      return const DictionaryPresetsState();
    }
  }

  Future<void> setRule(int groupId, PresetRule rule) async {
    final rules = {...state.rules, groupId: rule};
    state = state.copyWith(rules: rules);
    await prefs.setString(presetRulesPrefsKey, encodePresetRules(rules));
    onWebSettingsEdited?.call();
  }

  Future<void> setAutoSwitch(bool value) async {
    state = state.copyWith(autoSwitch: value);
    await prefs.setBool(presetAutoSwitchPrefsKey, value);
    onWebSettingsEdited?.call();
  }

  Future<void> setStudyLanguage(String code) async {
    state = state.copyWith(studyLanguage: code);
    await prefs.setString(presetStudyLanguagePrefsKey, code);
    onWebSettingsEdited?.call();
  }

  Future<void> setMaxLiveWebPages(int value) async {
    final limit = value < 0 ? 0 : value;
    state = state.copyWith(maxLiveWebPages: limit);
    webDictionaryLoadGate.limit = limit;
    await prefs.setInt(webDictionaryMaxLivePrefsKey, limit);
  }
}

final dictionaryPresetsProvider =
    NotifierProvider<DictionaryPresetsNotifier, DictionaryPresetsState>(
      DictionaryPresetsNotifier.new,
    );

/// Moves to the preset that fits [word], when automatic switching is on
/// and the current group does not fit. Switching reloads the lookup, as a
/// switch by hand does.
Future<void> applyDictionaryPresetFor(WidgetRef ref, String word) async {
  final presets = ref.read(dictionaryPresetsProvider);
  if (!presets.autoSwitch || presets.rules.isEmpty) return;
  final model = ref.read(dictManagerModelProvider);
  if (model.isSwitchingGroup) return;
  final target = pickPresetGroup(
    text: word,
    groupIds: [for (final group in dictManager.groups) group.id],
    currentGroupId: model.groupId,
    rules: presets.rules,
    studyLanguage: presets.studyLanguage,
  );
  if (target != null) await model.setCurrentGroup(target);
}

/// Decides which web pages may load when a device limit is set. Pages
/// get a place in the order they ask; one that is over the limit waits,
/// and loads when an earlier page goes away or when it is tapped. A page
/// that has loaded keeps its place until it is closed.
class WebDictionaryLoadGate extends ChangeNotifier {
  int _limit = 0;
  final _loaded = <Object>{};
  final _waiting = <Object>[];

  int get limit => _limit;
  set limit(int value) {
    if (value == _limit) return;
    _limit = value;
    notifyListeners();
  }

  /// Whether [page] may load now. A page that may not is queued.
  bool request(Object page) {
    if (_loaded.contains(page)) return true;
    final hasRoom = _limit <= 0 || _loaded.length < _limit;
    if (hasRoom && (_waiting.isEmpty || identical(_waiting.first, page))) {
      _waiting.remove(page);
      _loaded.add(page);
      if (_waiting.isNotEmpty && (_limit <= 0 || _loaded.length < _limit)) {
        // Room for the next one too: let it ask again.
        scheduleMicrotask(notifyListeners);
      }
      return true;
    }
    if (!_waiting.contains(page)) _waiting.add(page);
    return false;
  }

  /// Loads [page] now, past the limit, because the user asked for it.
  void force(Object page) {
    _waiting.remove(page);
    if (_loaded.add(page)) notifyListeners();
  }

  void leave(Object page) {
    final wasLoaded = _loaded.remove(page);
    _waiting.remove(page);
    if (wasLoaded) notifyListeners();
  }
}

final webDictionaryLoadGate = WebDictionaryLoadGate();
