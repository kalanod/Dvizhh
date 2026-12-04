import 'package:material_ui/material_ui.dart';

import 'async_content.dart';

class ActionButton extends StatefulWidget {
  const ActionButton({super.key, required this.label, required this.action})
    : icon = null;

  const ActionButton.icon({
    super.key,
    required this.label,
    required IconData this.icon,
    required this.action,
  });

  final IconData? icon;
  final String label;
  final Future<void> Function()? action;

  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.action!();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || widget.action == null ? null : _run;
    if (widget.icon case final icon?) {
      return IconButton.filledTonal(
        tooltip: widget.label,
        onPressed: onPressed,
        icon: _busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon),
      );
    }
    return FilledButton(
      onPressed: onPressed,
      child: Text(_busy ? 'Выполняется…' : widget.label),
    );
  }
}
