import 'package:cerita_core/cerita_core.dart';
import 'package:flutter/material.dart';

import '../chat/chat_view.dart';
import '../clues/case_board.dart';
import '../common/avatar.dart';
import '../common/media_widgets.dart';
import '../common/tagged_text.dart';
import '../l10n/cerita_strings.dart';
import '../l10n/story_language.dart';
import '../skin/story_skin.dart';
import '../story_controller.dart';
import '../story_setup.dart';

/// A phone app (CE-14, presentation modes §1.3): the inbox, the feed or notes, as a list and one opened item.
///
/// In a scene ([onMenu] set) it follows the story: what the story opens shows, and the tray takes prompts. From the
/// Phone menu ([onMenu] null) it is read-only. Either way the player can go back to the list and open anything
/// already delivered, which doesn't change the story.
class PhoneAppView extends StatefulWidget {
  final StoryController controller;
  final StorySetup setup;
  final PhoneAppKey app;
  final VoidCallback? onMenu;
  final VoidCallback? onGallery;

  const PhoneAppView({
    super.key,
    required this.controller,
    required this.setup,
    required this.app,
    this.onMenu,
    this.onGallery,
  });

  bool get live => onMenu != null;

  @override
  State<PhoneAppView> createState() => _PhoneAppViewState();
}

class _PhoneAppViewState extends State<PhoneAppView> {
  final _scroll = ScrollController();

  /// What the story opened when this view last looked, to tell when it opens something else.
  ({String? opened, String? profile})? _story;

  /// What the player has open: a mail, post or note id, or an account's profile.
  String? _opened;
  String? _profile;

  /// The item last drawn and how many parts it had, to scroll a new note entry into view.
  String? _partsOf;
  int _parts = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  StoryController get _controller => widget.controller;

  /// Follows the story when it opens something else. The player's own navigation holds until then.
  void _follow(PhoneApp app) {
    final story = (opened: app.opened, profile: app.profile);
    if (story == _story) return;
    final first = _story == null;
    _story = story;
    _opened = story.opened;
    _profile = story.profile;
    // From the menu, the list comes first: the player picks what to reread.
    if (first && !widget.live) {
      _opened = null;
      _profile = null;
    }
    final thread = app.byId(_opened);
    // The story added an entry to another note: show that note, then scroll its new entry into view.
    final added =
        !first && thread != null && thread.head is NoteItemType && thread.parts.isNotEmpty && app.list.first == thread;
    _partsOf = _opened;
    _parts = (thread?.parts.length ?? 0) - (added ? 1 : 0);
    if (!added) _jump(top: true);
  }

  void _jump({required bool top}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (top) {
        position.jumpTo(0);
      } else {
        _scroll.animateTo(position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  void _open({String? id, String? profile}) => setState(() {
    _opened = id;
    _profile = profile;
    _jump(top: true);
  });

  /// Back from an item to the list, or from a post to the profile it was opened from.
  bool get _canGoBack => _opened != null || _profile != null;

  void _back() => setState(() {
    if (_opened != null && _profile != null) {
      _opened = null;
    } else {
      _opened = null;
      _profile = null;
    }
    _jump(top: true);
  });

  @override
  Widget build(BuildContext context) {
    final app = _controller.phoneAppOf(widget.app);
    _follow(app);
    final opened = app.byId(_opened);
    // A new entry in the opened note scrolls into view.
    final parts = opened?.parts.length ?? 0;
    if (opened != null && opened.id == _partsOf && parts > _parts && opened.head is NoteItemType) _jump(top: false);
    _partsOf = opened?.id;
    _parts = parts;

    final strings = StoryLanguage.of(context).strings;
    final owner = widget.app.owner == null ? null : _controller.profileById(widget.app.owner!);
    final scene = _controller.scene;
    final subtitle = [
      if (owner != null) strings.phoneOf(owner.name),
      if (widget.live && scene.time != null) strings.sceneTime(scene.time!),
    ].join(" · ");
    final content = _PhoneScope(
      controller: _controller,
      setup: widget.setup,
      app: app,
      owner: owner,
      onOpen: _open,
      child: switch ((opened, _profile)) {
        (final thread?, _) => _Opened(key: ValueKey(thread.id), thread: thread, scroll: _scroll),
        (null, final profile?) => _ProfilePage(key: ValueKey(profile), profileId: profile, scroll: _scroll),
        _ => _AppList(scroll: _scroll),
      },
    );

    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _canGoBack) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: _canGoBack || !widget.live ? 0 : null,
          toolbarHeight: 64,
          leading: _canGoBack
              ? IconButton(tooltip: strings.back, icon: const Icon(Icons.arrow_back), onPressed: _back)
              : null,
          automaticallyImplyLeading: !widget.live,
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.appName(widget.app.mode), maxLines: 1, overflow: TextOverflow.ellipsis),
              if (subtitle.isNotEmpty)
                Text(subtitle, style: const TextStyle(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
          actions: [
            if (widget.onGallery case final onGallery?)
              IconButton(
                tooltip: strings.gallery,
                icon: const Icon(Icons.photo_library_outlined),
                onPressed: onGallery,
              ),
            if (widget.live && _controller.hasClues && _controller.current is! EvidenceItemType)
              IconButton(
                tooltip: strings.caseBoard,
                icon: Badge(
                  isLabelVisible: _controller.newClues.isNotEmpty,
                  label: Text("${_controller.newClues.length}"),
                  child: const Icon(Icons.push_pin_outlined),
                ),
                onPressed: () => CaseBoardScreen.open(context, _controller),
              ),
            if (widget.onMenu case final onMenu?)
              IconButton(tooltip: strings.menu, icon: const Icon(Icons.more_vert), onPressed: onMenu),
          ],
        ),
        body: widget.live
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: PacingGate(
                      controller: _controller,
                      // Screen readers take the tray's Tap to continue instead.
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        excludeFromSemantics: true,
                        onTap: _waitsForTap ? _controller.advance : null,
                        child: content,
                      ),
                    ),
                  ),
                  if (_line case final line?)
                    _LineCard(controller: _controller, item: line, onTap: _controller.advance),
                  InteractionTray(controller: _controller, setup: widget.setup, idle: _idle(strings)),
                ],
              )
            : content,
      ),
    );
  }

  /// A line shown over the app: a character's line, narration or a photo's caption (presentation modes §1.3).
  ItemType? get _line {
    final item = _controller.current;
    if (_controller.phase != StoryPhase.showing) return null;
    return item is TextItemType || item is NarrationItemType || item is MediaItemType ? item : null;
  }

  bool get _waitsForTap => _controller.canAdvance && (_controller.sceneEndHeld || _line != null);

  Widget _idle(CeritaStrings strings) => _waitsForTap
      ? SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _controller.advance,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.chevron_right),
            label: Text(strings.tapToContinue),
          ),
        )
      : const SizedBox.shrink();
}

/// What every part of an app needs: the story, the app as the transcript leaves it, and how to open things.
class _PhoneScope extends InheritedWidget {
  final StoryController controller;
  final StorySetup setup;
  final PhoneApp app;
  final Profile? owner;
  final void Function({String? id, String? profile}) onOpen;

  const _PhoneScope({
    required this.controller,
    required this.setup,
    required this.app,
    required this.owner,
    required this.onOpen,
    required super.child,
  });

  static _PhoneScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_PhoneScope>()!;

  @override
  bool updateShouldNotify(_PhoneScope oldWidget) => true;

  Profile? profileOf(ItemType item) => controller.profileOf(item);

  String? avatarOf(Profile? profile) => profile?.avatar == null ? null : setup.config.avatar(profile!.avatar!);

  /// Who writes the owner's replies: the owner, or the player.
  Profile? get me => owner ?? controller.profileById(ProfileInfo.playerId);

  String clock(BuildContext context, String? time) =>
      time == null ? "" : StoryLanguage.of(context).strings.sceneTime(time);

  String image(String file) => setup.config.media(file);
}

class _AppList extends StatelessWidget {
  final ScrollController scroll;

  const _AppList({required this.scroll});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final list = scope.app.list;
    if (list.isEmpty) {
      return Center(child: Text(StoryLanguage.of(context).strings.nothingHereYet));
    }
    return ListView.separated(
      controller: scroll,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: list.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, index) {
        final thread = list[index];
        return switch (thread.head) {
          MailItemType() => _MailRow(thread: thread),
          PostItemType() => _PostCard(thread: thread, compact: true),
          _ => _NoteRow(thread: thread),
        };
      },
    );
  }
}

class _Opened extends StatelessWidget {
  final PhoneThread thread;
  final ScrollController scroll;

  const _Opened({super.key, required this.thread, required this.scroll});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: scroll,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    child: switch (thread.head) {
      MailItemType() => _MailPage(thread: thread),
      PostItemType() => _PostCard(thread: thread, compact: false),
      _ => _NotePage(thread: thread),
    },
  );
}

/* Inbox */

class _MailRow extends StatelessWidget {
  final PhoneThread thread;

  const _MailRow({required this.thread});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final mail = thread.head as MailItemType;
    final sender = scope.profileOf(mail);
    final theme = Theme.of(context);
    final strings = StoryLanguage.of(context).strings;
    final unread = !thread.read;
    final weight = unread ? FontWeight.w700 : FontWeight.w400;
    final from = mail.from ?? sender?.name ?? "";
    return Semantics(
      label: unread ? strings.unread : null,
      child: InkWell(
        onTap: () => scope.onOpen(id: thread.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StoryAvatar(asset: scope.avatarOf(sender), name: from, radius: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            from,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: weight),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(scope.clock(context, thread.time), style: theme.textTheme.labelSmall),
                      ],
                    ),
                    Text(
                      _plain(mail.subject),
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: weight),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _plain(mail.text).replaceAll("\n", " "),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (unread)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 6),
                  child: CircleAvatar(radius: 4, backgroundColor: theme.colorScheme.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MailPage extends StatelessWidget {
  final PhoneThread thread;

  const _MailPage({required this.thread});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final mail = thread.head as MailItemType;
    final sender = scope.profileOf(mail);
    final theme = Theme.of(context);
    final strings = StoryLanguage.of(context).strings;
    final from = mail.from ?? sender?.name ?? "";
    final recipients = [
      if (mail.to case final to?) "${strings.mailTo} $to",
      if (mail.cc case final cc?) "${strings.mailCc} $cc",
    ].join(" · ");
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TaggedText(mail.subject, style: theme.textTheme.titleLarge),
        const SizedBox(height: 16),
        _Header(avatar: scope.avatarOf(sender), name: from, detail: recipients, time: scope.clock(context, mail.time)),
        const Divider(height: 24),
        TaggedText(mail.text, style: theme.textTheme.bodyLarge),
        if (mail.image case final image?) _Photo(path: scope.image(image), caption: mail.imageTitle),
        for (final part in thread.parts)
          if (part.reply case final reply?)
            _Reply(
              title: strings.replySubject(_plain(mail.subject)),
              avatar: scope.avatarOf(scope.me),
              name: scope.me?.name ?? strings.you,
              text: reply,
            ),
      ],
    );
  }
}

class _Reply extends StatelessWidget {
  final String title;
  final String? avatar;
  final String name;
  final String text;

  const _Reply({required this.title, required this.avatar, required this.name, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(avatar: avatar, name: name, detail: title),
              const SizedBox(height: 8),
              Text(text, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

/* Feed */

class _PostCard extends StatelessWidget {
  final PhoneThread thread;

  /// In the feed: the post without its comments, and a tap opens it.
  final bool compact;

  const _PostCard({required this.thread, required this.compact});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final post = thread.head as PostItemType;
    final account = scope.profileOf(post);
    final theme = Theme.of(context);
    final strings = StoryLanguage.of(context).strings;
    final comments = [for (final part in thread.parts) part];
    final commentCount = (post.comments ?? 0) < comments.length ? comments.length : post.comments ?? 0;
    final muted = theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.outline);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(
          avatar: scope.avatarOf(account),
          name: account?.name ?? "",
          detail: [?account?.handle, if (post.time != null) scope.clock(context, post.time)].join(" · "),
          onTap: account == null ? null : () => scope.onOpen(profile: account.id),
        ),
        const SizedBox(height: 10),
        TaggedText(post.text, style: theme.textTheme.bodyLarge),
        if (post.image case final image?) _Photo(path: scope.image(image), caption: post.imageTitle, wide: true),
        const SizedBox(height: 10),
        // The counts wrap onto two lines at large text.
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Icon(Icons.favorite, size: 18, color: theme.colorScheme.error),
                Text(strings.likes(post.likes ?? 0), style: muted),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Icon(Icons.mode_comment_outlined, size: 18, color: theme.colorScheme.outline),
                Text(strings.comments(commentCount), style: muted),
              ],
            ),
          ],
        ),
        if (!compact && comments.isNotEmpty) ...[
          const Divider(height: 24),
          for (final part in comments) _Comment(part: part),
        ],
      ],
    );
    if (!compact) return body;
    return InkWell(
      onTap: () => scope.onOpen(id: thread.id, profile: _PhoneProfile.of(context)),
      child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: body),
    );
  }
}

class _Comment extends StatelessWidget {
  final PhonePart part;

  const _Comment({required this.part});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final item = part.item;
    final profile = item == null ? scope.me : scope.profileOf(item);
    final theme = Theme.of(context);
    final name = profile?.name ?? StoryLanguage.of(context).strings.you;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StoryAvatar(asset: scope.avatarOf(profile), name: name, radius: 14),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (item?.time case final time?)
                        TextSpan(
                          text: "  ${scope.clock(context, time)}",
                          style: TextStyle(color: theme.colorScheme.outline),
                        ),
                    ],
                  ),
                  style: theme.textTheme.labelMedium,
                ),
                Text(item?.getText() ?? part.reply ?? "", style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The profile a post was opened from, so back returns to it.
class _PhoneProfile extends InheritedWidget {
  final String profileId;

  const _PhoneProfile({required this.profileId, required super.child});

  static String? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_PhoneProfile>()?.profileId;

  @override
  bool updateShouldNotify(_PhoneProfile oldWidget) => oldWidget.profileId != profileId;
}

class _ProfilePage extends StatelessWidget {
  final String profileId;
  final ScrollController scroll;

  const _ProfilePage({super.key, required this.profileId, required this.scroll});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final profile = scope.controller.profileById(profileId);
    final theme = Theme.of(context);
    final strings = StoryLanguage.of(context).strings;
    final posts = scope.app.postsBy(profileId);
    return _PhoneProfile(
      profileId: profileId,
      child: ListView(
        controller: scroll,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Center(
            child: StoryAvatar(asset: scope.avatarOf(profile), name: profile?.name ?? profileId, radius: 40),
          ),
          const SizedBox(height: 12),
          Text(profile?.name ?? profileId, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
          if (profile?.handle case final handle?)
            Text(
              handle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline),
            ),
          if (profile?.bio case final bio?)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Text(bio, textAlign: TextAlign.center),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Text(strings.posts, style: theme.textTheme.titleSmall),
          ),
          const Divider(height: 1),
          for (final thread in posts) _PostCard(thread: thread, compact: true),
        ],
      ),
    );
  }
}

/* Notes */

class _NoteRow extends StatelessWidget {
  final PhoneThread thread;

  const _NoteRow({required this.thread});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final theme = Theme.of(context);
    final last = thread.entries.last;
    return InkWell(
      onTap: () => scope.onOpen(id: thread.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_plain(thread.title ?? ""), style: theme.textTheme.titleMedium, maxLines: 1),
            const SizedBox(height: 2),
            Text(
              [?thread.time, _plain(last.getText() ?? "").replaceAll("\n", " ")].join("  "),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _NotePage extends StatelessWidget {
  final PhoneThread thread;

  const _NotePage({required this.thread});

  @override
  Widget build(BuildContext context) {
    final scope = _PhoneScope.of(context);
    final theme = Theme.of(context);
    final date = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary);
    final parts = [(thread.head, null as String?), for (final part in thread.parts) (part.item, part.reply)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (thread.title case final title?) TaggedText(title, style: theme.textTheme.headlineSmall),
        for (final (item, reply) in parts) ...[
          if (item?.time case final time?)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text(time, style: date),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: item == null
                ? Text(reply ?? "", style: theme.textTheme.bodyLarge)
                : TaggedText(item.getText() ?? "", style: theme.textTheme.bodyLarge),
          ),
          if (item?.image case final image?) _Photo(path: scope.image(image), caption: item!.imageTitle),
        ],
      ],
    );
  }
}

/* Shared parts */

class _Header extends StatelessWidget {
  final String? avatar;
  final String name;
  final String detail;
  final String? time;
  final VoidCallback? onTap;

  const _Header({required this.avatar, required this.name, required this.detail, this.time, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StoryAvatar(asset: avatar, name: name, radius: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: theme.textTheme.titleSmall),
              if (detail.isNotEmpty)
                Text(detail, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
            ],
          ),
        ),
        if (time != null && time!.isNotEmpty) Text(time!, style: theme.textTheme.labelSmall),
      ],
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

class _Photo extends StatelessWidget {
  final String path;
  final String? caption;
  final bool wide;

  const _Photo({required this.path, this.caption, this.wide = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Builder(
      builder: (thumbnail) => Semantics(
        button: true,
        label: caption ?? StoryLanguage.of(context).strings.photo,
        child: GestureDetector(
          onTap: () => ImageViewerPage.open(context, path, caption: caption, from: thumbnail),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              path,
              width: wide ? double.infinity : 220,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A line over the app: who says it and what, tapped to go on.
class _LineCard extends StatelessWidget {
  final StoryController controller;
  final ItemType item;
  final VoidCallback onTap;

  const _LineCard({required this.controller, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final speaker = item is NarrationItemType ? null : controller.profileOf(item);
    final text = switch (item) {
      MediaItemType(:final caption) => caption ?? "",
      _ => item.getText() ?? "",
    };
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (speaker != null)
                Text(speaker.name, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
              TaggedText(
                text,
                style: item is NarrationItemType
                    ? StorySkin.of(context).narrationStyle.merge(theme.textTheme.bodyMedium)
                    : theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _plain(String text) => TextMarkup.plain(text);
