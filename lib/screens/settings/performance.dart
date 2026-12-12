import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/settings/settings_layout.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/services/providers/settings.dart';
import 'package:segui/src/rust/api/compute.dart';
import 'package:segui/styles/decoration.dart';
import 'package:segui/styles/design_tokens.dart';

class PerformanceSettings extends StatelessWidget {
  const PerformanceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Performance'),
        backgroundColor: getSEGULBackgroundColor(context),
      ),
      backgroundColor: getSEGULBackgroundColor(context),
      body: const SafeArea(child: PerformanceSettingsView()),
    );
  }
}

/// Performance settings: whether tasks may run on the GPU.
class PerformanceSettingsView extends ConsumerWidget {
  const PerformanceSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ComputeDeviceSetting mode = ref.watch(computeDeviceProvider);
    final ThemeData theme = Theme.of(context);
    final bool isPhone = isPhoneScreen(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: SeguiContentWidth.form),
        child: ListView(
          padding: EdgeInsets.all(
            isPhone ? SeguiPageMargin.compact : SeguiPageMargin.regular,
          ),
          children: [
            if (!isPhone) ...[
              const SettingsPageHeader(
                title: 'Performance',
                detail: 'Hardware used to run tasks.',
              ),
              const SizedBox(height: SeguiSpacing.xl),
            ],
            FormCard(
              children: [
                Text('Compute device', style: theme.textTheme.titleSmall),
                FieldWithHelper(
                  helper: mode.description,
                  child: SegmentedButton<ComputeDeviceSetting>(
                    showSelectedIcon: false,
                    segments: [
                      for (final option in ComputeDeviceSetting.values)
                        ButtonSegment<ComputeDeviceSetting>(
                          value: option,
                          label: Text(option.label),
                        ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (selection) {
                      ref
                          .read(computeDeviceProvider.notifier)
                          .set(selection.first);
                    },
                  ),
                ),
                const _GpuStatusRow(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the GPU found on this machine.
class _GpuStatusRow extends ConsumerWidget {
  const _GpuStatusRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<ComputeStatus?> status = ref.watch(computeStatusProvider);
    final ThemeData theme = Theme.of(context);
    final String text = switch (status) {
      AsyncData(value: final ComputeStatus? s) => _label(s),
      AsyncError() => 'GPU: Unknown',
      _ => 'GPU: Checking…',
    };
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  String _label(ComputeStatus? status) {
    if (status == null) {
      return 'GPU: Unknown';
    }
    if (!status.gpuSupported) {
      return 'GPU: Not supported on this device';
    }
    final String? name = status.gpuName;
    if (!status.gpuAvailable || name == null) {
      return 'GPU: None found';
    }
    final String? backend = status.gpuBackend;
    return backend == null ? 'GPU: $name' : 'GPU: $name ($backend)';
  }
}
