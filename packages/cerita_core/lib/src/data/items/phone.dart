import 'package:cerita_core/src/data/items/profile_info.dart';
import 'package:cerita_core/src/l10n/localized_text.dart';

import 'base.dart';
import 'media.dart';

/// What the phone apps show (CE-14, data schema §4.14): a mail, a post, a comment or a note entry. They land in the
/// app of the scene's mode, on the scene's owner's phone.
sealed class PhoneItemType extends ItemType {
  /// When, as the app shows it: `"21:40"`, "3 days ago", a note entry's date.
  final String? time;

  /// A photo in the media folder: a mail's attachment, a post's photo, a note entry's photo.
  final String? image;

  /// The photo's Gallery entry, like [MediaItemType.unlockId].
  final String? unlockId;

  /// The photo's name in the Gallery.
  final String? imageTitle;

  final String? sfx;

  PhoneItemType(super.json, {required Localizer localizer})
    : time = localizer.json(json["time"]),
      image = json["image"] as String?,
      unlockId = json["unlock_id"] as String?,
      imageTitle = localizer.json(json["image_title"]),
      sfx = json["sfx"] as String?;

  /// The id of the mail, post or note this item is, or is under.
  String get target;

  @override
  ProfileInfo? getProfileInfo() => ProfileInfo.parse(json["profile"]);

  /// The photo as a Gallery entry, when it has an [unlockId], with its text in [localizer]'s language.
  MediaItemType? galleryItem({Localizer localizer = const Localizer()}) => unlockId == null || image == null
      ? null
      : MediaItemType.fromJson({
          "type": MediaItemType.type,
          "media_type": MediaType.image.key,
          "uri": image,
          "unlock_id": unlockId,
          "title": ?json["image_title"],
          "caption": ?json["text"],
        }, localizer: localizer);
}

/// One email in the inbox.
class MailItemType extends PhoneItemType {
  static const type = "MAIL";

  final String mailId;

  /// The sender as the mail shows it. Null shows the sender profile's name.
  final String? from;
  final String? to;
  final String? cc;
  final String subject;

  /// The body.
  final String text;

  MailItemType.fromJson(super.json, {super.localizer = const Localizer()})
    : mailId = json["mail"] as String,
      from = localizer.json(json["from"]),
      to = localizer.json(json["to"]),
      cc = localizer.json(json["cc"]),
      subject = localizer.required(json, "subject"),
      text = localizer.required(json, "text");

  @override
  String get target => mailId;

  @override
  String getType() => type;

  @override
  String? getText() => text;
}

/// One post in the feed, by the account [getProfileInfo] names.
class PostItemType extends PhoneItemType {
  static const type = "POST";

  final String postId;
  final String text;
  final int? likes;

  /// The comment count as written. The app shows at least the comments it has.
  final int? comments;

  PostItemType.fromJson(super.json, {super.localizer = const Localizer()})
    : postId = json["post"] as String,
      text = localizer.required(json, "text"),
      likes = (json["likes"] as num?)?.toInt(),
      comments = (json["comments"] as num?)?.toInt();

  @override
  String get target => postId;

  @override
  String getType() => type;

  @override
  String? getText() => text;
}

/// A comment under the post [postId].
class CommentItemType extends PhoneItemType {
  static const type = "COMMENT";

  final String postId;
  final String text;

  CommentItemType.fromJson(super.json, {super.localizer = const Localizer()})
    : postId = json["post"] as String,
      text = localizer.required(json, "text");

  @override
  String get target => postId;

  @override
  String getType() => type;

  @override
  String? getText() => text;
}

/// One entry of the note [noteId]. It opens the note.
class NoteItemType extends PhoneItemType {
  static const type = "NOTE";

  final String noteId;

  /// The note's title. Set on its first entry, and a later entry can change it.
  final String? title;
  final String text;

  NoteItemType.fromJson(super.json, {super.localizer = const Localizer()})
    : noteId = json["note"] as String,
      title = localizer.json(json["title"]),
      text = localizer.required(json, "text");

  @override
  String get target => noteId;

  @override
  String getType() => type;

  @override
  String? getText() => text;
}

/// What an [OpenItemType] opens.
enum PhoneTarget {
  mail,
  post,
  note,
  profile;

  static PhoneTarget? fromName(String? name) => values.where((target) => target.name == name).firstOrNull;
}

/// Opens a mail, a post or a note delivered earlier, or an account's profile in the feed.
class OpenItemType extends ItemType {
  static const type = "OPEN";

  final PhoneTarget kind;
  final String target;

  OpenItemType._(super.json, this.kind, this.target);

  factory OpenItemType.fromJson(Map<String, dynamic> json) {
    for (final kind in PhoneTarget.values) {
      if (json[kind.name] case final String target) return OpenItemType._(json, kind, target);
    }
    throw FormatException("OPEN needs one of mail, post, note or profile", json);
  }

  @override
  String getType() => type;

  @override
  String? getText() => null;
}
