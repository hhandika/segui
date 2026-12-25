import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/phylopic/phylopic_sheet.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/styles/design_tokens.dart';

/// Copies [credits] and says so on [messenger].
Future<void> copySilhouetteCredits(
  ScaffoldMessengerState? messenger,
  String credits,
) async {
  await Clipboard.setData(ClipboardData(text: credits));
  messenger?.showSnackBar(const SnackBar(content: Text('Credits copied')));
}

/// [silhouette] in one [color], facing the other side when [flip] is set.
class SilhouetteImage extends StatelessWidget {
  const SilhouetteImage({
    super.key,
    required this.silhouette,
    required this.color,
    this.flip = false,
  });

  final FigureSilhouette silhouette;
  final Color color;
  final bool flip;

  @override
  Widget build(BuildContext context) => Transform.flip(
        flipX: flip,
        child: SvgPicture.string(
          silhouette.svg,
          semanticsLabel: silhouette.name,
          colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        ),
      );
}

/// [silhouette] as drawn, with its credit and a button to pick another.
class SilhouettePreview extends StatelessWidget {
  const SilhouettePreview({
    super.key,
    required this.silhouette,
    required this.color,
    required this.flip,
    required this.onChange,
    this.changeLabel = 'Change',
  });

  final FigureSilhouette silhouette;
  final Color color;
  final bool flip;
  final VoidCallback onChange;
  final String changeLabel;

  @override
  Widget build(BuildContext context) => Row(
        spacing: SeguiSpacing.lg,
        children: [
          SizedBox(
            width: SeguiContentWidth.silhouetteTile,
            height: SeguiControlSize.silhouettePreview,
            child: SilhouetteImage(
              silhouette: silhouette,
              color: color,
              flip: flip,
            ),
          ),
          Expanded(child: SilhouetteCredit.of(silhouette)),
          OutlinedButton(
            key: const ValueKey('silhouette-change'),
            onPressed: onChange,
            child: Text(changeLabel),
          ),
        ],
      );
}
