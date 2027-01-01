import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/styles/segui_icons.dart';

/// A step in the quick start guide. Every tool follows the same steps.
class QuickStartStep {
  const QuickStartStep({
    required this.title,
    required this.description,
    required this.icon,
  });

  final String title;
  final String description;
  final IconData icon;
}

const List<QuickStartStep> quickStartSteps = [
  QuickStartStep(
    title: 'Select a tool',
    description: 'Choose a tool on the home screen, or from Genomics, '
        'Alignments, Sequences, or Trees in the navigation.',
    icon: Icons.apps,
  ),
  QuickStartStep(
    title: 'Add input',
    description: 'Add files, a folder, an archive, or database records, '
        'then check the input format and data type.',
    icon: SeguiIcons.inputFolderOutlined,
  ),
  QuickStartStep(
    title: 'Set output',
    description: 'Choose a folder for the results, then adjust the output '
        'options. Most have defaults.',
    icon: SeguiIcons.outputFolderOutlined,
  ),
  QuickStartStep(
    title: 'Run',
    description: 'Press the button named for the task, such as Concatenate. '
        'Keep the screen open until it finishes.',
    icon: Icons.play_arrow_rounded,
  ),
  QuickStartStep(
    title: 'Review results',
    description: 'The workbench sums up the run and suggests next tools. '
        'New files are marked in the output list.',
    icon: Icons.task_alt_rounded,
  ),
];

/// Platforms with their own ways to add input files.
enum InputPlatform {
  desktop('On desktop'),
  android('On Android'),
  ios('On iPhone and iPad');

  const InputPlatform(this.label);

  final String label;

  static InputPlatform get current {
    if (Platform.isAndroid) {
      return InputPlatform.android;
    }
    if (Platform.isIOS) {
      return InputPlatform.ios;
    }
    return InputPlatform.desktop;
  }

  /// Phones and tablets copy picked files into the app first.
  bool get isMobile => this != InputPlatform.desktop;
}

/// A way to add input files, named after its picker button.
class InputGuideline {
  const InputGuideline({
    required this.title,
    required this.description,
    required this.icon,
  });

  final String title;
  final String description;
  final IconData icon;
}

const InputGuideline _archiveGuideline = InputGuideline(
  title: 'Open archive',
  description: 'Select one .zip or .tar.gz file. SEGUI extracts it and keeps '
      'the matching files. Not for raw reads: add .fastq.gz files as files '
      'or a folder.',
  icon: Icons.folder_zip_outlined,
);

const InputGuideline _databaseGuideline = InputGuideline(
  title: 'Search databases',
  description: 'Download records from GenBank or ENA. Not for tools that '
      'need aligned sequences.',
  icon: Icons.travel_explore_outlined,
);

/// Ways to add input files on [platform], most useful first.
List<InputGuideline> inputGuidelinesFor(InputPlatform platform) {
  return switch (platform) {
    InputPlatform.desktop => const [
        InputGuideline(
          title: 'Browse files',
          description: 'Select files, or drag them onto the input area.',
          icon: Icons.note_add_outlined,
        ),
        InputGuideline(
          title: 'Browse folder',
          description: 'Adds every matching file in a folder and its '
              'subfolders. You can drop folders too.',
          icon: Icons.create_new_folder_outlined,
        ),
        _archiveGuideline,
        _databaseGuideline,
      ],
    InputPlatform.android => const [
        InputGuideline(
          title: 'Browse files',
          description: 'For a few files. Android copies each one into SEGUI '
              'first.',
          icon: Icons.note_add_outlined,
        ),
        InputGuideline(
          title: 'Browse folder',
          description: 'For many files. SEGUI copies the matching files and '
              'counts them. Tap ✕ to stop.',
          icon: Icons.create_new_folder_outlined,
        ),
        InputGuideline(
          title: 'Open archive',
          description: 'For the largest datasets. Only one file is copied, '
              'then SEGUI extracts it. Not for raw reads: add .fastq.gz '
              'files as files or a folder.',
          icon: Icons.folder_zip_outlined,
        ),
        InputGuideline(
          title: 'Use shared files',
          description: 'Share files or an archive to SEGUI from another app, '
              'then select them in the tool.',
          icon: Icons.move_to_inbox_outlined,
        ),
        _databaseGuideline,
      ],
    InputPlatform.ios => const [
        InputGuideline(
          title: 'Browse files',
          description: 'For a few files. iOS copies each one into SEGUI '
              'first.',
          icon: Icons.note_add_outlined,
        ),
        InputGuideline(
          title: 'Browse folder',
          description: 'For many files. SEGUI opens the folder in place, '
              'without copying.',
          icon: Icons.create_new_folder_outlined,
        ),
        _archiveGuideline,
        InputGuideline(
          title: 'SEGUI folder',
          description: 'Copy data into On My iPhone › SEGUI › inputs in the '
              'Files app, then add it in the tool.',
          icon: Icons.snippet_folder_outlined,
        ),
        InputGuideline(
          title: 'Use shared files',
          description: 'Open or share files with SEGUI from another app, '
              'then select them in the tool.',
          icon: Icons.move_to_inbox_outlined,
        ),
        _databaseGuideline,
      ],
  };
}

/// Advice for large inputs on phones and tablets.
const String mobileInputTip = 'For more than about 500 files, use a folder '
    'or an archive instead of selecting files. Clearing the inputs deletes '
    'the copies SEGUI made.';

/// A part of a run report and how to read it.
class ReportGuideline {
  const ReportGuideline({
    required this.title,
    required this.description,
    required this.icon,
  });

  final String title;
  final String description;
  final IconData icon;
}

/// Where to find the report a run writes.
const String reportGuideIntro = 'Most tools save a report.json with their '
    'results. Tap View report on the workbench, or open the file from the '
    'output list.';

/// Parts of a report viewer, in tab order.
const List<ReportGuideline> reportGuidelines = [
  ReportGuideline(
    title: 'Overview',
    description: 'Totals for the whole dataset, such as loci, samples, or '
        'reads. Start here to check the run looks as expected.',
    icon: Icons.dashboard_outlined,
  ),
  ReportGuideline(
    title: 'Tables',
    description: 'One row per locus, sample, or file. Sort a column to '
        'find outliers. Cell colors run from low to high.',
    icon: Icons.table_rows_outlined,
  ),
  ReportGuideline(
    title: 'Charts',
    description: 'Show how values spread. A long tail or a separate peak '
        'marks items worth a closer look.',
    icon: Icons.bar_chart_rounded,
  ),
  ReportGuideline(
    title: 'Run details',
    description: 'Parameters, inputs, and outputs of the run. Check files '
        'tells you if any output changed or went missing since.',
    icon: Icons.verified_outlined,
  ),
  ReportGuideline(
    title: 'Reuse',
    description: 'Load into tool repeats the run with the same settings. '
        'Export methods drafts text for a methods section.',
    icon: Icons.replay_rounded,
  ),
];

/// Tools with a feature guide in [category], or every tool when null,
/// in home screen order.
List<HomeTool> featureGuidesFor(ToolCategory? category) {
  return [
    for (final tool in homeTools)
      if (category == null || tool.category == category) tool,
  ];
}
