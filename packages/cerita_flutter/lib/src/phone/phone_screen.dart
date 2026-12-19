import 'package:cerita_core/cerita_core.dart';
import 'package:flutter/material.dart';

import '../l10n/story_language.dart';
import '../story_controller.dart';
import '../story_setup.dart';
import 'phone_app_view.dart';

/// The Phone entry of the in-game menu (CE-14, presentation modes §1.4): the apps the story has opened, each on its
/// phone, reopened read-only with everything delivered so far.
class PhoneScreen extends StatelessWidget {
  final StoryController controller;
  final StorySetup setup;

  const PhoneScreen({super.key, required this.controller, required this.setup});

  static Future<void> open(BuildContext context, StoryController controller, StorySetup setup) async {
    controller.holdStory(true);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PhoneScreen(controller: controller, setup: setup),
        ),
      );
    } finally {
      controller.holdStory(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = StoryLanguage.of(context).strings;
    final apps = controller.phoneApps;
    return Scaffold(
      appBar: AppBar(title: Text(strings.phone)),
      body: ListView(
        children: [
          for (final app in apps)
            ListTile(
              leading: Icon(iconOf(app.mode)),
              title: Text(strings.appName(app.mode)),
              subtitle: app.owner == null
                  ? null
                  : Text(strings.phoneOf(controller.profileById(app.owner!)?.name ?? app.owner!)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PhoneAppView(controller: controller, setup: setup, app: app.key),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The icon of a phone app, in the Phone menu and on save slots.
  static IconData iconOf(SceneMode mode) => switch (mode) {
    SceneMode.mail => Icons.mail_outline,
    SceneMode.feed => Icons.dynamic_feed_outlined,
    SceneMode.notes => Icons.sticky_note_2_outlined,
    SceneMode.call => Icons.call_outlined,
    _ => Icons.chat_bubble_outline,
  };
}
