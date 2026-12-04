import 'package:material_ui/material_ui.dart';

import '../../../design_system/floating_list_panel.dart';
import 'event_map.dart';
import 'map/discovery_toolbar.dart';

class DiscoveryScreen extends StatelessWidget {
  const DiscoveryScreen({super.key, required this.panel});

  final FloatingListPanelController panel;

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: EventMap(
      panel: panel,
      toolbarBuilder:
          (progress, panelExpanded, onLocate, onSearch, onCollapsePanel) =>
              DiscoveryToolbar(
                dockingProgress: progress,
                panelExpanded: panelExpanded,
                onLocate: onLocate,
                onSearch: onSearch,
                onCollapsePanel: onCollapsePanel,
              ),
    ),
  );
}
