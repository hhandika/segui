import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/settings/settings_layout.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/viewers/tree/tree_timescale.dart';
import 'package:segui/services/providers/timescale.dart';
import 'package:segui/services/viewers/timescale.dart';
import 'package:segui/src/rust/api/timescale.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

class TimescaleSettingsScreen extends StatelessWidget {
  const TimescaleSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Geologic timescale'),
        backgroundColor: getSEGULBackgroundColor(context),
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: const SafeArea(child: TimescaleSettingsView()),
    );
  }
}

/// Chart version and citation, with updates and file checks.
class TimescaleSettingsView extends ConsumerStatefulWidget {
  const TimescaleSettingsView({super.key});

  @override
  ConsumerState<TimescaleSettingsView> createState() =>
      _TimescaleSettingsViewState();
}

class _TimescaleSettingsViewState extends ConsumerState<TimescaleSettingsView> {
  static const TimescaleServices _services = TimescaleServices();

  bool _isBusy = false;
  String? _status;
  bool _isError = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<TimescaleChart> chart = ref.watch(timescaleChartProvider);
    final TimescaleInfo? info = chart.value?.info();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(SeguiSpacing.xxl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: SeguiContentWidth.form),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsPageHeader(
                title: 'Geologic timescale',
                detail: 'Chart used for bands under dated trees.',
              ),
              const SizedBox(height: SeguiSpacing.xl),
              FormCard(
                children: [
                  if (info != null)
                    TimescaleCitationCard(info: info)
                  else if (chart.hasError)
                    Text(
                      'Failed loading the chart: ${chart.error}',
                      style: TextStyle(color: theme.colorScheme.error),
                    )
                  else
                    const LinearProgressIndicator(),
                  if (info != null)
                    Wrap(
                      spacing: SeguiSpacing.md,
                      runSpacing: SeguiSpacing.sm,
                      children: [
                        CopyTimescaleCitationButton(citation: info.citation),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: SeguiSpacing.xl),
              FormCard(
                children: [
                  Text('Updates', style: theme.textTheme.titleMedium),
                  Wrap(
                    spacing: SeguiSpacing.md,
                    runSpacing: SeguiSpacing.sm,
                    children: [
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.sync_rounded),
                        label: const Text('Check for updates'),
                        onPressed: _isBusy ? null : _update,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.rule_rounded),
                        label: const Text('Check a file'),
                        onPressed: _isBusy ? null : _validate,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.file_open_outlined),
                        label: const Text('Use a file'),
                        onPressed: _isBusy ? null : _import,
                      ),
                      if (info?.origin == TimescaleOrigin.downloaded)
                        TextButton.icon(
                          icon: const Icon(Icons.restore_rounded),
                          label: const Text('Use bundled chart'),
                          onPressed: _isBusy ? null : _restore,
                        ),
                    ],
                  ),
                  if (_isBusy) const LinearProgressIndicator(),
                  if (_status case final String status)
                    SelectableText(
                      status,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _isError
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _update() => _run(() async {
        final TimescaleUpdate result = await _services.update();
        await ref.read(timescaleChartProvider.notifier).reload();
        return result.isUpdated
            ? 'Updated to ${result.release}.'
            : 'Up to date (${result.release}).';
      });

  Future<void> _validate() => _run(() async {
        final String? path = await _services.pickFile();
        if (path == null) return null;
        final String? problems = _services.validate(path);
        if (problems != null) throw Exception(problems);
        return 'Valid chart file.';
      });

  Future<void> _import() => _run(() async {
        final String? path = await _services.pickFile();
        if (path == null) return null;
        final TimescaleInfo info = await _services.import(path);
        await ref.read(timescaleChartProvider.notifier).reload();
        final TimescaleChart? chart = ref.read(timescaleChartProvider).value;
        return chart?.info().origin == TimescaleOrigin.downloaded
            ? 'Using ${info.release}.'
            : 'The bundled chart is the same or newer, so it stays in use.';
      });

  Future<void> _restore() => _run(() async {
        await _services.restoreBundled();
        await ref.read(timescaleChartProvider.notifier).reload();
        return 'Using the bundled chart.';
      });

  // Runs [task], showing its note or error.
  Future<void> _run(Future<String?> Function() task) async {
    setState(() {
      _isBusy = true;
      _status = null;
    });
    String? status;
    bool isError = false;
    try {
      status = await task();
    } catch (e) {
      status = e.toString().replaceFirst('Exception: ', '');
      isError = true;
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _status = status;
      _isError = isError;
    });
  }
}
