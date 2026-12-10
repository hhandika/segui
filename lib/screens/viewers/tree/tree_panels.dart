/// Tree viewer panels, split by area.
library;

import 'package:intl/intl.dart' show NumberFormat;

export 'package:segui/screens/viewers/tree/tree_header.dart';
export 'package:segui/screens/viewers/tree/tree_toolbar.dart';
export 'package:segui/screens/viewers/tree/tree_sheets.dart';
export 'package:segui/screens/viewers/tree/tree_overview.dart';
export 'package:segui/screens/viewers/tree/tree_status.dart';
export 'package:segui/screens/viewers/tree/tree_style.dart';

/// Whole numbers with thousands separators, such as `12,345`.
final NumberFormat treeCountFormat = NumberFormat('#,###');
