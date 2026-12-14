import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../story_setup.dart';

/// The playtest log's entries in the developer panel and the admin sheet: how many events it holds, Copy, Share
/// (when the app gave [StorySetup.sharePlaytestLog]) and Clear (presentation modes §9.3). Shows nothing when
/// [StorySetup.playtestLog] is off.
class PlaytestLogTiles extends StatefulWidget {
  final StorySetup setup;

  const PlaytestLogTiles({super.key, required this.setup});

  @override
  State<PlaytestLogTiles> createState() => _PlaytestLogTilesState();
}

class _PlaytestLogTilesState extends State<PlaytestLogTiles> {
  int? _events;
  String? _status;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    final log = widget.setup.playtestLog;
    if (log == null) return;
    await widget.setup.observers?.flush();
    final events = await log.length;
    if (mounted) setState(() => _events = events);
  }

  /// The log with every queued event in it.
  Future<String> _export() async {
    await widget.setup.observers?.flush();
    return widget.setup.playtestLog!.export();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: await _export()));
    if (mounted) setState(() => _status = "Copied to the clipboard.");
  }

  Future<void> _share() async {
    await widget.setup.sharePlaytestLog!(await _export());
  }

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Clear the playtest log?"),
        content: const Text("Every event recorded on this device is removed."),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text("Cancel")),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text("Clear")),
        ],
      ),
    );
    if (sure != true) return;
    await widget.setup.observers?.flush();
    await widget.setup.playtestLog!.clear();
    if (!mounted) return;
    setState(() => _status = "Cleared.");
    await _count();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.setup.playtestLog == null) return const SizedBox.shrink();
    final events = _events;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title: const Text("Playtest log"),
          subtitle: Text(_status ?? (events == null ? "Reading..." : "$events events on this device.")),
        ),
        ListTile(
          leading: const Icon(Icons.copy_outlined),
          title: const Text("Copy"),
          enabled: (events ?? 0) > 0,
          onTap: _copy,
        ),
        if (widget.setup.sharePlaytestLog != null)
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text("Share"),
            enabled: (events ?? 0) > 0,
            onTap: _share,
          ),
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: const Text("Clear"),
          enabled: (events ?? 0) > 0,
          onTap: _clear,
        ),
      ],
    );
  }
}
