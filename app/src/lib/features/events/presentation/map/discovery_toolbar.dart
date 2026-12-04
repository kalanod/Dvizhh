import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/async_content.dart';
import '../discovery_options.dart';
import '../event_filters_sheet.dart';
import 'map_user_location.dart';

class DiscoveryToolbar extends ConsumerStatefulWidget {
  const DiscoveryToolbar({
    super.key,
    required this.dockingProgress,
    required this.panelExpanded,
    required this.onLocate,
    required this.onSearch,
    required this.onCollapsePanel,
  });

  final double dockingProgress;
  final bool panelExpanded;
  final ValueChanged<GeoPoint> onLocate;
  final VoidCallback onSearch;
  final VoidCallback onCollapsePanel;
  bool get docked => dockingProgress == 1;

  @override
  ConsumerState<DiscoveryToolbar> createState() => _DiscoveryToolbarState();
}

class _DiscoveryToolbarState extends ConsumerState<DiscoveryToolbar>
    with WidgetsBindingObserver {
  late final TextEditingController _search;
  final _focus = FocusNode();
  Timer? _debounce;
  bool _locating = false;
  bool _keyboardVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _search = TextEditingController(
      text: ref.read(discoveryOptionsProvider).query.text,
    );
  }

  @override
  void didUpdateWidget(covariant DiscoveryToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.docked && !widget.docked) _focus.unfocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboardVisible = View.of(context).viewInsets.bottom > 0;
  }

  @override
  void didChangeMetrics() {
    final wasVisible = _keyboardVisible;
    _keyboardVisible = View.of(context).viewInsets.bottom > 0;
    // Android may dismiss the keyboard without dispatching a route pop.
    if (wasVisible && !_keyboardVisible && widget.docked && _focus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // The panel has now been laid out with the restored viewport height.
        if (mounted && !_keyboardVisible && widget.docked && _focus.hasFocus) {
          _collapsePanel();
        }
      });
    }
  }

  void _collapsePanel() {
    _applySearch();
    _focus.unfocus();
    widget.onCollapsePanel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _focus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _debounce?.cancel();
    final composing = _search.value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    _debounce = Timer(const Duration(milliseconds: 350), _applySearch);
  }

  void _applySearch() {
    _debounce?.cancel();
    final query = ref.read(discoveryOptionsProvider).query;
    final text = _search.text.trim();
    if (text == query.text) return;
    ref.read(discoveryOptionsProvider.notifier).setQuery((
      text: text,
      tagId: query.tagId,
      dateFrom: query.dateFrom,
      dateTo: query.dateTo,
      availableOnly: query.availableOnly,
      freeOnly: query.freeOnly,
      sort: query.sort,
    ));
  }

  void _clearSearch() {
    _search.clear();
    _applySearch();
  }

  Future<void> _openFilters() async {
    _applySearch();
    _focus.unfocus();
    final initial = ref.read(discoveryOptionsProvider).query;
    final query = await showEventFiltersSheet(context, initial);
    if (mounted && query != null) {
      ref.read(discoveryOptionsProvider.notifier).setQuery(query);
    }
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final point = await ref.read(mapUserLocationProvider.notifier).locate();
      if (!mounted || point == null) return;
      widget.onLocate(point);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(discoveryOptionsProvider.select((state) => state.query.text), (
      previous,
      text,
    ) {
      if (_search.text.trim() == text) return;
      _debounce?.cancel();
      _search.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });

    final docking = widget.dockingProgress;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => PopScope<void>(
        canPop: !_focus.hasFocus && !widget.panelExpanded,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && (_focus.hasFocus || widget.panelExpanded)) {
            _collapsePanel();
          }
        },
        child: child!,
      ),
      child: Material(
        animationDuration: Duration.zero,
        elevation: 3 * (1 - docking),
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(26 * (1 - docking)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 4),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Поиск событий',
                onPressed: () {
                  _focus.requestFocus();
                  widget.onSearch();
                },
                color: theme.colorScheme.onSurfaceVariant,
                icon: const Icon(Icons.search),
              ),
              Expanded(
                child: TextField(
                  controller: _search,
                  focusNode: _focus,
                  readOnly: !widget.docked,
                  onTap: widget.onSearch,
                  textInputAction: TextInputAction.search,
                  onChanged: _scheduleSearch,
                  onSubmitted: (value) {
                    _applySearch();
                    _focus.unfocus();
                  },
                  decoration: const InputDecoration(
                    hintText: 'Название или описание',
                    filled: false,
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _search,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Очистить поиск',
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.close),
                      ),
              ),
              IconButton(
                tooltip: 'Фильтры',
                onPressed: _openFilters,
                icon: const Icon(Icons.tune),
              ),
              ClipRect(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1 - docking,
                  child: ExcludeSemantics(
                    excluding: widget.docked,
                    child: IconButton(
                      tooltip: 'Рядом со мной',
                      onPressed: _locating || widget.docked ? null : _locate,
                      icon: const Icon(Icons.my_location),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
