import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'funnel.dart';

/// The iOS Firebase app config from the git-ignored `firebase_options.json`, passed with `--dart-define-from-file`
/// like the RevenueCat keys. Empty in a build without it. Android reads `android/app/google-services.json` instead,
/// since Firebase Analytics there needs the app id in the app's resources.
abstract final class _Ios {
  static const projectId = String.fromEnvironment("FIREBASE_PROJECT_ID");
  static const senderId = String.fromEnvironment("FIREBASE_SENDER_ID");
  static const apiKey = String.fromEnvironment("FIREBASE_IOS_API_KEY");
  static const appId = String.fromEnvironment("FIREBASE_IOS_APP_ID");

  static FirebaseOptions? get options => projectId.isEmpty || apiKey.isEmpty || appId.isEmpty
      ? null
      : const FirebaseOptions(
          apiKey: apiKey,
          appId: appId,
          messagingSenderId: senderId,
          projectId: projectId,
          iosBundleId: "id.twk.lastseen",
        );
}

/// Sends funnel events to Firebase Analytics.
class FirebaseFunnelSink implements FunnelSink {
  final FirebaseAnalytics _analytics;

  FirebaseFunnelSink._(this._analytics);

  /// Starts Firebase and returns a sink, or null when analytics is off: a debug or tester build, a build without the
  /// config, or Firebase failing to start. Analytics is never why the game doesn't open.
  static Future<FirebaseFunnelSink?> start({required bool tester}) async {
    if (kDebugMode || tester || kIsWeb) return null;
    final FirebaseOptions? options;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        options = null; // From google-services.json. Without it, initializeApp throws below.
      case TargetPlatform.iOS:
        options = _Ios.options;
        if (options == null) return null;
      default:
        return null;
    }
    try {
      await Firebase.initializeApp(options: options);
      return FirebaseFunnelSink._(FirebaseAnalytics.instance);
    } on Object catch (error) {
      debugPrint("Analytics is off: Firebase didn't start ($error)");
      return null;
    }
  }

  @override
  Future<void> log(String name, Map<String, Object> parameters) =>
      _analytics.logEvent(name: name, parameters: parameters);
}
