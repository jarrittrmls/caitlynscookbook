import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/version_gate.dart';

class CookbookApp extends ConsumerStatefulWidget {
  const CookbookApp({super.key});

  @override
  ConsumerState<CookbookApp> createState() => _CookbookAppState();
}

class _CookbookAppState extends ConsumerState<CookbookApp> {
  late final AppLifecycleListener _lifecycle;
  DateTime? _hiddenAt;

  /// Coming back to the app after this long reloads its data quietly, so
  /// changes made on another phone show up without pulling to refresh.
  static const _staleAfter = Duration(minutes: 5);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onShow: () {
        final hiddenAt = _hiddenAt;
        _hiddenAt = null;
        if (hiddenAt == null ||
            DateTime.now().difference(hiddenAt) < _staleAfter) {
          return;
        }
        // Reloading the session reloads everything built on it (recipes,
        // plan, list), and picks up household changes such as someone
        // joining, or this person being removed.
        ref.invalidate(sessionProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: "Caitlyn's Cookbook",
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(routerProvider),
      // Older builds ask for an update when config/app says so.
      builder: (context, child) => VersionGate(child: child ?? const SizedBox.shrink()),
    );
  }
}
