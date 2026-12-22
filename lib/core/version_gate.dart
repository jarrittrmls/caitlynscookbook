import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'firebase_providers.dart';
import 'json.dart';
import 'theme.dart';

/// What `config/app` in Firestore says about versions. Edit that document in
/// the Firebase console to make older copies of the app ask for an update,
/// e.g. after a change to how data is saved.
class AppConfig {
  const AppConfig({this.minBuild = 0, this.iosUrl, this.androidUrl, this.message});

  factory AppConfig.fromJson(Json j) => AppConfig(
        minBuild: readInt(j, 'minBuild') ?? 0,
        iosUrl: readStringOrNull(j, 'iosUrl'),
        androidUrl: readStringOrNull(j, 'androidUrl'),
        message: readStringOrNull(j, 'message'),
      );

  /// Builds below this (the number after "+" in pubspec.yaml) must update.
  final int minBuild;
  final String? iosUrl;
  final String? androidUrl;
  final String? message;
}

final appConfigProvider = FutureProvider<AppConfig>((ref) async {
  try {
    final doc = await ref.read(firestoreProvider).collection('config').doc('app').get();
    final data = doc.data();
    return data == null ? const AppConfig() : AppConfig.fromJson(data);
  } catch (_) {
    // Offline or unreadable: never lock someone out over the check itself.
    return const AppConfig();
  }
});

final appBuildProvider = FutureProvider<int>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return int.tryParse(info.buildNumber) ?? 0;
});

/// Shows "Please update" instead of the app when this build is older than
/// `config/app.minBuild`. Until both are known, the app shows as normal.
class VersionGate extends ConsumerWidget {
  const VersionGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final build = ref.watch(appBuildProvider);
    if (!config.hasValue || !build.hasValue) return child;
    if (build.requireValue >= config.requireValue.minBuild) return child;
    return _UpdateRequired(config: config.requireValue);
  }
}

class _UpdateRequired extends StatelessWidget {
  const _UpdateRequired({required this.config});

  final AppConfig config;

  String? get _storeUrl =>
      defaultTargetPlatform == TargetPlatform.iOS ? config.iosUrl : config.androidUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = _storeUrl;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Caitlyn's Cookbook", style: wordmarkStyle(size: 34, color: AppColors.brown)),
                const SizedBox(height: 24),
                Text(
                  'Time to update',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                Text(
                  config.message ??
                      'This version is out of date. Update the app to keep '
                          'your recipes, plan and list working.',
                  textAlign: TextAlign.center,
                ),
                if (url != null) ...[
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                    child: const Text('Update'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
