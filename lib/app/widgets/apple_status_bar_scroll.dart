import 'package:flutter/material.dart';

/// Scrolls [controller] to the top when iOS sends a status-bar tap.
///
/// iPhone and iPad deliver that tap through the status bar channel. Android
/// does not, and this widget ignores the callback on every other platform.
/// A list that is offstage, such as a hidden tab, does not move.
class AppleStatusBarScroll extends StatefulWidget {
  const AppleStatusBarScroll({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  @override
  State<AppleStatusBarScroll> createState() => _AppleStatusBarScrollState();
}

class _AppleStatusBarScrollState extends State<AppleStatusBarScroll>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void handleStatusBarTap() {
    if (Theme.of(context).platform != TargetPlatform.iOS) return;
    if (!_isOnTop(context)) return;
    if (!TickerMode.of(context)) return;
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final position = controller.position;
    if (position.pixels <= position.minScrollExtent) return;
    controller.animateTo(
      position.minScrollExtent,
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCirc,
    );
  }

  /// Whether nothing covers this page, in its own tab or above all tabs.
  static bool _isOnTop(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null) return true;
    final navigator = route.navigator;
    return route.isCurrent &&
        (navigator == null || _isOnTop(navigator.context));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
