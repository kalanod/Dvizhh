import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/app_segmented_control.dart';
import '../design_system/floating_list_panel.dart';
import '../design_system/tab_swipe.dart';

typedef TabDestination = ({IconData icon, String label});

class TabScaffold extends StatefulWidget {
  const TabScaffold({
    super.key,
    required this.shell,
    required this.discoveryPanel,
    required this.destinations,
  });

  final StatefulNavigationShell shell;
  final FloatingListPanelController discoveryPanel;
  final List<TabDestination> destinations;

  @override
  State<TabScaffold> createState() => _TabScaffoldState();
}

class _TabScaffoldState extends State<TabScaffold> {
  static const _exitWindow = Duration(seconds: 2);
  static const _menuSideInset = 12.0;
  Timer? _exitTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) {
      _cancelExitConfirmation();
    }
  }

  @override
  void dispose() {
    _cancelExitConfirmation();
    super.dispose();
  }

  void _cancelExitConfirmation() {
    _exitTimer?.cancel();
    _exitTimer = null;
  }

  void _confirmExit() {
    if (_exitTimer != null) {
      _cancelExitConfirmation();
      unawaited(SystemNavigator.pop());
      return;
    }

    _exitTimer = Timer(_exitWindow, () => _exitTimer = null);
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Нажмите ещё раз, чтобы выйти'),
          duration: _exitWindow,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _selectTab(int index) {
    _cancelExitConfirmation();
    widget.shell.goBranch(index);
  }

  void _stepTab(int step) {
    final index = widget.shell.currentIndex + step;
    if (index >= 0 && index < widget.destinations.length) _selectTab(index);
  }

  @override
  Widget build(BuildContext context) {
    final onDiscovery = widget.shell.currentIndex == 0;
    final options = {
      for (final (index, destination) in widget.destinations.indexed)
        index: destination.label,
    };
    final icons = {
      for (final (index, destination) in widget.destinations.indexed)
        index: Icon(destination.icon),
    };
    final confirmExit =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return PopScope<void>(
      canPop: !confirmExit,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && confirmExit) _confirmExit();
      },
      child: Scaffold(
        extendBody: true,
        // Each screen handles the keyboard insets for its own content.
        resizeToAvoidBottomInset: false,
        body: NotificationListener<NavigationNotification>(
          // The shell handles Android back even when a branch is at its root.
          onNotification: (_) => confirmExit,
          child: TabSwipeArea(onStep: _stepTab, child: widget.shell),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          left: !onDiscovery,
          right: !onDiscovery,
          minimum: onDiscovery
              ? const EdgeInsets.only(bottom: 8)
              : const EdgeInsets.fromLTRB(_menuSideInset, 4, _menuSideInset, 8),
          child: ListenableBuilder(
            listenable: widget.discoveryPanel.dockingChanges,
            builder: (context, _) {
              final safe = MediaQuery.paddingOf(context);
              final floating = 1 - widget.discoveryPanel.dockingProgress;
              return Padding(
                padding: onDiscovery
                    ? EdgeInsets.only(
                        left: math.max(_menuSideInset, safe.left) * floating,
                        right: math.max(_menuSideInset, safe.right) * floating,
                      )
                    : EdgeInsets.zero,
                child: AppSegmentedControl<int>(
                  trackBorderRadius: onDiscovery
                      ? BorderRadius.circular(28 * floating)
                      : null,
                  options: options,
                  icons: icons,
                  value: widget.shell.currentIndex,
                  onChanged: _selectTab,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
