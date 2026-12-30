import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/recent_searches_store.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/ui/place_search/destination_speech_dialog.dart';
import 'package:munich_ways/ui/widgets/bottom_sheet.dart';
import 'package:munich_ways/ui/place_search/place_search_body.dart';
import 'package:munich_ways/ui/place_search/place_search_result.dart';
import 'package:munich_ways/ui/place_search/place_search_screen_model.dart';
import 'package:provider/provider.dart';

/// An [initialQuery] from another app is searched at once. A single match is
/// returned without a further tap; otherwise results or a hint are shown and
/// the text can be edited.
Future<Object?> showPlaceSearchSheet(
  BuildContext context, {
  LatLng? searchCenter,
  bool showRoutePlannerOption = true,
  bool enableSpeechInput = true,
  String? initialQuery,
  @visibleForTesting PlaceSearchScreenViewModel Function()? createViewModel,
}) async {
  final sheetController = DraggableScrollableController();
  ModalRoute<Object?>? sheetRoute;
  try {
    final result = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        sheetRoute = ModalRoute.of<Object?>(ctx);
        return ChangeNotifierProvider<PlaceSearchScreenViewModel>(
          create: (_) =>
              createViewModel?.call() ??
              PlaceSearchScreenViewModel(
                recentSearchesRepo: recentSearchesRepo,
                searchCenter: searchCenter,
              ),
          child: DraggableScrollableSheet(
            controller: sheetController,
            expand: false,
            initialChildSize: 0.55,
            minChildSize: 0.28,
            maxChildSize: 1,
            shouldCloseOnMinExtent: false,
            snap: true,
            snapSizes: const [0.28, 0.55, 1],
            builder: (context, scrollController) => SizedBox.expand(
              child: _PlaceSearchSheet(
                showRoutePlannerOption: showRoutePlannerOption,
                enableSpeechInput: enableSpeechInput,
                initialQuery: initialQuery,
                scrollController: scrollController,
                sheetController: sheetController,
              ),
            ),
          ),
        );
      },
    );
    // A pop result arrives before the closing animation. Keep the controller
    // alive and do not open/close the next sheet until this overlay is removed.
    await sheetRoute?.completed;
    return result;
  } finally {
    sheetController.dispose();
  }
}

class _PlaceSearchSheet extends StatefulWidget {
  const _PlaceSearchSheet({
    required this.showRoutePlannerOption,
    required this.enableSpeechInput,
    required this.initialQuery,
    required this.scrollController,
    required this.sheetController,
  });

  final bool showRoutePlannerOption;
  final bool enableSpeechInput;
  final String? initialQuery;
  final ScrollController scrollController;
  final DraggableScrollableController sheetController;

  @override
  State<_PlaceSearchSheet> createState() => _PlaceSearchSheetState();
}

class _PlaceSearchSheetState extends State<_PlaceSearchSheet> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  bool _hasQuery = false;
  bool _expandedForKeyboard = false;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_handleSearchFocus);
    if (widget.initialQuery case final query?) {
      _query.text = query;
      _hasQuery = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_searchInitialQuery(query));
      });
    }
  }

  Future<void> _searchInitialQuery(String query) async {
    final model = context.read<PlaceSearchScreenViewModel>();
    await model.startSearch(query);
    // Meanwhile the text may have been edited or the sheet closed.
    if (!mounted ||
        _query.text != query ||
        ModalRoute.of(context)?.isCurrent != true) return;
    final match = model.unambiguousMatch(query);
    if (match == null) return;
    model.addToRecentSearches(match);
    Navigator.of(context).pop(match);
  }

  void _handleSearchFocus() {
    if (!_searchFocusNode.hasFocus) {
      _expandedForKeyboard = false;
      return;
    }
    if (_expandedForKeyboard) return;
    _expandedForKeyboard = true;
    _expandForKeyboard();
  }

  void _expandForKeyboard() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_searchFocusNode.hasFocus) return;
      if (!widget.sheetController.isAttached) {
        _expandForKeyboard();
        return;
      }
      widget.sheetController.animateTo(
        1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchFocusNode
      ..removeListener(_handleSearchFocus)
      ..dispose();
    _query.dispose();
    super.dispose();
  }

  void _submitSearch() {
    _searchDebounce?.cancel();
    context.read<PlaceSearchScreenViewModel>().startSearch(_query.text);
  }

  void _previewSearch(String query) {
    final hasQuery = query.isNotEmpty;
    if (hasQuery != _hasQuery) {
      setState(() => _hasQuery = hasQuery);
    }
    _searchDebounce?.cancel();
    if (query.trim().length < 3) {
      context.read<PlaceSearchScreenViewModel>().resetSearch();
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted) {
        context.read<PlaceSearchScreenViewModel>().startSearch(query);
      }
    });
  }

  Future<void> _startVoiceSearch() async {
    _searchDebounce?.cancel();
    _searchFocusNode.unfocus();
    final text = await showDestinationSpeechDialog(context);
    if (!mounted || text == null) return;
    _searchDebounce?.cancel();
    _query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _hasQuery = true);
    _submitSearch();
  }

  void _clearQuery() {
    _searchDebounce?.cancel();
    _query.clear();
    setState(() => _hasQuery = false);
    context.read<PlaceSearchScreenViewModel>().resetSearch();
  }

  @override
  Widget build(BuildContext context) {
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          top: bottomSheetTopPadding(context),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: bottomSheetMaxHeight(context),
          ),
          child: Container(
            decoration: bottomSheetDecoration(context),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DraggableBottomSheetRegion(
                    controller: widget.sheetController,
                    onDismiss: () => Navigator.of(context).pop(),
                    child: const BottomSheetDragHandle(),
                  ),
                  DraggableBottomSheetRegion(
                    controller: widget.sheetController,
                    onDismiss: () => Navigator.of(context).pop(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 4, 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _query,
                              focusNode: _searchFocusNode,
                              autofocus: widget.initialQuery == null,
                              decoration: InputDecoration(
                                labelText: context.l10n.tr('Ziel suchen'),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 12,
                                ),
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                              textInputAction: TextInputAction.done,
                              onChanged: _previewSearch,
                              onSubmitted: (_) => _submitSearch(),
                            ),
                          ),
                          if (widget.enableSpeechInput)
                            IconButton(
                              tooltip: context.l10n.isEnglish
                                  ? 'Speak destination'
                                  : 'Ziel sprechen',
                              icon: const Icon(Icons.mic_none),
                              onPressed: _startVoiceSearch,
                            ),
                          if (_hasQuery)
                            IconButton(
                              tooltip: context.l10n.tr('Eingabe löschen'),
                              icon: const Icon(Icons.close),
                              onPressed: _clearQuery,
                            ),
                          IconButton(
                            tooltip: context.l10n.close,
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                    child: Row(
                      children: [
                        if (widget.showRoutePlannerOption) ...[
                          Expanded(
                            child: TextButton.icon(
                              onPressed: () => Navigator.of(context).pop(
                                PlaceSearchSheetResult.planRoute,
                              ),
                              icon: const Icon(Icons.route, size: 20),
                              label: Text(
                                context.l10n.isEnglish
                                    ? 'Plan route'
                                    : 'Route planen',
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: TextButton.icon(
                            onPressed: () {
                              FocusScope.of(context).unfocus();
                              Navigator.of(context).pop(
                                PlaceSearchSheetResult.selectOnMap,
                              );
                            },
                            icon: const Icon(
                              Icons.add_location_alt_outlined,
                              size: 20,
                            ),
                            label: Text(
                              context.l10n.tr('Auf Karte wählen'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: viewInsetsBottom),
                      child: Consumer<PlaceSearchScreenViewModel>(
                        builder: (context, model, _) {
                          return PlaceSearchBody(
                            model: model,
                            showSavedRoutes: widget.showRoutePlannerOption,
                            scrollController: widget.scrollController,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
