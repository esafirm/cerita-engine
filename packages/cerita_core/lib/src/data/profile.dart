import '../l10n/localized_text.dart';
import 'items/profile_info.dart';

class ProfileData {
  final List<Profile> profiles;

  const ProfileData(this.profiles);

  factory ProfileData.fromJson(Map<String, dynamic> json, {Localizer localizer = const Localizer()}) {
    final list = json["profiles"] as List<dynamic>;
    return ProfileData(
      list.map((item) => Profile.fromJson(item as Map<String, dynamic>, localizer: localizer)).toList(),
    );
  }

  Profile? byId(String id) => profiles.where((element) => element.id == id).firstOrNull;

  ProfileData localized(Localizer localizer) =>
      ProfileData([for (final profile in profiles) profile.localized(localizer)]);
}

class Profile {
  final String id;
  final String name;
  final String? handle;
  final String? bio;
  final String? avatar;
  final List<String> sprites;

  /// How tall the character is, in any unit the whole cast shares (`"height"`). Null when not given: the stage then
  /// takes them as tall as the tallest character.
  final double? height;

  /// Where the head is on the sprites (`"head"`), so the stage can size every head to the character's [height]
  /// whatever the art's framing. Null takes the sprites as head to toe.
  final SpriteHead? head;

  /// Blink and talk frames per sprite file (`"frames"`, CE-13), drawn over the sprite on the VN stage. Empty when the
  /// story has none: the sprites stay still.
  final Map<String, SpriteFrames> frames;

  /// The motion map that says where the character moves while they stand on the VN stage (`"motion"`, CE-13): a
  /// sprite file whose red marks hair, green marks cloth and blue marks the shoulders. It serves every sprite without
  /// a map of its own ([SpriteFrames.motion]). Null keeps them still in those: a robot or a statue shouldn't breathe.
  final String? motion;

  /// The JSON it was read from, to show it in another language. Null when built in code.
  final Map<String, dynamic>? _json;

  const Profile({
    required this.id,
    required this.name,
    this.handle,
    this.bio,
    this.avatar,
    this.sprites = const [],
    this.height,
    this.head,
    this.frames = const {},
    this.motion,
  }) : _json = null;

  Profile._fromJson(Map<String, dynamic> json, Localizer localizer)
    : id = json["id"] as String,
      name = localizer.required(json, "name"),
      handle = json["handle"] as String?,
      bio = localizer.json(json["bio"]),
      avatar = json["avatar"] as String?,
      sprites = [for (final sprite in json["sprites"] as List<dynamic>? ?? const []) sprite.toString()],
      height = (json["height"] as num?)?.toDouble(),
      head = SpriteHead.fromJson(json["head"]),
      frames = SpriteFrames.mapFromJson(json["frames"]),
      motion = json["motion"] as String?,
      _json = json;

  factory Profile.fromJson(Map<String, dynamic> json, {Localizer localizer = const Localizer()}) =>
      Profile._fromJson(json, localizer);

  /// The same profile with [name] and [bio] in [localizer]'s language.
  Profile localized(Localizer localizer) => switch (_json) {
    final json? => Profile._fromJson(json, localizer),
    null => this,
  };

  bool get isPlayer => id == ProfileInfo.playerId;

  String? getSprite(ProfileInfo info) {
    if (sprites.isEmpty) return null;
    final index = info.spriteIndex;
    return sprites[index.clamp(0, sprites.length - 1)];
  }

  /// The frames of [sprite], one of [sprites]. Null when it has none.
  SpriteFrames? framesOf(String sprite) => frames[sprite];

  /// The motion map of [sprite]: its own, or else the profile's [motion]. Null keeps the character still in it.
  String? motionOf(String sprite) => frames[sprite]?.motion ?? motion;
}

/// Where a character's head is on their sprites, as shares of the sprite's height from its top edge: the top of the
/// hair and the bottom of the chin. Measured once per character, as every pose of a character is drawn at one
/// framing.
///
/// From it the stage knows how big the art draws the character, so every head comes out in proportion to the
/// character's height ([ofHeight] of it) whether the art cuts them at the knees or at the waist. The whole head counts,
/// hair included, because that is what the eye compares: art styles draw faces differently (big low eyes and a
/// short chin on one character, a long jaw on another), so sizing by eyes to chin alone can make one head half again
/// as big as another.
class SpriteHead {
  /// The top of the hair to the chin, as a share of the character's height: about a sixth in this style of art.
  static const ofHeight = 1 / 6;

  final double top;
  final double chin;

  const SpriteHead({required this.top, required this.chin});

  static SpriteHead? fromJson(Object? json) => switch (json) {
    {"top": final num top, "chin": final num chin} => SpriteHead(top: top.toDouble(), chin: chin.toDouble()),
    _ => null,
  };

  Map<String, dynamic> toJson() => {"top": top, "chin": chin};
}

/// The overlays an expression's sprite is animated with on the VN stage (CE-13). Each one is drawn on the sprite's
/// canvas, the same size as the sprite and transparent except for the part that moves, so eyes and mouth can move
/// at once.
class SpriteFrames {
  /// Eyes closing, in order. A blink plays them forward and back.
  final List<String> blink;

  /// Open mouths. While the character talks the stage picks among them and the sprite itself, the closed mouth.
  final List<String> talk;

  /// The motion map of this sprite, for a pose that moves differently from the character's others. Null takes the
  /// profile's [Profile.motion].
  final String? motion;

  const SpriteFrames({this.blink = const [], this.talk = const [], this.motion});

  /// Whether the entry adds nothing: no frames and no motion map.
  bool get isEmpty => blink.isEmpty && talk.isEmpty && motion == null;

  /// Every frame file, without the motion map.
  Iterable<String> get files => [...blink, ...talk];

  /// The same frames with every file passed through [path], e.g. to make asset paths.
  SpriteFrames map(String Function(String file) path) => SpriteFrames(
    blink: [for (final file in blink) path(file)],
    talk: [for (final file in talk) path(file)],
    motion: switch (motion) {
      final motion? => path(motion),
      null => null,
    },
  );

  /// A `"frames"` map, keyed by sprite file. Entries that aren't maps are skipped, and so are empty ones.
  static Map<String, SpriteFrames> mapFromJson(Object? json) {
    if (json is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in json.entries)
        if (SpriteFrames.fromJson(value) case final frames? when !frames.isEmpty) key.toString(): frames,
    };
  }

  static SpriteFrames? fromJson(Object? json) {
    if (json is! Map) return null;
    List<String> files(Object? list) => [
      if (list is List)
        for (final file in list) file.toString(),
    ];
    return SpriteFrames(blink: files(json["blink"]), talk: files(json["talk"]), motion: json["motion"] as String?);
  }
}
