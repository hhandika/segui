import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:segui/src/rust/api/tree_view.dart';

/// Names of the formats trees are saved in.
const Map<TreeSaveFormat, String> treeSaveFormatNames = {
  TreeSaveFormat.newick: 'Newick',
  TreeSaveFormat.extendedNewick: 'Extended Newick',
  TreeSaveFormat.nexus: 'NEXUS',
  TreeSaveFormat.phyloXml: 'PhyloXML',
  TreeSaveFormat.neXml: 'NeXML',
};

/// File extensions a tree in [format] may have, without the dot; the first
/// is the usual one. Matches the check in Rust before saving.
const Map<TreeSaveFormat, List<String>> treeSaveExtensions = {
  TreeSaveFormat.newick: [
    'nwk',
    'newick',
    'tre',
    'tree',
    'treefile',
    'contree',
    'trees',
  ],
  TreeSaveFormat.extendedNewick: ['enwk', 'nwk', 'newick', 'tre', 'tree'],
  TreeSaveFormat.nexus: ['nex', 'nexus', 'nxs', 'trees', 'tre'],
  TreeSaveFormat.phyloXml: ['phyloxml', 'xml'],
  TreeSaveFormat.neXml: ['nexml', 'xml'],
};

/// Where and how to save the open tree.
typedef TreeSaveRequest = ({
  String path,
  TreeSaveFormat format,
  bool allTrees,
  bool isOverwrite,
});

/// Whether the extension of [path], past any `.gz`, fits [format].
bool treeSaveExtensionFits(String path, TreeSaveFormat format) {
  String name = p.basename(path).toLowerCase();
  if (p.extension(name) == '.gz') name = p.withoutExtension(name);
  final String ext = p.extension(name).replaceFirst('.', '');
  return treeSaveExtensions[format]!.contains(ext);
}

/// [path] with an extension that fits [format], adding the usual one when
/// it does not.
String treeSavePath(String path, TreeSaveFormat format) =>
    treeSaveExtensionFits(path, format)
        ? path
        : '$path.${treeSaveExtensions[format]!.first}';

/// A file name for a copy of [source] in [format], such as `tree.nex`.
String treeSaveFileName(String source, TreeSaveFormat format) {
  String stem = p.basename(source);
  if (p.extension(stem).toLowerCase() == '.gz') stem = p.withoutExtension(stem);
  return '${p.withoutExtension(stem)}.${treeSaveExtensions[format]!.first}';
}

/// Asks where to save a tree in [format], starting from [suggestedName] in
/// [directory]. Returns the path with a fitting extension, or null.
Future<String?> pickTreeSaveLocation({
  required String suggestedName,
  required TreeSaveFormat format,
  String? directory,
}) async {
  final FileSaveLocation? location = await getSaveLocation(
    suggestedName: suggestedName,
    initialDirectory: directory,
    acceptedTypeGroups: [
      XTypeGroup(
        label: treeSaveFormatNames[format],
        extensions: treeSaveExtensions[format],
      ),
    ],
  );
  if (location == null) return null;
  return treeSavePath(location.path, format);
}
