import 'package:material_ui/material_ui.dart';

import 'async_content.dart';

class ActionButton extends StatefulWidget {
  const ActionButton({super.key, required this.label, required this.action});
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
  Widget build(BuildContext context) => FilledButton(
    onPressed: _busy || widget.action == null ? null : _run,
    child: Text(_busy ? 'Выполняется…' : widget.label),
  );
}
