import 'package:cerita_flutter/cerita_flutter.dart';
import 'package:flutter/material.dart';

import 'cerita_theme.dart';

/// Modern anime visual novel look: flat dialogue box with a slanted name plate,
/// fade-through-black scene changes, sprites that rise into place and a chapter title card.
class AnimeVnSkin extends StorySkin {
  const AnimeVnSkin();

  @override
  Duration get sceneTransitionDuration => const Duration(milliseconds: 1100);

  @override
  Widget sceneTransition(SceneMode mode, Animation<double> animation, Widget child) {
    // Every switch dips to black: the outgoing scene runs the reverse animation, so it is gone by
    // the midpoint and the incoming one only appears in the second half. The two never overlap.
    final fadeThrough = animation.drive(
      const DirectionalCurveTween(
        curve: Interval(0.5, 1, curve: Curves.easeOutCubic),
        reverseCurve: Interval(0.5, 1, curve: Curves.easeInCubic),
      ),
    );
    return FadeTransition(
      opacity: fadeThrough,
      child: switch (mode) {
        // The phone rises into view.
        SceneMode.chat || SceneMode.mail || SceneMode.feed || SceneMode.notes => SlideTransition(
          position: Tween(begin: const Offset(0, 0.12), end: Offset.zero).animate(fadeThrough),
          child: child,
        ),
        // The call screen settles in.
        SceneMode.call => ScaleTransition(scale: Tween(begin: 1.12, end: 1.0).animate(fadeThrough), child: child),
        SceneMode.vn => child,
      },
    );
  }

  @override
  Duration get backgroundTransitionDuration => const Duration(milliseconds: 900);

  @override
  Widget backgroundTransition(Animation<double> animation, Widget child) {
    final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(scale: Tween(begin: 1.08, end: 1.0).animate(curved), child: child),
    );
  }

  @override
  Duration get spriteTransitionDuration => const Duration(milliseconds: 380);

  @override
  Widget spriteTransition(Animation<double> animation, Widget child) {
    final curved = animation.drive(
      DirectionalCurveTween(curve: Curves.easeOutBack, reverseCurve: Curves.easeIn.flipped),
    );
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }

  @override
  Duration get chapterCardDuration => const Duration(milliseconds: 2600);

  @override
  Widget? chapterCard(BuildContext context, Conversation conversation) =>
      _ChapterCard(chapter: conversation.chapter!, title: conversation.title);

  @override
  Widget dialogueFrame(BuildContext context, DialogueFrame frame) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 124),
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 26),
          decoration: BoxDecoration(
            color: CeritaColors.night.withAlpha(235),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withAlpha(46), width: 1.4),
          ),
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 17, height: 1.55, fontWeight: FontWeight.w500, color: CeritaColors.moon),
            child: frame.body,
          ),
        ),
        Positioned(
          left: 18,
          top: -17,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: const Offset(-0.15, 0), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            child: frame.speaker == null
                ? const SizedBox.shrink()
                : _NamePlate(key: ValueKey(frame.speaker), name: frame.speaker!),
          ),
        ),
        Positioned(
          right: 18,
          bottom: 8,
          child: AnimatedOpacity(
            opacity: frame.done ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: _NextIndicator(active: frame.done),
          ),
        ),
      ],
    );
  }

  @override
  Widget choiceButton(BuildContext context, Choice choice, int index, VoidCallback? onTap, {required bool dark}) {
    return _StaggeredEntrance(
      index: index,
      child: _ChoiceButton(
        choice: choice,
        onTap: onTap,
        marker: choice.memoryMarker && !choice.locked ? memoryMarker(context, choice, dark: dark) : null,
      ),
    );
  }

  /// A HUD pill shrinks to fit rather than run off a narrow screen, with large text or long translations.
  static Widget _fit(Widget pill) => FittedBox(fit: BoxFit.scaleDown, child: pill);

  @override
  Widget vnHud(BuildContext context, VnHud hud) {
    final strings = StoryLanguage.of(context).strings;
    // The HUD's short tags sit in pills that can't wrap, so their text grows to 1.3x at most. The story text and
    // choices follow the full system size.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                children: [
                  // A long chapter name is cut short rather than pushing the buttons off screen.
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: hud.label == null ? null : _HudLabel(hud.label!),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // The chapter name keeps at least a quarter of the width.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
                    child: _fit(
                      _Glass(
                        radius: 999,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _HudButton(strings.log.toUpperCase(), onTap: hud.onBacklog),
                            _HudButton(strings.auto.toUpperCase(), active: hud.autoMode, onTap: hud.onAuto),
                            _HudButton(strings.skip.toUpperCase(), active: hud.skipMode, onTap: hud.onSkip),
                            _HudButton(strings.menu.toUpperCase(), onTap: hud.onMenu),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _fit(
                _Glass(
                  radius: 999,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _HudButton(strings.back.toUpperCase(), onTap: hud.onBack),
                      _HudButton(strings.quickSaveShort.toUpperCase(), onTap: hud.onQuickSave),
                      _HudButton(strings.quickLoadShort.toUpperCase(), onTap: hud.onQuickLoad),
                      _HudButton(strings.hide.toUpperCase(), onTap: hud.onHide),
                      if (hud.onCaseBoard case final onCaseBoard?)
                        _HudButton(
                          [strings.caseBoardShort.toUpperCase(), if (hud.newClues > 0) "${hud.newClues}"].join(" "),
                          active: hud.newClues > 0,
                          onTap: onCaseBoard,
                        ),
                    ],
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

class _NamePlate extends StatelessWidget {
  final String name;

  const _NamePlate({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    // Slanted tab: skew the plate, counter-skew the label so the text stays upright.
    return Transform(
      transform: Matrix4.skewX(-0.22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
        decoration: BoxDecoration(color: CeritaColors.blossom, borderRadius: BorderRadius.circular(6)),
        child: Transform(
          transform: Matrix4.skewX(0.22),
          child: Text(
            name,
            style: const TextStyle(
              color: CeritaColors.night,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
              fontSize: 15,
            ),
          ),
        ),
      ),
    );
  }
}

/// Bobbing chevron shown once the line is fully typed.
class _NextIndicator extends StatefulWidget {
  final bool active;

  const _NextIndicator({required this.active});

  @override
  State<_NextIndicator> createState() => _NextIndicatorState();
}

class _NextIndicatorState extends State<_NextIndicator> with SingleTickerProviderStateMixin {
  AnimationController? _bob;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(_NextIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    if (widget.active && !_reduced) {
      final bob = _bob ??= AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
      if (!bob.isAnimating) bob.repeat(reverse: true);
    } else {
      _bob?.stop();
    }
  }

  @override
  void dispose() {
    _bob?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.keyboard_arrow_down_rounded, color: CeritaColors.blossom, size: 22);
    final bob = _bob;
    if (!widget.active || bob == null || _reduced) return icon;
    return SlideTransition(
      position: bob
          .drive(CurveTween(curve: Curves.easeInOut))
          .drive(Tween(begin: Offset.zero, end: const Offset(0, 0.25))),
      child: icon,
    );
  }
}

/// Slides and fades in, each [index] a beat after the previous one.
class _StaggeredEntrance extends StatelessWidget {
  static const _step = 90;
  static const _length = 320;

  final int index;
  final Widget child;

  const _StaggeredEntrance({required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final delay = index * _step;
    final total = delay + _length;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(28 * (1 - value), 0), child: child),
      ),
      child: child,
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  final Choice choice;
  final VoidCallback? onTap;

  /// The skin's memory marker, null when the choice has none.
  final Widget? marker;

  const _ChoiceButton({required this.choice, required this.onTap, this.marker});

  @override
  Widget build(BuildContext context) {
    final locked = choice.locked;
    final foreground = locked ? CeritaColors.moon.withAlpha(110) : CeritaColors.moon;
    return Material(
      color: CeritaColors.night.withAlpha(locked ? 170 : 225),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: locked ? Colors.white12 : CeritaColors.blossom, width: 1.4),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        splashColor: CeritaColors.blossom.withAlpha(70),
        highlightColor: CeritaColors.lavender.withAlpha(40),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (locked) ...[Icon(Icons.lock_outline, size: 16, color: foreground), const SizedBox(width: 8)],
              if (marker case final marker?) ...[marker, const SizedBox(width: 8)],
              // Picked in an earlier playthrough.
              if (choice.chosen && !locked) ...[
                Icon(Icons.check_rounded, size: 16, color: foreground.withAlpha(150)),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: TaggedText(
                  choice.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: foreground, fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Glass extends StatelessWidget {
  final double radius;
  final Widget child;

  const _Glass({required this.radius, required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: CeritaColors.night.withAlpha(200),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withAlpha(36)),
        ),
        child: child,
      ),
    );
  }
}

class _HudLabel extends StatelessWidget {
  final String label;

  const _HudLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 999,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 4,
              height: 14,
              decoration: BoxDecoration(color: CeritaColors.blossom, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: CeritaColors.moon,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HudButton extends StatelessWidget {
  final String label;
  final bool active;

  /// Null shows the button disabled.
  final VoidCallback? onTap;

  const _HudButton(this.label, {this.active = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // Its own node, so a disabled one reads as a disabled button rather than as text beside the chapter name.
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            style: TextStyle(
              color: active ? CeritaColors.blossom : CeritaColors.moon.withAlpha(onTap == null ? 80 : 200),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}

class _ChapterCard extends StatelessWidget {
  final String chapter;
  final String? title;

  const _ChapterCard({required this.chapter, this.title});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xF20E0F1F),
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1200),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 160 * value, height: 1.5, color: CeritaColors.blossom),
              const SizedBox(height: 18),
              Text(
                chapter.toUpperCase(),
                style: TextStyle(
                  color: CeritaColors.moon,
                  fontSize: 30,
                  fontWeight: FontWeight.w300,
                  letterSpacing: 4 + 8 * (1 - value),
                ),
              ),
              if (title != null) ...[
                const SizedBox(height: 10),
                Opacity(
                  opacity: value,
                  child: Text(
                    title!,
                    style: const TextStyle(
                      color: CeritaColors.lavender,
                      fontSize: 15,
                      fontStyle: FontStyle.italic,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Container(width: 160 * value, height: 1.5, color: CeritaColors.blossom),
            ],
          ),
        ),
      ),
    );
  }
}
