import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/widgets/common.dart';
import '../data/recipe_import.dart';

/// Opens [url] in a browser inside the app, for websites that refuse to be
/// read by the server. The person sees the page as normal (and answers any
/// "are you human?" check themselves); Import then sends the recipe parts of
/// the page they're looking at to be read. Pops with the [ImportedRecipe].
Future<ImportedRecipe?> openBrowserImport(
  BuildContext context, {
  required String url,
  String? recipeId,
}) {
  return Navigator.of(context, rootNavigator: true).push<ImportedRecipe>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => BrowserImportScreen(url: url, recipeId: recipeId),
    ),
  );
}

/// Collects what the recipe reader needs from the open page: the schema.org
/// data blocks, the og: meta tags, the title, and a microdata recipe if the
/// page has one. Much smaller than the whole page.
const _collectScript = r'''
(() => {
  const parts = [];
  document.querySelectorAll('script[type="application/ld+json"]').forEach((s) => {
    parts.push('<script type="application/ld+json">' + s.textContent + '</' + 'script>');
  });
  document.querySelectorAll('meta[property^="og:"], meta[name^="og:"]').forEach((m) => {
    parts.push(m.outerHTML);
  });
  parts.push('<title>' + (document.title || '').replace(/</g, '') + '</title>');
  const micro = document.querySelector('[itemtype*="schema.org/Recipe" i]');
  if (micro) parts.push(micro.outerHTML);
  return JSON.stringify({ url: location.href, html: parts.join('\n') });
})()
''';

class BrowserImportScreen extends ConsumerStatefulWidget {
  const BrowserImportScreen({super.key, required this.url, this.recipeId});

  final String url;

  /// Where to save the site's photo; null to skip the photo.
  final String? recipeId;

  @override
  ConsumerState<BrowserImportScreen> createState() => _BrowserImportScreenState();
}

class _BrowserImportScreenState extends ConsumerState<BrowserImportScreen> {
  late final WebViewController _controller;
  var _progress = 0;
  var _importing = false;
  var _canGoBack = false;
  String _host = '';

  @override
  void initState() {
    super.initState();
    _host = Uri.tryParse(widget.url)?.host.replaceFirst('www.', '') ?? '';
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageFinished: (_) async {
          final back = await _controller.canGoBack();
          final current = await _controller.currentUrl();
          if (!mounted) return;
          setState(() {
            _canGoBack = back;
            final host = Uri.tryParse(current ?? '')?.host;
            if (host != null && host.isNotEmpty) _host = host.replaceFirst('www.', '');
          });
        },
        // Only web pages: no app links, phone numbers or downloads.
        onNavigationRequest: (request) {
          final scheme = Uri.tryParse(request.url)?.scheme;
          return (scheme == 'http' || scheme == 'https')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
  }

  /// The page's JavaScript result comes back JSON-encoded on Android and as
  /// a plain string on iOS; unwrap until it's the object.
  Map<String, Object?>? _decode(Object? raw) {
    Object? value = raw;
    for (var i = 0; i < 3 && value is String; i++) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return null;
      }
    }
    return value is Map ? value.map((k, v) => MapEntry(k.toString(), v)) : null;
  }

  Future<void> _import() async {
    setState(() => _importing = true);
    try {
      final page = _decode(await _controller.runJavaScriptReturningResult(_collectScript));
      final html = page?['html'];
      final pageUrl = page?['url'];
      if (html is! String || pageUrl is! String) {
        throw const ImportFailure("Couldn't read this page. Wait for it to finish loading, then try again.");
      }
      final imported = await ref.read(recipeImporterProvider).importHtml(
            pageUrl: pageUrl,
            html: html,
            savedUrl: widget.url,
            recipeId: widget.recipeId,
          );
      if (mounted) Navigator.pop(context, imported);
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      final message = e is ImportFailure
          ? (e.code == 'no-recipe'
              ? "There's no recipe on this page yet. Open the recipe itself, then tap Import."
              : e.message)
          : friendlyError(e);
      showMessage(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      // The back button goes back a page in the browser first.
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && await _controller.canGoBack()) await _controller.goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Import a recipe'),
              Text(
                _host,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Reload',
              icon: const Icon(Icons.refresh),
              onPressed: _controller.reload,
            ),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress / 100, minHeight: 3),
                )
              : null,
        ),
        body: WebViewWidget(controller: _controller),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'When the recipe shows, tap Import.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13),
                ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  onPressed: _importing || _progress < 30 ? null : _import,
                  icon: _importing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined),
                  label: Text(_importing ? 'Importing…' : 'Import this recipe'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
