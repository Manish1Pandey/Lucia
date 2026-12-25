import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';

bool _catching = false;

/// Sends Flutter framework errors and uncaught async errors to
/// `Lucia.crashes` and `Lucia.logger` (FR-48). Call once in `main`,
/// after setting `Lucia.crashes`. Flutter's own error output is kept.
///
/// Framework errors (a build or layout failure) are recorded as non-fatal
/// unless [flutterErrorsFatal]; uncaught async errors as fatal.
///
/// ```dart
/// void main() {
///   WidgetsFlutterBinding.ensureInitialized();
///   Lucia.crashes = MyCrashes();
///   catchErrors();
///   runApp(const App());
/// }
/// ```
void catchErrors({bool flutterErrorsFatal = false}) {
  if (_catching) return;
  _catching = true;
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    previousFlutter?.call(details);
    Lucia.recordError(
      details.exception,
      details.stack ?? StackTrace.empty,
      fatal: flutterErrorsFatal,
      reason: details.context?.toDescription() ?? 'Flutter error',
      context: {if (details.library != null) 'library': details.library},
    );
  };
  final dispatcher = PlatformDispatcher.instance;
  final previousPlatform = dispatcher.onError;
  dispatcher.onError = (error, stackTrace) {
    Lucia.recordError(error, stackTrace, fatal: true, reason: 'Uncaught error');
    return previousPlatform?.call(error, stackTrace) ?? true;
  };
}

/// Undoes [catchErrors] for tests: the next call installs the handlers
/// again. Not for app code.
@visibleForTesting
void debugResetCatchErrors() => _catching = false;

/// Reports screen views to `Lucia.screen` (FR-49): analytics, a crash
/// breadcrumb and a log line. Add it to `navigatorObservers`.
///
/// The screen name is, in order: [nameOf] (when it returns a name), the
/// route's name, or for an unnamed route the type of the page widget it
/// shows (`DetailScreen`), found after the route's first frame.
class LuciaRouteObserver extends NavigatorObserver {
  /// Creates the observer. [nameOf] can name routes your own way.
  LuciaRouteObserver({this.nameOf});

  /// Optional custom naming; return null to use the default.
  final String? Function(Route<Object?> route)? nameOf;

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) =>
      _show(route);

  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) {
    // `replaceRouteBelow` swaps a page under the top one: not on screen,
    // so not a screen view (it is reported when it shows, on a pop).
    if (newRoute != null && newRoute.isCurrent) _show(newRoute);
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) {
    // Closing a dialog or sheet over the page last reported is not a new
    // screen view; closing one that brings back a different page is.
    if (previousRoute is PageRoute<Object?> &&
        !identical(previousRoute, _last?.target)) {
      _show(previousRoute);
    }
  }

  /// The page route reported last, so a dialog closing over it is skipped.
  WeakReference<Route<Object?>>? _last;

  void _show(Route<Object?>? route) {
    if (route is! PageRoute<Object?>) return; // dialogs, sheets: not screens
    _last = WeakReference(route);
    final name = nameOf?.call(route) ?? route.settings.name;
    if (name != null) {
      Lucia.screen(name);
      return;
    }
    final known = _pageNames[route];
    if (known != null) {
      Lucia.screen(known);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final found = _pageWidgetType(route.subtreeContext);
      final screen = found ?? route.runtimeType.toString();
      _pageNames[route] = screen;
      Lucia.screen(screen);
    });
  }

  final Expando<String> _pageNames = Expando('lucia screen names');

  /// The first widget below the route's frame that the app wrote: the
  /// first [StatelessWidget] or [StatefulWidget] that is not a [Builder].
  static String? _pageWidgetType(BuildContext? context) {
    if (context == null || !context.mounted) return null;
    String? found;
    void visit(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if ((widget is StatelessWidget || widget is StatefulWidget) &&
          widget is! Builder) {
        found = widget.runtimeType.toString();
        return;
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }
}
