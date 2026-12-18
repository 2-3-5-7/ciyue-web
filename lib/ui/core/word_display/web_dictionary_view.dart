// ciyue-web: the word page of a web dictionary.

import "dart:async";
import "dart:collection";
import "dart:convert";
import "dart:io";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/repositories/web_dictionary_ad_hosts.dart";
import "package:ciyue/services/lemma.dart";
import "package:ciyue/src/generated/i18n/app_localizations.dart";
import "package:ciyue/ui/core/word_display/web_dictionary_api_view.dart";
import "package:ciyue/ui/core/word_display/web_dictionary_chat_script.dart";
import "package:ciyue/viewModels/dictionary_presets.dart";
import "package:ciyue/ui/core/e_ink.dart";
import "package:ciyue/ui/core/word_display/webview_widgets.dart";
import "package:flutter/foundation.dart";
import "package:flutter/gestures.dart";
import "package:flutter_inappwebview/flutter_inappwebview.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";

/// Elements hidden on every page while ad blocking is on. Only selectors
/// that name ads explicitly, so ordinary page parts are never caught.
const webDictionaryAdSelectors = [
  "ins.adsbygoogle",
  "[id^='google_ads_']",
  "[id^='div-gpt-ad']",
  "[id^='gpt-ad']",
  "[data-google-query-id]",
  "[data-ad-slot]",
  "[data-ad-unit]",
  "[data-adunit]",
  "[aria-label='Advertisement']",
  "[aria-label='advertisement']",
  ".adsbygoogle",
  ".advertisement",
  ".ad-slot",
  ".ad-container",
  ".ad-banner",
  ".ad-wrapper",
  ".adslot",
  ".adunit",
  ".OUTBRAIN",
  "[id^='taboola-']",
  "iframe[src*='doubleclick.net']",
  "iframe[src*='googlesyndication.com']",
  "iframe[src*='amazon-adsystem.com']",
];

List<ContentBlocker> _adContentBlockers() => [
  for (final host in webDictionaryAdHosts)
    ContentBlocker(
      trigger: ContentBlockerTrigger(
        urlFilter: "^https?://([^/]+\\.)?${RegExp.escape(host)}[:/]",
      ),
      action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
    ),
];

/// Script that adds [css] as a style sheet, re-adding it if the page
/// replaces the document head.
String webDictionaryStyleScript(String css, {required String id}) {
  final encoded = jsonEncode(css);
  final encodedId = jsonEncode(id);
  return """
(function() {
  var css = $encoded;
  var id = $encodedId;
  function add() {
    if (document.getElementById(id)) return;
    var style = document.createElement('style');
    style.id = id;
    style.textContent = css;
    (document.head || document.documentElement).appendChild(style);
  }
  add();
  document.addEventListener('DOMContentLoaded', add);
  new MutationObserver(add).observe(document.documentElement, {childList: true});
})();
""";
}

/// Script that removes ad elements the style sheet cannot hide well
/// (iframes that keep their space, nodes added later).
String webDictionaryAdRemovalScript() {
  final selector = jsonEncode(webDictionaryAdSelectors.join(","));
  return """
(function() {
  var selector = $selector;
  function clean() {
    var nodes = document.querySelectorAll(selector);
    for (var i = 0; i < nodes.length; i++) nodes[i].remove();
  }
  var pending = false;
  function schedule() {
    if (pending) return;
    pending = true;
    setTimeout(function() { pending = false; clean(); }, 300);
  }
  clean();
  if (document.body) {
    new MutationObserver(schedule).observe(document.body, {childList: true, subtree: true});
  }
})();
""";
}

/// Reports the page height to Flutter, for the expanded layout.
const _heightScript = """
(function() {
  if (window.__ciyueWebHeight) return;
  window.__ciyueWebHeight = true;
  var last = 0;
  function report() {
    var root = document.documentElement;
    var h = Math.max(root ? root.scrollHeight : 0,
        document.body ? document.body.scrollHeight : 0);
    if (h !== last) {
      last = h;
      window.flutter_inappwebview.callHandler('WebDictionaryHeight', h);
    }
  }
  if (window.ResizeObserver && document.body) {
    new ResizeObserver(report).observe(document.body);
  }
  window.addEventListener('load', report);
  report();
})();
""";

/// What an AI chat page is doing with the current lookup.
enum WebDictionaryChatStatus {
  filling,
  filled,
  noInput,
  fillFailed,
  sending,
  sent,
}

/// The response that stands in for a blocked ad request on Windows, where
/// WebView2 has no content blockers: an empty answer, so nothing from the
/// ad network is downloaded.
WebResourceResponse webDictionaryBlockedResponse() => WebResourceResponse(
  contentType: "text/plain",
  data: Uint8List(0),
  statusCode: 204,
  reasonPhrase: "No Content",
);

/// Opens a web dictionary's page for [word].
///
/// In the tab layout the page fills the tab and scrolls by itself. In the
/// expanded layout it is as tall as its content up to most of the screen,
/// and scrolls inside past that, so one long page cannot push every other
/// dictionary out of reach.
///
/// An AI chat dictionary opens its chat page fresh for every lookup, types
/// the prompt into the input box and waits for the Send button above the
/// page, so each press sends exactly one question. With auto send on it
/// sends once by itself as soon as the prompt is in.
class WebDictionaryView extends ConsumerStatefulWidget {
  final String word;
  final WebDictionary dictionary;
  final bool isExpansion;

  const WebDictionaryView({
    super.key,
    required this.word,
    required this.dictionary,
    required this.isExpansion,
  });

  @override
  ConsumerState<WebDictionaryView> createState() => _WebDictionaryViewState();
}

class _WebDictionaryViewState extends ConsumerState<WebDictionaryView> {
  static const _minExpandedHeight = 320.0;

  InAppWebViewController? _controller;
  double _contentHeight = 0;
  String? _loadedUrl;
  Future<WebViewEnvironment>? _environment;

  /// The page address for the current word, once its base form is known.
  String? _pageUrl;

  /// The word a base form was asked for, so one lookup asks only once.
  String? _lemmaAskedFor;

  /// Look up the word as selected this once, not its base form.
  bool _showOriginal = false;

  /// Identifies the current chat lookup, so reports from a page that was
  /// opened for an earlier word are ignored.
  int _chatToken = 0;
  int? _fillStartedFor;
  int? _sendStartedFor;
  WebDictionaryChatStatus _chatStatus = WebDictionaryChatStatus.filling;

  bool get _isWindows => !kIsWeb && Platform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      _environment = sharedWindowsWebViewEnvironment();
    }
    webDictionaryLoadGate.addListener(_onGateChanged);
  }

  @override
  void dispose() {
    webDictionaryLoadGate.removeListener(_onGateChanged);
    webDictionaryLoadGate.leave(this);
    super.dispose();
  }

  void _onGateChanged() {
    if (mounted) setState(() {});
  }

  /// Shown instead of the page while this device's limit on pages that
  /// load at once is reached.
  Widget _waitingForRoom(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final body = Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.webDictWaitingForRoom(webDictionaryLoadGate.limit),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              key: const ValueKey("webDictLoadNow"),
              onPressed: () => webDictionaryLoadGate.force(this),
              child: Text(l10n.webDictLoadNow),
            ),
          ],
        ),
      ),
    );
    return widget.isExpansion ? SizedBox(height: 160, child: body) : body;
  }

  @override
  void didUpdateWidget(WebDictionaryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.word != oldWidget.word) _showOriginal = false;
    final config = widget.dictionary.config;
    final controller = _controller;
    if (controller == null) return;
    if (config.isChat) {
      if (widget.word != oldWidget.word ||
          config.chat != oldWidget.dictionary.config.chat) {
        _restartChat();
      }
    }
    // Pages load their new address from build, once the base form of the
    // new word is known.
  }

  bool get _usesLemma {
    final config = widget.dictionary.config;
    return !config.isChat &&
        config.api == null &&
        config.lemma &&
        lemmaService.enabled &&
        canLemmatize(widget.word);
  }

  /// The word to open the page for, or null while its base form is being
  /// asked for.
  String? _pageWord() {
    final word = widget.word;
    if (!_usesLemma || _showOriginal) return word;
    final known = lemmaService.cached(word);
    if (known != null) return known;
    if (_lemmaAskedFor != word) {
      _lemmaAskedFor = word;
      unawaited(
        lemmaService.lemmaOf(word).then((_) {
          if (mounted && widget.word == word) setState(() {});
        }),
      );
    }
    // A failed lookup is not cached; it answers with the word itself.
    return null;
  }

  /// "Häuser → Haus" with a button to look up the selected form once.
  Widget _lemmaBar(BuildContext context, String lemma) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _showOriginal
                  ? l10n.webDictLemmaShowingOriginal(widget.word)
                  : "${widget.word} → $lemma",
              style: theme.textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            key: const ValueKey("webDictLemmaToggle"),
            onPressed: () => setState(() => _showOriginal = !_showOriginal),
            child: Text(
              _showOriginal
                  ? l10n.webDictLemmaUseBase(lemma)
                  : l10n.webDictLemmaUseOriginal(widget.word),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the chat page again, which starts a new conversation on most
  /// sites, and fills the prompt for the current word once it has loaded.
  void _restartChat() {
    final controller = _controller;
    final url = widget.dictionary.config.urlFor(widget.word);
    setState(() {
      _chatToken++;
      _chatStatus = WebDictionaryChatStatus.filling;
      _loadedUrl = url;
    });
    if (controller != null) {
      unawaited(controller.loadUrl(urlRequest: URLRequest(url: WebUri(url))));
    }
  }

  Map<String, Object> _chatOptions(WebDictionaryChat chat) {
    return webDictionaryChatOptions(
      token: _chatToken,
      text: chat.promptFor(widget.word),
      inputSelector: chat.inputSelector,
      submitSelector: chat.submitSelector,
      richEditor: chat.richEditor,
    );
  }

  Future<void> _fill(InAppWebViewController controller) async {
    final chat = widget.dictionary.config.chat;
    // Fill once per lookup, but again after a sign-in page led back to
    // the chat, where the first try found no input box.
    if (chat == null ||
        _fillStartedFor == _chatToken &&
            _chatStatus != WebDictionaryChatStatus.noInput) {
      return;
    }
    if (_chatStatus == WebDictionaryChatStatus.noInput) {
      setState(() => _chatStatus = WebDictionaryChatStatus.filling);
    }
    _fillStartedFor = _chatToken;
    await controller.evaluateJavascript(
      source: webDictionaryChatCall("fill", _chatOptions(chat)),
    );
  }

  Future<void> _send() async {
    final chat = widget.dictionary.config.chat;
    final controller = _controller;
    // One send per lookup: a second press, or auto send after a press,
    // does nothing until the next word or Start over.
    if (chat == null || controller == null || _sendStartedFor == _chatToken) {
      return;
    }
    _sendStartedFor = _chatToken;
    setState(() => _chatStatus = WebDictionaryChatStatus.sending);
    await controller.evaluateJavascript(
      source: webDictionaryChatCall("send", _chatOptions(chat)),
    );
  }

  void _onChatReport(List<dynamic> args) {
    if (args.isEmpty || args[0] is! String || !mounted) return;
    final Object? message;
    try {
      message = jsonDecode(args[0] as String);
    } on FormatException {
      return;
    }
    if (message is! Map || message["token"] != _chatToken) return;
    final status = switch (message["event"]) {
      "filled" => WebDictionaryChatStatus.filled,
      "noInput" => WebDictionaryChatStatus.noInput,
      "fillFailed" => WebDictionaryChatStatus.fillFailed,
      "sent" => WebDictionaryChatStatus.sent,
      _ => null,
    };
    if (status == null) return;
    // Once a send has started, only its own result counts.
    if (_sendStartedFor == _chatToken &&
        status != WebDictionaryChatStatus.sent &&
        status != WebDictionaryChatStatus.noInput) {
      return;
    }
    setState(() => _chatStatus = status);
    final chat = widget.dictionary.config.chat;
    if (status == WebDictionaryChatStatus.filled &&
        chat != null &&
        chat.autoSend) {
      unawaited(_send());
    }
  }

  bool _isDark(BuildContext context) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    return themeMode == ThemeMode.dark ||
        themeMode == ThemeMode.system &&
            MediaQuery.of(context).platformBrightness == Brightness.dark;
  }

  UnmodifiableListView<UserScript> _userScripts(WebDictionaryConfig config) {
    return UnmodifiableListView([
      if (config.css.trim().isNotEmpty)
        UserScript(
          source: webDictionaryStyleScript(config.css, id: "ciyue-web-css"),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      if (config.adBlock) ...[
        UserScript(
          source: webDictionaryStyleScript(
            "${webDictionaryAdSelectors.join(",")} "
            "{display: none !important;}",
            id: "ciyue-web-adblock",
          ),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
        UserScript(
          source: webDictionaryAdRemovalScript(),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
        ),
      ],
    ]);
  }

  Widget _buildWebView(
    BuildContext context, {
    required bool isDark,
    required bool scrollsInside,
    WebViewEnvironment? environment,
  }) {
    final config = widget.dictionary.config;
    final url = config.isChat
        ? config.urlFor(widget.word)
        : _pageUrl ?? config.urlFor(widget.word);
    _loadedUrl ??= url;
    // Android, iOS and macOS block ad requests with content blockers.
    // WebView2 on Windows has none, so there every request is checked
    // against the same list before it is sent.
    final interceptAds = config.adBlock && _isWindows;
    return InAppWebView(
      key: ValueKey("web-dict-${widget.dictionary.id}-$isDark"),
      webViewEnvironment: environment,
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialUserScripts: _userScripts(config),
      initialSettings: InAppWebViewSettings(
        algorithmicDarkeningAllowed: isDark && config.autoDarkMode,
        supportMultipleWindows: false,
        javaScriptCanOpenWindowsAutomatically: false,
        mediaPlaybackRequiresUserGesture: true,
        useHybridComposition: true,
        contentBlockers: config.adBlock && !_isWindows
            ? _adContentBlockers()
            : null,
        useShouldInterceptRequest: interceptAds,
      ),
      shouldInterceptRequest: interceptAds
          ? (controller, request) async =>
                isWebDictionaryAdUrl(request.url.toString())
                ? webDictionaryBlockedResponse()
                : null
          : null,
      gestureRecognizers: {
        if (scrollsInside)
          Factory<VerticalDragGestureRecognizer>(
            () => VerticalDragGestureRecognizer(),
          ),
        Factory<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(
            duration: const Duration(milliseconds: 200),
          ),
        ),
      },
      onWebViewCreated: (controller) {
        _controller = controller;
        if (config.isChat) {
          controller.addJavaScriptHandler(
            handlerName: "WebDictionaryChat",
            callback: _onChatReport,
          );
        } else if (widget.isExpansion) {
          controller.addJavaScriptHandler(
            handlerName: "WebDictionaryHeight",
            callback: (args) {
              if (args.isEmpty || args[0] is! num || !mounted) return;
              final height = (args[0] as num).toDouble();
              if ((height - _contentHeight).abs() < 1) return;
              setState(() => _contentHeight = height);
            },
          );
        }
      },
      onLoadStop: (controller, url) async {
        if (widget.dictionary.config.isChat) {
          await _fill(controller);
        } else if (widget.isExpansion) {
          await controller.evaluateJavascript(source: _heightScript);
        }
      },
    );
  }

  Widget _chatBar(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final text = switch (_chatStatus) {
      WebDictionaryChatStatus.filling => l10n.webDictChatFilling,
      WebDictionaryChatStatus.filled => l10n.webDictChatFilled,
      WebDictionaryChatStatus.noInput => l10n.webDictChatNoInput,
      WebDictionaryChatStatus.fillFailed => l10n.webDictChatFillFailed,
      WebDictionaryChatStatus.sending => l10n.webDictChatSending,
      WebDictionaryChatStatus.sent => l10n.webDictChatSent,
    };
    final canSend =
        _sendStartedFor != _chatToken &&
        (_chatStatus == WebDictionaryChatStatus.filled ||
            _chatStatus == WebDictionaryChatStatus.fillFailed);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              key: const ValueKey("webDictChatStatus"),
              style: theme.textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            key: const ValueKey("webDictChatRestart"),
            tooltip: l10n.webDictChatRestart,
            icon: const Icon(Icons.refresh),
            onPressed: _restartChat,
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            key: const ValueKey("webDictChatSend"),
            onPressed: canSend ? _send : null,
            icon: const Icon(Icons.send, size: 18),
            label: Text(l10n.webDictChatSend),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.dictionary.config.api;
    if (api != null) {
      return WebDictionaryApiView(
        word: widget.word,
        api: api,
        isExpansion: widget.isExpansion,
      );
    }
    final isDark = _isDark(context);
    if (!webDictionaryLoadGate.request(this)) return _waitingForRoom(context);
    final isChat = widget.dictionary.config.isChat;
    String? lemma;
    if (!isChat) {
      final pageWord = _pageWord();
      if (pageWord == null) {
        const spinner = Center(child: EInkAwareSpinner());
        return widget.isExpansion
            ? const SizedBox(height: 160, child: spinner)
            : spinner;
      }
      final url = widget.dictionary.config.urlFor(pageWord);
      _pageUrl = url;
      final controller = _controller;
      if (controller != null && url != _loadedUrl) {
        _loadedUrl = url;
        _contentHeight = 0;
        unawaited(controller.loadUrl(urlRequest: URLRequest(url: WebUri(url))));
      }
      final base = _usesLemma ? lemmaService.cached(widget.word) : null;
      if (base != null && base != widget.word.trim()) lemma = base;
    }
    final maxHeight = MediaQuery.of(context).size.height * 0.75;
    // A chat page grows as the answer streams in, so in the expanded
    // layout it gets a fixed height and scrolls inside.
    final height = !widget.isExpansion
        ? null
        : isChat
        ? maxHeight
        : _contentHeight.clamp(_minExpandedHeight, maxHeight);
    // The page only takes vertical drags when it has something to scroll
    // that the surrounding list cannot: always in a tab, and in the
    // expanded layout once it is cut off.
    final scrollsInside =
        isChat || !widget.isExpansion || _contentHeight > maxHeight;

    Widget webview;
    final environment = _environment;
    if (environment != null) {
      webview = FutureBuilder<WebViewEnvironment>(
        future: environment,
        builder: (context, snapshot) {
          if (!snapshot.hasData && !snapshot.hasError) {
            return const Center(child: EInkAwareSpinner());
          }
          return _buildWebView(
            context,
            isDark: isDark,
            scrollsInside: scrollsInside,
            environment: snapshot.data,
          );
        },
      );
    } else {
      webview = _buildWebView(
        context,
        isDark: isDark,
        scrollsInside: scrollsInside,
      );
    }
    final sized = height == null
        ? webview
        : SizedBox(height: height, child: webview);
    if (!isChat) {
      if (lemma == null) return sized;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _lemmaBar(context, lemma),
          if (height == null) Expanded(child: sized) else sized,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _chatBar(context),
        if (height == null) Expanded(child: sized) else sized,
      ],
    );
  }
}

/// Whether tabs should build every dictionary up front, so web pages are
/// already loaded when their tab is opened.
class WebDictionaryPreloadAllNotifier extends Notifier<bool> {
  @override
  bool build() {
    try {
      return prefs.getBool(webDictionaryPreloadAllPrefsKey) ?? false;
    } catch (_) {
      // Preferences are not initialized in some tests.
      return false;
    }
  }

  Future<void> set(bool value) async {
    state = value;
    await prefs.setBool(webDictionaryPreloadAllPrefsKey, value);
  }
}

final webDictionaryPreloadAllProvider =
    NotifierProvider<WebDictionaryPreloadAllNotifier, bool>(
      WebDictionaryPreloadAllNotifier.new,
    );

/// A tab body that builds every tab at once and keeps them all, so the
/// pages of web dictionaries load side by side instead of one at a time as
/// their tabs are opened. Swiping sideways still changes tabs.
class PreloadedTabView extends StatefulWidget {
  final List<Widget> children;
  final bool swipeEnabled;

  const PreloadedTabView({
    super.key,
    required this.children,
    this.swipeEnabled = true,
  });

  @override
  State<PreloadedTabView> createState() => _PreloadedTabViewState();
}

class _PreloadedTabViewState extends State<PreloadedTabView> {
  TabController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = DefaultTabController.maybeOf(context);
    if (controller != _controller) {
      _controller?.removeListener(_onTabChanged);
      _controller = controller;
      _controller?.addListener(_onTabChanged);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTabChanged);
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  void _onSwipe(DragEndDetails details) {
    final controller = _controller;
    final velocity = details.primaryVelocity ?? 0;
    if (controller == null || velocity.abs() < 300) return;
    final next = controller.index + (velocity < 0 ? 1 : -1);
    if (next >= 0 && next < controller.length) controller.animateTo(next);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.children.length;
    final index = (_controller?.index ?? 0).clamp(
      0,
      count == 0 ? 0 : count - 1,
    );
    final stack = IndexedStack(
      index: index,
      sizing: StackFit.expand,
      children: widget.children,
    );
    if (!widget.swipeEnabled) return stack;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: _onSwipe,
      child: stack,
    );
  }
}
