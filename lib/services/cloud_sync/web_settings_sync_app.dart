// ciyue-web: wiring of the web settings sync into the running app.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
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

/// Shows what a sync brought in: the preset rules, the group list, and the
/// dictionaries of the group in use.
void reloadAfterWebSettingsSync(WidgetRef ref) {
  ref.invalidate(dictionaryPresetsProvider);
  unawaited(_reloadGroups(ref.read(dictManagerModelProvider)));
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
