import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/model/rated_way.dart';
import 'package:munich_ways/ui/info/rating_formula_sheet.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart'
    show cyclingRatingColorValue;
import 'package:munich_ways/ui/theme.dart';
import 'package:munich_ways/ui/widgets/bottom_sheet.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// "Details anzeigen" for a way of the Radkarte that is not part of the
/// MunichWays network: its colour, why it has it and, in Bavaria, the way in
/// OpenStreetMap. A compact form of RadlNavi's details window (#324).
class RatedWayDetailsSheet extends StatelessWidget {
  const RatedWayDetailsSheet({super.key, required this.way, this.onRouteHere});

  final RatedWay way;

  /// Plans a route to the pressed point, as in the other details sheets.
  final VoidCallback? onRouteHere;

  @override
  Widget build(BuildContext context) {
    final english = context.l10n.isEnglish;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final lines = explainRatedWay(way, english: english);
    final osmId = way.osmId;
    final (formulaSection, formulaLabel) = switch (way.source) {
      RatedWaySource.osmRatingLevel => (
          'osm-bewertungs-level',
          english
              ? 'What is the OSM rating level?'
              : 'Was ist das OSM-Bewertungs-Level?',
        ),
      RatedWaySource.formula => (
          null,
          english
              ? 'How the MunichWays formula works'
              : 'So rechnet die MunichWays Formel',
        ),
      RatedWaySource.coarse => (
          'ausserhalb',
          english
              ? 'How the map colours by type of way'
              : 'So färbt die Radkarte nach Art des Wegs',
        ),
    };
    final note = way.source == RatedWaySource.coarse
        ? (english
            ? 'Worldwide the map colours every way by its type and surface '
                'from OpenStreetMap.'
            : 'Weltweit färbt die Radkarte jeden Weg nach seiner Art und '
                'Oberfläche aus OpenStreetMap.')
        : (english
            ? 'Something wrong? Corrections in OpenStreetMap appear here '
                'after the weekly update.'
            : 'Etwas stimmt nicht? Korrekturen in OpenStreetMap erscheinen '
                'hier nach der wöchentlichen Aktualisierung.');

    return BottomSheetFrame(
      title: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: ShapeDecoration(
              color: Color(cyclingRatingColorValue(way.rating, dark: dark)),
              shape: const CircleBorder(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: BottomSheetTitle(
              title: '${ratingColourLabel(way.rating, english: english)} · '
                  '${ratingSourceLabel(way.source, english: english)}',
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (onRouteHere != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: AppButtonStyles.primary(context),
                    onPressed: onRouteHere,
                    icon: const Icon(Icons.navigation_outlined),
                    label: Text(english ? 'Route here' : 'Route hierhin'),
                  ),
                ),
              ),
            if (lines != null && lines.isNotEmpty) ...[
              Text(
                english ? 'Why this colour?' : 'Warum diese Farbe?',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    line.steps == null
                        ? line.text
                        : '${line.text} → '
                            '${ratingStepLabel(line.steps!, english: english)}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              const SizedBox(height: 4),
            ],
            _Link(
              label: formulaLabel,
              onPressed: () =>
                  showRatingFormulaSheet(context, section: formulaSection),
            ),
            if (osmId != null)
              _Link(
                label: english
                    ? 'View way $osmId in OpenStreetMap'
                    : 'Weg $osmId in OpenStreetMap ansehen',
                onPressed: () => launchUrlString(
                  'https://www.openstreetmap.org/way/$osmId',
                  mode: LaunchMode.externalApplication,
                ),
              ),
            const SizedBox(height: 4),
            Text(note, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: AlignmentDirectional.centerStart,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.open_in_new, size: 18),
      label: Text(label),
    );
  }
}
