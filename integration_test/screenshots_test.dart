// Captures the app screens used in the GUI guide on the documentation
// website. Run on a native target:
//
//   flutter test integration_test/screenshots_test.dart -d macos
//
// The sandboxed app saves the captures in its own temporary folder and
// prints the path. Pass --dart-define=SCREENSHOT_DIR=<folder> to save them
// elsewhere on unsandboxed targets.
//
// Desktop runs capture the large-screen layout and mobile runs capture the
// small-screen layout, matching the `-large` and `-small` image names the
// website expects.
//
// Pass --dart-define=SCREENSHOT_LANDSCAPE=true on a mobile target to capture
// its landscape layout, such as for iPad store screenshots.
//
// Pass --dart-define=SCREENSHOT_PHONE=true on a computer to capture the
// small-screen layout at the size of a phone, when none is connected.
//
// Pass --dart-define=SCREENSHOT_TREE=<file> to show a real tree instead of a
// generated one. The file is copied, not changed. Silhouettes on it are
// downloaded from PhyloPic, only those that need no credit.
//
// Pass --dart-define=SCREENSHOT_ONLY=<prefix> to capture only the screens
// whose names start with it, such as `viewer`. Separate several with commas.
//
// Pass --dart-define=SCREENSHOT_MAF=<file> to open that file in the MAF
// viewer. scripts/docs/terminal_shots.py writes the example the guides use.
//
// Pass --dart-define=SCREENSHOT_SCALE=<factor> to render the captures at a
// higher pixel ratio than the display, such as 2 for sharp 4K store
// screenshots, without changing the layout.
//
// Pass --dart-define=SCREENSHOT_ALIGNMENTS=<folder> to show real alignments
// instead of generated ones. The folder is copied, not changed. Add
// --dart-define=SCREENSHOT_SITE=<site> to scroll the alignment viewer there
// with its Go to site field, and --dart-define=SCREENSHOT_HIDE_WINDOWS=true
// to hide its window list.
//
// Pass --dart-define=SCREENSHOT_REPORT=<file> to also capture a summary
// report, such as `alignment-report.json`, as `viewer-report`, and
// --dart-define=SCREENSHOT_REPORT_TAB=<tab> to open a tab of it first.
//
// Pass --dart-define=SCREENSHOT_VIEWER_FILE=<name> to open that alignment
// in the viewer instead of the first one listed, and
// --dart-define=SCREENSHOT_VIEWER_SITE=<site> to scroll it to that site, so
// the capture shows aligned bases rather than the gaps at its ends.
//
// Pass --dart-define=SCREENSHOT_READS=<folder> to show real raw reads
// instead of generated ones. The reads are read in place, not changed.
//
// The read and alignment report screens summarize these inputs, so real
// datasets give realistic plots. The sandboxed macOS app can only read its
// own container, so copy the datasets into
// ~/Library/Containers/com.hhandika.segui/Data/tmp first.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
// Comes with path_provider; replaced so captures leave the app's data alone.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:segui/screens/figure_composer/composer_page.dart';
import 'package:segui/screens/viewers/tree/tree_canvas.dart';
import 'package:segui/screens/viewers/tree/tree_compare_panel.dart';
import 'package:segui/screens/viewers/tree/tree_export.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/figures/recipe.dart';
import 'package:segui/services/io/figure_export.dart';
import 'package:segui/services/io/io.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/providers/alignment_view.dart';
import 'package:segui/services/providers/figure_composer.dart';
import 'package:segui/services/providers/figure_tray.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/providers/tree_view.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/services/viewers/tree.dart';
import 'package:segui/services/viewers/tree_compare.dart';
import 'package:segui/services/viewers/tree_overview_figure.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/src/rust/api/tree_view.dart';
import 'package:segui/styles/themes.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/main.dart';
import 'package:segui/screens/shared/file_loading.dart';
import 'package:segui/screens/viewers/alignment/alignment_grid.dart';
import 'package:segui/screens/viewers/alignment_report.dart';
import 'package:segui/screens/viewers/common.dart';
import 'package:segui/screens/viewers/maf/maf_view.dart';
import 'package:segui/screens/viewers/read_report.dart';
import 'package:segui/screens/viewers/run_report.dart';
import 'package:segui/screens/viewers/tabulated.dart';
import 'package:segui/screens/viewers/viewer_page.dart';
import 'package:segui/services/io/file.dart';
import 'package:segui/services/io/rust_library.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/navigation.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/providers/viewer.dart';
import 'package:segui/services/types.dart';
import 'package:segui/src/rust/api/progress.dart';
import 'package:segui/src/rust/api/reads.dart';
import 'package:segui/src/rust/api/sequence/alignment.dart';
import 'package:segui/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _outputDir = String.fromEnvironment('SCREENSHOT_DIR');
const String _only = String.fromEnvironment('SCREENSHOT_ONLY');
const String _scale = String.fromEnvironment('SCREENSHOT_SCALE');
const String _alignmentDir = String.fromEnvironment('SCREENSHOT_ALIGNMENTS');
const String _readDir = String.fromEnvironment('SCREENSHOT_READS');
const String _viewerFile = String.fromEnvironment('SCREENSHOT_VIEWER_FILE');
const String _treeFile = String.fromEnvironment('SCREENSHOT_TREE');
const String _mafFile = String.fromEnvironment('SCREENSHOT_MAF');
const bool _phone = bool.fromEnvironment('SCREENSHOT_PHONE');
const int _viewerSite = int.fromEnvironment('SCREENSHOT_VIEWER_SITE');
const bool _landscape = bool.fromEnvironment('SCREENSHOT_LANDSCAPE');
const String _site = String.fromEnvironment('SCREENSHOT_SITE');
const bool _hideWindows = bool.fromEnvironment('SCREENSHOT_HIDE_WINDOWS');
const String _report = String.fromEnvironment('SCREENSHOT_REPORT');
const String _reportTab = String.fromEnvironment('SCREENSHOT_REPORT_TAB');

/// Most tips of a tree to add silhouettes to.
const int _maxTreeTips = 500;

/// A small tree of rats and their relatives.
const String _exampleTree =
    '((((Bunomys_andrewsi:0.8,Bunomys_penitus:0.9)99:0.3,'
    '(Bunomys_fratrorum:0.7,Bunomys_chrysocomus:0.6)97:0.4)100:0.8,'
    '((Sundamys_muelleri:0.9,Sundamys_maxi:0.8)100:0.5,'
    'Sundamys_infraluteus:1.2)100:0.6)88:0.4,'
    '((Bullimus_gamay:0.7,Bullimus_luzonicus:0.6)100:1.1,'
    '(Rattus_hoffmanni:0.5,Rattus_facetus:0.6)100:1.2)75:0.3);';

/// Two made-up trees of the rats that place a few species differently.
const Map<String, String> _tanglegramTrees = {
  'nuclear.nwk': '((((Bunomys_andrewsi:0.8,Bunomys_penitus:0.9)99:0.3,'
      '(Bunomys_fratrorum:0.7,Bunomys_chrysocomus:0.6)97:0.4)100:0.8,'
      '((Sundamys_muelleri:0.9,Sundamys_maxi:0.8)100:0.5,'
      'Sundamys_infraluteus:1.2)100:0.6)88:0.4,'
      '((Bullimus_gamay:0.7,Bullimus_luzonicus:0.6)100:1.1,'
      '(Rattus_hoffmanni:0.5,Rattus_facetus:0.6)100:1.2)75:0.3);',
  'mitochondrial.nwk': '(((Rattus_facetus:0.6,Rattus_hoffmanni:0.6)100:1.0,'
      '((Sundamys_infraluteus:0.8,Sundamys_maxi:0.9)92:0.4,'
      'Sundamys_muelleri:1.1)100:0.7)64:0.3,'
      '((Bullimus_luzonicus:0.7,Bullimus_gamay:0.6)100:1.2,'
      '((Bunomys_chrysocomus:0.8,Bunomys_penitus:0.7)81:0.3,'
      '(Bunomys_andrewsi:0.9,Bunomys_fratrorum:0.8)85:0.3)100:0.9)71:0.3);',
};

/// Whether to capture the screen called [name].
bool _wants(String name) =>
    _only.split(',').any((prefix) => name.startsWith(prefix));

/// Logical size of the large-screen captures.
const Size _largeSize = Size(1280, 800);

/// Logical size and system bars of the phone captures made on a computer.
const Size _phoneSize = Size(402, 874);
const EdgeInsets _phoneInsets = EdgeInsets.only(top: 62, bottom: 34);

/// Keeps the figures, settings, and charts of the captures out of the app's
/// own folders.
class _CapturePaths extends PathProviderPlatform {
  _CapturePaths(this.root);

  final Directory root;

  String _folder(String name) =>
      (Directory(p.join(root.path, name))..createSync()).path;

  @override
  Future<String?> getTemporaryPath() async => _folder('temporary');

  @override
  Future<String?> getApplicationSupportPath() async => _folder('support');

  @override
  Future<String?> getApplicationDocumentsPath() async => _folder('documents');

  @override
  Future<String?> getApplicationCachePath() async => _folder('cache');

  @override
  Future<String?> getDownloadsPath() async => _folder('downloads');
}

const List<String> _taxa = [
  'Bunomys_chrysocomus',
  'Crunomys_celebensis',
  'Echiothrix_centrosa',
  'Maxomys_hellwaldii',
  'Paruromys_dominator',
  'Rattus_hoffmanni',
  'Taeromys_celebensis',
  'Tateomys_macrocercus',
];

/// One captured screen: the tab and tool to open and the input to load.
class _Shot {
  const _Shot(this.name, {this.tab = 0, this.tool, this.input});

  final String name;
  final int tab;
  final Enum? tool;
  final _Input? input;
}

enum _Input { alignments, sequences, reads, contigs, maf, trees }

const List<_Shot> _shots = [
  _Shot('home'),
  _Shot(
    'align-concat',
    tab: 2,
    tool: AlignmentOperationType.concatenation,
    input: _Input.alignments,
  ),
  _Shot(
    'align-convert',
    tab: 2,
    tool: AlignmentOperationType.conversion,
    input: _Input.alignments,
  ),
  _Shot('align-partition', tab: 2, tool: AlignmentOperationType.partition),
  _Shot(
    'align-filter',
    tab: 2,
    tool: AlignmentOperationType.filter,
    input: _Input.alignments,
  ),
  _Shot('align-split', tab: 2, tool: AlignmentOperationType.split),
  _Shot(
    'align-summary',
    tab: 2,
    tool: AlignmentOperationType.summary,
    input: _Input.alignments,
  ),
  _Shot(
    'align-distance',
    tab: 2,
    tool: AlignmentOperationType.distance,
    input: _Input.alignments,
  ),
  _Shot(
    'align-trim',
    tab: 2,
    tool: AlignmentOperationType.trimming,
    input: _Input.alignments,
  ),
  _Shot(
    'align-unalign',
    tab: 2,
    tool: AlignmentOperationType.unalignment,
    input: _Input.alignments,
  ),
  _Shot(
    'genomic-read',
    tab: 1,
    tool: GenomicOperationType.readSummary,
    input: _Input.reads,
  ),
  _Shot(
    'genomic-contig',
    tab: 1,
    tool: GenomicOperationType.contigSummary,
    input: _Input.contigs,
  ),
  _Shot(
    'maf-convert',
    tab: 1,
    tool: GenomicOperationType.mafConversion,
    input: _Input.maf,
  ),
  _Shot(
    'maf-summary',
    tab: 1,
    tool: GenomicOperationType.mafSummary,
    input: _Input.maf,
  ),
  _Shot(
    'sequence-extract',
    tab: 3,
    tool: SequenceOperationType.extraction,
    input: _Input.sequences,
  ),
  _Shot(
    'sequence-id',
    tab: 3,
    tool: SequenceOperationType.idExtraction,
    input: _Input.sequences,
  ),
  _Shot(
    'sequence-remove',
    tab: 3,
    tool: SequenceOperationType.removal,
    input: _Input.sequences,
  ),
  _Shot(
    'sequence-rename',
    tab: 3,
    tool: SequenceOperationType.renaming,
    input: _Input.sequences,
  ),
  _Shot(
    'sequence-translate',
    tab: 3,
    tool: SequenceOperationType.translation,
    input: _Input.sequences,
  ),
  _Shot('sequence-add', tab: 3, tool: SequenceOperationType.addition),
  _Shot(
    'sequence-filter',
    tab: 3,
    tool: SequenceOperationType.filtering,
    input: _Input.sequences,
  ),
  _Shot(
    'sequence-transpose',
    tab: 3,
    tool: SequenceOperationType.transposition,
    input: _Input.sequences,
  ),
  _Shot(
    'tree-convert',
    tab: 4,
    tool: TreeOperationType.conversion,
    input: _Input.trees,
  ),
  _Shot(
    'tree-infer',
    tab: 4,
    tool: TreeOperationType.inference,
    input: _Input.alignments,
  ),
  _Shot(
    'tree-rename',
    tab: 4,
    tool: TreeOperationType.renaming,
    input: _Input.trees,
  ),
  _Shot(
    'tree-distance',
    tab: 4,
    tool: TreeOperationType.distance,
    input: _Input.trees,
  ),
  _Shot(
    'tree-summary',
    tab: 4,
    tool: TreeOperationType.summary,
    input: _Input.trees,
  ),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final bool isComputer =
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;
  final bool isLarge = isComputer && !_phone;
  final String suffix = isLarge ? 'large' : 'small';
  late Directory dataDir;
  late Map<_Input, List<XFile>> inputs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'themeMode': 'light'});
    await RustLibraryService.init();
    dataDir = await Directory.systemTemp.createTemp('segui-screenshots-');
    PathProviderPlatform.instance = _CapturePaths(dataDir);
    inputs = await _writeInputs(dataDir);
    if (_alignmentDir.isNotEmpty) {
      final List<XFile> alignments = await _copyAlignments(
        Directory(_alignmentDir),
        dataDir,
      );
      inputs[_Input.alignments] = alignments;
      inputs[_Input.sequences] = alignments;
    }
    if (_readDir.isNotEmpty) {
      inputs[_Input.reads] = _listFiles(
        Directory(_readDir),
        genomicRawReadTypeGroup,
      );
    }
  });

  tearDownAll(() async {
    RustLib.dispose();
    await dataDir.delete(recursive: true);
  });

  testWidgets('Capture GUI guide screenshots', (tester) async {
    final Directory output = Directory(
      _outputDir.isEmpty
          ? p.join(Directory.systemTemp.path, 'segui-screenshots')
          : _outputDir,
    );
    await output.create(recursive: true);
    if (isLarge) {
      tester.view.physicalSize = _largeSize * tester.view.devicePixelRatio;
      addTearDown(tester.view.resetPhysicalSize);
    } else if (isComputer) {
      final double ratio = tester.view.devicePixelRatio;
      tester.view
        ..physicalSize = _phoneSize * ratio
        ..padding = FakeViewPadding(
          top: _phoneInsets.top * ratio,
          bottom: _phoneInsets.bottom * ratio,
        );
      tester.view.viewPadding = tester.view.padding;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      debugRunningPlatform = PlatformType.isMobile;
    } else if (_landscape) {
      // Tablets and foldables render their landscape layout at the device's
      // own resolution, whichever way the simulator is turned.
      final Size size = tester.view.physicalSize;
      tester.view.physicalSize = Size(
        max(size.width, size.height),
        min(size.width, size.height),
      );
      addTearDown(tester.view.resetPhysicalSize);
    }

    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [settingProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    final GlobalKey boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: UncontrolledProviderScope(
          container: container,
          child: const MyApp(),
        ),
      ),
    );
    await _settle(tester);

    for (final _Shot shot in _shots.where((shot) => _wants(shot.name))) {
      container.read(tabSelectionProvider.notifier).setTab(shot.tab);
      final Enum? tool = shot.tool;
      if (tool is AlignmentOperationType) {
        container
            .read(alignmentOperationSelectionProvider.notifier)
            .setOperation(tool);
      } else if (tool is GenomicOperationType) {
        container
            .read(genomicOperationSelectionProvider.notifier)
            .setOperation(tool);
      } else if (tool is SequenceOperationType) {
        container
            .read(sequenceOperationSelectionProvider.notifier)
            .setOperation(tool);
      } else if (tool is TreeOperationType) {
        container
            .read(treeOperationSelectionProvider.notifier)
            .setOperation(tool);
      }
      await _settle(tester);
      final _Input? input = shot.input;
      if (input != null) {
        await container
            .read(fileInputProvider.notifier)
            .addFiles(inputs[input]!, _typeGroups[input]!);
      }
      await _settle(tester);
      await _capture(
        tester,
        boundaryKey,
        File(p.join(output.path, '${shot.name}-$suffix.png')),
      );
    }
    if (_wants('genomic-read-report')) {
      final File report = await _summarizeReads(inputs[_Input.reads]!, dataDir);
      await _captureRoute(
        tester,
        boundaryKey,
        ReadReportView(file: report),
        tab: 'Quality',
        File(p.join(output.path, 'genomic-read-report-$suffix.png')),
      );
    }
    // One summary serves both alignment report captures.
    File? alignmentReport;
    if (_wants('align-summary-report')) {
      alignmentReport ??= await _summarizeAlignments(
        inputs[_Input.alignments]!,
        dataDir,
      );
      await _captureRoute(
        tester,
        boundaryKey,
        AlignmentReportView(file: alignmentReport),
        tab: 'Distributions',
        File(p.join(output.path, 'align-summary-report-$suffix.png')),
      );
    }
    if (_wants('viewer-summary-report')) {
      alignmentReport ??= await _summarizeAlignments(
        inputs[_Input.alignments]!,
        dataDir,
      );
      await _captureRoute(
        tester,
        boundaryKey,
        AlignmentReportView(file: alignmentReport),
        File(p.join(output.path, 'viewer-summary-report-$suffix.png')),
      );
    }
    if (_wants('viewer-run-report') || _wants('viewer-table')) {
      alignmentReport ??= await _summarizeAlignments(
        inputs[_Input.alignments]!,
        dataDir,
      );
      if (_wants('viewer-run-report')) {
        await _captureRoute(
          tester,
          boundaryKey,
          RunReportView(file: alignmentReport),
          File(p.join(output.path, 'viewer-run-report-$suffix.png')),
        );
      }
      if (_wants('viewer-table')) {
        final File table = alignmentReport.parent
            .listSync()
            .whereType<File>()
            .firstWhere((file) => file.path.endsWith('taxon_summary.csv'));
        await _captureRoute(
          tester,
          boundaryKey,
          TabulatedFileView(file: table),
          File(p.join(output.path, 'viewer-table-$suffix.png')),
        );
      }
    }
    if (_wants('viewer-maf')) {
      final File maf = _mafFile.isEmpty
          ? File(inputs[_Input.maf]!.first.path)
          : await File(_mafFile)
              .copy(p.join(dataDir.path, p.basename(_mafFile)));
      await _captureRoute(
        tester,
        boundaryKey,
        MafFileView(file: maf),
        File(p.join(output.path, 'viewer-maf-$suffix.png')),
      );
    }
    if (_wants('viewer-tree') || _wants('tree-silhouettes')) {
      await _captureTree(
        tester,
        container,
        boundaryKey,
        dataDir,
        isLarge: isLarge,
        (name) => File(p.join(output.path, '$name-$suffix.png')),
      );
    }
    if (_wants('tree-dated')) {
      await _captureDatedTree(
        tester,
        container,
        boundaryKey,
        dataDir,
        isLarge: isLarge,
        File(p.join(output.path, 'tree-dated-$suffix.png')),
        File(p.join(output.path, 'figure-composer-$suffix.png')),
      );
    }
    if (_wants('viewer-tanglegram')) {
      await _captureTanglegram(
        tester,
        container,
        boundaryKey,
        dataDir,
        isLarge: isLarge,
        (name) => File(p.join(output.path, '$name-$suffix.png')),
      );
    }
    if (_wants('viewer') || _wants('viewer-alignment')) {
      await _captureViewer(
          tester,
          container,
          boundaryKey,
          [
            for (final XFile file in inputs[_Input.alignments]!)
              File(file.path),
          ],
          (name) => File(p.join(output.path, '$name-$suffix.png')));
    }
    if (_report.isNotEmpty && _wants('viewer-report')) {
      await _captureReport(
        tester,
        boundaryKey,
        File(_report),
        File(p.join(output.path, 'viewer-report-$suffix.png')),
      );
    }
    // Checked at the end of the test, before tear-downs run.
    debugDefaultTargetPlatformOverride = null;
    debugRunningPlatform = null;
    debugPrint('Screenshots saved in ${output.path}');
  });
}

/// Summarizes [reads] in Complete mode and returns the read report.
Future<File> _summarizeReads(List<XFile> reads, Directory dir) async {
  final RunMonitor monitor = RunMonitor();
  final ReadSummaryOutput output = await RawReadServices(
    files: [for (final XFile file in reads) file.path],
    fileFmt: 'auto',
    outputDir: p.join(dir.path, 'read-summary'),
  ).summarize(mode: 'complete', phred: 'auto', monitor: monitor);
  monitor.close();
  return File(output.reportPath!);
}

/// Summarizes [alignments] and returns the alignment report.
Future<File> _summarizeAlignments(List<XFile> alignments, Directory dir) async {
  final String report = await AlignmentServices(
    inputFiles: [for (final XFile file in alignments) file.path],
    inputFmt: 'auto',
    datatype: 'dna',
    outputDir: p.join(dir.path, 'alignment-summary'),
  ).summarizeAlignment(
    outputPrefix: _alignmentDir.isEmpty ? 'uce' : p.basename(_alignmentDir),
    interval: BigInt.from(5),
  );
  return File(report);
}

/// Pushes [page], opens its [tab], captures it in [file] once its report
/// loads, and closes it.
Future<void> _captureRoute(
  WidgetTester tester,
  GlobalKey boundaryKey,
  Widget page,
  File file, {
  String? tab,
}) async {
  final NavigatorState navigator = tester.state<NavigatorState>(
    find.byType(Navigator).first,
  );
  navigator.push(MaterialPageRoute(builder: (context) => page));
  for (int i = 0; i < 100; i++) {
    await _settle(tester);
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  if (tab != null) {
    await tester.tap(find.widgetWithText(Tab, tab).first);
  }
  await _settle(tester);
  await _capture(tester, boundaryKey, file);
  navigator.pop();
  await _settle(tester);
}

/// Captures the Viewer page with [files] open, then the alignment viewer
/// opened from it.
Future<void> _captureViewer(
  WidgetTester tester,
  ProviderContainer container,
  GlobalKey boundaryKey,
  List<File> files,
  File Function(String name) target,
) async {
  // A readable folder name, since the files list shows it. Real alignments
  // are already in a folder named after their dataset.
  final List<File> copies;
  if (_alignmentDir.isNotEmpty) {
    copies = files;
  } else {
    final Directory folder = Directory(
      p.join(p.dirname(files.first.path), 'uce-loci'),
    )..createSync();
    copies = [
      for (final File file in files)
        file.copySync(p.join(folder.path, p.basename(file.path))),
    ];
  }
  // Opened as a folder, so Recent lists the folder rather than each file.
  container.read(viewerRecentsProvider.notifier).clear();
  await container
      .read(viewerFilesProvider.notifier)
      .addFolder(Directory(p.dirname(copies.first.path)));
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .push(MaterialPageRoute(builder: (context) => const ViewerPage()));
  await _settle(tester);
  await _capture(tester, boundaryKey, target('viewer'));
  if (_viewerFile.isNotEmpty) {
    final File file = copies.firstWhere(
      (file) => p.basename(file.path) == _viewerFile,
    );
    unawaited(
      openFileView(
        tester.element(find.byType(ViewerPage)),
        file,
        siblings: copies,
      ),
    );
  } else {
    // Open the first file shown, since the list order may differ from the
    // order of [copies].
    final Finder firstFile = copies
        .map((file) => find.text(p.basename(file.path)).hitTestable())
        .firstWhere((finder) => finder.evaluate().isNotEmpty);
    await tester.tap(firstFile.first);
  }
  // The viewer opens at once and reads the file inside, which takes a while
  // for large datasets, so wait until the grid shows.
  for (int i = 0; i < 100; i++) {
    await _settle(tester);
    if (find.byType(AlignmentGrid).evaluate().isNotEmpty &&
        find.byType(FileLoadingIndicator).evaluate().isEmpty) {
      break;
    }
  }
  await _settle(tester);
  if (_viewerSite > 1) {
    final AlignmentGrid grid = tester.widget(find.byType(AlignmentGrid));
    final ScrollPosition position = grid.horizontalController.position;
    position.jumpTo(
      min(
        (_viewerSite - 1 - grid.siteRange.start) * grid.cellSize,
        position.maxScrollExtent,
      ),
    );
    await _settle(tester);
  }
  if (_site.isNotEmpty) {
    final Finder goToSite = find.ancestor(
      of: find.text('Go to site'),
      matching: find.byType(TextField),
    );
    await tester.enterText(goToSite, _site);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await _settle(tester);
    // Leave the field so its cursor is not in the capture.
    FocusManager.instance.primaryFocus?.unfocus();
    await _settle(tester);
  }
  if (_hideWindows) {
    await tester.tap(find.byTooltip('Hide window list'));
    await _settle(tester);
  }
  await _capture(tester, boundaryKey, target('viewer-alignment'));
  await _captureTrimming(tester, container, boundaryKey, target);
}

/// Captures the open alignment with the trim panel showing what it removes.
Future<void> _captureTrimming(
  WidgetTester tester,
  ProviderContainer container,
  GlobalKey boundaryKey,
  File Function(String name) target,
) async {
  final Finder trim = find.byTooltip('Trim by criteria');
  container.read(alignmentViewSettingsProvider.notifier).setEditing(true);
  await _settle(tester);
  if (trim.evaluate().isEmpty) {
    await tester.tap(find.widgetWithText(TextButton, 'Edit'));
    await _settle(tester);
    await tester.tap(find.text('Trim by criteria'));
  } else {
    await tester.tap(trim);
  }
  await _settle(tester);
  await _capture(tester, boundaryKey, target('viewer-alignment-trim'));
}

/// Captures a tree, the same tree with silhouettes, and a figure of it in the
/// composer.
Future<void> _captureTree(
  WidgetTester tester,
  ProviderContainer container,
  GlobalKey boundaryKey,
  Directory dir,
  File Function(String name) target, {
  required bool isLarge,
}) async {
  final File file = File(p.join(dir.path, 'murine_tree.nwk'));
  if (_treeFile.isEmpty) {
    await file.writeAsString(_exampleTree);
  } else {
    await File(_treeFile).copy(file.path);
  }
  final NavigatorState navigator = tester.state<NavigatorState>(
    find.byType(Navigator).first,
  );
  unawaited(openFileView(navigator.context, file));
  for (int i = 0; i < 50; i++) {
    await _settle(tester);
    if (find.byType(TreeCanvas).evaluate().isNotEmpty) break;
  }
  final TreeViewStyle original = container.read(treeViewStyleProvider);
  final TreeViewController tree =
      tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;
  // More room for the tree, and values that fit their branches.
  final TreeViewStyle tidy =
      original.copyWith(showSettings: false, labelDecimals: () => 2);
  // Large screens show the toolbar too, with a plot that suits dated trees.
  container.read(treeViewStyleProvider.notifier).update(
        isLarge
            ? tidy.copyWith(
                showSettings: true,
                overview: TreeOverviewKind.lineages,
              )
            : tidy,
      );
  await _settle(tester);
  await _capture(tester, boundaryKey, target('viewer-tree'));
  container.read(treeViewStyleProvider.notifier).update(tidy);
  await _settle(tester);

  final Map<String, FigureSilhouette> drawings =
      await _downloadSilhouettes(const ['Bunomys', 'Rattus', 'Mus musculus']);
  debugPrint('Silhouettes: ${drawings.map((k, v) => MapEntry(k, v.name))}');
  final List<FigureSilhouette> found = drawings.values.toList();
  if (found.isEmpty) {
    debugPrint('No silhouettes; captured without them.');
  } else {
    void mark(String genus, FigureSilhouette drawing, TreeSilhouetteSide side,
        {int color = 0, int size = 100, bool eachTip = false}) {
      final int? clade = _cladeOf(tree.source, genus);
      if (clade == null) return;
      tree
        ..select(clade, reveal: false)
        ..markSelection(_silhouette(
          drawing,
          side,
          color: ChartPalette.series[color],
          size: size,
          eachTip: eachTip,
        ));
    }

    mark('Bunomys', found[0], TreeSilhouetteSide.before, eachTip: true);
    mark('Sundamys', found.last, TreeSilhouetteSide.after,
        color: 1, size: isLarge ? 300 : 200);
    mark('Bullimus', found.last, TreeSilhouetteSide.below, color: 2, size: 140);
    tree.clearSelection();
  }
  // Fewer values, so the silhouettes stand out.
  final TreeViewStyle plain =
      tidy.copyWith(tipSpaces: true, showSelection: false);
  if (isLarge) {
    container.read(treeViewStyleProvider.notifier).update(
          plain.copyWith(rowHeight: 16),
        );
  } else {
    container.read(treeViewStyleProvider.notifier).update(plain);
  }
  await _settle(tester);
  await _capture(tester, boundaryKey, target('tree-silhouettes'));

  final FigureComposer composer = container.read(
    figureComposerProvider.notifier,
  )..newFigure();
  for (final TreeViewStyle style in [
    plain,
    plain.copyWith(shape: TreeViewShape.circular),
  ]) {
    final ({String? source, String? error}) result = await tree.figureSource(
      settings: treeFigureSettings(style, colormap: 'viridis'),
    );
    if (result.source case final String json) {
      final FigureSource source = FigureSource.parse(json);
      composer.addSource(
        source,
        id: container.read(figureTrayProvider.notifier).add(source),
      );
    }
  }
  composer
    ..setGrid(columns: 1, rows: 2)
    ..select(null);
  navigator.popUntil((route) => route.isFirst);
  await _settle(tester);
  unawaited(navigator.push(
    MaterialPageRoute<void>(builder: (_) => const FigureComposerPage()),
  ));
  // Previews draw in the background.
  for (int i = 0; i < 6; i++) {
    await _settle(tester);
  }
  await _capture(tester, boundaryKey, target('viewer-figures'));
  navigator.popUntil((route) => route.isFirst);
  container.read(treeViewStyleProvider.notifier).update(original);
  await _settle(tester);
}

/// Captures a tree styled for a figure: a label and color for each genus,
/// support symbols on the nodes, and silhouettes.
Future<void> _captureDatedTree(
  WidgetTester tester,
  ProviderContainer container,
  GlobalKey boundaryKey,
  Directory dir,
  File target,
  File composerTarget, {
  required bool isLarge,
}) async {
  final File file = File(p.join(dir.path, 'rodents.nwk'));
  if (_treeFile.isEmpty) {
    await file.writeAsString(_exampleTree);
  } else {
    await File(_treeFile).copy(file.path);
  }
  final NavigatorState navigator = tester.state<NavigatorState>(
    find.byType(Navigator).first,
  );
  unawaited(openFileView(navigator.context, file));
  await _settleUntil(tester, find.byType(TreeCanvas));
  final TreeViewStyle original = container.read(treeViewStyleProvider);
  final TreeViewController tree =
      tester.widget<TreeCanvas>(find.byType(TreeCanvas)).controller;

  final Map<String, FigureSilhouette> drawings =
      await _downloadSilhouettes(const ['Rattus']);
  const List<String> genera = [
    'Taeromys',
    'Bunomys',
    'Halmaheramys',
    'Sundamys',
    'Bullimus',
    'Rattus',
  ];
  for (final (int i, String genus) in genera.indexed) {
    final int? clade = _cladeOf(tree.source, genus);
    if (clade == null) continue;
    final Color color = ChartPalette.series[i];
    tree.select(clade, reveal: false);
    for (final TreeMarkStyle style in [
      TreeMarkStyle.branches,
      TreeMarkStyle.label,
    ]) {
      tree.markSelection(TreeMarkSpec(
        style: style,
        color: color.toARGB32(),
        label: style == TreeMarkStyle.label ? genus : '',
        reach: TreeBoxReach.names,
        radius: 0,
        align: TreeLabelAlign.center,
        alignTo: TreeMarkAlign.tree,
        textSize: isLarge ? 120 : 100,
        bold: true,
        italic: true,
        barWidth: 150,
        shade: true,
      ));
    }
    if (drawings[genus] case final FigureSilhouette drawing when isLarge) {
      tree.markSelection(_silhouette(
        drawing,
        TreeSilhouetteSide.after,
        color: color,
        size: 250,
        eachTip: false,
      ));
    }
  }
  final int? division = _cladeOf(
    tree.source,
    'Bunomys',
    others: const ['Taeromys', 'Paruromys', 'Lenomys', 'Eropeplus', 'Genuss'],
  );
  if (division != null) {
    tree
      ..select(division, reveal: false)
      ..markSelection(TreeMarkSpec(
        style: TreeMarkStyle.label,
        color: ChartPalette.series.last.toARGB32(),
        label: 'Sulawesi Bunomys Division',
        reach: TreeBoxReach.names,
        radius: 0,
        align: TreeLabelAlign.center,
        alignTo: TreeMarkAlign.tree,
        textSize: isLarge ? 120 : 100,
        bold: true,
        italic: false,
        barWidth: 150,
        shade: false,
        direction: TreeLabelDirection.vertical,
      ));
  }
  // Names without specimen numbers.
  for (int node = 0; node < 2 * _maxTreeTips; node++) {
    final TreeNodeInfo? info = tree.source.nodeInfo(node);
    if (info == null) break;
    if (!info.isLeaf) continue;
    final List<String> words =
        (info.label ?? '').replaceAll('_', ' ').split(' ');
    final String genus = words.first == 'Genuss' ? 'Gen.' : words.first;
    final String species = words[1] == 'spnov' ? 'sp. nov.' : words[1];
    tree.setTipName(node, '$genus $species');
  }
  tree.clearSelection();
  container.read(treeViewStyleProvider.notifier).update(
        original.copyWith(
          showSettings: false,
          showSelection: false,
          showBranchLabels: false,
          rowHeight: isLarge ? 16.5 : null,
          branchWidth: 2,
          barOpacity: 0.22,
          barThickness: 0.35,
          italicRule: TreeItalicRule.pattern,
          italicPattern: r'^[A-Z][a-z]{3,}( [a-z]{3,})?',
          supportPreset: () => TreeSupportPreset.posterior,
          showLegend: true,
          legendItems: const {TreeLegendItem.symbols},
          legendCorner: TreeLegendCorner.topLeft,
          legendBackground: TreeLegendBackground.none,
        ),
      );
  final TimescaleSettings timescale = container.read(timescaleSettingsProvider);
  await container.read(timescaleSettingsProvider.notifier).update(
        timescale.copyWith(
          ranks: const [TimescaleRank.epoch, TimescaleRank.age],
        ),
      );
  await _settle(tester);
  await _capture(tester, boundaryKey, target);

  // The same tree with its node ages and lineages through time.
  container.read(treeViewStyleProvider.notifier).update(
        container
            .read(treeViewStyleProvider)
            .copyWith(legendSize: TreeLegendSize.custom, legendFontSize: 9),
      );
  await _settle(tester);
  final BuildContext context = tester.element(find.byType(TreeCanvas));
  final WidgetRef ref = tester.allElements.whereType<WidgetRef>().first;
  final SeguiColors colors = SeguiColors.of(context);
  final FigureComposer composer = container.read(
    figureComposerProvider.notifier,
  )..newFigure();
  void add(String? json, String name) {
    if (json == null) return;
    final FigureSource source =
        FigureSource({...FigureSource.parse(json).json, 'name': name});
    composer.addSource(
      source,
      id: container.read(figureTrayProvider.notifier).add(source),
    );
  }

  final ({String? source, String? error}) drawn = await tree.figureSource(
    settings: await treeFigureSettingsOf(
      context,
      ref,
      controller: tree,
      fileName: null,
    ),
  );
  add(drawn.source, 'Dated tree');
  for (final (int i, (TreeOverviewKind kind, String title)) in const [
    (TreeOverviewKind.nodeAges, 'Node ages'),
    (TreeOverviewKind.lineages, 'Lineages through time'),
  ].indexed) {
    final chart = treeOverviewFigure(
      plot: await tree.source.overviewPlot(
        kind,
        treeOverviewFigureBins,
        tree.scale,
      ),
      kind: kind,
      scale: tree.scale,
      title: title,
      color: ChartPalette.series[i].toARGB32(),
      secondColor: ChartPalette.series[i + 1].toARGB32(),
    );
    if (chart == null) continue;
    final ({String? source, String? error}) result = await chartFigureSourceFor(
      reportPath: file.path,
      report: 'tree-overview',
      chart: chart,
      palette: container.read(chartPaletteProvider),
      colors: colors,
    );
    add(result.source, title);
  }
  composer
    ..setGrid(columns: 3, rows: 2)
    ..setLayout(container.read(figureComposerProvider).recipe.layout.copyWith(
          pageSize: FigurePageSize.custom,
          customWidthMm: 280,
          customHeightMm: 170,
          margins: const FigureMargins.all(8),
          panelLabels: FigurePanelLabels.upper,
        ))
    ..rename('Rodent phylogeny')
    ..select(0)
    ..updatePanel((panel) => panel.copyWith(colSpan: 2, rowSpan: 2))
    ..select(null);
  navigator.popUntil((route) => route.isFirst);
  await _settle(tester);
  unawaited(navigator.push(
    MaterialPageRoute<void>(builder: (_) => const FigureComposerPage()),
  ));
  // Previews draw in the background.
  for (int i = 0; i < 6; i++) {
    await _settle(tester);
  }
  await _capture(tester, boundaryKey, composerTarget);
  navigator.popUntil((route) => route.isFirst);
  container.read(treeViewStyleProvider.notifier).update(original);
  await _settle(tester);
}

/// Captures two trees side by side with their tips linked, then the clades
/// that conflict.
Future<void> _captureTanglegram(
  WidgetTester tester,
  ProviderContainer container,
  GlobalKey boundaryKey,
  Directory dir,
  File Function(String name) target, {
  required bool isLarge,
}) async {
  final Directory folder = Directory(p.join(dir.path, 'tanglegram'))
    ..createSync();
  final List<String> paths = [];
  for (final MapEntry(key: name, value: tree) in _tanglegramTrees.entries) {
    final File file = File(p.join(folder.path, name));
    await file.writeAsString(tree);
    paths.add(file.path);
  }
  // Listed under Open files in the compare sheet.
  await container.read(viewerFilesProvider.notifier).addPaths(paths);
  final NavigatorState navigator = tester.state<NavigatorState>(
    find.byType(Navigator).first,
  );
  unawaited(openFileView(navigator.context, File(paths.first)));
  await _settleUntil(tester, find.byType(TreeCanvas));
  final TreeViewStyle original = container.read(treeViewStyleProvider);
  // More room for the trees, without the overview.
  container.read(treeViewStyleProvider.notifier).update(
        original.copyWith(
          showSettings: false,
          tipSpaces: true,
          rowHeight: isLarge ? 44 : 40,
          // Short genus names, so species fit beside two trees on phones.
          tipFontSize: isLarge ? null : () => 10,
          tipFind: isLarge ? null : r'^([A-Z][a-z]{2})[a-z]*[_ ]',
          tipReplace: isLarge ? null : r'$1. ',
          tipRegex: !isLarge,
        ),
      );
  await _settle(tester);

  if (isLarge) {
    container.read(treeViewStyleProvider.notifier).update(
          container.read(treeViewStyleProvider).copyWith(showSettings: true),
        );
    await _settle(tester);
    await tester.tap(find.byTooltip('Compare with another tree'));
  } else {
    await tester.tap(find.byTooltip('View settings'));
    await _settle(tester);
    final Finder compare = find.text('Compare with another tree');
    await tester.ensureVisible(compare);
    await _settle(tester);
    await tester.tap(compare);
  }
  await _settle(tester);
  await tester.tap(find.text(p.basename(paths.last)).last);
  await _settle(tester);
  await tester.tap(find.widgetWithText(FilledButton, 'Compare'));
  await _settleUntil(tester, find.byType(TreeCompareToolbar));
  final TreeCompareController compare = tester
      .widget<TreeCompareToolbar>(find.byType(TreeCompareToolbar))
      .compare;
  for (int i = 0; i < 50 && compare.data == null; i++) {
    await _settle(tester);
  }
  expect(compare.error, isNull);
  container.read(treeViewStyleProvider.notifier).update(
        container.read(treeViewStyleProvider).copyWith(showSettings: false),
      );
  compare
    ..setLinkColorMode(TreeLinkColorMode.status)
    ..styleLinks(width: 2);
  await _settle(tester);
  await _capture(tester, boundaryKey, target('viewer-tanglegram'));
  compare.setView(TreeCompareView.conflicts);
  // One tree has room for longer names.
  container.read(treeViewStyleProvider.notifier).update(
        container.read(treeViewStyleProvider).copyWith(
              tipFontSize: () => original.tipFontSize,
              tipFind: original.tipFind,
              tipReplace: original.tipReplace,
              tipRegex: original.tipRegex,
            ),
      );
  await _settle(tester);
  await _capture(tester, boundaryKey, target('viewer-tanglegram-conflicts'));

  navigator.popUntil((route) => route.isFirst);
  container.read(treeViewStyleProvider.notifier).update(original);
  container.read(viewerFilesProvider.notifier).clear();
  await _settle(tester);
}

/// The largest clade whose tips all belong to [genus], or [others].
int? _cladeOf(
  TreeSource source,
  String genus, {
  List<String> others = const [],
}) {
  int? clade;
  int most = 1;
  for (int node = 0; node < 2 * _maxTreeTips; node++) {
    final TreeNodeInfo? info = source.nodeInfo(node);
    if (info == null) break;
    if (info.isLeaf) continue;
    final List<String> tips = source.cladeTips(node);
    if (tips.length > most &&
        tips.every((t) =>
            [genus, ...others].contains(t.split(RegExp('[_ ]')).first))) {
      clade = node;
      most = tips.length;
    }
  }
  return clade;
}

/// Drawings of [names] that may be used without credit, by name.
Future<Map<String, FigureSilhouette>> _downloadSilhouettes(
  List<String> names,
) async {
  final HttpDatabaseClient client =
      HttpDatabaseClient(isAllowed: isPhyloPicUrl);
  final PhyloPicService service = PhyloPicService(client);
  final Map<String, FigureSilhouette> drawings = {};
  for (final String name in names) {
    try {
      final PhyloPicResults results = await service.search(
        [name],
        license: PhyloPicLicense.noCredit,
      );
      if (results.images.isEmpty) continue;
      drawings[name] = await service.download(results.images.first);
    } on DatabaseException catch (e) {
      debugPrint('No silhouette of $name: ${e.message}');
    }
  }
  client.close();
  return drawings;
}

TreeMarkSpec _silhouette(
  FigureSilhouette drawing,
  TreeSilhouetteSide side, {
  required Color color,
  required int size,
  required bool eachTip,
}) =>
    TreeMarkSpec(
      style: TreeMarkStyle.silhouette,
      color: color.toARGB32(),
      label: '',
      reach: TreeBoxReach.names,
      radius: 0,
      align: TreeLabelAlign.center,
      alignTo: TreeMarkAlign.clade,
      textSize: 100,
      bold: false,
      italic: false,
      barWidth: 100,
      shade: false,
      silhouette: drawing,
      side: side,
      size: size,
      eachTip: eachTip,
      opacity: 100,
    );

/// Opens [report] in the file viewer and captures it to [target].
Future<void> _captureReport(
  WidgetTester tester,
  GlobalKey boundaryKey,
  File report,
  File target,
) async {
  final NavigatorState navigator = tester.state<NavigatorState>(
    find.byType(Navigator).first,
  );
  navigator.popUntil((route) => route.isFirst);
  await _settle(tester);
  // The route stays open until the capture, so the future is not awaited.
  openFileView(navigator.context, report);
  for (int i = 0; i < 50; i++) {
    await _settle(tester);
    if (find.text(p.basename(report.path)).evaluate().isNotEmpty &&
        find.byType(FileLoadingIndicator).evaluate().isEmpty) {
      break;
    }
  }
  await _settle(tester);
  if (_reportTab.isNotEmpty) {
    await tester.tap(find.text(_reportTab).first);
    await _settle(tester);
    await _settle(tester);
  }
  await _capture(tester, boundaryKey, target);
}

const Map<_Input, XTypeGroup> _typeGroups = {
  _Input.alignments: sequenceTypeGroup,
  _Input.sequences: sequenceTypeGroup,
  _Input.reads: genomicRawReadTypeGroup,
  _Input.contigs: genomicContigTypeGroup,
  _Input.maf: mafTypeGroup,
  _Input.trees: treeTypeGroup,
};

/// Pumps frames until [finder] finds something, with a cap.
Future<void> _settleUntil(WidgetTester tester, Finder finder) async {
  for (int i = 0; i < 50; i++) {
    await _settle(tester);
    if (finder.evaluate().isNotEmpty) return;
  }
}

/// Pumps frames until animations end, with a cap for looping animations.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  for (int i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  File file,
) async {
  await tester.runAsync(() async {
    final boundary = boundaryKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage(
      pixelRatio: double.tryParse(_scale) ?? tester.view.devicePixelRatio,
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

/// Files in [source] that match [group], sorted by name.
List<XFile> _listFiles(Directory source, XTypeGroup group) {
  final List<File> files = source
      .listSync()
      .whereType<File>()
      .where(
        (file) => group.extensions!.any(
          (ext) => p.basename(file.path).endsWith('.$ext'),
        ),
      )
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return [for (final File file in files) XFile(file.path)];
}

/// Copies the alignments in [source] into a folder of the same name in [dir],
/// sorted by name.
Future<List<XFile>> _copyAlignments(Directory source, Directory dir) async {
  final Directory folder = Directory(p.join(dir.path, p.basename(source.path)))
    ..createSync();
  final List<File> files = source
      .listSync()
      .whereType<File>()
      .where(
        (file) => sequenceTypeGroup.extensions!.contains(
          p.extension(file.path).replaceFirst('.', ''),
        ),
      )
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return [
    for (final File file in files)
      XFile(file.copySync(p.join(folder.path, p.basename(file.path))).path),
  ];
}

/// Writes small example inputs with realistic names for each input type.
Future<Map<_Input, List<XFile>>> _writeInputs(Directory dir) async {
  final Random random = Random(7);
  String dna(int length) =>
      List.generate(length, (_) => 'ACGT'[random.nextInt(4)]).join();
  final List<XFile> alignments = [];
  for (int i = 1; i <= 12; i++) {
    final int length = 400 + random.nextInt(600);
    final String base = dna(length);
    final StringBuffer matrix = StringBuffer();
    for (final String taxon in _taxa) {
      final List<String> sites = base.split('');
      for (int s = 0; s < sites.length; s++) {
        if (random.nextInt(12) == 0) sites[s] = 'ACGT-'[random.nextInt(5)];
      }
      matrix.writeln('$taxon ${sites.join()}');
    }
    final File file = File(p.join(dir.path, 'uce-$i.nex'));
    await file.writeAsString(
      '#NEXUS\nbegin data;\n'
      'dimensions ntax=${_taxa.length} nchar=$length;\n'
      'format datatype=dna missing=? gap=-;\nmatrix\n$matrix;\nend;\n',
    );
    alignments.add(XFile(file.path));
  }
  final List<XFile> reads = [];
  final List<XFile> contigs = [];
  for (final String taxon in _taxa.take(4)) {
    for (final String read in ['R1', 'R2']) {
      final File file = File(p.join(dir.path, '${taxon}_$read.fastq.gz'));
      final String record = '@$taxon\n${dna(150)}\n+\n${'I' * 150}\n';
      await file.writeAsBytes(gzip.encode(record.codeUnits));
      reads.add(XFile(file.path));
    }
    final File contig = File(p.join(dir.path, '${taxon}_contigs.fasta'));
    await contig.writeAsString('>${taxon}_1\n${dna(800)}\n');
    contigs.add(XFile(contig.path));
  }
  final List<XFile> maf = [];
  for (final String name in ['chr1', 'chr2']) {
    final File file = File(p.join(dir.path, '$name.maf'));
    final String a = dna(60);
    await file.writeAsString(
      '##maf version=1\n\na score=0\n'
      's hg38.$name 100 60 + 248956422 $a\n'
      's mm39.$name 200 60 + 195154279 $a\n\n',
    );
    maf.add(XFile(file.path));
  }
  final List<XFile> trees = [];
  for (final String name in ['uce-1', 'uce-2', 'uce-3']) {
    final File file = File(p.join(dir.path, '$name.nwk'));
    final String tips = [
      for (final String taxon in _taxa) '$taxon:0.0${random.nextInt(9) + 1}',
    ].join(',');
    await file.writeAsString('($tips);\n');
    trees.add(XFile(file.path));
  }
  return {
    _Input.alignments: alignments,
    _Input.sequences: alignments,
    _Input.reads: reads,
    _Input.contigs: contigs,
    _Input.maf: maf,
    _Input.trees: trees,
  };
}
