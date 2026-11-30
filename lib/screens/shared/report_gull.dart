import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/home/components/greeting.dart';
import 'package:segui/screens/home/components/illustration.dart';
import 'package:segui/services/utils.dart';

/// The SEGUL gull perched on a bar chart, the mark of a finished report.
///
/// Plays once when shown and again when [playKey] changes: the bars rise,
/// the gull hops onto the middle bar, and it flaps twice. Hovering or
/// tapping the gull replays the flap. With reduced motion it shows its
/// final pose and stays still.
class ReportGull extends StatefulWidget {
  const ReportGull({super.key, required this.playKey, this.size = 72});

  /// Bars that rise under the gull.
  static const String barsAsset = 'assets/images/report/report_bars.svg';

  static const Duration duration = Duration(milliseconds: 1400);

  /// Point in the entrance where the gull has landed and starts flapping.
  static const double flapStart = 0.55;

  /// Replays the entrance when it changes, such as for a new report.
  final Object playKey;
  final double size;

  @override
  State<ReportGull> createState() => _ReportGullState();
}

class _ReportGullState extends State<ReportGull>
    with SingleTickerProviderStateMixin {
  // View box points the animation pivots around.
  static const Offset _wingShoulder = Offset(62, 50);
  static const double _baseline = 90;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ReportGull.duration,
  );
  bool _reduceMotion = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _controller.value = 1;
    } else if (!_started) {
      _controller.forward();
    }
    _started = true;
  }

  @override
  void didUpdateWidget(covariant ReportGull oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playKey != widget.playKey && !_reduceMotion) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorMapper mapper =
        HomeIllustrationColors.scene(Theme.of(context).colorScheme);
    // Built once per build so animation frames reuse the same widgets.
    const Widget bars = _Layer(asset: ReportGull.barsAsset);
    const Widget body = _Layer(asset: GreetingTime.gullBodyAsset);
    const Widget wing = _Layer(asset: GreetingTime.gullWingAsset);
    return ExcludeSemantics(
      child: _LayerColors(
        mapper: mapper,
        child: MouseRegion(
          cursor: _reduceMotion ? MouseCursor.defer : SystemMouseCursors.click,
          onEnter: (_) => _flap(),
          child: GestureDetector(
            onTap: _flap,
            child: SizedBox.square(
              dimension: widget.size,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final double v = _controller.value;
                  final double unit =
                      widget.size / GreetingIllustration.viewBox;
                  final double barsIn = _ease(v, 0, 0.35);
                  final double drop = Interval(
                    0.15,
                    ReportGull.flapStart,
                    curve: Curves.easeInCubic,
                  ).transform(v);
                  // A small dip as the gull's weight lands on the bar.
                  final double dip = v > 0.5 && v < 0.7
                      ? math.sin(math.pi * (v - 0.5) / 0.2) * 2.5
                      : 0;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Transform.scale(
                        scaleY: barsIn,
                        alignment: _fraction(const Offset(48, _baseline)),
                        child: bars,
                      ),
                      Opacity(
                        opacity: _ease(v, 0.1, 0.3),
                        child: Transform.translate(
                          offset: Offset(0, (-30 * (1 - drop) + dip) * unit),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              body,
                              Transform.rotate(
                                angle: _wingAngle(v),
                                alignment: _fraction(_wingShoulder),
                                child: wing,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Replays the flap once the gull has landed.
  void _flap() {
    if (_reduceMotion ||
        _controller.isAnimating ||
        _controller.value < ReportGull.flapStart) {
      return;
    }
    _controller.forward(from: ReportGull.flapStart);
  }

  /// Eased progress of [v] through the [begin]-[end] part of the entrance.
  double _ease(double v, double begin, double end) {
    return Interval(begin, end, curve: Curves.easeOutCubic).transform(v);
  }

  /// Wing rotation in radians; positive raises the wing tip.
  double _wingAngle(double v) {
    const double flapStart = ReportGull.flapStart;
    if (v < flapStart) {
      // Wings up as the gull drops, folding as it lands.
      return 0.5 * Curves.easeOut.transform(1 - v / flapStart);
    }
    // Two full flaps after landing.
    final double t = (v - flapStart) / (1 - flapStart);
    return 0.6 * math.sin(2 * math.pi * t).abs();
  }

  FractionalOffset _fraction(Offset point) {
    return FractionalOffset(
      point.dx / GreetingIllustration.viewBox,
      point.dy / GreetingIllustration.viewBox,
    );
  }
}

/// Theme colors for the [_Layer]s below it, so the layers can be const and
/// animation frames reuse them.
class _LayerColors extends InheritedWidget {
  const _LayerColors({required this.mapper, required super.child});

  final ColorMapper mapper;

  static ColorMapper of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_LayerColors>()!.mapper;
  }

  @override
  bool updateShouldNotify(_LayerColors oldWidget) => oldWidget.mapper != mapper;
}

/// One themed SVG layer of the report gull.
class _Layer extends StatelessWidget {
  const _Layer({required this.asset});

  final String asset;

  @override
  Widget build(BuildContext context) {
    return GreetingLayer(asset: asset, colorMapper: _LayerColors.of(context));
  }
}
