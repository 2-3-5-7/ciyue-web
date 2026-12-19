// ciyue-web: asks how to restore the web dictionaries in a backup when
// restoring exactly would delete some on this device.

import "package:ciyue/services/backup.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:material_ui/material_ui.dart";

const _shown = 8;

/// The name a person knows a sync key by.
String webRestoreLabel(String key, AppLocalizations l10n) {
  if (key.startsWith("dict:")) return key.substring(5);
  if (key.startsWith("preset:")) {
    return l10n.webRestorePreset(key.substring(7));
  }
  return switch (key) {
    "setting:lemmaService" => l10n.webDictLemmaService,
    "setting:studyLanguage" => l10n.presetStudyLanguage,
    "setting:presetAutoSwitch" => l10n.presetAutoSwitch,
    _ => key,
  };
}

/// Shows what restoring exactly would delete and lets the person pick.
/// Returns null when they cancel.
Future<WebRestoreMode?> chooseWebRestoreMode(
  BuildContext context,
  List<String> removed,
) {
  final l10n = AppLocalizations.of(context)!;
  final names = [for (final key in removed) webRestoreLabel(key, l10n)];
  return showDialog<WebRestoreMode>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.webRestoreTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.webRestoreRemoves(names.length)),
            const SizedBox(height: 8),
            for (final name in names.take(_shown)) Text("• $name"),
            if (names.length > _shown)
              Text(l10n.webRestoreMore(names.length - _shown)),
            const SizedBox(height: 16),
            ListTile(
              key: const ValueKey("webRestoreExact"),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restore_rounded),
              title: Text(l10n.webRestoreExact),
              subtitle: Text(l10n.webRestoreExactDescription),
              onTap: () =>
                  Navigator.of(dialogContext).pop(WebRestoreMode.exact),
            ),
            ListTile(
              key: const ValueKey("webRestoreMerge"),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.merge_rounded),
              title: Text(l10n.webRestoreMerge),
              subtitle: Text(l10n.webRestoreMergeDescription),
              onTap: () =>
                  Navigator.of(dialogContext).pop(WebRestoreMode.merge),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.cancel),
        ),
      ],
    ),
  );
}
