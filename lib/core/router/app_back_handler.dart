import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app_router.dart';

/// Lets the back handler show "press back again" from outside any screen.
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

final appBackHandlerProvider = Provider<AppBackHandler>((ref) {
  return AppBackHandler(ref.watch(appRouterProvider), appMessengerKey);
});

/// The phone's back button / back gesture.
///
/// Menus, tabs and dashboard cards open pages with context.go(), which replaces
/// the current page, so the router has nothing to go back to and Android would
/// close the app. Instead, back:
///   1. closes an open dialog / sheet, or a page opened on top of another
///      (a detail or form page returns to its list), as before;
///   2. from any menu page, goes straight to the user's home screen;
///   3. on the home screen, asks for a second back within 2 seconds to exit.
///
/// AndroidManifest.xml sets enableOnBackInvokedCallback="false" so Android
/// always asks the app about back instead of closing it by itself.
class AppBackHandler extends RootBackButtonDispatcher {
  AppBackHandler(this._router, this._messengerKey);

  final GoRouter _router;
  final GlobalKey<ScaffoldMessengerState> _messengerKey;

  static const _exitWindow = Duration(seconds: 2);

  static const _homes = {
    R.dashboard, R.agentHome, R.supervisorHome, R.retailerHome,
    R.superAdmin, R.saDashboard,
  };

  DateTime? _firstBackAt;

  /// The user's home for [path]; null for sign-in / setup pages.
  static String? _homeFor(String path) {
    if (_homes.contains(path)) return path;
    if (path.startsWith('/t/')) return R.dashboard;
    if (path.startsWith('/a/')) return R.agentHome;
    if (path.startsWith('/s/')) return R.supervisorHome;
    if (path.startsWith('/sa/')) return R.superAdmin;
    return null;
  }

  @override
  Future<bool> didPopRoute() async {
    try {
      // Dialogs and sheets open on the root navigator, above every page.
      final root = _router.routerDelegate.navigatorKey.currentState;
      if (root != null && root.canPop()) return await root.maybePop();
      if (await super.didPopRoute()) return true;
    } catch (e, st) {
      // An error here would otherwise make Flutter close the app.
      FlutterError.reportError(FlutterErrorDetails(
          exception: e, stack: st, library: 'app back handler'));
    }

    final path = _router.routerDelegate.currentConfiguration.uri.path;
    final home = _homeFor(path);
    if (home != null && !_homes.contains(path)) {
      _firstBackAt = null;
      _router.go(home);
      return true;
    }
    return !_shouldExit();
  }

  bool _shouldExit() {
    final now = DateTime.now();
    final first = _firstBackAt;
    if (first != null && now.difference(first) < _exitWindow) return true;
    _firstBackAt = now;
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Press back again to close the app'),
        behavior: SnackBarBehavior.floating,
        duration: _exitWindow,
      ));
    return false;
  }

  // ── Android's newer back system ───────────────────────────────────────────
  // Second safeguard, for an Android version that ignores the manifest setting
  // above: there Flutter must say that the app handles back, and by default it
  // only does so while a page can be popped, never for a go() page.
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool _claimBack(NavigationNotification _) {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.detached) {
      SystemNavigator.setFrameworkHandlesBack(true);
    }
    return true;
  }

  /// For MaterialApp.onNavigationNotification; null keeps Flutter's default.
  static NotificationListenerCallback<NavigationNotification>?
      get onNavigationNotification => _isAndroid ? _claimBack : null;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (_isAndroid && state == AppLifecycleState.resumed) {
      SystemNavigator.setFrameworkHandlesBack(true);
    }
  }
}
