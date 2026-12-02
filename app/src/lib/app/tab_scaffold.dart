import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class TabScaffold extends StatelessWidget {
  const TabScaffold({
    super.key,
    required this.shell,
    required this.destinations,
  });
  final StatefulNavigationShell shell;
  final List<NavigationDestination> destinations;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (index) => shell.goBranch(index),
      destinations: destinations,
    ),
  );
}
