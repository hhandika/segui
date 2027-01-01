/// Picks a silhouette from PhyloPic, from those already used, or from a file,
/// in a dialog on larger screens and a bottom sheet on phones.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:segui/screens/shared/common.dart';
import 'package:segui/screens/shared/forms.dart';
import 'package:segui/screens/shared/phylopic/silhouette_file_sheet.dart';
import 'package:segui/screens/shared/phylopic/silhouette_image.dart';
import 'package:segui/services/databases/client.dart';
import 'package:segui/services/databases/types.dart';
import 'package:segui/services/phylopic/phylopic.dart';
import 'package:segui/services/phylopic/silhouette_file.dart';
import 'package:segui/services/providers/phylopic.dart';
import 'package:segui/src/rust/api/silhouette.dart';
import 'package:segui/styles/design_tokens.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens [PhyloPicSheet] searching for [names], most specific first, and
/// returns the silhouette picked, or null when closed. [used] silhouettes
/// can be picked again under [usedLabel].
Future<FigureSilhouette?> showPhyloPicSheet(
  BuildContext context, {
  List<String> names = const [],
  List<FigureSilhouette> used = const [],
  String usedLabel = 'On this tree',
}) =>
    showResponsiveSheet<FigureSilhouette>(
      context: context,
      builder: (context) =>
          PhyloPicSheet(names: names, used: used, usedLabel: usedLabel),
    );

/// A search field, filters, and the silhouettes found. Pops the
/// [FigureSilhouette] picked.
class PhyloPicSheet extends ConsumerStatefulWidget {
  const PhyloPicSheet({
    super.key,
    this.names = const [],
    this.used = const [],
    this.usedLabel = 'On this tree',
  });

  /// Names searched when opened, most specific first.
  final List<String> names;

  /// Silhouettes to pick again, which needs no connection.
  final List<FigureSilhouette> used;
  final String usedLabel;

  @override
  ConsumerState<PhyloPicSheet> createState() => _PhyloPicSheetState();
}

class _PhyloPicSheetState extends ConsumerState<PhyloPicSheet> {
  static const Duration _suggestDelay = Duration(milliseconds: 300);
  static const int _suggestionsShown = 6;

  late final TextEditingController _query =
      TextEditingController(text: widget.names.firstOrNull ?? '');
  late List<String> _names = widget.names;
  PhyloPicLicense _license = PhyloPicLicense.any;
  List<String> _suggestions = const [];
  Timer? _suggestTimer;
  CancelToken _suggesting = CancelToken();
  CancelToken _searching = CancelToken();

  PhyloPicResults? _results;
  List<PhyloPicImage> _images = const [];
  PhyloPicImage? _picked;

  /// Picked again; null while a search result is picked.
  FigureSilhouette? _reused;

  /// Each drawing once.
  late final List<FigureSilhouette> _used = {
    for (final FigureSilhouette silhouette in widget.used)
      silhouette.svg: silhouette,
  }.values.toList();
  String? _error;
  bool _isBusy = false;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    if (_names.isNotEmpty) unawaited(_search());
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _suggesting.cancel();
    _searching.cancel();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PhyloPicImage? picked = _picked;
    final FigureSilhouette? reused = _reused;
    return SheetContent(
      title: 'Silhouettes',
      actions: [
        OutlinedButton(
          key: const ValueKey('silhouette-open'),
          onPressed: _isDownloading ? null : () => unawaited(_openFile()),
          child: const Text('Open SVG…'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('phylopic-use'),
          onPressed: _isDownloading
              ? null
              : reused != null
                  ? () => Navigator.of(context).pop(reused)
                  : picked != null
                      ? () => unawaited(_use(picked))
                      : null,
          child: Text(_isDownloading ? 'Adding…' : 'Use silhouette'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SeguiSpacing.lg,
        children: [
          // Room for the floating label, which scrolling would cut off.
          const SizedBox.shrink(),
          if (_used.isNotEmpty)
            SheetSection(
              label: widget.usedLabel,
              child: Wrap(
                spacing: SeguiSpacing.md,
                runSpacing: SeguiSpacing.md,
                children: [
                  for (final (int i, FigureSilhouette silhouette)
                      in _used.indexed)
                    SilhouetteTile(
                      key: ValueKey('silhouette-used-$i'),
                      name: silhouette.name,
                      license: silhouette.licenseUrl,
                      isPicked: identical(silhouette, reused),
                      onTap: () => setState(() {
                        _reused = silhouette;
                        _picked = null;
                      }),
                      child: SilhouetteImage(
                        silhouette: silhouette,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                ],
              ),
            ),
          FormFieldTheme(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: SeguiFormLayout.fieldGap,
              children: [
                TextField(
                  key: const ValueKey('phylopic-query'),
                  controller: _query,
                  autofocus: widget.names.isEmpty && _used.isEmpty,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search PhyloPic',
                    hintText: 'e.g. Rattus norvegicus',
                    suffixIcon: IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.search),
                      onPressed: () => _submit(_query.text),
                    ),
                  ),
                  onChanged: _onTyped,
                  onSubmitted: _submit,
                ),
                if (_suggestions.isNotEmpty)
                  Wrap(
                    spacing: SeguiSpacing.xs,
                    runSpacing: SeguiSpacing.xs,
                    children: [
                      for (final String name in _suggestions)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(name),
                          onPressed: () {
                            _query.text = name;
                            _submit(name);
                          },
                        ),
                    ],
                  ),
                DropdownButtonFormField<PhyloPicLicense>(
                  key: const ValueKey('phylopic-license'),
                  initialValue: _license,
                  decoration: const InputDecoration(labelText: 'License'),
                  items: [
                    for (final PhyloPicLicense license
                        in PhyloPicLicense.values)
                      DropdownMenuItem(
                        value: license,
                        child: Text(license.label),
                      ),
                  ],
                  onChanged: (license) {
                    if (license == null || license == _license) return;
                    setState(() => _license = license);
                    if (_names.isNotEmpty) unawaited(_search());
                  },
                ),
              ],
            ),
          ),
          if (_error case final String error)
            _PhyloPicNotice(
              text: error,
              onRetry: _names.isEmpty || _results != null
                  ? null
                  : () => unawaited(_search()),
            )
          else if (_results case final PhyloPicResults results)
            _PhyloPicNotice(
              text: _images.isEmpty
                  ? 'No silhouettes found.'
                  : 'Silhouettes of ${results.name}',
            ),
          if (_images.isNotEmpty)
            Wrap(
              spacing: SeguiSpacing.md,
              runSpacing: SeguiSpacing.md,
              children: [
                for (final PhyloPicImage image in _images)
                  PhyloPicTile(
                    key: ValueKey('phylopic-${image.id}'),
                    image: image,
                    isPicked: image.id == picked?.id,
                    onTap: () => setState(() {
                      _picked = image;
                      _reused = null;
                    }),
                  ),
              ],
            ),
          if (_isBusy) const LinearProgressIndicator(),
          if (!_isBusy && (_results?.hasMore ?? false))
            Center(
              child: OutlinedButton(
                key: const ValueKey('phylopic-more'),
                onPressed: () => unawaited(_loadMore()),
                child: const Text('Load more'),
              ),
            ),
          if (picked != null)
            SilhouetteCredit.image(picked)
          else if (reused != null)
            SilhouetteCredit.of(reused),
        ],
      ),
    );
  }

  void _onTyped(String text) {
    _suggestTimer?.cancel();
    _suggesting.cancel();
    _suggestTimer = Timer(_suggestDelay, () => unawaited(_suggest(text)));
  }

  Future<void> _suggest(String text) async {
    final CancelToken cancel = _suggesting = CancelToken();
    try {
      final List<String> names =
          await ref.read(phyloPicProvider).suggest(text, cancel: cancel);
      if (!mounted || cancel.isCancelled) return;
      setState(
        () => _suggestions = names.take(_suggestionsShown).toList(),
      );
    } on DatabaseCancelled {
      // Typed on.
    } on DatabaseException {
      // Searching reports the problem.
    }
  }

  void _submit(String text) {
    final String name = text.trim();
    if (name.isEmpty) return;
    _suggestTimer?.cancel();
    _suggesting.cancel();
    setState(() => _suggestions = const []);
    _names = [name];
    unawaited(_search());
  }

  Future<void> _search() => _load(
        (service, cancel) =>
            service.search(_names, license: _license, cancel: cancel),
        isNew: true,
      );

  Future<void> _loadMore() async {
    final PhyloPicResults? results = _results;
    if (results == null) return;
    await _load((service, cancel) => service.more(results, cancel: cancel));
  }

  Future<void> _load(
    Future<PhyloPicResults> Function(PhyloPicService, CancelToken) request, {
    bool isNew = false,
  }) async {
    _searching.cancel();
    final CancelToken cancel = _searching = CancelToken();
    setState(() {
      _isBusy = true;
      _error = null;
      if (isNew) {
        _results = null;
        _images = const [];
        _picked = null;
      }
    });
    try {
      final PhyloPicResults results =
          await request(ref.read(phyloPicProvider), cancel);
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _results = results;
        _images = [..._images, ...results.images];
        _isBusy = false;
      });
    } on DatabaseCancelled {
      // A newer search took over.
    } on DatabaseException catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _error = e.message;
        _isBusy = false;
      });
    }
  }

  Future<void> _openFile() async {
    String? error;
    try {
      final String? path = await ref.read(silhouettePathProvider)();
      if (path == null) return;
      final FigureSilhouette drawing = await readSilhouetteFile(path);
      // Refuses drawings that figures cannot hold.
      ref.read(silhouetteToolsProvider).ratio(drawing);
      if (!mounted) return;
      final FigureSilhouette? silhouette =
          await showSilhouetteFileSheet(context, drawing);
      if (silhouette != null && mounted) {
        Navigator.of(context).pop(silhouette);
      }
      return;
    } on FormatException catch (e) {
      error = e.message;
    } on Object {
      error = 'This file cannot be used as a silhouette.';
    }
    if (mounted) setState(() => _error = error);
  }

  Future<void> _use(PhyloPicImage image) async {
    setState(() {
      _isDownloading = true;
      _error = null;
    });
    String? error;
    try {
      final FigureSilhouette silhouette =
          await ref.read(phyloPicProvider).download(image, cancel: _searching);
      // Refuses drawings that figures cannot hold.
      ref.read(silhouetteToolsProvider).ratio(silhouette);
      if (mounted) Navigator.of(context).pop(silhouette);
      return;
    } on DatabaseCancelled {
      // Closed or searched again.
    } on DatabaseException catch (e) {
      error = e.message;
    } on Object {
      error = 'This silhouette cannot be used. Select another one.';
    }
    if (!mounted) return;
    setState(() {
      _isDownloading = false;
      _error = error;
    });
  }
}

/// A muted line about the results, with a way to try again.
class _PhyloPicNotice extends StatelessWidget {
  const _PhyloPicNotice({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

/// A silhouette in the results, with its taxon and license.
class PhyloPicTile extends StatelessWidget {
  const PhyloPicTile({
    super.key,
    required this.image,
    required this.isPicked,
    required this.onTap,
  });

  final PhyloPicImage image;
  final bool isPicked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SilhouetteTile(
        name: image.name,
        license: image.licenseUrl,
        isPicked: isPicked,
        onTap: onTap,
        child: PhyloPicThumbnail(url: image.thumbnailUrl),
      );
}

/// A silhouette to pick, drawn by [child], with its name and license.
class SilhouetteTile extends ConsumerWidget {
  const SilhouetteTile({
    super.key,
    required this.name,
    required this.license,
    required this.isPicked,
    required this.onTap,
    required this.child,
  });

  final String name;

  /// Link to the license or its name.
  final String? license;
  final bool isPicked;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String? license = this.license;
    return Semantics(
      selected: isPicked,
      button: true,
      child: SizedBox(
        width: SeguiContentWidth.silhouetteTile,
        child: Material(
          color:
              isPicked ? colors.secondaryContainer : colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SeguiRadius.sm),
            side: BorderSide(
              color: isPicked ? colors.primary : colors.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(SeguiSpacing.sm),
              child: Column(
                spacing: SeguiSpacing.xs,
                children: [
                  SizedBox(
                    height: SeguiControlSize.silhouettePreview,
                    child: child,
                  ),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    license == null
                        ? 'Unknown license'
                        : ref.read(silhouetteToolsProvider).license(license),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The black PNG of a silhouette, tinted to show on dark themes.
class PhyloPicThumbnail extends StatelessWidget {
  const PhyloPicThumbnail({super.key, required this.url});

  final Uri? url;

  @override
  Widget build(BuildContext context) {
    final Color color = Theme.of(context).colorScheme.onSurface;
    final Icon missing = Icon(Icons.image_not_supported_outlined, color: color);
    if (url == null) return missing;
    return Image.network(
      '$url',
      color: color,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => missing,
    );
  }
}

/// Who made a silhouette and its license, with links to both.
class SilhouetteCredit extends ConsumerWidget {
  const SilhouetteCredit({
    super.key,
    required this.name,
    this.creator,
    this.licenseUrl,
    this.pageUrl,
  });

  /// Credit of [silhouette].
  SilhouetteCredit.of(FigureSilhouette silhouette, {super.key})
      : name = silhouette.name,
        creator = silhouette.attribution ?? silhouette.contributor,
        licenseUrl = silhouette.licenseUrl,
        pageUrl = silhouette.sourceUrl;

  /// Credit of a PhyloPic [image].
  SilhouetteCredit.image(PhyloPicImage image, {super.key})
      : name = image.name,
        creator = image.creator,
        licenseUrl = image.licenseUrl,
        pageUrl = image.pageUrl;

  final String name;
  final String? creator;
  final String? licenseUrl;
  final String? pageUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          creator == null ? name : '$name by $creator',
          style: theme.textTheme.bodyMedium,
        ),
        Wrap(
          spacing: SeguiSpacing.xs,
          children: [
            if (_link(licenseUrl) case final Uri url)
              TextButton(
                onPressed: () => unawaited(_open(url)),
                child: Text(ref.read(silhouetteToolsProvider).license('$url')),
              )
            else if (licenseUrl case final String license)
              Text(license, style: theme.textTheme.bodySmall),
            if (_link(pageUrl) case final Uri url)
              TextButton(
                onPressed: () => unawaited(_open(url)),
                child: const Text('Source'),
              ),
          ],
        ),
      ],
    );
  }

  // Recipes come from other people, so only web pages open.
  static Uri? _link(String? address) {
    final Uri? url = address == null ? null : Uri.tryParse(address);
    return url != null && (url.isScheme('https') || url.isScheme('http'))
        ? url
        : null;
  }

  Future<void> _open(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);
}
