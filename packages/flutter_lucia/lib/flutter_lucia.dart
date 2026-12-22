/// Flutter widgets for Lucia: [Scope] provides stores, [Watch] rebuilds
/// when what it read changes, [React] runs side effects. Re-exports
/// `package:lucia`, so one import is enough. Also re-exports `FileStorage`
/// and the rolling file log except on web; on web they are
/// simply absent (a conditional export), so web builds are unaffected.
library;

export 'package:lucia/lucia.dart';
export 'package:lucia/file_storage.dart'
    if (dart.library.js_interop) 'no_storage.dart';
export 'package:lucia/file_log.dart' if (dart.library.js_interop) 'no_log.dart';

export 'src/scope.dart'
    show LuciaContext, RefOverride, Scope, ScopeLink, StoreRefOf;
export 'src/text_cell.dart' show StoreTextFields, TextCell, ValidateOn;
export 'src/forms.dart' show FormCells, LuciaLocaleTag, Validators;
export 'src/watch.dart' show React, ReadableListenable, Watch;
export 'src/log_view.dart'
    show
        LogViewEntry,
        LuciaLogBuffer,
        LuciaLogOverlay,
        LuciaLogView,
        LuciaLogViewTheme;
export 'src/services.dart'
    show LuciaRouteObserver, catchErrors, debugResetCatchErrors;
export 'src/watch_widget.dart'
    show
        ListenableWatch,
        ValueListenableWatch,
        WatchStatefulWidget,
        WatchWidget;
export 'src/cells_state.dart' show CellsState;
export 'src/watch_paint.dart' show WatchPaint;
export 'src/screen.dart' show LuciaScreen;
export 'src/owned.dart' show owned;
export 'src/watch_when.dart' show WatchWhen;
export 'src/restore.dart' show Restore, RestoreStores;
export 'src/refetch.dart' show RefetchOnResume;
export 'src/async_refresh.dart' show AsyncRefresh;
export 'src/cell_builder.dart' show CellBuilder;
export 'src/watch_text.dart' show WatchText;
