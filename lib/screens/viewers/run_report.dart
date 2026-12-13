import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/viewers/report/layout.dart';
import 'package:segui/screens/viewers/report/run_details.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';
import 'package:segui/services/utils.dart';

/// Run details of a unified `report.json` on their own page, for reports
/// without charts.
class RunReportView extends StatelessWidget {
  const RunReportView({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    final bool isPhone = isPhoneScreen(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [ViewerActions(file: file, guideUrl: runReportGuideUrl)],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
          child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SeguiContentWidth.wide),
            child: ListView(
              padding: EdgeInsets.all(
                isPhone ? SeguiPageMargin.compact : SeguiPageMargin.regular,
              ),
              children: [RunDetailsPanel(file: file)],
            ),
          ),
        ),
      )),
    );
  }
}

/// The Run tab of a report viewer: how the run was made and whether its
/// files still match.
class RunReportTab extends ReportTab {
  RunReportTab({required File file})
      : super(
          label: 'Run',
          sections: [
            ReportSection(
              title: 'Run details',
              description: 'How this report was made, and whether its files '
                  'still match.',
              child: RunDetailsPanel(file: file),
            ),
          ],
        );
}
