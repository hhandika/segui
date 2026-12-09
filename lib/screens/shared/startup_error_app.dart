import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:segui/styles/themes.dart';

/// Fallback app shown when the native SEGUL library fails to load at startup.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({
    super.key,
    required this.error,
    this.stackTrace,
  });

  final Object error;
  final StackTrace? stackTrace;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SEGUI',
      debugShowCheckedModeBanner: false,
      theme: SeguiTheme.lightTheme(),
      darkTheme: SeguiTheme.darkTheme(),
      themeMode: ThemeMode.system,
      home: _StartupErrorPage(error: error, stackTrace: stackTrace),
    );
  }
}

class _StartupErrorPage extends StatefulWidget {
  const _StartupErrorPage({
    required this.error,
    this.stackTrace,
  });

  final Object error;
  final StackTrace? stackTrace;

  @override
  State<_StartupErrorPage> createState() => _StartupErrorPageState();
}

class _StartupErrorPageState extends State<_StartupErrorPage> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String details = _detailsText;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(SeguiSpacing.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: SeguiContentWidth.form,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: SeguiControlSize.iconLarge,
                    color: colors.error,
                  ),
                  const SizedBox(height: SeguiSpacing.lg),
                  Text(
                    'Unable to start SEGUI',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: SeguiSpacing.md),
                  Text(
                    'The native SEGUL engine could not be loaded. Reinstall '
                    'SEGUI or report this error with the details below.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: SeguiSpacing.xl),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(SeguiSpacing.lg),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(SeguiRadius.md),
                    ),
                    child: SelectableText(
                      details,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  const SizedBox(height: SeguiSpacing.xl),
                  FilledButton.icon(
                    onPressed: _copyDetails,
                    icon: Icon(_copied ? Icons.check : Icons.copy),
                    label: Text(_copied ? 'Copied' : 'Copy details'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _detailsText {
    final StackTrace? trace = widget.stackTrace;
    if (trace == null || trace.toString().trim().isEmpty) {
      return '${widget.error}';
    }
    return '${widget.error}\n\n$trace';
  }

  Future<void> _copyDetails() async {
    await Clipboard.setData(ClipboardData(text: _detailsText));
    if (!mounted) return;
    setState(() => _copied = true);
  }
}
