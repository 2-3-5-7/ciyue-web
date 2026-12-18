// ciyue-web: adding, editing and importing web dictionaries.

import "dart:async";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/database/app/app.dart";
import "package:ciyue/repositories/dictionary.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/services/toast.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/ui/core/word_display/web_dictionary_view.dart";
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
  late bool _isChat;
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
    final chat = config?.chat;
    _isChat = chat != null;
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
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    final name = _name.text.trim();
    final existingChat = widget.existing?.config.chat;
    final config = WebDictionaryConfig(
      urlTemplate: _url.text.trim(),
      css: _css.text,
      spaceReplacement: _space.text.trim(),
      adBlock: _adBlock,
      autoDarkMode: _autoDark,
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
              SegmentedButton<bool>(
                key: const ValueKey("webDictKind"),
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(l10n.webDictKindStatic),
                    icon: const Icon(Icons.public),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(l10n.webDictKindChat),
                    icon: const Icon(Icons.forum_outlined),
                  ),
                ],
                selected: {_isChat},
                onSelectionChanged: (value) =>
                    setState(() => _isChat = value.first),
              ),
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
    final url = webDictionaryStore.get(_id)?.urlTemplate ?? "";
    final host = Uri.tryParse(url)?.host ?? url;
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
        leading: Icon(Icons.public_rounded, color: colorScheme.primary),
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
