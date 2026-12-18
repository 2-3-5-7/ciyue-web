// ciyue-web: settings for presets (dictionary groups with rules) and the
// per-device limit on web pages that load at once.

import "dart:async";

import "package:ciyue/database/app/app.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/viewModels/dictionary_presets.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";

/// Opens the rule of [group] from its tile in the group list.
class PresetRuleButton extends ConsumerWidget {
  final DictGroupData group;

  const PresetRuleButton({super.key, required this.group});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rule = ref.watch(
      dictionaryPresetsProvider.select((s) => s.ruleFor(group.id)),
    );
    return IconButton(
      key: ValueKey("presetRule_${group.id}"),
      tooltip: AppLocalizations.of(context)!.presetRules,
      icon: Icon(rule.auto ? Icons.tune : Icons.tune_outlined, size: 20),
      color: rule.auto ? Theme.of(context).colorScheme.primary : null,
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => PresetRuleDialog(group: group),
      ),
    );
  }
}

class PresetRuleDialog extends ConsumerWidget {
  final DictGroupData group;

  const PresetRuleDialog({super.key, required this.group});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final rule = ref.watch(
      dictionaryPresetsProvider.select((s) => s.ruleFor(group.id)),
    );
    final notifier = ref.read(dictionaryPresetsProvider.notifier);
    void save(PresetRule next) => unawaited(notifier.setRule(group.id, next));
    return AlertDialog(
      title: Text(
        "${l10n.presetRules} · ${group.name == "Default" ? l10n.default_ : group.name}",
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const ValueKey("presetRuleAuto"),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.presetAuto),
              value: rule.auto,
              onChanged: (value) => save(rule.copyWith(auto: value)),
            ),
            const SizedBox(height: 8),
            Text(l10n.presetKind),
            const SizedBox(height: 6),
            SegmentedButton<PresetTextKind>(
              key: const ValueKey("presetRuleKind"),
              segments: [
                ButtonSegment(
                  value: PresetTextKind.any,
                  label: Text(l10n.presetKindAny),
                ),
                ButtonSegment(
                  value: PresetTextKind.word,
                  label: Text(l10n.presetKindWord),
                ),
                ButtonSegment(
                  value: PresetTextKind.sentence,
                  label: Text(l10n.presetKindSentence),
                ),
              ],
              selected: {rule.kind},
              onSelectionChanged: rule.auto
                  ? (value) => save(rule.copyWith(kind: value.first))
                  : null,
            ),
            const SizedBox(height: 12),
            Text(l10n.presetLanguage),
            const SizedBox(height: 6),
            _LanguageChips(
              selected: rule.language,
              enabled: rule.auto,
              onSelected: (code) => save(rule.copyWith(language: code)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}

class _LanguageChips extends StatelessWidget {
  final String selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  const _LanguageChips({
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final entry in {
          "": l10n.presetLanguageAny,
          ...presetLanguages,
        }.entries)
          ChoiceChip(
            key: ValueKey("presetLanguage_${entry.key}"),
            label: Text(entry.value),
            selected: selected == entry.key,
            onSelected: enabled ? (_) => onSelected(entry.key) : null,
          ),
      ],
    );
  }
}

/// The switch for automatic preset switching and the study language, at
/// the top of the group list where presets are picked by hand.
class PresetQuickBar extends ConsumerWidget {
  const PresetQuickBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final presets = ref.watch(dictionaryPresetsProvider);
    final notifier = ref.read(dictionaryPresetsProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const ValueKey("presetAutoSwitch"),
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.presetAutoSwitch),
          subtitle: Text(l10n.presetAutoSwitchDescription),
          value: presets.autoSwitch,
          onChanged: (value) => unawaited(notifier.setAutoSwitch(value)),
        ),
        Text(l10n.presetStudyLanguage),
        const SizedBox(height: 4),
        _LanguageChips(
          selected: presets.studyLanguage,
          onSelected: (code) => unawaited(notifier.setStudyLanguage(code)),
        ),
        const Divider(height: 20),
      ],
    );
  }
}

/// Lets the user pick how many web pages may load at once on this device.
Future<void> showMaxLiveWebPagesDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _MaxLiveWebPagesDialog(),
  );
}

class _MaxLiveWebPagesDialog extends ConsumerWidget {
  const _MaxLiveWebPagesDialog();

  static const _choices = [0, 1, 2, 3, 4, 6, 8];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final current = ref.watch(
      dictionaryPresetsProvider.select((s) => s.maxLiveWebPages),
    );
    return AlertDialog(
      title: Text(l10n.webDictMaxLive),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.webDictMaxLiveDescription),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final value in _choices)
                ChoiceChip(
                  key: ValueKey("webDictMaxLive_$value"),
                  label: Text(
                    value == 0 ? l10n.webDictMaxLiveUnlimited : "$value",
                  ),
                  selected: current == value,
                  onSelected: (_) => unawaited(
                    ref
                        .read(dictionaryPresetsProvider.notifier)
                        .setMaxLiveWebPages(value),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
