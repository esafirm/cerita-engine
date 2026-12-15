import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';

/// The `lock_screen` custom step of Wrong Number (CE-11): a phone lock screen with a keypad. It finishes with the
/// code once `params.digits` keys are pressed. The code stays a string, so a leading zero is kept.
class LockScreen extends StatefulWidget {
  final CustomStep step;

  const LockScreen({super.key, required this.step});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _code = "";

  int get _digits => (widget.step.item.params["digits"] as num?)?.toInt() ?? 4;

  void _press(String digit) {
    if (_code.length >= _digits) return;
    setState(() => _code += digit);
    if (_code.length == _digits) widget.step.finish(_code);
  }

  void _delete() {
    if (_code.isEmpty) return;
    setState(() => _code = _code.substring(0, _code.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = widget.step.item.labels["title"];
    Widget key(String digit) => SizedBox.square(
          dimension: 64,
          child: TextButton(
            style: TextButton.styleFrom(shape: const CircleBorder(), backgroundColor: Colors.white12),
            onPressed: () => _press(digit),
            child: Text(digit, style: const TextStyle(fontSize: 24, color: Colors.white)),
          ),
        );

    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [scheme.primary.withValues(alpha: 0.85), Colors.black87],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock_outline, color: Colors.white70),
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TaggedText(title, style: const TextStyle(color: Colors.white, fontSize: 18)),
            ),
          // The dots say how many digits are in, for sight and for screen readers.
          Semantics(
            label: "${_code.length} of $_digits digits",
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _digits; i++)
                    Container(
                      width: 14,
                      height: 14,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < _code.length ? Colors.white : Colors.transparent,
                        border: Border.all(color: Colors.white70),
                      ),
                    ),
                ],
              ),
            ),
          ),
          for (final row in const [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final d in row) key(d)]),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              const SizedBox.square(dimension: 64),
              key("0"),
              SizedBox.square(
                dimension: 64,
                child: IconButton(
                  tooltip: "Delete",
                  onPressed: _code.isEmpty ? null : _delete,
                  icon: const Icon(Icons.backspace_outlined, color: Colors.white),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
