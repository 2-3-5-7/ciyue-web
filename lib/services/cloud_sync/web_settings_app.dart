// ciyue-web: wiring of the web settings snapshot into the running app.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/app_router.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/repositories/dictionary.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/services/cloud_sync/web_settings.dart";
import "package:ciyue/viewModels/dictionary.dart";
import "package:ciyue/viewModels/dictionary_presets.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

/// The web settings of this app, for the backup file and the cloud copy.
WebSettingsSource appWebSettingsSource() => AppWebSettingsSource(
  db: mainDatabase,
  store: webDictionaryStore,
  preferences: WebSyncPrefs.app(),
  currentGroupId: () => dictManager.groupId,
);

/// Shows restored web settings: the preset rules, the group list, and the
/// dictionaries of the group in use.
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
