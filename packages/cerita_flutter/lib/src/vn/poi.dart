import 'dart:async';
import 'dart:math';

import 'package:cerita_core/cerita_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../common/motion.dart';
import '../skin/story_skin.dart';
import 'cg_layer.dart';
import 'sprite_warp.dart';
import 'stage_transitions.dart';
import 'weather_layer.dart';

/// A character on the [Poi] stage.
class PoiActor {
  /// Profile id. A character keeps its widget while it moves between slots or changes expression.
  final String id;

  /// Sprite asset path.
  final String sprite;
  final SpritePosition position;

  /// How tall the character is ([Profile.height]). Null takes them as tall as the tallest one in the [PoiCast].
  final double? height;

  /// Where the head is on the sprite ([Profile.head]). Null takes the sprite as head to toe.
  final SpriteHead? head;

  /// Blink and talk frames of [sprite], as asset paths (CE-13). Null keeps the sprite still.
  final SpriteFrames? frames;

  /// The asset of the [MotionMap] of [sprite], which says where the character moves while standing in that pose
  /// ([Profile.motionOf]). Null keeps them still.
  final String? motion;

  const PoiActor({
    required this.id,
    required this.sprite,
    required this.position,
    this.height,
    this.head,
    this.frames,
    this.motion,
  });

  /// [height] and [head] from [profile].
  PoiActor.of(Profile profile, {required this.sprite, required this.position, this.frames, this.motion})
    : id = profile.id,
      height = profile.height,
      head = profile.head;
}

/// The measures that size every sprite on the stage alike, like one camera on the whole cast: a taller character
/// stands taller with a bigger head, and a sprite cut higher up the body stands lower, so every cut stays under the
/// stage's bottom edge.
class PoiCast {
  /// The tallest character's height.
  final double tallest;

  /// How high above the floor the highest sprite reaches, its hair included.
  final double top;

  /// The highest cut: how far above the floor the sprite cut highest up the body ends.
  final double highestCut;

  const PoiCast({this.tallest = 1, double? top, this.highestCut = 0}) : top = top ?? tallest;

  /// The measures of [cast]. A null height is as tall as the tallest.
  factory PoiCast.of(Iterable<({double? height, SpriteHead? head})> cast) {
    final heights = [for (final member in cast) ?member.height];
    final tallest = heights.isEmpty ? 1.0 : heights.reduce(max);
    var top = 0.0;
    var highestCut = 0.0;
    for (final member in cast) {
      final reach = span(member.height ?? tallest, member.head);
      top = max(top, reach.top);
      highestCut = max(highestCut, reach.bottom);
    }
    return PoiCast(tallest: tallest, top: cast.isEmpty ? tallest : top, highestCut: highestCut);
  }

  /// The measures of the characters in [profiles] that have sprites.
  factory PoiCast.ofProfiles(Iterable<Profile> profiles) => PoiCast.of([
    for (final profile in profiles)
      if (profile.sprites.isNotEmpty) (height: profile.height, head: profile.head),
  ]);

  /// How high above the floor the top and bottom edges of a sprite reach, for a character [height] tall whose head
  /// is at [head] on it. The top of the hair is at [height], and the head is [SpriteHead.ofHeight] of it: that sets
  /// how long the whole sprite is. Without [head], the sprite is head to toe.
  static ({double top, double bottom}) span(double height, SpriteHead? head) {
    if (head == null) return (top: height, bottom: 0);
    final length = SpriteHead.ofHeight * height / max(head.chin - head.top, 0.01);
    final top = height + head.top * length;
    return (top: top, bottom: top - length);
  }

  /// [actor]'s span, a null height as tall as the tallest.
  ({double top, double bottom}) _spanOf(PoiActor actor) => span(actor.height ?? tallest, actor.head);
}

/// [Poi] draws the VN stage: background, up to five characters, weather, a held CG ([CgLayer]) and the camera
/// (zoom, shake, flash). The CG covers the rest of the stage but still shakes and flashes with it. The active speaker is full opacity and slightly larger; others are dimmed.
///
/// [direction] is the `STAGE` item being played. Its transitions are used for the changes it
/// makes, and its shake / flash play once when it arrives.
class Poi extends StatefulWidget {
  final String? background;
  final List<PoiActor> actors;

  /// Profile id of the speaker. Null makes every character active.
  final String? speakerId;
  final StageItemType? direction;
  final double zoom;
  final SpritePosition zoomFocus;
  final String? weather;

  /// Asset path of the CG held over the stage, and its camera. See [CgLayer].
  final String? cg;
  final double cgZoom;
  final CgFocus cgFocus;

  /// Applies every change without animating, e.g. while skipping.
  final bool instant;

  /// The measures of the whole cast, so a character keeps their size whoever is on stage. Null measures the
  /// [actors] on stage.
  final PoiCast? cast;

  /// Profile id of the character whose mouth moves, with talk frames (CE-13). Null moves no mouth.
  final String? talkingId;

  /// Optional decoded pixel height for background, sprites and CGs (e.g. for small save thumbnails).
  final int? imageCacheHeight;

  const Poi({
    super.key,
    this.background,
    this.actors = const [],
    this.speakerId,
    this.direction,
    this.zoom = 1,
    this.zoomFocus = SpritePosition.center,
    this.weather,
    this.cg,
    this.cgZoom = 1,
    this.cgFocus = CgFocus.center,
    this.instant = false,
    this.cast,
    this.imageCacheHeight,
    this.talkingId,
  });

  /// Slot x positions while only the three inner slots are used: wide apart. See [_PoiState._slotCenter].
  static const _wideX = {SpritePosition.left: -1.3, SpritePosition.center: 0.0, SpritePosition.right: 1.3};

  /// How high the tallest head of the cast reaches, as a share of the stage height, with [present] characters on
  /// stage. A fractional [present] is between two counts, while the share eases from one to the other. On a
  /// [narrow] (portrait) stage the camera barely pulls back for a crowd: the characters overlap instead of
  /// shrinking into dolls against the background.
  static double heightShare(num present, {bool narrow = false}) =>
      narrow ? _between(present, 0.82, 0.8, 0.66) : _between(present, 0.82, 0.82, 0.66);

  /// How far apart, as a share of the stage width, [count] characters stand on a narrow stage.
  static double spacing(int count) => switch (count) {
    <= 2 => 0.5,
    3 => 0.34,
    4 => 0.27,
    _ => 0.22,
  };

  static double _between(num present, double one, double two, double more) {
    final count = present.clamp(1, 3).toDouble();
    return count <= 2 ? one + (two - one) * (count - 1) : two + (more - two) * (count - 2);
  }

  static const _fiveX = {
    SpritePosition.farLeft: -1.5,
    SpritePosition.left: -0.75,
    SpritePosition.center: 0.0,
    SpritePosition.right: 0.75,
    SpritePosition.farRight: 1.5,
  };

  @override
  State<Poi> createState() => _PoiState();
}

class _ActorEntry {
  PoiActor actor;
  final AnimationController controller;
  StageTransition? transition;
  bool leaving = false;

  /// The center x on a narrow stage, kept while the character leaves.
  double? narrowX;

  _ActorEntry(this.actor, this.controller);
}

class _PoiState extends State<Poi> with TickerProviderStateMixin {
  static const _moveDuration = Duration(milliseconds: 300);

  final Map<String, _ActorEntry> _entries = {};
  late final AnimationController _shake = AnimationController(vsync: this);
  late final AnimationController _flash = AnimationController(vsync: this, value: 1);
  double _shakeIntensity = 0;
  Color _flashColor = Colors.white;
  double _flashPeak = 1;

  /// Characters on stage that size the sprites, 1 to 3. See [Poi.heightShare].
  int _crowd = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // First build: needs the skin, so it can't run in initState.
    if (_entries.isEmpty && widget.actors.isNotEmpty) _syncActors(initial: true);
  }

  @override
  void initState() {
    super.initState();
    _playCues();
  }

  @override
  void didUpdateWidget(Poi oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncActors();
    if (!identical(widget.direction, oldWidget.direction)) _playCues();
  }

  @override
  void dispose() {
    for (final entry in _entries.values) {
      entry.controller.dispose();
    }
    _shake.dispose();
    _flash.dispose();
    super.dispose();
  }

  /// The last action of type [T] in [Poi.direction] that matches [test].
  T? _action<T extends StageAction>([bool Function(T action)? test]) =>
      widget.direction?.actions.whereType<T>().where(test ?? (_) => true).lastOrNull;

  Duration _duration(StageAction? action, Duration fallback) =>
      widget.instant ? Duration.zero : (action == null ? fallback : Duration(milliseconds: action.durationMs));

  /// Starts enter animations for new characters and exit animations for removed ones.
  /// On the [initial] build, only characters shown by [Poi.direction] animate in.
  void _syncActors({bool initial = false}) {
    final skin = StorySkin.of(context);
    final ids = {for (final actor in widget.actors) actor.id};

    for (final actor in widget.actors) {
      final entry = _entries[actor.id];
      if (entry != null && !entry.leaving) {
        entry.actor = actor;
        continue;
      }
      final show = _action<ShowAction>((action) => action.profile.id == actor.id);
      final added = entry ?? _ActorEntry(actor, AnimationController(vsync: this));
      _entries[actor.id] = added
        ..actor = actor
        ..leaving = false
        ..transition = show?.transition;
      added.controller.duration = _duration(show, skin.spriteTransitionDuration);
      if (widget.instant || (initial && show == null)) {
        added.controller.value = 1;
      } else {
        added.controller.forward();
      }
    }

    for (final MapEntry(key: id, value: entry) in _entries.entries.toList()) {
      if (ids.contains(id) || entry.leaving) continue;
      final hide = _action<HideAction>((action) => action.profileId == null || action.profileId == id);
      entry
        ..leaving = true
        ..transition = hide?.transition;
      entry.controller.duration = _duration(hide, skin.spriteTransitionDuration);
      if (widget.instant) {
        _remove(id);
      } else {
        entry.controller.reverse().whenComplete(() {
          if (mounted && entry.leaving && identical(_entries[id], entry)) setState(() => _remove(id));
        });
      }
    }
  }

  void _remove(String id) => _entries.remove(id)?.controller.dispose();

  /// Plays the shake and flash of [Poi.direction]. With reduced motion the stage doesn't shake and the flash is a
  /// soft tint instead of a full-screen strobe.
  void _playCues() {
    if (widget.instant) return;
    final shake = _action<ShakeAction>();
    if (shake != null && !reduceMotion) {
      _shakeIntensity = shake.intensity;
      _shake.duration = Duration(milliseconds: shake.durationMs);
      _shake.forward(from: 0);
    }
    final flash = _action<FlashAction>();
    if (flash != null) {
      _flashColor = _parseColor(flash.color);
      _flashPeak = reduceMotion ? 0.3 : 1;
      _flash.duration = Duration(milliseconds: flash.durationMs);
      _flash.forward(from: 0);
    }
  }

  static Color _parseColor(String hex) {
    final digits = hex.replaceFirst("#", "");
    final value = int.tryParse(digits, radix: 16) ?? 0xFFFFFF;
    return Color(digits.length > 6 ? value : 0xFF000000 | value);
  }

  @override
  Widget build(BuildContext context) {
    final skin = StorySkin.of(context);
    final backgroundAction = _action<BackgroundAction>();
    final backgroundTransition = backgroundAction?.transition;
    final zoom = _action<ZoomAction>();

    final stage = AnimatedScale(
      scale: widget.zoom,
      alignment: Alignment((Poi._fiveX[widget.zoomFocus]! / 1.5).clamp(-1.0, 1.0), 0),
      duration: reduceMotion ? Duration.zero : _duration(zoom, const Duration(milliseconds: 500)),
      curve: Curves.easeInOut,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: _duration(backgroundAction, skin.backgroundTransitionDuration),
            transitionBuilder: (child, animation) => backgroundTransition == null
                ? skin.backgroundTransition(animation, child)
                : stageTransition(backgroundTransition, animation, child, keepOutgoing: true),
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: widget.background == null
                ? Container(key: const ValueKey("no-bg"), color: Colors.black)
                : Image.asset(
                    widget.background!,
                    key: ValueKey(widget.background),
                    excludeFromSemantics: true,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheHeight: widget.imageCacheHeight,
                  ),
          ),
          LayoutBuilder(builder: (context, box) => _characters(skin, box)),
        ],
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        AnimatedBuilder(
          animation: _shake,
          child: Stack(
            fit: StackFit.expand,
            children: [
              stage,
              if (widget.weather != null) WeatherLayer(weather: widget.weather!, still: widget.instant || reduceMotion),
              CgLayer(
                image: widget.cg,
                zoom: widget.cgZoom,
                focus: widget.cgFocus,
                direction: widget.direction,
                instant: widget.instant,
                imageCacheHeight: widget.imageCacheHeight,
              ),
            ],
          ),
          builder: (context, child) {
            final t = _shake.value;
            final dx = sin(t * pi * 10) * _shakeIntensity * (1 - t);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
        ),
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _flash,
            builder: (context, _) => _flash.value >= 1
                ? const SizedBox.shrink()
                : ColoredBox(
                    color: _flashColor.withValues(alpha: _flashPeak * (1 - Curves.easeOut.transform(_flash.value))),
                  ),
          ),
        ),
      ],
    );
  }

  /// The characters on a stage of size [box].
  Widget _characters(StorySkin skin, BoxConstraints box) {
    final entries = _entries.values.toList();
    final present = entries.where((e) => !e.leaving).toList();
    // While the last characters leave, they keep their size.
    if (present.isNotEmpty) _crowd = min(present.length, 3);
    final width = box.maxWidth;
    final narrow = width < box.maxHeight;
    final xs = entries.any((e) => !Poi._wideX.containsKey(e.actor.position)) ? Poi._fiveX : Poi._wideX;
    final speaker = widget.speakerId;
    final cast = widget.cast ?? PoiCast.of([for (final e in entries) (height: e.actor.height, head: e.actor.head)]);

    // Eases the size over the sprite transition, so the others don't jump when a character enters or leaves.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _crowd.toDouble()),
      duration: widget.instant ? Duration.zero : skin.spriteTransitionDuration,
      curve: Curves.easeInOut,
      builder: (context, crowd, _) {
        // One scale for everyone: the highest head of the cast reaches the crowd's share of the stage height.
        final scale = box.maxHeight * Poi.heightShare(crowd, narrow: narrow) / max(cast.top - cast.highestCut, 1e-6);
        double spriteHeight(_ActorEntry entry) {
          final reach = cast._spanOf(entry.actor);
          return (reach.top - reach.bottom) * scale;
        }

        if (narrow) _spread(present, width, spriteHeight);
        return Stack(
          fit: StackFit.expand,
          children: [
            // A fixed paint order: moving the speaker to the front made the sprites swap places in one frame.
            for (final entry in entries)
              _character(skin, entry, cast, scale, spriteHeight(entry), width, narrow, xs, speaker),
          ],
        );
      },
    );
  }

  Widget _character(
    StorySkin skin,
    _ActorEntry entry,
    PoiCast cast,
    double scale,
    double spriteHeight,
    double stageWidth,
    bool narrow,
    Map<SpritePosition, double> xs,
    String? speaker,
  ) {
    final actor = entry.actor;
    // How far the sprite's bottom edge sits below the stage's: the cut highest up the body sits right on it.
    final drop = (cast.highestCut - cast._spanOf(actor).bottom) * scale;
    final center = (narrow ? entry.narrowX : null) ?? _slotCenter(xs[actor.position] ?? 0, stageWidth);
    return Positioned(
      key: ValueKey(actor.id),
      left: 0,
      right: 0,
      bottom: -drop,
      height: spriteHeight,
      child: AnimatedAlign(
        duration: _duration(_action<MoveAction>((action) => action.profileId == actor.id), _moveDuration),
        curve: Curves.easeInOut,
        alignment: Alignment(stageWidth == 0 ? 0 : 2 * center / stageWidth - 1, 1),
        // A zero-wide anchor at the character's center, the sprite as wide as it is drawn around it.
        child: SizedBox(
          width: 0,
          height: spriteHeight,
          child: OverflowBox(
            maxWidth: double.infinity,
            alignment: Alignment.bottomCenter,
            child: entry.transition == null
                ? skin.spriteTransition(entry.controller, _sprite(entry, speaker))
                : stageTransition(entry.transition!, entry.controller, _sprite(entry, speaker)),
          ),
        ),
      ),
    );
  }

  /// The center of slot [x] on a stage [stageWidth] wide: the far slots (±1.5) a twelfth of the width in from the
  /// edges, so a character there is half on screen, the middle one in the middle.
  static double _slotCenter(double x, double stageWidth) => stageWidth * (0.5 + x / 3.6);

  /// Places the [present] characters on a narrow stage, as centers in [stageWidth]. There the slots can't keep
  /// their spacing: a `far_*` slot would push its character off the edge and the inner ones would cover each other.
  /// So they stand evenly around the middle, left to right in slot order, as close as [Poi.spacing] says and
  /// overlapping a little like people in one shot. A lone character stands at its slot, kept on screen.
  void _spread(List<_ActorEntry> present, double stageWidth, double Function(_ActorEntry) spriteHeight) {
    final ordered = present.toList()..sort((a, b) => a.actor.position.index.compareTo(b.actor.position.index));
    final xs = ordered.any((e) => !Poi._wideX.containsKey(e.actor.position)) ? Poi._fiveX : Poi._wideX;
    final gap = stageWidth * Poi.spacing(ordered.length);
    for (final (rank, entry) in ordered.indexed) {
      if (ordered.length == 1) {
        // Kept on screen: a sprite of the usual 1:2 shape stays inside the edges.
        final half = min(spriteHeight(entry) / 4, stageWidth / 2);
        entry.narrowX = _slotCenter(xs[entry.actor.position]!, stageWidth).clamp(half, stageWidth - half);
        continue;
      }
      entry.narrowX = stageWidth / 2 + (rank - (ordered.length - 1) / 2) * gap;
    }
  }

  Widget _sprite(_ActorEntry entry, String? speaker) {
    final slot = _slot(entry, speaker);
    // Stays still with reduced motion: the whole body moves, unlike a blink.
    return reduceMotion ? slot : _Idle(seed: entry.actor.id, moving: entry.actor.motion != null, child: slot);
  }

  Widget _slot(_ActorEntry entry, String? speaker) => _SpriteSlot(
    sprite: entry.actor.sprite,
    frames: entry.actor.frames,
    motion: entry.actor.motion,
    talking: !widget.instant && widget.talkingId == entry.actor.id,
    seed: entry.actor.id,
    active: speaker == null || speaker == entry.actor.id,
    imageCacheHeight: widget.imageCacheHeight,
  );
}

/// One character. Cross-fades expression changes and dims when someone else speaks.
///
/// A new expression waits until its image is decoded before the cross-fade starts. A pose not shown before takes
/// a moment to decode on a phone, and the old one used to fade out on time over an empty slot, so the character
/// blinked out mid-change.
class _SpriteSlot extends StatefulWidget {
  final String sprite;

  /// The blink and talk frames of [sprite]. Null keeps it still.
  final SpriteFrames? frames;

  /// The motion map of [sprite]. Null keeps it still.
  final String? motion;

  /// Whether the mouth moves.
  final bool talking;

  /// Sets the character's own blink clock, so the cast doesn't blink in sync.
  final String seed;
  final bool active;
  final int? imageCacheHeight;

  const _SpriteSlot({
    required this.sprite,
    required this.active,
    this.frames,
    this.motion,
    this.talking = false,
    this.seed = "",
    this.imageCacheHeight,
  });

  @override
  State<_SpriteSlot> createState() => _SpriteSlotState();
}

class _SpriteSlotState extends State<_SpriteSlot> {
  /// The expression on screen, which [_SpriteSlot.sprite] replaces once it is decoded.
  late String _shown = widget.sprite;

  /// The frames of [_shown].
  late SpriteFrames? _shownFrames = widget.frames;

  /// The motion map of [_shown]. An outgoing pose keeps its own while the new one fades in.
  late String? _shownMotion = widget.motion;
  ImageStream? _loading;
  ImageStreamListener? _listener;

  @override
  void didUpdateWidget(_SpriteSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sprite != oldWidget.sprite) {
      _load(widget.sprite);
    } else if (widget.sprite == _shown) {
      _shownFrames = widget.frames;
      _shownMotion = widget.motion;
    }
  }

  void _load(String sprite) {
    _stopLoading();
    if (sprite == _shown) {
      _shownFrames = widget.frames;
      _shownMotion = widget.motion;
      return;
    }
    void ready(bool synchronous) {
      _stopLoading();
      if (!mounted || widget.sprite != sprite) return;
      void show() {
        _shown = sprite;
        _shownFrames = widget.frames;
        _shownMotion = widget.motion;
      }

      // A cached image answers while this widget updates, before its build: no setState then.
      synchronous ? show() : setState(show);
    }

    final listener = ImageStreamListener(
      (image, synchronous) {
        image.dispose();
        ready(synchronous);
      },
      // A missing sprite shows as nothing, at once.
      onError: (error, stackTrace) => ready(false),
    );
    _listener = listener;
    final provider = ResizeImage.resizeIfNeeded(null, widget.imageCacheHeight, AssetImage(sprite));
    _loading = provider.resolve(createLocalImageConfiguration(context))..addListener(listener);
  }

  void _stopLoading() {
    if (_listener case final listener?) _loading?.removeListener(listener);
    _loading = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stopLoading();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = StorySkin.of(context);
    final active = widget.active;
    final frames = _shownFrames;
    final motion = _shownMotion;
    return AnimatedScale(
      scale: active ? 1.04 : 0.97,
      alignment: Alignment.bottomCenter,
      duration: const Duration(milliseconds: 250),
      child: AnimatedSwitcher(
        duration: skin.spriteTransitionDuration,
        // Stands on the stage floor. The default layout centers the sprite in its slot, which is taller than the
        // sprite on a portrait stage, so the cut-off legs floated above the bottom edge.
        layoutBuilder: (current, previous) =>
            Stack(alignment: Alignment.bottomCenter, children: [...previous, ?current]),
        // The new expression fades in over the old one in the first half, and the old one fades out under it in
        // the second. A plain cross-fade leaves both half see-through midway, which shows what's behind.
        // drive() adds no listeners until the transition listens, so nothing is left to dispose.
        transitionBuilder: (child, animation) =>
            skin.spriteTransition(animation.drive(CurveTween(curve: const Interval(0, 0.5))), child),
        child: TweenAnimationBuilder<double>(
          key: ValueKey(_shown),
          tween: Tween(end: active ? 0 : 0.45),
          duration: const Duration(milliseconds: 250),
          builder: (context, dim, child) => dim <= 0
              ? child!
              : ColorFiltered(
                  colorFilter: ColorFilter.mode(Colors.black.withAlpha((dim * 255).round()), BlendMode.srcATop),
                  child: child,
                ),
          child: frames == null || frames.files.isEmpty
              ? _spriteImage(context, _shown, widget.imageCacheHeight, motion)
              : _AnimatedSprite(
                  sprite: _shown,
                  frames: frames,
                  talking: widget.talking,
                  motion: motion,
                  seed: widget.seed,
                  imageCacheHeight: widget.imageCacheHeight,
                ),
        ),
      ),
    );
  }
}

/// A sprite or one of its frames, as tall as the slot. Frames are drawn on the sprite's canvas (CE-13), so one
/// drawn over its sprite at this size lines up with it. Bent by the sprite's [motion] map while the character stands
/// idle.
Widget _spriteImage(BuildContext context, String asset, int? cacheHeight, String? motion) {
  final image = Image.asset(
    asset,
    excludeFromSemantics: true,
    fit: BoxFit.contain,
    alignment: Alignment.bottomCenter,
    gaplessPlayback: true,
    cacheHeight: cacheHeight,
    // As tall as the slot, however small the image file is.
    height: double.infinity,
    // A missing sprite should not break the scene, and a missing frame shows the sprite under it.
    errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
  );
  final idle = context.dependOnInheritedWidgetOfExactType<_IdleScope>();
  if (idle == null || motion == null) return image;
  return idle.state.bend(ResizeImage.resizeIfNeeded(null, cacheHeight, AssetImage(asset)), image, motion);
}

/// A sprite that blinks and talks with its frames (CE-13, presentation modes §2.1). The eyes frame and the mouth
/// frame are drawn over the sprite, each on its own clock, so the character can blink mid-sentence.
class _AnimatedSprite extends StatefulWidget {
  /// How long each blink frame shows.
  static const blinkFrame = Duration(milliseconds: 50);

  /// The shortest and longest wait between blinks.
  static const blinkEvery = (min: Duration(seconds: 2), max: Duration(seconds: 6));

  static const mouthFade = Duration(milliseconds: 70);
  static const blinkFade = Duration(milliseconds: 40);

  final String sprite;
  final SpriteFrames frames;
  final bool talking;

  /// The motion map of [sprite], which bends its frames with it.
  final String? motion;
  final String seed;
  final int? imageCacheHeight;

  const _AnimatedSprite({
    required this.sprite,
    required this.frames,
    required this.talking,
    required this.seed,
    this.motion,
    this.imageCacheHeight,
  });

  @override
  State<_AnimatedSprite> createState() => _AnimatedSpriteState();
}

class _AnimatedSpriteState extends State<_AnimatedSprite> {
  /// Frame files already reported for a size that isn't their sprite's, so each is reported once.
  static final _misfits = <String>{};

  /// Seeded by the character, so a test sees the same blinks every run and two characters see different ones.
  late final Random _random = Random(widget.seed.hashCode ^ widget.sprite.hashCode);

  /// The blink frame showing, and the mouth frame. Null shows the sprite's own eyes or mouth.
  final _eyes = ValueNotifier<String?>(null);
  final _mouth = ValueNotifier<String?>(null);
  Timer? _blink;
  Timer? _talk;

  @override
  void initState() {
    super.initState();
    _scheduleBlink();
    // Mount the closed mouth before fading in the first frame.
    if (widget.talking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncTalking();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (kDebugMode) _checkSizes();
  }

  @override
  void didUpdateWidget(_AnimatedSprite oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.talking != oldWidget.talking) _syncTalking();
  }

  @override
  void dispose() {
    _blink?.cancel();
    _talk?.cancel();
    _eyes.dispose();
    _mouth.dispose();
    super.dispose();
  }

  ImageProvider _provider(String asset) => ResizeImage.resizeIfNeeded(null, widget.imageCacheHeight, AssetImage(asset));

  void _checkSizes() {
    final config = createLocalImageConfiguration(context);
    _sizeOf(_provider(widget.sprite), config).then((size) async {
      if (size == null) return;
      for (final frame in widget.frames.files) {
        if (_misfits.contains(frame)) continue;
        final frameSize = await _sizeOf(_provider(frame), config);
        if (frameSize != null && frameSize != size && _misfits.add(frame)) {
          debugPrint("Sprite frame $frame is $frameSize, but its sprite ${widget.sprite} is $size");
        }
      }
    });
  }

  static Future<Size?> _sizeOf(ImageProvider provider, ImageConfiguration config) {
    final size = Completer<Size?>();
    final stream = provider.resolve(config);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (image, _) {
        if (!size.isCompleted) size.complete(Size(image.image.width.toDouble(), image.image.height.toDouble()));
        image.dispose();
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!size.isCompleted) size.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return size.future;
  }

  Duration _between(Duration min, Duration max) =>
      min + Duration(milliseconds: _random.nextInt(max.inMilliseconds - min.inMilliseconds + 1));

  void _scheduleBlink() {
    if (widget.frames.blink.isEmpty) return;
    _blink = Timer(_between(_AnimatedSprite.blinkEvery.min, _AnimatedSprite.blinkEvery.max), () {
      // Now and then a quick second blink.
      _playBlink(twice: _random.nextDouble() < 0.15);
    });
  }

  /// Shows the blink frames forward and back: eyes half shut, shut, half shut, open.
  void _playBlink({required bool twice}) {
    final blink = widget.frames.blink;
    final sequence = [...blink, ...blink.reversed.skip(1), null];
    var step = 0;
    void next() {
      if (!mounted) return;
      _eyes.value = sequence[step];
      step++;
      if (step < sequence.length) {
        _blink = Timer(step < blink.length ? _AnimatedSprite.blinkFrame : const Duration(milliseconds: 75), next);
      } else if (twice) {
        _blink = Timer(_AnimatedSprite.blinkFrame * 3, () => _playBlink(twice: false));
      } else {
        _scheduleBlink();
      }
    }

    next();
  }

  /// A lip flap, as most VN engines do it: the sprite's own mouth, then the talk frames in order and back. With one talk frame the mouth just opens and closes.
  void _syncTalking() {
    _talk?.cancel();
    _talk = null;
    final talk = widget.frames.talk;
    if (!widget.talking || talk.isEmpty) {
      _mouth.value = null;
      return;
    }
    final cycle = <String?>[null, ...talk, ...talk.reversed.skip(1)];
    var step = 0;
    void next() {
      if (!mounted) return;
      step = (step + 1) % cycle.length;
      _mouth.value = cycle[step];
      final hold = step == 0 ? 100 : 140;
      _talk = Timer(Duration(milliseconds: hold + _random.nextInt(41)), next);
    }

    // Opens at once: the line has started.
    next();
  }

  Widget _overlay(String asset, ValueNotifier<String?> current, Duration fade) => ValueListenableBuilder<String?>(
    valueListenable: current,
    child: _spriteImage(context, asset, widget.imageCacheHeight, widget.motion),
    builder: (_, active, child) => AnimatedOpacity(opacity: active == asset ? 1 : 0, duration: fade, child: child),
  );

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.bottomCenter,
    children: [
      _spriteImage(context, widget.sprite, widget.imageCacheHeight, widget.motion),
      for (final eyes in widget.frames.blink.toSet()) _overlay(eyes, _eyes, _AnimatedSprite.blinkFade),
      for (final mouth in widget.frames.talk.toSet()) _overlay(mouth, _mouth, _AnimatedSprite.mouthFade),
    ],
  );
}

/// A character standing on the stage who breathes, with hair and clothes that drift (CE-13). The [MotionMap] of
/// each pose says which parts move, and a pose leaving in a cross-fade keeps its own. Each image of the character,
/// the sprite and its blink and talk frames, is bent from one [SpritePose] so they stay lined up. Each character has
/// their own seeded pace and phase, so a cast never moves in step.
class _Idle extends StatefulWidget {
  /// One breath, give or take a tenth.
  static const breath = Duration(milliseconds: 4000);

  /// How far the shoulders rise at the top of a breath, as a fraction of the sprite's height.
  static const breathRise = 0.008;

  /// One drift of the hair from side to side and back, give or take a tenth.
  static const hair = Duration(milliseconds: 5000);

  /// How far the hair tips drift, as a fraction of the sprite's height.
  static const hairDrift = 0.022;

  /// One drift of the cloth from side to side and back, give or take a tenth.
  static const cloth = Duration(milliseconds: 6000);

  /// How far the hem drifts, as a fraction of the sprite's height.
  static const clothDrift = 0.006;

  /// How far behind the top the bottom of the sprite drifts, in radians: the tips follow the roots.
  static const lag = 3.0;

  final String seed;

  /// Whether the pose on stage has a motion map. Without one the clock stops, so a stage with no moving pose
  /// settles.
  final bool moving;
  final Widget child;

  const _Idle({required this.seed, required this.moving, required this.child});

  @override
  State<_Idle> createState() => _IdleState();
}

class _IdleState extends State<_Idle> with SingleTickerProviderStateMixin {
  late final Random _random = Random(widget.seed.hashCode);
  late final double _breath = _vary(_Idle.breath);
  late final double _hair = _vary(_Idle.hair);
  late final double _cloth = _vary(_Idle.cloth);
  late final double _phase = _random.nextDouble() * 2 * pi;
  final ValueNotifier<SpritePose> pose = ValueNotifier(const SpritePose());

  /// The motion maps read so far, by asset. Null for one that can't be read.
  final Map<String, MotionMap?> _maps = {};

  /// How many maps have been read, which tells the images to look again.
  var _read = 0;
  late AssetBundle _bundle;

  /// Seconds since the character came on stage, as the controller's value.
  late final AnimationController _clock = AnimationController.unbounded(vsync: this)..addListener(_move);

  double _vary(Duration duration) => duration.inMilliseconds / 1000 * (0.9 + 0.2 * _random.nextDouble());

  void _move() {
    final t = _clock.value;
    pose.value = SpritePose(
      // 0 at the bottom of a breath, 1 at the top, eased by the cosine.
      breath: (1 - cos(2 * pi * t / _breath + _phase)) / 2 * _Idle.breathRise,
      hair: _Idle.hairDrift,
      hairPhase: 2 * pi * t / _hair + _phase,
      hairLag: _Idle.lag,
      cloth: _Idle.clothDrift,
      clothPhase: 2 * pi * t / _cloth + _phase * 2,
      clothLag: _Idle.lag,
    );
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bundle = DefaultAssetBundle.of(context);
  }

  @override
  void didUpdateWidget(_Idle oldWidget) {
    super.didUpdateWidget(oldWidget);
    _run();
  }

  /// Runs the clock while the pose on stage moves. It picks up where it stopped.
  void _run() {
    if (!widget.moving) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat(min: 0, max: 3600, period: const Duration(seconds: 3600));
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _IdleScope(state: this, read: _read, child: widget.child);

  /// The image of [asset] bent by this character's pose through the map in [motion], or [still] until the map is
  /// read and if it can't be.
  Widget bend(ImageProvider asset, Widget still, String motion) {
    if (!_maps.containsKey(motion)) {
      _maps[motion] = null;
      MotionMap.load(_bundle, motion).then((map) {
        if (!mounted || map == null) return;
        setState(() {
          _maps[motion] = map;
          _read++;
        });
      });
    }
    final map = _maps[motion];
    return map == null ? still : WarpedImage(image: asset, map: map, pose: pose);
  }
}

class _IdleScope extends InheritedWidget {
  final _IdleState state;

  /// How many motion maps have been read, so the images bend once theirs is.
  final int read;
  const _IdleScope({required this.state, required this.read, required super.child});
  @override
  bool updateShouldNotify(_IdleScope oldWidget) => state != oldWidget.state || read != oldWidget.read;
}
