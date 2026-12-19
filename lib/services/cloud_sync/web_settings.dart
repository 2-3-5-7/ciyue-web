// ciyue-web: the web dictionary settings as one snapshot, for the backup
// file and for the manual cloud copy (web_config_cloud.dart).
//
// Web dictionaries, presets and the lemma service live in the app
// preferences, outside Ciyue's own data. Here they are read as one map,
// keyed by name rather than by local id (ids differ between devices), and
// written back. Restoring a snapshot exactly also deletes what it lacks.
//
// What stays on each device: how many pages load at once and the preload
// switch (a phone wants fewer than a desktop). API keys are never part of
// a web dictionary; they stay in the AI settings.

import "dart:convert";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/models/dictionary_lookup.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/services/lemma.dart";

const _dictionaryPrefix = "dict:";
const _presetPrefix = "preset:";
const _settingPrefix = "setting:";

/// The default group is Ciyue's own and exists on every device; it is
/// never part of the snapshot.
const _defaultGroupName = "Default";

/// Settings in the snapshot, by key, with their preference keys.
const webSnapshotSettings = <String, String>{
  "${_settingPrefix}lemmaService": lemmaServicePrefsKey,
  "${_settingPrefix}studyLanguage": presetStudyLanguagePrefsKey,
};
const _autoSwitchKey = "${_settingPrefix}presetAutoSwitch";

/// [value] as JSON with sorted keys, so equal data compares equal.
String canonicalWebSettingsJson(Object? value) => jsonEncode(_sorted(value));

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return value.map(_sorted).toList();
  return value;
}

bool sameWebSettingsData(Object? a, Object? b) =>
    canonicalWebSettingsJson(a) == canonicalWebSettingsJson(b);

/// Reads this device's web settings and writes a snapshot back.
abstract interface class WebSettingsSource {
  /// The current values by key (`dict:<name>`, `preset:<name>`,
  /// `setting:<name>`).
  Future<Map<String, Map<String, dynamic>>> read();

  /// Makes this device hold [target]. Returns whether anything changed.
  Future<bool> apply(Map<String, Map<String, dynamic>?> target);
}

/// What to give [WebSettingsSource.apply] so this device holds exactly
/// [snapshot]: everything in it, and a deletion for each key of [local]
/// it lacks.
Map<String, Map<String, dynamic>?> exactWebSettingsTarget(
  Map<String, Map<String, dynamic>> snapshot,
  Map<String, Map<String, dynamic>> local,
) => {
  for (final entry in snapshot.entries)
    if (!sameWebSettingsData(entry.value, local[entry.key]))
      entry.key: entry.value,
  for (final key in local.keys)
    if (!snapshot.containsKey(key)) key: null,
};

/// The keys of [local] that restoring [snapshot] exactly deletes.
List<String> webSettingsRemovedBy(
  Map<String, Map<String, dynamic>> snapshot,
  Map<String, Map<String, dynamic>> local,
) => [
  for (final key in local.keys)
    if (!snapshot.containsKey(key)) key,
];

/// Preference access for [AppWebSettingsSource]; tests pass a map.
class WebSyncPrefs {
  final Object? Function(String key) get;
  final Future<void> Function(String key, Object value) set;
  final Future<void> Function(String key) remove;

  const WebSyncPrefs({
    required this.get,
    required this.set,
    required this.remove,
  });

  factory WebSyncPrefs.app() => WebSyncPrefs(
    get: prefs.get,
    set: (key, value) => switch (value) {
      final bool v => prefs.setBool(key, v),
      final int v => prefs.setInt(key, v),
      _ => prefs.setString(key, value.toString()),
    },
    remove: prefs.remove,
  );

  factory WebSyncPrefs.memory([Map<String, Object>? values]) {
    final map = values ?? <String, Object>{};
    return WebSyncPrefs(
      get: (key) => map[key],
      set: (key, value) async => map[key] = value,
      remove: (key) async => map.remove(key),
    );
  }
}

/// The web dictionaries, presets and settings of this app.
class AppWebSettingsSource implements WebSettingsSource {
  final AppDatabase db;
  final WebDictionaryStore store;
  final WebSyncPrefs preferences;

  /// The group in use; a deleted preset that is in use stays here.
  final int Function() currentGroupId;

  AppWebSettingsSource({
    required this.db,
    required this.store,
    required this.preferences,
    required this.currentGroupId,
  });

  DictionaryListDao get _dictionaries => DictionaryListDao(db);
  DictGroupDao get _groups => DictGroupDao(db);

  Map<int, PresetRule> get _rules =>
      decodePresetRules(preferences.get(presetRulesPrefsKey) as String?);

  Future<void> _saveRules(Map<int, PresetRule> rules) =>
      preferences.set(presetRulesPrefsKey, encodePresetRules(rules));

  @override
  Future<Map<String, Map<String, dynamic>>> read() async {
    final result = <String, Map<String, dynamic>>{};
    final configs = store.all();
    final rows = await _dictionaries.all();
    final titles = <int, String>{};
    for (final row in rows) {
      final title = row.title ?? "";
      titles[row.id] = title;
      final config = configs[row.id];
      if (!DictionaryType.isWeb(row.type) || config == null) continue;
      result.putIfAbsent("$_dictionaryPrefix$title", config.toJson);
    }

    final rules = _rules;
    for (final group in await _groups.getAllGroups()) {
      final rule = rules[group.id];
      if (rule == null || group.name == _defaultGroupName) continue;
      final key = "$_presetPrefix${group.name}";
      if (result.containsKey(key)) continue;
      final here = [
        for (final id in await _groups.getDictIds(group.id)) ?titles[id],
      ];
      result[key] = {"members": here, "rule": rule.toJson()};
    }

    for (final entry in webSnapshotSettings.entries) {
      final value = preferences.get(entry.value);
      if (value is String && value.isNotEmpty) {
        result[entry.key] = {"value": value};
      }
    }
    final autoSwitch = preferences.get(presetAutoSwitchPrefsKey);
    if (autoSwitch is bool) result[_autoSwitchKey] = {"value": autoSwitch};
    return result;
  }

  @override
  Future<bool> apply(Map<String, Map<String, dynamic>?> target) async {
    var changed = false;
    final service = WebDictionaryService(db, store);

    // Dictionaries first, so presets can find them by name.
    final webIds = <String, int>{};
    for (final dict in await service.list()) {
      webIds.putIfAbsent(dict.name, () => dict.id);
    }
    for (final entry in target.entries) {
      if (!entry.key.startsWith(_dictionaryPrefix)) continue;
      final name = entry.key.substring(_dictionaryPrefix.length);
      final id = webIds[name];
      final data = entry.value;
      try {
        if (data == null) {
          if (id == null) continue;
          await service.delete(id);
        } else {
          final config = WebDictionaryConfig.fromJson(data);
          if (id == null) {
            await service.create(name, config);
          } else {
            await store.put(id, config);
          }
        }
        changed = true;
      } catch (e) {
        talker.warning("Could not sync web dictionary $name: $e");
      }
    }

    final idsByTitle = <String, int>{};
    for (final row in await _dictionaries.all()) {
      idsByTitle.putIfAbsent(row.title ?? "", () => row.id);
    }
    final groupsByName = <String, int>{};
    for (final group in await _groups.getAllGroups()) {
      groupsByName.putIfAbsent(group.name, () => group.id);
    }
    final rules = _rules;
    var rulesChanged = false;
    for (final entry in target.entries) {
      if (!entry.key.startsWith(_presetPrefix)) continue;
      final name = entry.key.substring(_presetPrefix.length);
      if (name == _defaultGroupName) continue;
      final id = groupsByName[name];
      final data = entry.value;
      if (data == null) {
        if (id == null || id == currentGroupId()) continue;
        await _groups.removeGroup(id);
        rules.remove(id);
        rulesChanged = changed = true;
        continue;
      }
      final members = [
        for (final title in (data["members"] as List? ?? const []))
          ?idsByTitle[title],
      ];
      final rule = PresetRule.fromJson(
        (data["rule"] as Map? ?? const {}).cast<String, dynamic>(),
      );
      if (id == null) {
        final created = await _groups.addGroup(name, members);
        rules[created] = rule;
      } else {
        final current = await _groups.getDictIds(id);
        if (current.join(",") != members.join(",")) {
          await _groups.updateDictIds(id, members);
        }
        rules[id] = rule;
      }
      rulesChanged = changed = true;
    }
    if (rulesChanged) await _saveRules(rules);

    for (final entry in target.entries) {
      final prefsKey = entry.key == _autoSwitchKey
          ? presetAutoSwitchPrefsKey
          : webSnapshotSettings[entry.key];
      if (prefsKey == null) continue;
      final value = entry.value?["value"];
      if (value == null) {
        await preferences.remove(prefsKey);
      } else {
        await preferences.set(prefsKey, value as Object);
      }
      changed = true;
    }
    return changed;
  }
}
