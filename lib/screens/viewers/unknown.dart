import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as path;
import 'package:segui/screens/shared/buttons.dart';
import 'package:segui/screens/shared/color_vision.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/io/io.dart';
import 'package:segui/services/io/metadata.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/screens/viewers/viewer_actions.dart';

class UnknownFileView extends StatelessWidget {
  const UnknownFileView({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(path.basename(file.path)),
        backgroundColor: getSEGULBackgroundColor(context),
        actions: [
          ViewerActions(file: file),
        ],
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: ColorVisionFilter(
          child: SafeArea(
        child: Center(
          child: Padding(
              padding: const EdgeInsets.all(SeguiSpacing.xl),
              child: OutlinedPanel(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(SeguiSpacing.xl),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          PrimaryFileIcon(file: file),
                          const SizedBox(width: SeguiSpacing.md),
                          FileIOSubtitle(file: file),
                        ],
                      ),
                    ),
                    const TopDivider(),
                    Expanded(
                      child: UnknownFileViewBody(file: file),
                    ),
                  ],
                ),
              )),
        ),
      )),
    );
  }
}

class UnknownFileViewBody extends StatelessWidget {
  const UnknownFileViewBody({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
        future: FileMetadata(file: file).metadata,
        builder: (context, snapshot) {
          if (snapshot.hasData) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const FileErrorIcon(),
                const Text(
                  'Unsupported file format.',
                ),
                // Open external viewer
                const SizedBox(height: SeguiSpacing.md),
                ExternalAppLauncher(file: file, fromPopUp: false)
              ],
            );
          } else {
            return const SizedBox();
          }
        });
  }
}

class UnknownViewIcon extends StatelessWidget {
  const UnknownViewIcon({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/images/unknown.svg',
      width: SeguiControlSize.illustration,
      height: SeguiControlSize.illustration,
      colorFilter: ColorFilter.mode(
        Theme.of(context).colorScheme.primary,
        BlendMode.srcIn,
      ),
    );
  }
}
