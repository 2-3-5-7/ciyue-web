// ciyue-web: wiring of the web settings sync into the running app.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/app_router.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/repositories/dictionary.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/services/cloud_sync/web_settings_sync.dart";
import "package:ciyue/viewModels/dictionary.dart";
import "package:ciyue/viewModels/dictionary_presets.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

/// The web settings of this app, for [WebSettingsSync].
WebSettingsSource appWebSettingsSource() => AppWebSettingsSource(
  db: mainDatabase,
  store: webDictionaryStore,
  preferences: WebSyncPrefs.app(),
  currentGroupId: () => dictManager.groupId,
);

var _stamping = false;
var _stampAgain = false;

/// Starts noting when web settings are edited, for the sync to compare.
void startWebSettingsEditStamps() {
  onWebSettingsEdited = () {
    if (_stamping) {
      _stampAgain = true;
      return;
    }
    _stamping = true;
    unawaited(_stamp());
  };
}

Future<void> _stamp() async {
  try {
    do {
      _stampAgain = false;
      await stampWebSettingsEdits(appWebSettingsSource(), WebSyncPrefs.app());
    } while (_stampAgain);
  } catch (e) {
    talker.warning("Could not note web settings edits: $e");
  } finally {
    _stamping = false;
  }
}

/// Shows what a sync brought in: the preset rules, the group list, and the
/// dictionaries of the group in use.
void reloadAfterWebSettingsSync(WidgetRef ref) {
  ref.invalidate(dictionaryPresetsProvider);
  unawaited(_reloadGroups(ref.read(dictManagerModelProvider)));
}

/// The same after a backup is restored, which has no [WidgetRef].
void reloadAfterWebSettingsImport() {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  final container = ProviderScope.containerOf(context, listen: false);
  container.invalidate(dictionaryPresetsProvider);
  unawaited(_reloadGroups(container.read(dictManagerModelProvider)));
}

Future<void> _reloadGroups(DictManagerModel model) async {
  try {
    await model.updateGroupList();
    await dictManager.waitForGroupSwitch();
    final stored = await dictGroupDao.getDictIds(dictManager.groupId);
    final loaded = dictManager.dictIds;
    for (final id in loaded.where((id) => !stored.contains(id)).toList()) {
      await model.close(id);
    }
    for (final id in stored.where((id) => !loaded.contains(id))) {
      final path = await dictionaryListDao.getPath(id);
      if (path != null) await model.add(id, path);
    }
    dictManager.dictIds = stored;
    model.update();
  } catch (e) {
    talker.warning("Could not reload dictionaries after sync: $e");
  }
}
