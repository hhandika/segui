import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:segui/services/home_features.dart';
import 'package:segui/services/providers/io.dart';
import 'package:segui/services/providers/recent_reports.dart';
import 'package:segui/services/providers/rerun.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/services/tasks/history.dart';

final runHistoryServicesProvider =
    Provider<RunHistoryServices>((ref) => const RunHistoryServices());

final runHistoryProvider =
    NotifierProvider<RunHistorySetting, bool>(RunHistorySetting.new);

/// Remembers whether completed runs are recorded.
class RunHistorySetting extends Notifier<bool> {
  static const String prefsKey = 'runHistory';

  @override
  bool build() => ref.watch(settingProvider).getBool(prefsKey) ?? true;

  Future<void> setEnabled(bool value) async {
    await ref.read(settingProvider).setBool(prefsKey, value);
    await ref.read(runHistoryServicesProvider).configure(isEnabled: value);
    state = value;
  }

  /// Clears past runs and the reports opened before, and returns how many
  /// runs there were.
  Future<int> clear() async {
    final int count = await ref.read(runHistoryServicesProvider).clear();
    ref.read(openedReportsProvider.notifier).clear();
    ref.invalidate(runEstimateProvider);
    ref.invalidate(pastRunsProvider);
    return count;
  }
}

/// Completed runs, newest first. Read again each time a page lists them, and
/// invalidated after a run.
final pastRunsProvider = FutureProvider.autoDispose<List<PastRun>>(
  (ref) => ref.watch(runHistoryServicesProvider).list(
        toolTitle: (kind) => toolForTaskKind(kind)?.title,
      ),
);

/// Time the current tool is likely to take on its input files, or null when
/// it is unknown.
final runEstimateProvider = FutureProvider.autoDispose<RunEstimate?>(
  (ref) async {
    try {
      final HomeTool? tool = ref.watch(currentToolProvider);
      final files = ref.watch(fileInputProvider).value ?? const [];
      final bool isEnabled = ref.watch(runHistoryProvider);
      // Checksums take time, and new outputs mean a run was just recorded.
      ref.watch(checksumModeProvider);
      ref.watch(fileOutputProvider);
      final String? kind = tool == null ? null : taskKindForTool(tool);
      if (kind == null || files.isEmpty || !isEnabled) {
        return null;
      }
      return await ref.read(runHistoryServicesProvider).estimate(
        taskKind: kind,
        files: [for (final input in files) input.file.path],
      );
    } catch (_) {
      // An estimate is optional, such as in tests without saved settings.
      return null;
    }
  },
);
