// ciyue-web: DictBund is a fork of Ciyue (词悦) and keeps its MIT notice.

import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:material_ui/material_ui.dart";

class BasedOnCiyueTile extends StatelessWidget {
  const BasedOnCiyueTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      leading: const Icon(Icons.favorite_outline_rounded),
      title: Text(l10n.aboutBasedOnCiyue),
      subtitle: const Text("MIT License \u{b7} \u{a9} 2024-2025 Mumulhl"),
    );
  }
}
