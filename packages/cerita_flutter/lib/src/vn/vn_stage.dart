import 'package:cerita_core/cerita_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../clues/case_board.dart';
import '../common/backlog_sheet.dart';
import '../common/choice_list.dart';
import '../common/custom_step_view.dart';
import '../common/hold_to_peek.dart';
import '../common/input_prompt.dart';
import '../common/media_widgets.dart';
import '../common/tagged_text.dart';
import '../common/tap_to_continue.dart';
import '../l10n/story_language.dart';
import '../skin/story_skin.dart';
import '../story_controller.dart';
import '../story_setup.dart';
import 'dialogue_box.dart';
import 'nvl_page.dart';
import 'poi.dart';

/// Visual Novel stage: background, sprite slots, held CGs, dialogue box or NVL page, CG overlays,
/// choice / input overlays and quick controls (backlog, auto, skip, menu, back, quick save / load, hide).
/// A mouse wheel scroll up rolls back. On a keyboard, Space / Enter advance, Escape opens the menu, Page Up / Arrow Up
/// roll back and H hides the UI, see [_VnStageState._onKey].
class VnStage extends StatefulWidget {
  final StoryController controller;
  final StorySetup setup;
  final VoidCallback onMenu;

  const VnStage({super.key, required this.controller, required this.setup, required this.onMenu});

  @override
  State<VnStage> createState() => _VnStageState();
}

class _VnStageState extends State<VnStage> {
  final _dialogueKey = GlobalKey<DialogueBoxState>();
  final _nvlKey = GlobalKey<TypewriterTextState>();

  /// The item whose line is fully shown. Choices and the input prompt wait for it, so they
  /// don't cover a question that is still being asked.
  ItemType? _typedItem;

  /// The dialogue box, overlays and controls are hidden to look at the stage.
  bool _hidden = false;

  /// [_hidden] by holding the stage, not by the hide button.
  bool _peeking = false;

  /// Takes the keys, see [_onKey].
  final _focus = FocusNode(debugLabel: "VnStage");

  StoryController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    // Not autofocus: on a scene change the outgoing stage still holds the focus while this one is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true) && !_typing) _focus.requestFocus();
    });
  }

  LoaderConfig get config => widget.setup.config;

  void _onTap() {
    if (_hidden) {
      _setHidden(false);
      return;
    }
    if (_dialogueKey.currentState?.complete() ?? false) return;
    if (_nvlKey.currentState?.complete() ?? false) return;
    controller.advance();
  }

  /// The line of [item] is fully shown: choices can appear, auto mode can count, and `{nw}` lines move on.
  void _lineTyped(ItemType? item, String text) {
    if (!identical(_typedItem, item)) setState(() => _typedItem = item);
    controller.lineTyped();
    if (TextMarkup.parse(text).noWait && !controller.rolledBack && !controller.skipMode) controller.advance();
  }

  void _setHidden(bool hidden) {
    setState(() => _hidden = hidden);
    controller.setUiHidden(hidden);
  }

  /// Hides the UI while the stage is held. A release brings it back, unless the hide button had hidden it.
  void _peek(bool held) {
    // A custom step's widget takes long presses of its own, so holding doesn't hide it.
    if (held && controller.phase == StoryPhase.custom) return;
    if (held == _hidden || (!held && !_peeking)) return;
    _peeking = held;
    _setHidden(held);
  }

  @override
  void dispose() {
    // A scene change can take the stage away while the UI is hidden.
    if (_hidden) controller.setUiHidden(false);
    _focus.dispose();
    super.dispose();
  }

  /// Desktop keys. They reach the stage only while it has focus: a dialog, a sheet or another route takes focus
  /// away, and a text field keeps the keys it types. Over choices and the input prompt only Escape and H work.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (!(ModalRoute.of(context)?.isCurrent ?? true) || _typing) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;
    final asking = const {StoryPhase.choice, StoryPhase.input, StoryPhase.custom}.contains(controller.phase);
    if (key == LogicalKeyboardKey.escape) {
      if (!repeat) _hidden ? _setHidden(false) : widget.onMenu();
    } else if (key == LogicalKeyboardKey.keyH) {
      if (!repeat) _setHidden(!_hidden);
    } else if (_advanceKeys.contains(key) && (_hidden || !asking)) {
      _onTap();
    } else if ((key == LogicalKeyboardKey.pageUp || key == LogicalKeyboardKey.arrowUp) && !_hidden) {
      controller.rollback();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static final _advanceKeys = {LogicalKeyboardKey.space, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter};

  /// Whether a text field has focus, like the input prompt's.
  bool get _typing {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText || focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && event.scrollDelta.dy < 0 && !_hidden) controller.rollback();
  }

  List<PoiActor> _actors() => [
    for (final MapEntry(key: position, value: info) in controller.stage.sprites.entries)
      if (controller.profileById(info.id) case final profile?)
        if (profile.getSprite(info) case final sprite?)
          PoiActor.of(
            profile,
            sprite: config.sprite(sprite),
            position: position,
            frames: profile.framesOf(sprite)?.map(config.sprite),
            motion: switch (profile.motionOf(sprite)) {
              final motion? => config.sprite(motion),
              null => null,
            },
          ),
  ];

  /// Whose mouth moves (CE-13, presentation modes §2.1): the character whose voice is playing. A line that won't be
  /// heard, with no voice or with it turned off, moves its speaker's mouth while it types out instead.
  String? _talking(String? voiced, ItemType? item) {
    if (voiced != null) return voiced;
    if (item is! TextItemType || identical(_typedItem, item)) return null;
    final speaker = item.getProfileInfo()?.id;
    final settings = controller.settings.value;
    final heard = item.voice != null && settings.voiceVolume * (settings.voiceVolumes[speaker] ?? 1) > 0;
    return heard ? null : speaker;
  }

  @override
  Widget build(BuildContext context) {
    final item = controller.current;
    final scene = controller.scene;
    final stage = controller.stage;

    final (String? text, bool italic) = switch (item) {
      TextItemType(:final text) => (text, false),
      NarrationItemType(:final text) => (text, true),
      ChoiceItemType(:final text) => (text, false),
      InputItemType(:final text) => (text, false),
      WaitItemType(:final notificationText) => (notificationText, true),
      _ => (null, false),
    };

    final asked = text == null || item is MediaItemType || identical(_typedItem, item);
    // Rolled-back lines and their stage show at once, like skipped ones.
    final instant = controller.skipMode || controller.rolledBack;
    final nvl = stage.textbox == TextboxStyle.nvl;
    final msPerChar = controller.settings.value.textMsPerChar;
    final autoResume = controller.autoMode ? Duration(milliseconds: controller.settings.value.autoDelayMs) : null;
    final picking = controller.phase == StoryPhase.choice && item is EvidenceItemType && asked;
    final custom = controller.phase == StoryPhase.custom && item is CustomItemType ? item : null;

    // Top-anchored, so the bottom inset is not its concern. Above the picker it would leave a gap.
    // Clue notifications show under it, not over its buttons.
    // Its own semantics node, so its chapter name and disabled buttons aren't read as part of the stage.
    final hud = ClueNotifications.below(
      child: Semantics(
        container: true,
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: true,
          child: StorySkin.of(context).vnHud(
            context,
            VnHud(
              label: () {
                final parts = [
                  ?controller.conversation?.chapter,
                  // The same clock as chat headers and story timestamps: "9:40 PM", "21.40".
                  if (scene.time case final time?) StoryLanguage.of(context).strings.sceneTime(time),
                ];
                return parts.isEmpty ? null : parts.join(" · ");
              }(),
              autoMode: controller.autoMode,
              skipMode: controller.skipMode,
              onBacklog: () => BacklogSheet.show(context, controller),
              onAuto: controller.toggleAuto,
              onSkip: controller.toggleSkip,
              onMenu: widget.onMenu,
              onBack: controller.canRollback ? controller.rollback : null,
              onQuickSave: controller.replay ? null : controller.quickSave,
              onQuickLoad: controller.replay ? null : controller.quickLoad,
              onHide: () => _setHidden(true),
              onCaseBoard: controller.hasClues && item is! EvidenceItemType
                  ? () => CaseBoardScreen.open(context, controller)
                  : null,
              newClues: controller.newClues.length,
            ),
          ),
        ),
      ),
    );

    final view = Listener(
      onPointerSignal: _onPointerSignal,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _onTap,
        // Holding anywhere but a button hides the UI to look at the stage, until the finger lifts.
        child: HoldToPeek(
          onPeek: _peek,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Rebuilt on its own while a voice starts and stops, so the mouth follows it (CE-13).
              ValueListenableBuilder<String?>(
                valueListenable: controller.audio.voiceSpeaker,
                builder: (context, voiced, _) => Poi(
                  background: stage.background == null ? null : config.bg(stage.background!),
                  actors: _actors(),
                  speakerId: item is NarrationItemType ? null : stage.speakerId,
                  direction: controller.direction,
                  zoom: stage.zoom,
                  zoomFocus: stage.zoomFocus,
                  weather: stage.weather,
                  cg: stage.cg == null ? null : config.bg(stage.cg!),
                  cgZoom: stage.cgZoom,
                  cgFocus: stage.cgFocus,
                  instant: instant,
                  cast: PoiCast.ofProfiles(controller.profiles),
                  talkingId: instant ? null : _talking(voiced, item),
                ),
              ),
              if (item is MediaItemType) _MediaOverlay(item: item, setup: widget.setup, controller: controller),
              // Offstage rather than removed, so the line doesn't type out again when it comes back.
              Offstage(
                offstage: _hidden,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (nvl && item is! MediaItemType)
                      NvlPage(
                        controller: controller,
                        typewriterKey: _nvlKey,
                        instant: instant,
                        msPerChar: msPerChar,
                        autoResume: autoResume,
                        onTyped: () => _lineTyped(item, item?.getText() ?? ""),
                      ),
                    if (!nvl && text != null && item is! MediaItemType)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 16,
                        child: DialogueBox(
                          text,
                          key: _dialogueKey,
                          speaker: item is NarrationItemType ? null : controller.currentProfile?.name,
                          italic: italic,
                          instant: instant,
                          msPerChar: msPerChar,
                          autoResume: autoResume,
                          onTyped: () => _lineTyped(item, text),
                        ),
                      ),
                    // The picker fills the screen, so it goes below the HUD rather than under it: the prompt and
                    // countdown stay readable, and the backlog stays at hand to look up what was said.
                    if (picking)
                      _BelowHud(
                        hud: hud,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: EvidencePicker(
                            key: ValueKey(item),
                            controller: controller,
                            item: item,
                            paused: controller.storyHeld,
                          ),
                        ),
                      )
                    // A custom step's widget gets the same space, with the step's text above it.
                    else if (custom != null)
                      _BelowHud(
                        hud: hud,
                        child: Center(
                          child: CustomStepView(controller: controller, setup: widget.setup, item: custom, dark: true),
                        ),
                      )
                    else if (controller.phase == StoryPhase.choice && item is ChoiceItemType && asked)
                      _Dimmed(
                        child: ChoiceList(
                          key: ValueKey(item),
                          item: item,
                          dark: true,
                          paused: controller.storyHeld,
                          onSelected: controller.choose,
                          onTimeout: (choice) => controller.choose(choice, timedOut: true),
                        ),
                      ),
                    if (controller.phase == StoryPhase.input && item is InputItemType && asked)
                      _Dimmed(
                        liftAboveKeyboard: true,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: InputPrompt(key: ValueKey(item), item: item, onSubmit: controller.submitInput),
                          ),
                        ),
                      ),
                    if (controller.sceneEndHeld && (text == null || item is MediaItemType))
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 24,
                        child: SafeArea(top: false, child: Center(child: TapToContinue())),
                      ),
                    if (!picking && custom == null) Positioned(top: 0, left: 0, right: 0, child: hud),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Keys reach the stage while nothing in front of it has focus.
    // The pictures on the stage are left out of the semantics tree, so a screen reader hears what a tap does.
    final labeled = Semantics(label: StoryLanguage.of(context).strings.nextLine, child: view);
    return Focus(focusNode: _focus, onKeyEvent: _onKey, child: labeled);
  }
}

/// Fills the screen below the [hud] with [child] over a dark backdrop: the evidence picker and custom steps.
class _BelowHud extends StatelessWidget {
  final Widget hud;
  final Widget child;

  const _BelowHud({required this.hud, required this.child});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black54,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        hud,
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: SafeArea(minimum: const EdgeInsets.all(16), child: child),
          ),
        ),
      ],
    ),
  );
}

class _Dimmed extends StatelessWidget {
  final Widget child;

  /// Keeps [child] clear of the keyboard. The stage itself is not resized for it.
  final bool liftAboveKeyboard;

  const _Dimmed({required this.child, this.liftAboveKeyboard = false});

  @override
  Widget build(BuildContext context) {
    final keyboard = liftAboveKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    return ColoredBox(
      color: Colors.black54,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: keyboard),
        child: Center(
          child: Padding(padding: const EdgeInsets.all(24), child: child),
        ),
      ),
    );
  }
}

/// CG / photo full-screen overlay, or a centered card for voice notes and videos.
class _MediaOverlay extends StatelessWidget {
  final MediaItemType item;
  final StorySetup setup;
  final StoryController controller;

  const _MediaOverlay({required this.item, required this.setup, required this.controller});

  @override
  Widget build(BuildContext context) {
    final path = setup.mediaPath(item);
    final caption = item.caption;
    return Stack(
      fit: StackFit.expand,
      children: [
        switch (item.mediaType) {
          MediaType.cg || MediaType.image => TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 600),
            builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
            child: ColoredBox(
              color: Colors.black,
              child: Image.asset(
                path,
                fit: item.mediaType == MediaType.cg ? BoxFit.cover : BoxFit.contain,
                semanticLabel: item.title ?? caption ?? StoryLanguage.of(context).strings.photo,
              ),
            ),
          ),
          MediaType.audio => _Dimmed(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: VoiceNotePlayer(
                  asset: path,
                  transcript: item.transcript,
                  audio: controller.audio,
                  assets: setup.assets,
                ),
              ),
            ),
          ),
          MediaType.video => _Dimmed(
            child: SizedBox(
              width: 200,
              child: VideoPreview(asset: path, caption: caption, audio: controller.audio),
            ),
          ),
        },
        if (caption != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Text(
                caption,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
            ),
          ),
      ],
    );
  }
}
