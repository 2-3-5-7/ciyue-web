// ciyue-web: cloud sync for the web dictionary settings.
//
// Ciyue's record sync covers the wordbook and flashcards, and its package
// sync covers dictionary files. Web dictionaries, presets and the lemma
// service live in the app preferences instead, so they travel here, next
// to Ciyue's own files: every device writes its records to
// `sync/web/<device>.json` under the same cloud folder (WebDAV, SFTP or
// S3), and reads everyone else's.
//
// Records are keyed by name, not by local id, because ids differ between
// devices: two devices that both added the built-in dictionaries hold the
// same names under different ids. Each record carries when it was written;
// for one name the newest record wins. A deleted dictionary or preset
// leaves a record with no data, so the deletion reaches the other devices.
//
// What stays on each device: how many pages load at once and the preload
// switch (a phone wants fewer than a desktop). API keys are never part of
// a web dictionary; they stay in the AI settings, which this does not sync.

import "dart:convert";
import "dart:io";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/database/app/daos.dart";
import "package:ciyue/models/dictionary_lookup.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/services/cloud_sync/coordinator.dart";
import "package:ciyue/services/cloud_sync/file_store.dart";
import "package:ciyue/services/lemma.dart";
import "package:crypto/crypto.dart";
import "package:path/path.dart" as p;

const _dictionaryPrefix = "dict:";
const _presetPrefix = "preset:";
const _settingPrefix = "setting:";

/// The default group is Ciyue's own and exists on every device; it is
/// never synced as a preset.
const _defaultGroupName = "Default";

/// Settings that follow the user from device to device, by record key.
const webSyncedSettings = <String, String>{
  "${_settingPrefix}lemmaService": lemmaServicePrefsKey,
  "${_settingPrefix}studyLanguage": presetStudyLanguagePrefsKey,
};
const _autoSwitchKey = "${_settingPrefix}presetAutoSwitch";

/// One synced value: [data] is null when it was deleted.
class WebSyncRecord {
  final Map<String, dynamic>? data;

  /// Milliseconds since the epoch when [device] wrote it.
  final int at;
  final String device;

  const WebSyncRecord({
    required this.data,
    required this.at,
    required this.device,
  });

  bool get deleted => data == null;

  factory WebSyncRecord.fromJson(Map<String, dynamic> json) => WebSyncRecord(
    data: (json["data"] as Map?)?.cast<String, dynamic>(),
    at: (json["at"] as num?)?.toInt() ?? 0,
    device: json["device"] as String? ?? "",
  );

  Map<String, dynamic> toJson() => {"data": data, "at": at, "device": device};

  /// Whether this record was written after [other]; the device id breaks
  /// a tie so every device picks the same one.
  bool newerThan(WebSyncRecord other) =>
      at != other.at ? at > other.at : device.compareTo(other.device) > 0;

  @override
  bool operator ==(Object other) =>
      other is WebSyncRecord &&
      other.at == at &&
      other.device == device &&
      sameWebSyncData(other.data, data);

  @override
  int get hashCode => Object.hash(at, device, canonicalWebSyncJson(data));
}

/// [value] as JSON with sorted keys, so equal data compares equal.
String canonicalWebSyncJson(Object? value) => jsonEncode(_sorted(value));

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return value.map(_sorted).toList();
  return value;
}

bool sameWebSyncData(Object? a, Object? b) =>
    canonicalWebSyncJson(a) == canonicalWebSyncJson(b);

Map<String, WebSyncRecord> decodeWebSyncRecords(String text) {
  final decoded = jsonDecode(text);
  if (decoded is! Map || decoded["records"] is! Map) return {};
  return {
    for (final entry in (decoded["records"] as Map).entries)
      if (entry.value is Map)
        entry.key.toString(): WebSyncRecord.fromJson(
          (entry.value as Map).cast<String, dynamic>(),
        ),
  };
}

String encodeWebSyncRecords(Map<String, WebSyncRecord> records) => jsonEncode({
  "format": "ciyue-web-settings",
  "version": 1,
  "records": {
    for (final entry in records.entries) entry.key: entry.value.toJson(),
  },
});

/// Merges this device's settings with the other devices' records.
///
/// [local] is what this device has now, [base] what the last sync left
/// here, so a value that differs from [base] was changed on this device
/// and gets a new record, stamped with when it was edited ([editedAt], by
/// key) or else [now]. Everything else takes the newest record among
/// [base] and [remotes]. As in most settings sync: for each entry the
/// latest edit wins, and a deletion is an edit too.
Map<String, WebSyncRecord> mergeWebSyncRecords({
  required Map<String, Map<String, dynamic>> local,
  required Map<String, WebSyncRecord> base,
  required List<Map<String, WebSyncRecord>> remotes,
  required String deviceId,
  required int now,
  Map<String, int> editedAt = const {},
}) {
  final newest = <String, WebSyncRecord>{...base};
  for (final remote in remotes) {
    remote.forEach((key, record) {
      final current = newest[key];
      if (current == null || record.newerThan(current)) newest[key] = record;
    });
  }

  final merged = <String, WebSyncRecord>{};
  final keys = {...newest.keys, ...local.keys};
  for (final key in keys) {
    final mine = local[key];
    final known = base[key];
    final changedHere = !sameWebSyncData(mine, known?.data);
    final latest = newest[key];
    if (changedHere && (mine != null || known != null)) {
      final at = editedAt[key] ?? now;
      final record = WebSyncRecord(
        data: mine,
        at: at > now ? now : at,
        device: deviceId,
      );
      merged[key] = latest != null && latest.newerThan(record)
          ? latest
          : record;
    } else if (latest != null) {
      merged[key] = latest;
    }
  }
  return merged;
}

/// When each synced value was last edited on this device, kept in the
/// preferences: by record key, a hash of the value and the time it was
/// first seen with that value. A deletion is stamped like an edit.
const webSettingsEditStampsPrefsKey = "webSettingsEditStamps";

class WebEditStamps {
  final Map<String, ({String hash, int at})> entries;

  const WebEditStamps(this.entries);

  factory WebEditStamps.decode(String? text) {
    if (text == null || text.isEmpty) return const WebEditStamps({});
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return const WebEditStamps({});
      return WebEditStamps({
        for (final entry in decoded.entries)
          if (entry.value is Map)
            entry.key.toString(): (
              hash: (entry.value as Map)["h"]?.toString() ?? "",
              at: ((entry.value as Map)["at"] as num?)?.toInt() ?? 0,
            ),
      });
    } on FormatException {
      return const WebEditStamps({});
    }
  }

  String encode() => jsonEncode({
    for (final entry in entries.entries)
      entry.key: {"h": entry.value.hash, "at": entry.value.at},
  });

  static String hashOf(Object? data) => data == null
      ? "-"
      : sha256
            .convert(utf8.encode(canonicalWebSyncJson(data)))
            .toString()
            .substring(0, 16);

  /// Stamps every value of [local] that changed since the last look with
  /// [now]; values seen before keep their time.
  WebEditStamps refreshed(Map<String, Map<String, dynamic>> local, int now) {
    final next = <String, ({String hash, int at})>{};
    for (final key in {...entries.keys, ...local.keys}) {
      final hash = hashOf(local[key]);
      final known = entries[key];
      next[key] = known != null && known.hash == hash
          ? known
          : (hash: hash, at: now);
    }
    return WebEditStamps(next);
  }

  /// Edit times of the values in [local] that still match their stamp.
  Map<String, int> editedAt(Map<String, Map<String, dynamic>> local) => {
    for (final entry in entries.entries)
      if (entry.value.hash == hashOf(local[entry.key]))
        entry.key: entry.value.at,
  };
}

/// Reads this device's synced settings and writes merged ones back.
abstract interface class WebSettingsSource {
  /// The current values by record key. [base] is the last synced state,
  /// for values this device can only partly see.
  Future<Map<String, Map<String, dynamic>>> read(
    Map<String, WebSyncRecord> base,
  );

  /// Makes this device hold [target]. Returns whether anything changed.
  Future<bool> apply(Map<String, Map<String, dynamic>?> target);
}

/// Runs one sync of the web settings against the cloud folder.
class WebSettingsSync {
  final CloudFileStore fileStore;
  final String remoteRoot;
  final String deviceId;

  /// Where this device keeps the last synced state.
  final File baseFile;
  final WebSettingsSource source;
  final int Function() clock;

  /// Where edit times are kept. Without it, edits count from when a sync
  /// finds them.
  final WebSyncPrefs? preferences;

  WebSettingsSync({
    required this.fileStore,
    required this.remoteRoot,
    required this.deviceId,
    required this.baseFile,
    required this.source,
    this.preferences,
    int Function()? clock,
  }) : clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  String get _directory =>
      p.posix.join(normalizeCloudSyncRemoteRoot(remoteRoot), "sync", "web");

  /// Returns whether this device's settings changed.
  Future<bool> sync() async {
    await fileStore.ensureDirectory(_directory);
    final temporary = await Directory.systemTemp.createTemp("ciyue-web-sync-");
    try {
      final remotes = <Map<String, WebSyncRecord>>[];
      Map<String, WebSyncRecord>? ownRemote;
      final ownName = "$deviceId.json";
      final entries = await fileStore.listDirectory(_directory);
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (entry.isDirectory || !entry.name.endsWith(".json")) continue;
        final file = File(p.join(temporary.path, "$i.json"));
        try {
          await fileStore.downloadFile(entry.path, file);
          final records = decodeWebSyncRecords(await file.readAsString());
          remotes.add(records);
          if (entry.name == ownName) ownRemote = records;
        } catch (e) {
          // One unreadable device file must not stop the others.
          talker.warning("Skipped web settings from ${entry.name}: $e");
        }
      }

      final base = await _readBase();
      final local = await source.read(base);
      final now = clock();
      // Edits the hooks did not see get the time they are found.
      final stamps = WebEditStamps.decode(
        preferences?.get(webSettingsEditStampsPrefsKey) as String?,
      ).refreshed(local, now);
      final merged = mergeWebSyncRecords(
        local: local,
        base: base,
        remotes: remotes,
        deviceId: deviceId,
        now: now,
        editedAt: stamps.editedAt(local),
      );

      if (ownRemote == null || !_sameRecords(ownRemote, merged)) {
        final upload = File(p.join(temporary.path, "upload.json"));
        await upload.writeAsString(encodeWebSyncRecords(merged), flush: true);
        await fileStore.uploadFile(p.posix.join(_directory, ownName), upload);
      }

      final target = <String, Map<String, dynamic>?>{
        for (final entry in merged.entries)
          if (!sameWebSyncData(entry.value.data, local[entry.key]))
            entry.key: entry.value.data,
      };
      _applying = true;
      final bool changed;
      try {
        changed = target.isEmpty ? false : await source.apply(target);
      } finally {
        _applying = false;
      }
      await _writeBase(merged);
      // What came from elsewhere carries its own edit time, not now.
      await preferences?.set(
        webSettingsEditStampsPrefsKey,
        WebEditStamps({
          for (final entry in merged.entries)
            entry.key: (
              hash: WebEditStamps.hashOf(entry.value.data),
              at: entry.value.at,
            ),
        }).encode(),
      );
      return changed;
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  bool _sameRecords(
    Map<String, WebSyncRecord> a,
    Map<String, WebSyncRecord> b,
  ) =>
      a.length == b.length &&
      a.entries.every((entry) => b[entry.key] == entry.value);

  Future<Map<String, WebSyncRecord>> _readBase() async {
    if (!await baseFile.exists()) return {};
    try {
      return decodeWebSyncRecords(await baseFile.readAsString());
    } catch (e) {
      talker.warning("Web settings sync state is unreadable: $e");
      return {};
    }
  }

  Future<void> _writeBase(Map<String, WebSyncRecord> records) async {
    await baseFile.parent.create(recursive: true);
    final temporary = File("${baseFile.path}.tmp");
    await temporary.writeAsString(encodeWebSyncRecords(records), flush: true);
    await temporary.rename(baseFile.path);
  }
}

var _applying = false;

/// Whether a sync is writing settings right now; its writes are not edits.
bool get webSettingsSyncApplying => _applying;

/// Stamps the edits in [source] now, so a sync later knows when they were
/// made. Called after the settings change on this device.
Future<void> stampWebSettingsEdits(
  WebSettingsSource source,
  WebSyncPrefs preferences, {
  int? now,
}) async {
  if (_applying) return;
  final stored = WebEditStamps.decode(
    preferences.get(webSettingsEditStampsPrefsKey) as String?,
  );
  final local = await source.read(const {});
  final next = stored.refreshed(
    local,
    now ?? DateTime.now().millisecondsSinceEpoch,
  );
  final text = next.encode();
  if (text != stored.encode()) {
    await preferences.set(webSettingsEditStampsPrefsKey, text);
  }
}

/// Where [deviceId]'s sync state for [spaceId] is kept.
File webSettingsSyncBaseFile(Directory appSupport, String spaceId) {
  final safe = base64Url.encode(utf8.encode(spaceId)).replaceAll("=", "");
  return File(p.join(appSupport.path, "cloud_sync", "$safe-web.json"));
}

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
  Future<Map<String, Map<String, dynamic>>> read(
    Map<String, WebSyncRecord> base,
  ) async {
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

    final known = titles.values.toSet();
    final rules = _rules;
    for (final group in await _groups.getAllGroups()) {
      final rule = rules[group.id];
      if (rule == null || group.name == _defaultGroupName) continue;
      final key = "$_presetPrefix${group.name}";
      if (result.containsKey(key)) continue;
      final here = [
        for (final id in await _groups.getDictIds(group.id)) ?titles[id],
      ];
      result[key] = {
        "members": _keepUnknown(
          here,
          (base[key]?.data?["members"] as List?)?.cast<String>() ?? const [],
          known,
        ),
        "rule": rule.toJson(),
      };
    }

    for (final entry in webSyncedSettings.entries) {
      final value = preferences.get(entry.value);
      if (value is String && value.isNotEmpty) {
        result[entry.key] = {"value": value};
      }
    }
    final autoSwitch = preferences.get(presetAutoSwitchPrefsKey);
    if (autoSwitch is bool) result[_autoSwitchKey] = {"value": autoSwitch};
    return result;
  }

  /// A preset's members as seen here: the dictionaries this device has,
  /// with the synced ones it does not have (a local dictionary that lives
  /// only on another device) kept in their place, so they are not dropped
  /// for everyone.
  List<String> _keepUnknown(
    List<String> here,
    List<String> synced,
    Set<String> known,
  ) {
    final present = here.toSet();
    final result = [
      for (final name in synced)
        if (present.contains(name) || !known.contains(name)) name,
    ];
    final listed = result.toSet();
    return [
      ...result,
      for (final name in here)
        if (!listed.contains(name)) name,
    ];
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
          : webSyncedSettings[entry.key];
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
