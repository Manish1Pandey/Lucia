import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';

/// Refetches stale server data ([CachedQuery.refetchStale]) when the app
/// comes back to the foreground and, with [online], when the network
/// comes back (TanStack Query's `refetchOnWindowFocus` and
/// `refetchOnReconnect`).
///
/// Put it once near the top of the app:
///
/// ```dart
/// runApp(RefetchOnResume(child: const App()));
/// ```
///
/// Only cells that a widget or effect follows, and whose data is stale,
/// fetch again. Nothing happens for apps without a [CachedQuery].
class RefetchOnResume extends StatefulWidget {
  /// Refetches on resume, and when [online] turns true.
  const RefetchOnResume({super.key, this.online, required this.child});

  /// Whether the network is reachable now, from your connectivity code;
  /// optional.
  final Readable<bool>? online;

  /// The app.
  final Widget child;

  @override
  State<RefetchOnResume> createState() => _RefetchOnResumeState();
}

class _RefetchOnResumeState extends State<RefetchOnResume>
    with WidgetsBindingObserver {
  void Function()? _stopOnline;
  bool _wasOnline = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _follow();
  }

  @override
  void didUpdateWidget(RefetchOnResume oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.online, widget.online)) {
      _stopOnline?.call();
      _follow();
    }
  }

  void _follow() {
    final online = widget.online;
    _stopOnline = null;
    if (online == null) return;
    _wasOnline = online.peek;
    void changed() {
      final now = online.peek;
      if (now && !_wasOnline) unawaited(CachedQuery.refetchStale());
      _wasOnline = now;
    }

    online.addListener(changed);
    _stopOnline = () => online.removeListener(changed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(CachedQuery.refetchStale());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopOnline?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
