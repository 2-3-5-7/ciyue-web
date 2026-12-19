// ciyue-web: adding, editing and importing web dictionaries.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/repositories/dictionary.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/repositories/web_dictionary_defaults.dart";
import "package:ciyue/services/ai.dart";
import "package:ciyue/services/lemma.dart";
import "package:ciyue/services/lemma_table.dart";
import "package:ciyue/services/toast.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/ui/core/word_display/web_dictionary_view.dart";
import "package:ciyue/ui/pages/settings/manage_dictionaries/dictionary_presets.dart";
import "package:ciyue/viewModels/dictionary_presets.dart";
import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";

final webDictionaryServiceProvider = Provider<WebDictionaryService>(
  (ref) => WebDictionaryService(mainDatabase, webDictionaryStore),
);

/// App bar button of the dictionary list: add, import, export and the
/// preload switch.
class WebDictionaryMenuButton extends ConsumerWidget {
  const WebDictionaryMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: AppLocalizations.of(context)!.webDictionaries,
      icon: const Icon(Icons.travel_explore_rounded),
      onPressed: () => showWebDictionaryMenu(context),
    );
  }
}

Future<void> showWebDictionaryMenu(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => Consumer(
      builder: (sheetContext, ref, _) {
        final l10n = AppLocalizations.of(sheetContext)!;
        final preloadAll = ref.watch(webDictionaryPreloadAllProvider);
        final maxLive = ref.watch(
          dictionaryPresetsProvider.select((s) => s.maxLiveWebPages),
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.add_link_rounded),
                title: Text(l10n.webDictNew),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showWebDictionaryForm(context));
                },
              ),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: Text(l10n.webDictImport),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showWebDictionaryImportDialog(context));
                },
              ),
              ListTile(
                key: const ValueKey("webDictAddBuiltIn"),
                leading: const Icon(Icons.library_add_rounded),
                title: Text(l10n.webDictAddBuiltIn),
                subtitle: Text(l10n.webDictAddBuiltInDescription),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(addBuiltInWebDictionaries(context, ref));
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_all_rounded),
                title: Text(l10n.webDictExport),
                onTap: () async {
                  final list = await ref
                      .read(webDictionaryServiceProvider)
                      .list();
                  await Clipboard.setData(
                    ClipboardData(
                      text: exportDictionariezJson([
                        for (final dict in list)
                          (name: dict.name, config: dict.config),
                      ]),
                    ),
                  );
                  if (sheetContext.mounted) {
                    Navigator.of(sheetContext).pop();
                  }
                  if (context.mounted) {
                    unawaited(ToastService.show(l10n.copied, context));
                  }
                },
              ),
              ListTile(
                key: const ValueKey("webDictMaxLiveTile"),
                leading: const Icon(Icons.memory_outlined),
                title: Text(l10n.webDictMaxLive),
                subtitle: Text(
                  maxLive == 0 ? l10n.webDictMaxLiveUnlimited : "$maxLive",
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showMaxLiveWebPagesDialog(context));
                },
              ),
              ListTile(
                key: const ValueKey("webDictLemmaServiceTile"),
                leading: const Icon(Icons.spellcheck_rounded),
                title: Text(l10n.webDictLemmaService),
                subtitle: Text(
                  _lemmaSummary(l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showLemmaServiceDialog(context));
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.layers_outlined),
                title: Text(l10n.webDictPreloadAll),
                subtitle: Text(l10n.webDictPreloadAllDescription),
                value: preloadAll,
                onChanged: (value) => ref
                    .read(webDictionaryPreloadAllProvider.notifier)
                    .set(value),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Asks for the app-wide lemma service address.
Future<void> showLemmaServiceDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const LemmaServiceDialog(),
  );
}

class LemmaServiceDialog extends StatefulWidget {
  const LemmaServiceDialog({super.key});

  @override
  State<LemmaServiceDialog> createState() => _LemmaServiceDialogState();
}

class _LemmaServiceDialogState extends State<LemmaServiceDialog> {
  late final _address = TextEditingController(
    text: prefs.getString(lemmaServicePrefsKey) ?? "",
  );
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _address.text.trim();
    if (text.isNotEmpty && !isValidLemmaService(text)) {
      setState(
        () => _error = AppLocalizations.of(context)!.webDictLemmaServiceInvalid,
      );
      return;
    }
    await prefs.setString(lemmaServicePrefsKey, text);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.webDictLemmaService),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey("webDictLemmaServiceAddress"),
              controller: _address,
              autocorrect: false,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                hintText: suggestedLemmaService,
                helperText: l10n.webDictLemmaServiceHint,
                helperMaxLines: 3,
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () =>
                  setState(() => _address.text = suggestedLemmaService),
              child: Text(l10n.webDictLemmaServiceSuggested),
            ),
            const Divider(height: 24),
            const LemmaTableSection(),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.save)),
      ],
    );
  }
}

/// What finds base forms now: the word list, the service, both or neither.
String _lemmaSummary(AppLocalizations l10n) {
  final address = prefs.getString(lemmaServicePrefsKey) ?? "";
  final parts = [
    if (localLemmaTable.installed) l10n.webDictLemmaTableOn,
    if (isValidLemmaService(address)) address,
  ];
  return parts.isEmpty ? l10n.webDictLemmaServiceOff : parts.join(" · ");
}

/// Download or delete the German word list that finds base forms on the
/// device.
class LemmaTableSection extends StatefulWidget {
  const LemmaTableSection({super.key});

  @override
  State<LemmaTableSection> createState() => _LemmaTableSectionState();
}

class _LemmaTableSectionState extends State<LemmaTableSection> {
  int? _received;
  var _failed = false;

  bool get _busy => _received != null;

  Future<void> _download() async {
    final directory = localLemmaTable.directory;
    if (directory == null || _busy) return;
    setState(() {
      _received = 0;
      _failed = false;
    });
    try {
      await installLemmaTable(
        directory,
        onProgress: (received) {
          if (mounted) setState(() => _received = received);
        },
      );
      localLemmaTable.reload();
    } catch (e, stackTrace) {
      talker.error("Failed to download the lemma list", e, stackTrace);
      _failed = true;
    }
    if (mounted) setState(() => _received = null);
  }

  Future<void> _remove() async {
    final directory = localLemmaTable.directory;
    if (directory == null) return;
    localLemmaTable.reload();
    await removeLemmaTable(directory);
    localLemmaTable.reload();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final installed = localLemmaTable.installed;
    final sizeMb = (lemmaTableDownloadBytes / 1024 / 1024).toStringAsFixed(1);
    final Widget action;
    if (_busy) {
      final percent = (_received! * 100 ~/ lemmaTableDownloadBytes).clamp(
        0,
        100,
      );
      action = Text(l10n.webDictLemmaTableDownloading(percent));
    } else if (installed) {
      action = Row(
        children: [
          Text(l10n.webDictLemmaTableInstalled),
          const Spacer(),
          TextButton(
            key: const ValueKey("webDictLemmaTableRemove"),
            onPressed: _remove,
            child: Text(l10n.webDictLemmaTableRemove),
          ),
        ],
      );
    } else {
      action = FilledButton.tonal(
        key: const ValueKey("webDictLemmaTableDownload"),
        onPressed: localLemmaTable.directory == null ? null : _download,
        child: Text(l10n.webDictLemmaTableDownload("$sizeMb MB")),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.webDictLemmaTable, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          l10n.webDictLemmaTableDescription,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        action,
        if (_failed)
          Text(
            l10n.webDictLemmaTableFailed,
            style: TextStyle(color: theme.colorScheme.error),
          ),
      ],
    );
  }
}

/// Adds the built-in dictionaries and presets that are missing, gives the
/// new presets their rules and switches to the first one.
Future<void> addBuiltInWebDictionaries(
  BuildContext context,
  WidgetRef ref,
) async {
  final l10n = AppLocalizations.of(context)!;
  final DefaultDictionariesResult result;
  try {
    result = await addPnlDefaults(
      ref.read(webDictionaryServiceProvider),
      dictGroupDao,
    );
  } catch (e, stackTrace) {
    talker.error("Failed to add the built-in dictionaries", e, stackTrace);
    if (context.mounted) {
      unawaited(ToastService.show(l10n.webDictAddBuiltInFailed, context));
    }
    return;
  }
  final presets = ref.read(dictionaryPresetsProvider.notifier);
  for (final entry in result.presets.entries) {
    await presets.setRule(entry.key, entry.value);
  }
  if (ref.read(dictionaryPresetsProvider).studyLanguage.isEmpty) {
    await presets.setStudyLanguage("de");
  }
  final model = ref.read(dictManagerModelProvider);
  await model.updateGroupList();
  if (result.presets.isNotEmpty) {
    await model.setCurrentGroup(result.presets.keys.first);
  }
  ref.read(manageDictionariesModelProvider).update();
  if (context.mounted) {
    unawaited(
      ToastService.show(
        l10n.webDictAddedBuiltIn(result.added, result.presets.length),
        context,
      ),
    );
  }
}

/// Loads [id] into the current group, the way ticking its box does.
Future<void> _enable(WidgetRef ref, int id) async {
  final model = ref.read(dictManagerModelProvider);
  await model.add(id, webDictionaryPath(id));
  await model.updateDictIds();
}

/// The form for a new web dictionary, or for [existing] when given.
Future<void> showWebDictionaryForm(
  BuildContext context, {
  ({int id, String name, WebDictionaryConfig config})? existing,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => WebDictionaryFormDialog(existing: existing),
  );
}

class WebDictionaryFormDialog extends ConsumerStatefulWidget {
  final ({int id, String name, WebDictionaryConfig config})? existing;

  const WebDictionaryFormDialog({super.key, this.existing});

  @override
  ConsumerState<WebDictionaryFormDialog> createState() =>
      _WebDictionaryFormDialogState();
}

/// What a web dictionary is: a page with the word in its address, an AI
/// chat page the prompt is typed into, or an AI API.
enum _WebDictKind { page, chat, api }

class _WebDictionaryFormDialogState
    extends ConsumerState<WebDictionaryFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _url;
  late final TextEditingController _css;
  late final TextEditingController _space;
  late final TextEditingController _input;
  late final TextEditingController _submit;
  late final TextEditingController _prompt;
  late final TextEditingController _translationPrompt;
  late bool _adBlock;
  late bool _autoDark;
  late bool _lemma;
  late _WebDictKind _kind;
  late final TextEditingController _apiModel;
  late final TextEditingController _apiPrompt;
  late final TextEditingController _apiSentencePrompt;
  late String _apiProvider;
  late bool _apiManual;
  late bool _richEditor;
  late bool _autoSend;
  String? _nameError;
  String? _urlError;
  String? _inputError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final config = existing?.config;
    _name = TextEditingController(text: existing?.name ?? "");
    _url = TextEditingController(text: config?.urlTemplate ?? "https://");
    _css = TextEditingController(text: config?.css ?? "");
    _space = TextEditingController(text: config?.spaceReplacement ?? "");
    _adBlock = config?.adBlock ?? true;
    _autoDark = config?.autoDarkMode ?? true;
    _lemma = config?.lemma ?? true;
    final chat = config?.chat;
    final api = config?.api;
    _kind = api != null
        ? _WebDictKind.api
        : chat != null
        ? _WebDictKind.chat
        : _WebDictKind.page;
    _apiProvider = api?.provider ?? "";
    _apiModel = TextEditingController(text: api?.model ?? "");
    _apiPrompt = TextEditingController(text: api?.prompt ?? "");
    _apiSentencePrompt = TextEditingController(
      text: api?.translationPrompt ?? "",
    );
    _apiManual = api?.manual ?? false;
    _input = TextEditingController(text: chat?.inputSelector ?? "");
    _submit = TextEditingController(text: chat?.submitSelector ?? "");
    _prompt = TextEditingController(text: chat?.prompt ?? "");
    _translationPrompt = TextEditingController(
      text: chat?.translationPrompt ?? "",
    );
    _richEditor = chat?.richEditor ?? false;
    _autoSend = chat?.autoSend ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _css.dispose();
    _space.dispose();
    _input.dispose();
    _submit.dispose();
    _prompt.dispose();
    _translationPrompt.dispose();
    _apiModel.dispose();
    _apiPrompt.dispose();
    _apiSentencePrompt.dispose();
    super.dispose();
  }

  bool get _isChat => _kind == _WebDictKind.chat;

  bool get _isApi => _kind == _WebDictKind.api;

  void _setKind(_WebDictKind kind, AppLocalizations l10n) {
    setState(() {
      _kind = kind;
      // A new API dictionary starts from prompts that work, to edit.
      if (kind == _WebDictKind.api &&
          _apiPrompt.text.isEmpty &&
          _apiSentencePrompt.text.isEmpty) {
        _apiPrompt.text = l10n.webDictApiPromptDefault;
        _apiSentencePrompt.text = l10n.webDictApiSentencePromptDefault;
      }
    });
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    final name = _name.text.trim();
    final existingChat = widget.existing?.config.chat;
    final config = WebDictionaryConfig(
      site: widget.existing?.config.site ?? "",
      api: _isApi
          ? WebDictionaryApi(
              provider: _apiProvider,
              model: _apiModel.text.trim(),
              prompt: _apiPrompt.text,
              translationPrompt: _apiSentencePrompt.text,
              manual: _apiManual,
            )
          : null,
      urlTemplate: _isApi ? "" : _url.text.trim(),
      css: _css.text,
      spaceReplacement: _space.text.trim(),
      adBlock: _adBlock,
      autoDarkMode: _autoDark,
      lemma: _lemma,
      chat: _isChat
          ? WebDictionaryChat(
              inputSelector: _input.text.trim(),
              submitSelector: _submit.text.trim(),
              prompt: _prompt.text,
              // Not editable here, but kept for export.
              promptWithContext: existingChat?.promptWithContext ?? "",
              translationPrompt: _translationPrompt.text,
              richEditor: _richEditor,
              autoSend: _autoSend,
            )
          : null,
    );
    final problem = config.problem;
    setState(() {
      _nameError = name.isEmpty ? l10n.webDictNameEmpty : null;
      _urlError = switch (problem) {
        WebDictionaryUrlProblem.notHttp => l10n.webDictUrlInvalid,
        WebDictionaryUrlProblem.noPlaceholder => l10n.webDictUrlNoPlaceholder,
        _ => null,
      };
      _inputError = problem == WebDictionaryUrlProblem.noInputSelector
          ? l10n.webDictInputSelectorEmpty
          : null;
    });
    if (_nameError != null ||
        _urlError != null ||
        _inputError != null ||
        _saving) {
      return;
    }

    setState(() => _saving = true);
    final service = ref.read(webDictionaryServiceProvider);
    try {
      final existing = widget.existing;
      if (existing == null) {
        final id = await service.create(name, config);
        await _enable(ref, id);
      } else {
        await service.update(existing.id, name, config);
        // Reload a loaded dictionary so open word pages pick up the change.
        if (dictManager.contain(existing.id)) {
          final model = ref.read(dictManagerModelProvider);
          await model.close(existing.id);
          await _enable(ref, existing.id);
        }
      }
    } catch (e, stackTrace) {
      talker.error("Failed to save web dictionary", e, stackTrace);
      if (mounted) {
        setState(() => _saving = false);
        unawaited(
          ToastService.show(
            l10n.errorDetails(e.toString()),
            context,
            type: ToastType.error,
          ),
        );
      }
      return;
    }
    ref.read(manageDictionariesModelProvider).update();
    if (!mounted) return;
    unawaited(ToastService.show(l10n.webDictSaved, context));
    Navigator.of(context).pop();
  }

  List<Widget> _apiFields(AppLocalizations l10n) {
    final providers = ModelProviderManager.modelProviders;
    return [
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: const ValueKey("webDictApiProvider"),
        initialValue: providers.containsKey(_apiProvider) ? _apiProvider : "",
        decoration: InputDecoration(labelText: l10n.webDictApiProvider),
        items: [
          DropdownMenuItem(
            value: "",
            child: Text(l10n.webDictApiProviderDefault),
          ),
          for (final entry in providers.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value.displayedName),
            ),
        ],
        onChanged: (value) => setState(() => _apiProvider = value ?? ""),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictApiModel"),
        controller: _apiModel,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: l10n.webDictApiModel,
          helperText: l10n.webDictApiModelHint,
          helperMaxLines: 2,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictApiPrompt"),
        controller: _apiPrompt,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: l10n.webDictPrompt,
          helperText: l10n.webDictPromptHint,
          helperMaxLines: 3,
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictApiSentencePrompt"),
        controller: _apiSentencePrompt,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: l10n.webDictTranslationPrompt,
          helperText: l10n.webDictTranslationPromptHint,
          helperMaxLines: 3,
          alignLabelWithHint: true,
        ),
      ),
      SwitchListTile(
        key: const ValueKey("webDictApiManual"),
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.webDictApiManual),
        subtitle: Text(l10n.webDictApiManualDescription),
        value: _apiManual,
        onChanged: (value) => setState(() => _apiManual = value),
      ),
      const SizedBox(height: 4),
      Text(l10n.webDictApiNote, style: Theme.of(context).textTheme.bodySmall),
    ];
  }

  /// How many other entries share this one's site settings.
  int get _sharedWith {
    final site = widget.existing?.config.site ?? "";
    if (site.isEmpty) return 0;
    return webDictionaryStore
        .all()
        .entries
        .where((e) => e.key != widget.existing!.id && e.value.site == site)
        .length;
  }

  List<Widget> _chatFields(AppLocalizations l10n) {
    const code = TextStyle(fontFamily: "monospace", fontSize: 13);
    return [
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictInput"),
        controller: _input,
        autocorrect: false,
        style: code,
        decoration: InputDecoration(
          labelText: l10n.webDictInputSelector,
          helperText: l10n.webDictInputSelectorHint,
          helperMaxLines: 2,
          errorText: _inputError,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictSubmit"),
        controller: _submit,
        autocorrect: false,
        style: code,
        decoration: InputDecoration(
          labelText: l10n.webDictSubmitSelector,
          helperText: l10n.webDictSubmitSelectorHint,
          helperMaxLines: 2,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictPrompt"),
        controller: _prompt,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: l10n.webDictPrompt,
          helperText: l10n.webDictPromptHint,
          helperMaxLines: 3,
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey("webDictTranslationPrompt"),
        controller: _translationPrompt,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: l10n.webDictTranslationPrompt,
          helperText: l10n.webDictTranslationPromptHint,
          helperMaxLines: 3,
          alignLabelWithHint: true,
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.webDictRichEditor),
        value: _richEditor,
        onChanged: (value) => setState(() => _richEditor = value),
      ),
      SwitchListTile(
        key: const ValueKey("webDictAutoSend"),
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.webDictAutoSend),
        subtitle: Text(l10n.webDictAutoSendDescription),
        value: _autoSend,
        onChanged: (value) => setState(() => _autoSend = value),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(widget.existing == null ? l10n.webDictNew : l10n.webDictEdit),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey("webDictName"),
                controller: _name,
                autofocus: widget.existing == null,
                decoration: InputDecoration(
                  labelText: l10n.webDictName,
                  errorText: _nameError,
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<_WebDictKind>(
                key: const ValueKey("webDictKind"),
                segments: [
                  ButtonSegment(
                    value: _WebDictKind.page,
                    label: Text(l10n.webDictKindStatic),
                    icon: const Icon(Icons.public),
                  ),
                  ButtonSegment(
                    value: _WebDictKind.chat,
                    label: Text(l10n.webDictKindChat),
                    icon: const Icon(Icons.forum_outlined),
                  ),
                  ButtonSegment(
                    value: _WebDictKind.api,
                    label: Text(l10n.webDictKindApi),
                    icon: const Icon(Icons.auto_awesome_outlined),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (value) => _setKind(value.first, l10n),
              ),
              if (_sharedWith > 0) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.webDictSharedSite(_sharedWith),
                  key: const ValueKey("webDictSharedSite"),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (_isApi) ..._apiFields(l10n),
              if (!_isApi) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey("webDictUrl"),
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l10n.webDictUrl,
                    helperText: _isChat
                        ? l10n.webDictUrlChatHint
                        : l10n.webDictUrlHint,
                    helperMaxLines: 3,
                    errorText: _urlError,
                    errorMaxLines: 2,
                  ),
                ),
                if (_isChat) ..._chatFields(l10n),
                if (!_isChat) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey("webDictSpace"),
                    controller: _space,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: l10n.webDictSpace,
                      helperText: l10n.webDictSpaceHint,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey("webDictCss"),
                  controller: _css,
                  autocorrect: false,
                  minLines: 3,
                  maxLines: 8,
                  style: const TextStyle(fontFamily: "monospace", fontSize: 13),
                  decoration: InputDecoration(
                    labelText: l10n.webDictCss,
                    helperText: l10n.webDictCssHint,
                    helperMaxLines: 2,
                    alignLabelWithHint: true,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.webDictAdBlock),
                  subtitle: Text(l10n.webDictAdBlockDescription),
                  value: _adBlock,
                  onChanged: (value) => setState(() => _adBlock = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.webDictAutoDark),
                  value: _autoDark,
                  onChanged: (value) => setState(() => _autoDark = value),
                ),
                if (!_isChat)
                  SwitchListTile(
                    key: const ValueKey("webDictLemma"),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.webDictLemma),
                    subtitle: Text(l10n.webDictLemmaDescription),
                    value: _lemma,
                    onChanged: (value) => setState(() => _lemma = value),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _saving ? null : _save, child: Text(l10n.save)),
      ],
    );
  }
}

/// Paste-and-import of Dictionariez dictionaries.
Future<void> showWebDictionaryImportDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const WebDictionaryImportDialog(),
  );
}

class WebDictionaryImportDialog extends ConsumerStatefulWidget {
  const WebDictionaryImportDialog({super.key});

  @override
  ConsumerState<WebDictionaryImportDialog> createState() =>
      _WebDictionaryImportDialogState();
}

class _WebDictionaryImportDialogState
    extends ConsumerState<WebDictionaryImportDialog> {
  final _text = TextEditingController();
  String? _error;
  bool _importing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final l10n = AppLocalizations.of(context)!;
    final WebDictionaryImportResult result;
    try {
      result = parseDictionariezJson(_text.text);
    } on FormatException {
      setState(() => _error = l10n.webDictImportFailed);
      return;
    }
    setState(() {
      _error = null;
      _importing = true;
    });
    final service = ref.read(webDictionaryServiceProvider);
    var imported = 0;
    for (final dict in result.dictionaries) {
      try {
        final id = await service.create(dict.name, dict.config);
        await _enable(ref, id);
        imported++;
      } catch (e, stackTrace) {
        talker.error("Failed to import ${dict.name}", e, stackTrace);
      }
    }
    ref.read(manageDictionariesModelProvider).update();
    if (!mounted) return;
    final message = [
      l10n.webDictImported(imported),
      if (result.chatCount > 0) l10n.webDictImportedChat(result.chatCount),
      if (result.skippedInvalid > 0)
        l10n.webDictSkippedInvalid(result.skippedInvalid),
    ].join("\n");
    unawaited(ToastService.show(message, context));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.webDictImport),
      content: SizedBox(
        width: 480,
        child: TextField(
          key: const ValueKey("webDictImportText"),
          controller: _text,
          minLines: 6,
          maxLines: 14,
          autocorrect: false,
          style: const TextStyle(fontFamily: "monospace", fontSize: 13),
          decoration: InputDecoration(
            hintText: l10n.webDictImportHint,
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _importing ? null : _import,
          child: Text(l10n.import),
        ),
      ],
    );
  }
}

/// A web dictionary in the dictionary list.
class WebDictionaryCard extends ConsumerStatefulWidget {
  final DictionaryListData dictionary;

  const WebDictionaryCard({super.key, required this.dictionary});

  @override
  ConsumerState<WebDictionaryCard> createState() => _WebDictionaryCardState();
}

class _WebDictionaryCardState extends ConsumerState<WebDictionaryCard> {
  bool _toggling = false;

  int get _id => widget.dictionary.id;

  String get _title => widget.dictionary.title?.isNotEmpty == true
      ? widget.dictionary.title!
      : widget.dictionary.path;

  Future<void> _toggle(bool enable) async {
    if (_toggling) return;
    setState(() => _toggling = true);
    final model = ref.read(dictManagerModelProvider);
    try {
      if (enable) {
        await model.add(_id, widget.dictionary.path);
      } else {
        await model.close(_id);
      }
      model.checkIsEmpty();
      await model.updateDictIds();
    } catch (e, stackTrace) {
      talker.error("Failed to toggle web dictionary $_id", e, stackTrace);
      if (mounted) {
        unawaited(
          ToastService.show(
            AppLocalizations.of(context)!.errorDetails(e.toString()),
            context,
            type: ToastType.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.webDictDeleteConfirm),
        content: Text(_title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final model = ref.read(dictManagerModelProvider);
    if (dictManager.contain(_id)) await model.close(_id);
    await ref.read(webDictionaryServiceProvider).delete(_id);
    await model.updateDictIds();
    ref.read(manageDictionariesModelProvider).update();
  }

  /// Adds another entry on this dictionary's site and opens it, so the
  /// new entry gets its own name and prompts.
  Future<void> _addSameSite() async {
    final l10n = AppLocalizations.of(context)!;
    final service = ref.read(webDictionaryServiceProvider);
    try {
      final id = await service.addEntryOnSameSite(
        _id,
        l10n.webDictSameSiteName(_title),
      );
      await _enable(ref, id);
      ref.read(manageDictionariesModelProvider).update();
      final config = webDictionaryStore.get(id);
      if (!mounted || config == null) return;
      unawaited(
        showWebDictionaryForm(
          context,
          existing: (
            id: id,
            name: l10n.webDictSameSiteName(_title),
            config: config,
          ),
        ),
      );
    } catch (e, stackTrace) {
      talker.error("Failed to add a web dictionary entry", e, stackTrace);
      if (mounted) {
        unawaited(
          ToastService.show(
            l10n.errorDetails(e.toString()),
            context,
            type: ToastType.error,
          ),
        );
      }
    }
  }

  void _showActions() {
    final l10n = AppLocalizations.of(context)!;
    final config = webDictionaryStore.get(_id);
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (config != null)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(l10n.webDictEdit),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      showWebDictionaryForm(
                        context,
                        existing: (id: _id, name: _title, config: config),
                      ),
                    );
                  },
                ),
              if (config != null && (config.isChat || config.isApi))
                ListTile(
                  key: const ValueKey("webDictAddSameSite"),
                  leading: const Icon(Icons.library_add_outlined),
                  title: Text(l10n.webDictAddSameSite),
                  subtitle: Text(l10n.webDictAddSameSiteDescription),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_addSameSite());
                  },
                ),
              if (config != null)
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: Text(l10n.webDictCopyJson),
                  onTap: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text: exportDictionariezJson([
                          (name: _title, config: config),
                        ]),
                      ),
                    );
                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop();
                    }
                    if (mounted) {
                      unawaited(ToastService.show(l10n.copied, context));
                    }
                  },
                ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
                title: Text(
                  l10n.delete,
                  style: TextStyle(
                    color: Theme.of(sheetContext).colorScheme.error,
                  ),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_delete());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(dictManagerModelProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final isEnabled = dictManager.contain(_id);
    final config = webDictionaryStore.get(_id);
    final url = config?.urlTemplate ?? "";
    final api = config?.api;
    final host = api != null
        ? "API · ${api.provider.isEmpty ? l10n.webDictApiProviderDefault : (ModelProviderManager.modelProviders[api.provider]?.displayedName ?? api.provider)}"
        : (Uri.tryParse(url)?.host ?? url);
    return Card(
      key: ValueKey(_id),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(
            alpha: isEnabled ? 0.6 : 0.25,
          ),
          width: 0.8,
        ),
      ),
      child: ListTile(
        leading: Icon(
          api != null
              ? Icons.auto_awesome_outlined
              : config?.isChat == true
              ? Icons.forum_outlined
              : Icons.public_rounded,
          color: colorScheme.primary,
        ),
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(host, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: _showActions,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: isEnabled,
              onChanged: _toggling
                  ? null
                  : (value) => unawaited(_toggle(value == true)),
            ),
            IconButton(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              tooltip: l10n.more,
              onPressed: _showActions,
            ),
          ],
        ),
      ),
    );
  }
}
