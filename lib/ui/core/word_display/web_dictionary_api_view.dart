// ciyue-web: the word page of an API dictionary.

import "dart:async";

import "package:ciyue/repositories/settings.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/services/ai.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/ui/core/e_ink.dart";
import "package:genkit/genkit.dart" show CancellationController;
import "package:gpt_markdown/gpt_markdown.dart";
import "package:material_ui/material_ui.dart";

/// Asks the AI service of an API dictionary about [word] and shows the
/// answer as it streams in. The service, key and default model come from
/// Ciyue's AI settings, shared by every API dictionary on that service.
///
/// One request per lookup. With [WebDictionaryApi.manual] on, it waits for
/// a press of Ask first.
class WebDictionaryApiView extends StatefulWidget {
  final String word;
  final WebDictionaryApi api;
  final bool isExpansion;

  const WebDictionaryApiView({
    super.key,
    required this.word,
    required this.api,
    required this.isExpansion,
  });

  @override
  State<WebDictionaryApiView> createState() => _WebDictionaryApiViewState();
}

class _WebDictionaryApiViewState extends State<WebDictionaryApiView> {
  CancellationController? _cancel;
  String _answer = "";
  Object? _error;
  bool _running = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (!widget.api.manual) unawaited(_ask());
  }

  @override
  void didUpdateWidget(WebDictionaryApiView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word != widget.word || oldWidget.api != widget.api) {
      _cancel?.cancel();
      setState(() {
        _answer = "";
        _error = null;
        _running = false;
        _started = false;
      });
      if (!widget.api.manual) unawaited(_ask());
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  AI _service() {
    final provider = widget.api.provider.isEmpty
        ? settings.aiProvider
        : widget.api.provider;
    final config = settings.getAiProviderConfig(provider);
    return AI(
      provider: provider,
      model: widget.api.model.isNotEmpty
          ? widget.api.model
          : (config["model"]?.toString() ?? ""),
      apikey: config["apiKey"]?.toString() ?? "",
    );
  }

  Future<void> _ask() async {
    _cancel?.cancel();
    final cancel = CancellationController();
    _cancel = cancel;
    final word = widget.word;
    setState(() {
      _started = true;
      _running = true;
      _answer = "";
      _error = null;
    });
    final buffer = StringBuffer();
    try {
      await for (final chunk in _service().requestStream(
        widget.api.promptFor(word),
        cancel: cancel.token,
      )) {
        if (!mounted || cancel.isCancelled) return;
        buffer.write(chunk);
        setState(() => _answer = buffer.toString());
      }
      if (!mounted || cancel.isCancelled) return;
      if (buffer.isEmpty) {
        setState(() => _error = "The AI service sent an empty answer.");
      }
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() => _error = e);
    } finally {
      if (mounted && !cancel.isCancelled) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final Widget body;
    if (!_started) {
      body = Center(
        child: FilledButton.icon(
          key: const ValueKey("webDictApiAsk"),
          onPressed: _ask,
          icon: const Icon(Icons.auto_awesome_outlined),
          label: Text(l10n.webDictApiAsk),
        ),
      );
    } else if (_error != null && _answer.isEmpty) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.errorDetails(_error.toString()),
            style: TextStyle(color: theme.colorScheme.error),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _ask,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.webDictApiRetry),
          ),
        ],
      );
    } else if (_answer.isEmpty) {
      body = const Center(child: EInkAwareSpinner());
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectionArea(child: GptMarkdown(_answer)),
          if (!_running)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const ValueKey("webDictApiRetry"),
                tooltip: l10n.webDictApiRetry,
                onPressed: _ask,
                icon: const Icon(Icons.refresh),
              ),
            ),
        ],
      );
    }
    final padded = Padding(padding: const EdgeInsets.all(16), child: body);
    if (widget.isExpansion) return padded;
    return SingleChildScrollView(child: padded);
  }
}
