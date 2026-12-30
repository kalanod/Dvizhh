import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_text_field.dart';
import '../domain/event_editor.dart';

class EventAddressField extends StatefulWidget {
  const EventAddressField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.locating,
    required this.suggest,
    required this.onSelected,
    required this.onLocate,
    required this.onChanged,
    required this.validator,
    this.helperText,
    this.inputFeedback,
  });

  final TextEditingController controller;
  final bool enabled, locating;
  final Future<List<PlaceSuggestion>> Function(String) suggest;
  final ValueChanged<PlaceSuggestion> onSelected;
  final VoidCallback onLocate;
  final ValueChanged<String> onChanged;
  final FormFieldValidator<String> validator;
  final String? helperText, inputFeedback;

  @override
  State<EventAddressField> createState() => _EventAddressFieldState();
}

class _EventAddressFieldState extends State<EventAddressField> {
  final _focus = FocusNode();
  final _overlay = OverlayPortalController();
  Timer? _pause;
  int _revision = 0;
  List<PlaceSuggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void dispose() {
    _pause?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (!_focus.hasFocus) _clearSuggestions();
  }

  void _clearSuggestions() {
    _pause?.cancel();
    _revision++;
    _suggestions = const [];
    if (_overlay.isShowing) _overlay.hide();
  }

  void _textChanged(String value) {
    _clearSuggestions();
    widget.onChanged(value);
    final text = value.trim();
    if (text.length < 3) return;
    final revision = _revision;
    _pause = Timer(const Duration(milliseconds: 350), () async {
      List<PlaceSuggestion> results;
      try {
        results = await widget.suggest(text);
      } on Exception {
        return; // The field can still be filled in manually.
      }
      if (!mounted ||
          revision != _revision ||
          !_focus.hasFocus ||
          !widget.enabled ||
          widget.controller.text.trim() != text ||
          results.isEmpty) {
        return;
      }
      _suggestions = results;
      _overlay.show();
    });
  }

  void _choose(PlaceSuggestion place) {
    _clearSuggestions();
    _focus.unfocus();
    widget.onSelected(place);
  }

  Widget _buildSuggestions(BuildContext context, OverlayChildLayoutInfo info) {
    final field = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final padding = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final top = padding.top;
    final bottom = info.overlaySize.height - math.max(keyboard, padding.bottom);
    if (field.bottom <= top || field.top >= bottom) {
      return const SizedBox.shrink();
    }

    const gap = 6.0;
    final above = field.top - top - gap;
    final below = bottom - field.bottom - gap;
    final opensAbove = above > below;
    final room = opensAbove ? above : below;
    if (room < 48) return const SizedBox.shrink();

    return Positioned(
      left: field.left,
      width: field.width,
      top: opensAbove ? null : field.bottom + gap,
      bottom: opensAbove ? info.overlaySize.height - field.top + gap : null,
      child: TextFieldTapRegion(
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          elevation: 5,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.min(room, 280)),
            child: ListView.builder(
              primary: false,
              padding: const EdgeInsets.symmetric(vertical: 4),
              shrinkWrap: true,
              itemCount: _suggestions.length,
              itemBuilder: (_, index) {
                final place = _suggestions[index];
                return ListTile(
                  title: Text(
                    place.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: place.subtitle.isEmpty
                      ? null
                      : Text(
                          place.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  onTap: () => _choose(place),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _overlay,
    overlayChildBuilder: _buildSuggestions,
    child: AppTextField(
      controller: widget.controller,
      focusNode: _focus,
      label: 'Адрес или заведение',
      enabled: widget.enabled,
      keyboardType: TextInputType.streetAddress,
      helperText: widget.helperText,
      inputFeedback: widget.inputFeedback,
      onChanged: _textChanged,
      validator: widget.validator,
      suffixIcon: widget.locating
          ? const Center(
              widthFactor: 1,
              heightFactor: 1,
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : IconButton(
              tooltip: 'Моё местоположение',
              icon: const Icon(Icons.my_location_rounded),
              onPressed: widget.enabled
                  ? () {
                      _clearSuggestions();
                      _focus.unfocus();
                      widget.onLocate();
                    }
                  : null,
            ),
    ),
  );
}
