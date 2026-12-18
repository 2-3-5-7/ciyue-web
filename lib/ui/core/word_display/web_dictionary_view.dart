// ciyue-web: the word page of a web dictionary.

import "dart:async";
import "dart:collection";
import "dart:convert";
import "dart:io";

import "package:ciyue/core/app_globals.dart";
import "package:ciyue/core/providers.dart";
import "package:ciyue/repositories/web_dictionary.dart";
import "package:ciyue/ui/core/e_ink.dart";
import "package:ciyue/ui/core/word_display/webview_widgets.dart";
import "package:flutter/foundation.dart";
import "package:flutter/gestures.dart";
import "package:flutter_inappwebview/flutter_inappwebview.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";

/// Ad networks whose requests are blocked outright where the WebView
/// supports content blockers (Android, iOS, macOS).
const webDictionaryAdHosts = [
  "doubleclick.net",
  "googlesyndication.com",
  "googleadservices.com",
  "adservice.google.com",
  "googletagservices.com",
  "amazon-adsystem.com",
  "adnxs.com",
  "taboola.com",
  "outbrain.com",
  "criteo.com",
  "criteo.net",
  "pubmatic.com",
  "rubiconproject.com",
  "openx.net",
  "media.net",
  "moatads.com",
  "adsafeprotected.com",
  "smartadserver.com",
  "teads.tv",
  "yieldmo.com",
];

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

/// Opens a web dictionary's page for [word].
///
/// In the tab layout the page fills the tab and scrolls by itself. In the
/// expanded layout it is as tall as its content up to most of the screen,
/// and scrolls inside past that, so one long page cannot push every other
/// dictionary out of reach.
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

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && Platform.isWindows) {
      _environment = sharedWindowsWebViewEnvironment();
    }
  }

  @override
  void didUpdateWidget(WebDictionaryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final url = widget.dictionary.config.urlFor(widget.word);
    final controller = _controller;
    if (controller != null && url != _loadedUrl) {
      _loadedUrl = url;
      _contentHeight = 0;
      unawaited(controller.loadUrl(urlRequest: URLRequest(url: WebUri(url))));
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
    final url = config.urlFor(widget.word);
    _loadedUrl ??= url;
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
        contentBlockers: config.adBlock ? _adContentBlockers() : null,
      ),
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
        if (widget.isExpansion) {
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
        if (widget.isExpansion) {
          await controller.evaluateJavascript(source: _heightScript);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = _isDark(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.75;
    final height = widget.isExpansion
        ? _contentHeight.clamp(_minExpandedHeight, maxHeight)
        : null;
    // The page only takes vertical drags when it has something to scroll
    // that the surrounding list cannot: always in a tab, and in the
    // expanded layout once it is cut off.
    final scrollsInside = !widget.isExpansion || _contentHeight > maxHeight;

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
    return height == null ? webview : SizedBox(height: height, child: webview);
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
