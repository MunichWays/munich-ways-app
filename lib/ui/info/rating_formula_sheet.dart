import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart'
    show kRatingFormulaPageUrl, ratingFormulaPageUrl;
import 'package:munich_ways/ui/widgets/bottom_sheet.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// RadlNavi's formula page (how the Radkarte rates ways) inside the app, as
/// a sheet like the info pages: arrow back to where it was opened, cross
/// closes all sheets (#324). [section] is an anchor on the page, such as
/// `osm-bewertungs-level` or `ausserhalb`.
Future<void> showRatingFormulaSheet(BuildContext context, {String? section}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // The page scrolls; dragging it must not close the sheet.
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => RatingFormulaSheet(section: section),
  );
}

/// Script run on the loaded page. Its "zurück zu RadlNavi" links lead to the
/// RadlNavi web app, which makes no sense here: removed (the logo stays, but
/// without link). Links that open new tabs would do nothing in the web view
/// on iOS; without target they reach the navigation delegate, which opens
/// them in the browser.
const ratingFormulaPageScript = '''
document.querySelectorAll('a[href="/"]').forEach(function (a) {
  if (a.querySelector('img')) a.removeAttribute('href'); else a.remove();
});
document.querySelectorAll('a[target]').forEach(function (a) {
  a.removeAttribute('target');
});
''';

/// Whether a link stays in the sheet: only the formula page (German or
/// English) and its sections.
bool isRatingFormulaPageUrl(String url) {
  final uri = Uri.tryParse(url);
  final page = Uri.parse(kRatingFormulaPageUrl);
  if (uri == null || uri.scheme != page.scheme || uri.host != page.host) {
    return false;
  }
  final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
  return path == page.path || path == '${page.path}en/';
}

class RatingFormulaSheet extends StatefulWidget {
  const RatingFormulaSheet({super.key, this.section});

  final String? section;

  @override
  State<RatingFormulaSheet> createState() => _RatingFormulaSheetState();
}

class _RatingFormulaSheetState extends State<RatingFormulaSheet> {
  WebViewController? _controller;
  var _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Needs the app language, which initState cannot read yet.
    _controller ??= _createController(context.l10n.isEnglish);
  }

  WebViewController _createController(bool english) {
    final section = widget.section;
    final page = ratingFormulaPageUrl(english: english);
    late final WebViewController controller;
    return controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          if (isRatingFormulaPageUrl(request.url)) {
            return NavigationDecision.navigate;
          }
          unawaited(launchUrlString(request.url,
              mode: LaunchMode.externalApplication));
          return NavigationDecision.prevent;
        },
        onPageFinished: (_) async {
          try {
            await controller.runJavaScript(ratingFormulaPageScript);
          } catch (error, stackTrace) {
            log.w('Adjusting the formula page failed',
                error: error, stackTrace: stackTrace);
          }
          if (mounted) setState(() => _loading = false);
        },
      ))
      ..loadRequest(Uri.parse(section == null ? page : '$page#$section'));
  }

  @override
  Widget build(BuildContext context) {
    final english = context.l10n.isEnglish;
    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.only(top: bottomSheetTopPadding(context)),
        child: SizedBox(
          height: bottomSheetMaxHeight(context),
          child: Container(
            decoration: bottomSheetDecoration(context),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const BottomSheetDragHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back),
                        tooltip: context.l10n.tr('Zurück'),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: BottomSheetTitle(
                          title: english
                              ? 'MunichWays formula'
                              : 'MunichWays Formel',
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: context.l10n.close,
                        // Also the details or map sheet it was opened from.
                        onPressed: () => Navigator.of(context)
                            .popUntil((route) => route is! PopupRoute),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                Expanded(
                  child: Stack(
                    children: [
                      WebViewWidget(
                        controller: _controller!,
                        gestureRecognizers: {
                          Factory<OneSequenceGestureRecognizer>(
                              EagerGestureRecognizer.new),
                        },
                      ),
                      // Covers the page until its RadlNavi links are gone.
                      if (_loading)
                        Positioned.fill(
                          child: ColoredBox(
                            color: Theme.of(context).colorScheme.surface,
                            child: const Center(
                                child: CircularProgressIndicator()),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
