/// A button that leaves nested screens, such as a viewer opened from the
/// composer, straight back to the home screen.
library;

import 'package:material_ui/material_ui.dart';

/// Goes back to the home screen in one step. Hidden on the home screen.
class HomeButton extends StatelessWidget {
  const HomeButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.of(context)?.isFirst ?? true) {
      return const SizedBox.shrink();
    }
    return IconButton(
      key: const ValueKey('home-button'),
      tooltip: 'Home',
      icon: const Icon(Icons.home_outlined),
      onPressed: () => goHome(Navigator.of(context)),
    );
  }
}

/// Closes screens from the top down to the home screen. A screen that asks
/// before closing, such as one with unsaved edits, asks as the back button
/// would, and the closing stops there so nothing is lost.
void goHome(NavigatorState navigator) {
  while (true) {
    final Route<dynamic>? top = _topRoute(navigator);
    if (top == null || top.isFirst) return;
    if (top.popDisposition == RoutePopDisposition.doNotPop) {
      navigator.maybePop();
      return;
    }
    navigator.pop();
  }
}

// The route on top, read without closing it.
Route<dynamic>? _topRoute(NavigatorState navigator) {
  Route<dynamic>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}
