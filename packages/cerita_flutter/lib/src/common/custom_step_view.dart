import 'package:cerita_core/cerita_core.dart';
import 'package:flutter/material.dart';

import '../story_controller.dart';
import '../story_setup.dart';
import 'tagged_text.dart';

/// Builds the widget of a custom step the app registered in [StorySetup.customSteps] (presentation modes §10).
typedef CustomStepBuilder = Widget Function(BuildContext context, CustomStep step);

/// What a custom step's widget gets: the step, where it shows, and how to finish it.
class CustomStep {
  /// The step in the player's language: its `name`, `text`, `labels`, `params`, `variable`, `outcomes` and
  /// `samples`.
  final CustomItemType item;

  /// The scene mode it shows in.
  final SceneMode mode;

  /// True while the story is held: a sheet covers it, or the call is on hold. A widget with a clock stops it.
  final bool paused;

  /// The story's setup, for its assets: `setup.config` builds asset paths, `setup.assets` finds per-locale files.
  final StorySetup setup;

  /// Finishes the step with its result: a string, number or boolean, or `null` for a step without a `variable`.
  /// Only the first finish counts.
  final void Function([Object? result]) finish;

  const CustomStep({
    required this.item,
    required this.mode,
    required this.paused,
    required this.setup,
    required this.finish,
  });
}

/// The custom step on screen: the widget registered for [item], or a notice that none is (presentation modes §10.4).
/// With [showText], the step's `text` goes above it.
class CustomStepView extends StatefulWidget {
  final StoryController controller;
  final StorySetup setup;
  final CustomItemType item;
  final bool showText;

  /// Colors the text for a dark backdrop, like the VN stage's.
  final bool dark;

  const CustomStepView({
    super.key,
    required this.controller,
    required this.setup,
    required this.item,
    this.showText = true,
    this.dark = false,
  });

  @override
  State<CustomStepView> createState() => _CustomStepViewState();
}

class _CustomStepViewState extends State<CustomStepView> {
  int? _reported;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final item = widget.item;
    final serial = controller.customSerial;
    final builder = widget.setup.customSteps[item.name];
    final Widget body;
    if (builder == null) {
      final message = "Custom step '${item.name}' isn't registered";
      if (_reported != serial) {
        _reported = serial;
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: StateError(message),
            library: "cerita_flutter",
            context: ErrorDescription("Register it in StorySetup.customSteps"),
          ),
        );
      }
      body = Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(message, textAlign: TextAlign.center),
        ),
      );
    } else {
      final step = CustomStep(
        item: item,
        mode: controller.scene.mode,
        paused: controller.storyHeld || controller.onHold,
        setup: widget.setup,
        // A widget left over from an earlier showing, a load or a rollback can't finish this one.
        finish: ([result]) {
          if (controller.customSerial == serial) controller.finishCustom(item, result);
        },
      );
      body = KeyedSubtree(
        key: ValueKey(serial),
        child: Builder(builder: (context) => builder(context, step)),
      );
    }
    final text = item.text;
    if (!widget.showText || text.isEmpty) return body;
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(color: widget.dark ? Colors.white : null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TaggedText(text, style: style, textAlign: TextAlign.center),
        ),
        Flexible(child: body),
      ],
    );
  }
}
