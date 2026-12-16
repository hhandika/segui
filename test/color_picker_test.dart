import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/color_picker.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/figure_background.dart';
import 'package:segui/screens/shared/figure_sheet.dart';
import 'package:segui/src/rust/api/figure.dart';
import 'package:segui/screens/viewers/tree/tree_mark_sheet.dart';
import 'package:segui/screens/viewers/tree/tree_style.dart';
import 'package:segui/services/colors.dart';
import 'package:segui/services/providers/color_vision.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Color _white = Color(0xFFFFFFFF);
const Color _black = Color(0xFF000000);
const Color _lightGray = Color(0xFFC6C6C6);
const Color _deepBlue = Color(0xFF045687);

/// Swatch groups and a filter matrix without the Rust library.
class FakeSwatchLibrary extends ColorLibraryServices {
  const FakeSwatchLibrary();

  @override
  List<ColorPickerGroup> pickerGroups(PaletteChoice palette) => [
        ...super.pickerGroups(palette).take(1),
        const ColorPickerGroup(label: 'Black & gray', colors: [
          NamedColor(label: 'Black', color: _black),
          NamedColor(label: 'Lighter gray', color: _lightGray),
        ]),
        const ColorPickerGroup(
          label: 'More colors',
          columns: 2,
          colors: [
            NamedColor(label: 'Light blue', color: Color(0xFF9CCAFF)),
            NamedColor(label: 'Blue', color: Color(0xFF008AD4)),
            NamedColor(label: 'Deep blue', color: _deepBlue),
            NamedColor(label: 'Light red', color: Color(0xFFFEB4AC)),
            NamedColor(label: 'Red', color: Color(0xFFE3524F)),
            NamedColor(label: 'Deep red', color: Color(0xFF952D2D)),
          ],
        ),
      ];

  @override
  List<double>? cvdFilterMatrix(String cvd) => [
        0.3, 0.6, 0.1, 0, 0, //
        0.3, 0.6, 0.1, 0, 0, //
        0.3, 0.6, 0.1, 0, 0, //
        0, 0, 0, 1, 0,
      ];
}

Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  return ProviderContainer(overrides: [
    settingProvider.overrideWithValue(prefs),
    colorLibraryProvider.overrideWithValue(const FakeSwatchLibrary()),
  ]);
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container,
  Widget child,
) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: Scaffold(body: child)),
  ));
}

class _BackgroundPanel extends StatefulWidget {
  const _BackgroundPanel();

  @override
  State<_BackgroundPanel> createState() => _BackgroundPanelState();
}

class _BackgroundPanelState extends State<_BackgroundPanel> {
  Color? _color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: SeguiTreeLayout.stylePanel,
      child: FigureBackgroundSetting(
        background: _color,
        onChanged: (color) => setState(() => _color = color),
      ),
    );
  }
}

void main() {
  const ColorLibraryServices library = ColorLibraryServices();

  group('Contrast warning', () {
    test('lines need to stand out from the background', () {
      expect(
        library.contrastWarning(color: _lightGray, surface: _white),
        isNotNull,
      );
      expect(library.contrastWarning(color: _deepBlue, surface: _white), null);
      expect(
          library.contrastWarning(color: _black, surface: _black), isNotNull);
    });

    test('fills check text over them and their own visibility', () {
      expect(
        library.contrastWarning(
          color: _lightGray.withValues(alpha: 0.18),
          surface: _white,
          text: _black,
        ),
        'Barely visible on the background',
      );
      expect(
        library.contrastWarning(
          color: _deepBlue.withValues(alpha: 0.18),
          surface: _white,
          text: _black,
        ),
        null,
      );
      expect(
        library.contrastWarning(
          color: _black.withValues(alpha: 0.9),
          surface: _white,
          text: _black,
        ),
        'Text hard to read over this color',
      );
    });
  });

  test('Picker falls back to the palette, black, and white', () {
    const PaletteChoice palette = PaletteChoice(
      name: 'dark2',
      label: 'Dark2',
      colorblindSafe: 3,
      fills: [Color(0xFF1B9E77), Color(0xFFD95F02)],
      lines: [Color(0xFF1B9E77), Color(0xFFD95F02)],
    );
    final List<ColorPickerGroup> groups = library.pickerGroups(palette);
    expect(groups.first.label, 'Chart palette · Dark2');
    expect(groups.first.colors.map((c) => c.label), ['Dark2 1', 'Dark2 2']);
    expect(groups.last.colors.map((c) => c.color), [_black, _white]);
    expect(library.cvdFilterMatrix('deuteranopia'), null);
  });

  test('Named colors show their hex code', () {
    expect(
        const NamedColor(label: 'Deep blue', color: _deepBlue).hex, '#045687');
  });

  testWidgets('Picker names the selection and warns', (tester) async {
    final ProviderContainer container = await _container();
    Color selected = _deepBlue;
    await _pump(
      tester,
      container,
      StatefulBuilder(
        builder: (context, setState) => SeguiColorPicker(
          selected: selected,
          warning: selected == _lightGray ? 'Hard to see' : null,
          onChanged: (c) => setState(() => selected = c),
        ),
      ),
    );
    expect(find.text('Chart palette · ColorBrewer Dark2'), findsOneWidget);
    expect(find.text('Black & gray'), findsOneWidget);
    // Hue columns are headed by the mid shade.
    expect(find.text('Blue'), findsOneWidget);
    expect(find.text('Red'), findsOneWidget);
    expect(find.text('Deep blue · #045687'), findsOneWidget);
    expect(find.byKey(const ValueKey('color-picker-warning')), findsNothing);

    await tester.tap(find.bySemanticsLabel('Lighter gray'));
    await tester.pump();
    expect(selected, _lightGray);
    expect(find.text('Lighter gray · #C6C6C6'), findsOneWidget);
    expect(find.byKey(const ValueKey('color-picker-warning')), findsOneWidget);
  });

  testWidgets('Tree box sheet pops the picked color', (tester) async {
    final ProviderContainer container = await _container();
    TreeMarkResult? result;
    await _pump(
      tester,
      container,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showDialog<TreeMarkResult>(
              context: context,
              builder: (context) => const Dialog(
                child: TreeMarkSheet(style: TreeMarkStyle.box, count: 1),
              ),
            );
          },
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tree-mark-color-0')), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Lighter gray'));
    await tester.pump();
    expect(find.text('Barely visible on the background'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Deep blue'));
    await tester.pump();
    expect(find.byKey(const ValueKey('color-picker-warning')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('tree-mark-apply')));
    await tester.pumpAndSettle();
    expect(result?.spec.color, _deepBlue.toARGB32());
    expect(result?.index, isNull);
    expect(result?.spec.alignTo, TreeMarkAlign.clade);
  });

  testWidgets('Export starts with the viewer background', (tester) async {
    final ProviderContainer container = await _container();
    final List<FigureRequest?> results = [];
    await _pump(
      tester,
      container,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            results.add(await showDialog<FigureRequest>(
              context: context,
              builder: (context) => Dialog(
                child: FigureSheet(
                  name: 'tree',
                  background: _deepBlue,
                  pickLocation: ({
                    required String suggestedName,
                    required FigureFormat format,
                    String? directory,
                  }) async =>
                      'tree.pdf',
                ),
              ),
            ));
          },
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // A custom background sets the colors, so Light and Dark hide.
    expect(find.text('Light'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Choose file…'));
    await tester.pumpAndSettle();
    expect(results.single?.options.background, _deepBlue.toARGB32());

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('figure-background-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Choose file…'));
    await tester.pumpAndSettle();
    expect(results.last?.options.background, isNull);
  });

  testWidgets('Background theme reads on its color', (tester) async {
    final ProviderContainer container = await _container();
    Brightness? brightness;
    Color? surface;
    await _pump(
      tester,
      container,
      FigureBackgroundTheme(
        color: const Color(0xFF102040),
        child: Builder(builder: (context) {
          brightness = Theme.of(context).brightness;
          surface = Theme.of(context).colorScheme.surface;
          return const SizedBox();
        }),
      ),
    );
    expect(brightness, Brightness.dark);
    expect(surface, const Color(0xFF102040));
  });

  testWidgets('Colorblind view filters content once picked', (tester) async {
    final ProviderContainer container = await _container();
    await _pump(
      tester,
      container,
      const Column(
        children: [
          ColorVisionButton(),
          ColorVisionFilter(child: SizedBox.square(dimension: 10)),
        ],
      ),
    );
    final Finder filter = find.byKey(const ValueKey('color-vision-filter'));
    expect(filter, findsNothing);

    container.read(colorVisionProvider.notifier).set('deuteranopia');
    await tester.pump();
    expect(filter, findsOneWidget);
    expect(
      find.descendant(of: filter, matching: find.byType(ColorFiltered)),
      findsNWidgets(2),
    );

    container.read(colorVisionProvider.notifier).set(null);
    await tester.pump();
    expect(filter, findsNothing);
  });

  testWidgets('Custom background turns on inside a menu', (tester) async {
    await _pump(
      tester,
      await _container(),
      const Align(
        alignment: Alignment.topLeft,
        child: TreeStylePopover(
          tooltip: 'Style',
          icon: Icons.palette_outlined,
          child: _BackgroundPanel(),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom background'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ColorSwatchGrid), findsOneWidget);
  });

  for (final (double width, bool isFull) in const [
    (600.0, true),
    (44.0, false)
  ]) {
    testWidgets('Swatches stay round at $width wide', (tester) async {
      final ProviderContainer container = await _container();
      final ColorPickerGroup group = const FakeSwatchLibrary()
          .pickerGroups(
            container
                .read(colorChoicesProvider(Brightness.light))
                .palettes
                .first,
          )
          .last;
      await _pump(
        tester,
        container,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: ColorSwatchGrid(
              group: group,
              selected: _black,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      final Size size = tester.getSize(find.byType(ColorSwatchButton).first);
      expect(size.width, closeTo(size.height, 0.01));
      expect(
        size.width,
        isFull ? SeguiControlSize.swatch : (width - SeguiSpacing.xs) / 2,
      );
    });
  }
}
