import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/model/map_background.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart'
    show kRatingFormulaPageUrl;
import 'package:munich_ways/ui/map/map_screen_model.dart';
import 'package:munich_ways/ui/theme.dart';
import 'package:munich_ways/ui/widgets/bottom_sheet.dart';
import 'package:url_launcher/url_launcher_string.dart';

Future<void> showMapLayersSheet(
    BuildContext context, MapScreenViewModel model) async {
  if (!model.canChangeMapBackground) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => BikenetSelectionSheet(model: model),
  );
}

class BikenetSelectionSheet extends StatefulWidget {
  const BikenetSelectionSheet({super.key, required this.model});
  final MapScreenViewModel model;

  @override
  State<BikenetSelectionSheet> createState() => _BikenetSelectionSheetState();
}

class _BikenetSelectionSheetState extends State<BikenetSelectionSheet> {
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onModelChanged);
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModelChanged);
    super.dispose();
  }

  void _onModelChanged() {
    if (!mounted) return;
    if (!widget.model.canChangeMapBackground && !_closing) {
      _closing = true;
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || route == null || !route.isActive) return;
        // Never pop a newer dialog which happens to cover this sheet.
        if (route.isCurrent) {
          Navigator.of(context).pop();
        } else {
          Navigator.of(context).removeRoute(route);
        }
      });
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final english = context.l10n.isEnglish;
    final model = widget.model;
    return BottomSheetFrame(
      title: BottomSheetTitle(title: english ? 'Maps' : 'Karten'),
      body: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              // One card per row: three side by side wrapped the labels.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final background in MapBackground.values) ...[
                    if (background != MapBackground.values.first)
                      const SizedBox(height: 8),
                    _MapBackgroundCard(
                      background: background,
                      selected: model.mapBackground == background,
                      onTap: model.canChangeMapBackground
                          ? () => model.setMapBackground(background)
                          : null,
                    ),
                  ],
                ],
              ),
            ),
            if (model.mapBackground == MapBackground.cyclingRating) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(english
                    ? 'Cycling map: green comfortable, yellow acceptable, red '
                        'stressful, dark grey very stressful – a gap in the '
                        'network (red and grey dashed). In Bavaria rated '
                        'weekly from OpenStreetMap with the OSM rating level '
                        'or the MunichWays formula, outside only roughly.'
                    : 'Radkarte: grün gemütlich, gelb akzeptabel, rot '
                        'stressig, dunkelgrau sehr stressig – eine Lücke im '
                        'Radnetz (rot und grau gestrichelt). In Bayern '
                        'wöchentlich aus OpenStreetMap bewertet, mit dem '
                        'OSM-Bewertungs-Level oder der MunichWays Formel, '
                        'außerhalb nur grob.'),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: TextButton(
                    onPressed: () => launchUrlString(kRatingFormulaPageUrl,
                        mode: LaunchMode.externalApplication),
                    child: Text(english
                        ? 'How the MunichWays formula works (German)'
                        : 'So rechnet die MunichWays Formel'),
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(english
                  ? 'Aerial imagery is available in Bavaria.'
                  : 'Luftbilder sind für Bayern verfügbar.'),
            ),
            const Divider(),
            Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile.adaptive(
                    title: Text(context.l10n.tr('Radl-Vorrang-Netz')),
                    value: model.isRadlvorrangnetzVisible,
                    onChanged: (_) => model.toggleRadvorrangnetzVisible(),
                  ),
                  SwitchListTile.adaptive(
                    title: Text(context.l10n.tr('Weitere Strecken')),
                    value: model.isGesamtnetzVisible,
                    onChanged: (_) => model.toggleGesamtnetzVisible(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapBackgroundCard extends StatelessWidget {
  const _MapBackgroundCard(
      {required this.background, required this.selected, required this.onTap});
  final MapBackground background;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final english = context.l10n.isEnglish;
    final label = switch (background) {
      MapBackground.cyclingRating => english ? 'Cycling map' : 'Radkarte',
      MapBackground.osm => 'OSM',
      MapBackground.aerial => english ? 'Aerial Bavaria' : 'Luftbild Bayern',
    };
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: selected ? colors.primary : colors.outline,
              width: selected ? 3 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              SizedBox(
                height: 64,
                width: 96,
                child: switch (background) {
                  MapBackground.aerial => Image.asset(
                      'images/map_preview_aerial.jpg',
                      fit: BoxFit.cover),
                  MapBackground.cyclingRating =>
                    const CustomPaint(painter: _CyclingRatingMapPreview()),
                  MapBackground.osm =>
                    const CustomPaint(painter: _OsmMapPreview()),
                },
              ),
              const SizedBox(width: 12),
              Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                  size: 20,
                  color: selected ? colors.primary : colors.onSurface),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(label),
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// Local schematic preview: no extra renderer or map downloads in the menu.
class _OsmMapPreview extends CustomPainter {
  const _OsmMapPreview();

  @override
  void paint(Canvas canvas, Size size) {
    // Stroke widths were drawn for a 104 px high preview.
    final k = size.height / 104;
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xffefefef));
    canvas.drawRect(
        Rect.fromLTWH(size.width * .6, 0, size.width * .4, size.height * .6),
        Paint()..color = const Color(0xffd8e8c8));
    final river = Path()
      ..moveTo(size.width * .3, 0)
      ..cubicTo(size.width * .7, size.height * .3, size.width * .2,
          size.height * .7, size.width * .4, size.height);
    canvas.drawPath(
        river,
        Paint()
          ..color = const Color(0xff9dc8df)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10 * k);
    for (final y in [.25, .65]) {
      canvas.drawLine(
          Offset(0, size.height * y),
          Offset(size.width, size.height * (y + .1)),
          Paint()
            ..color = const Color(0xffd0b888)
            ..strokeWidth = 9 * k);
      canvas.drawLine(
          Offset(0, size.height * y),
          Offset(size.width, size.height * (y + .1)),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 6 * k);
    }
  }

  @override
  bool shouldRepaint(_OsmMapPreview oldDelegate) => false;
}

/// The standard preview with rated streets: green path, yellow street and a
/// dashed red main road.
class _CyclingRatingMapPreview extends CustomPainter {
  const _CyclingRatingMapPreview();

  @override
  void paint(Canvas canvas, Size size) {
    const _OsmMapPreview().paint(canvas, size);
    Paint line(Color color) => Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(size.width * .7, 0),
        Offset(size.width * .5, size.height), line(AppColors.mapGreen));
    canvas.drawLine(Offset(0, size.height * .65),
        Offset(size.width, size.height * .75), line(const Color(0xffe6b800)));
    final red = line(AppColors.mapRed)..strokeCap = StrokeCap.butt;
    final start = Offset(0, size.height * .25);
    final end = Offset(size.width, size.height * .35);
    const segments = 12;
    for (var i = 0; i < segments; i += 2) {
      canvas.drawLine(Offset.lerp(start, end, i / segments)!,
          Offset.lerp(start, end, (i + 1) / segments)!, red);
    }
  }

  @override
  bool shouldRepaint(_CyclingRatingMapPreview oldDelegate) => false;
}
