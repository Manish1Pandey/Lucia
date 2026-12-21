import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

/// The task columns, in board order.
const statuses = ['todo', 'doing', 'done'];

/// Flowboard's SQLite database.
final class Db {
  Db.open(String path) : _db = sqlite3.open(path) {
    _db
      ..execute('PRAGMA journal_mode = WAL')
      ..execute('PRAGMA foreign_keys = ON')
      ..execute(_schema);
  }

  Db.memory() : _db = sqlite3.openInMemory() {
    _db
      ..execute('PRAGMA foreign_keys = ON')
      ..execute(_schema);
  }

  final Database _db;

  static const _schema = '''
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  email TEXT NOT NULL UNIQUE COLLATE NOCASE,
  pass_hash TEXT NOT NULL,
  salt TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS tasks (
  id INTEGER PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  notes TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL CHECK (status IN ('todo', 'doing', 'done')),
  position REAL NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  done_at TEXT
);
CREATE INDEX IF NOT EXISTS tasks_user ON tasks(user_id, status, position);
CREATE TABLE IF NOT EXISTS items (
  id INTEGER PRIMARY KEY,
  task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  done INTEGER NOT NULL DEFAULT 0,
  position INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS focus (
  id INTEGER PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  task_id INTEGER REFERENCES tasks(id) ON DELETE SET NULL,
  minutes INTEGER NOT NULL,
  ended_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY,
  user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  params TEXT NOT NULL,
  at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS logs (
  id INTEGER PRIMARY KEY,
  user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  level TEXT NOT NULL,
  tag TEXT,
  message TEXT NOT NULL,
  at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS crashes (
  id INTEGER PRIMARY KEY,
  user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
  error TEXT NOT NULL,
  stack TEXT,
  reason TEXT,
  fatal INTEGER NOT NULL,
  context TEXT NOT NULL,
  at TEXT NOT NULL
);
''';

  /// The time source (tests set a fixed one).
  DateTime Function() clock = DateTime.now;

  String now() => clock().toUtc().toIso8601String();

  void close() => _db.close();

  /// Runs [body] in one transaction.
  T transaction<T>(T Function() body) {
    _db.execute('BEGIN');
    try {
      final result = body();
      _db.execute('COMMIT');
      return result;
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  // ------------------------------------------------------------------ users

  Map<String, Object?>? userByEmail(String email) =>
      _one('SELECT * FROM users WHERE email = ?', [email]);

  Map<String, Object?>? userById(int id) =>
      _one('SELECT * FROM users WHERE id = ?', [id]);

  int addUser(String name, String email, String hash, String salt) {
    _db.execute(
      'INSERT INTO users (name, email, pass_hash, salt, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [name, email, hash, salt, now()],
    );
    return _db.lastInsertRowId;
  }

  void renameUser(int id, String name) =>
      _db.execute('UPDATE users SET name = ? WHERE id = ?', [name, id]);

  static Map<String, Object?> userJson(Map<String, Object?> row) => {
    'id': row['id'],
    'name': row['name'],
    'email': row['email'],
  };

  // ------------------------------------------------------------------ sessions

  void addSession(String tokenHash, int userId) => _db.execute(
    'INSERT INTO sessions (token_hash, user_id, created_at) VALUES (?, ?, ?)',
    [tokenHash, userId, now()],
  );

  int? sessionUser(String tokenHash) =>
      _one('SELECT user_id FROM sessions WHERE token_hash = ?', [
            tokenHash,
          ])?['user_id']
          as int?;

  void removeSession(String tokenHash) =>
      _db.execute('DELETE FROM sessions WHERE token_hash = ?', [tokenHash]);

  // ------------------------------------------------------------------ tasks

  List<Map<String, Object?>> tasks(int userId, {String? status, String? q}) {
    final where = ['t.user_id = ?'];
    final args = <Object?>[userId];
    if (status != null) {
      where.add('t.status = ?');
      args.add(status);
    }
    if (q != null && q.trim().isNotEmpty) {
      where.add("(t.title LIKE ? ESCAPE '\\' OR t.notes LIKE ? ESCAPE '\\')");
      final like = '%${_escapeLike(q.trim())}%';
      args
        ..add(like)
        ..add(like);
    }
    final rows = _db.select('''
SELECT t.*,
  (SELECT COUNT(*) FROM items i WHERE i.task_id = t.id) AS item_count,
  (SELECT COUNT(*) FROM items i WHERE i.task_id = t.id AND i.done = 1) AS done_count
FROM tasks t WHERE ${where.join(' AND ')}
ORDER BY CASE t.status WHEN 'todo' THEN 0 WHEN 'doing' THEN 1 ELSE 2 END, t.position, t.id
''', args);
    return [for (final r in rows) _taskJson(r)];
  }

  Map<String, Object?>? task(int userId, int id) {
    final row = _one(
      '''
SELECT t.*,
  (SELECT COUNT(*) FROM items i WHERE i.task_id = t.id) AS item_count,
  (SELECT COUNT(*) FROM items i WHERE i.task_id = t.id AND i.done = 1) AS done_count
FROM tasks t WHERE t.id = ? AND t.user_id = ?''',
      [id, userId],
    );
    if (row == null) return null;
    return {
      ..._taskJson(row),
      'items': [
        for (final i in _db.select(
          'SELECT * FROM items WHERE task_id = ? ORDER BY position, id',
          [id],
        ))
          _itemJson(i),
      ],
    };
  }

  int addTask(int userId, String title, String notes, String status) {
    final last =
        _one(
              'SELECT MAX(position) AS p FROM tasks WHERE user_id = ? AND status = ?',
              [userId, status],
            )?['p']
            as num?;
    final at = now();
    _db.execute(
      'INSERT INTO tasks (user_id, title, notes, status, position, created_at, '
      'updated_at, done_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        userId,
        title,
        notes,
        status,
        (last ?? 0) + 1,
        at,
        at,
        status == 'done' ? at : null,
      ],
    );
    return _db.lastInsertRowId;
  }

  /// Changes the given fields. Moving into "done" stamps `done_at`;
  /// moving out clears it.
  void updateTask(int userId, int id, Map<String, Object?> fields) {
    final sets = <String>[];
    final args = <Object?>[];
    fields.forEach((key, value) {
      sets.add('$key = ?');
      args.add(value);
    });
    final status = fields['status'];
    if (status != null) {
      sets.add(
        "done_at = CASE WHEN ? = 'done' THEN COALESCE(done_at, ?) ELSE NULL END",
      );
      args
        ..add(status)
        ..add(now());
    }
    sets.add('updated_at = ?');
    args
      ..add(now())
      ..add(id)
      ..add(userId);
    _db.execute(
      'UPDATE tasks SET ${sets.join(', ')} WHERE id = ? AND user_id = ?',
      args,
    );
  }

  bool deleteTask(int userId, int id) {
    _db.execute('DELETE FROM tasks WHERE id = ? AND user_id = ?', [id, userId]);
    return _db.updatedRows > 0;
  }

  // ------------------------------------------------------------------ items

  /// The task the item belongs to, if it is the user's.
  int? itemTask(int userId, int itemId) =>
      _one(
            'SELECT i.task_id FROM items i JOIN tasks t ON t.id = i.task_id '
            'WHERE i.id = ? AND t.user_id = ?',
            [itemId, userId],
          )?['task_id']
          as int?;

  Map<String, Object?> addItem(int taskId, String text) {
    final last =
        _one('SELECT MAX(position) AS p FROM items WHERE task_id = ?', [
              taskId,
            ])?['p']
            as int?;
    _db.execute(
      'INSERT INTO items (task_id, text, position) VALUES (?, ?, ?)',
      [taskId, text, (last ?? 0) + 1],
    );
    return item(_db.lastInsertRowId)!;
  }

  Map<String, Object?>? item(int id) {
    final row = _one('SELECT * FROM items WHERE id = ?', [id]);
    return row == null ? null : _itemJson(row);
  }

  void updateItem(int id, {String? text, bool? done}) {
    if (text != null) {
      _db.execute('UPDATE items SET text = ? WHERE id = ?', [text, id]);
    }
    if (done != null) {
      _db.execute('UPDATE items SET done = ? WHERE id = ?', [
        if (done) 1 else 0,
        id,
      ]);
    }
  }

  void deleteItem(int id) =>
      _db.execute('DELETE FROM items WHERE id = ?', [id]);

  // ------------------------------------------------------------------ focus, stats

  void addFocus(int userId, int? taskId, int minutes) => _db.execute(
    'INSERT INTO focus (user_id, task_id, minutes, ended_at) VALUES (?, ?, ?, ?)',
    [userId, taskId, minutes, now()],
  );

  /// Done per day for the last 7 local days (oldest first), the status
  /// split, and focus minutes today and over the last 7 days.
  /// [offset] is the client's UTC offset.
  Map<String, Object?> stats(int userId, Duration offset, DateTime nowUtc) {
    final localNow = nowUtc.add(offset);
    final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
    final days = [
      for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i)),
    ];
    String dayOf(String iso) {
      final local = DateTime.parse(iso).toUtc().add(offset);
      return DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).toIso8601String().substring(0, 10);
    }

    final doneCounts = {
      for (final d in days) d.toIso8601String().substring(0, 10): 0,
    };
    final since = days.first.subtract(offset).toIso8601String();
    for (final row in _db.select(
      "SELECT done_at FROM tasks WHERE user_id = ? AND status = 'done' AND done_at >= ?",
      [userId, since],
    )) {
      final day = dayOf(row['done_at'] as String);
      if (doneCounts.containsKey(day)) doneCounts[day] = doneCounts[day]! + 1;
    }

    final split = {for (final s in statuses) s: 0};
    for (final row in _db.select(
      'SELECT status, COUNT(*) AS n FROM tasks WHERE user_id = ? GROUP BY status',
      [userId],
    )) {
      split[row['status'] as String] = row['n'] as int;
    }

    var focusToday = 0;
    var focusWeek = 0;
    final todayKey = today.toIso8601String().substring(0, 10);
    for (final row in _db.select(
      'SELECT minutes, ended_at FROM focus WHERE user_id = ? AND ended_at >= ?',
      [userId, since],
    )) {
      final minutes = row['minutes'] as int;
      focusWeek += minutes;
      if (dayOf(row['ended_at'] as String) == todayKey) focusToday += minutes;
    }

    return {
      'donePerDay': [
        for (final e in doneCounts.entries) {'day': e.key, 'count': e.value},
      ],
      'split': split,
      'focusToday': focusToday,
      'focusWeek': focusWeek,
    };
  }

  // ------------------------------------------------------------------ telemetry

  void addEvents(int? userId, List<Map<String, Object?>> events) {
    for (final e in events) {
      _db.execute(
        'INSERT INTO events (user_id, name, params, at) VALUES (?, ?, ?, ?)',
        [userId, e['name'], jsonEncode(e['params'] ?? {}), e['at'] ?? now()],
      );
    }
  }

  void addLogs(int? userId, List<Map<String, Object?>> lines) {
    for (final l in lines) {
      _db.execute(
        'INSERT INTO logs (user_id, level, tag, message, at) VALUES (?, ?, ?, ?, ?)',
        [userId, l['level'], l['tag'], l['message'], l['time'] ?? now()],
      );
    }
  }

  void addCrash(int? userId, Map<String, Object?> c) => _db.execute(
    'INSERT INTO crashes (user_id, error, stack, reason, fatal, context, at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      userId,
      c['error'],
      c['stack'],
      c['reason'],
      if (c['fatal'] == true) 1 else 0,
      jsonEncode(c['context'] ?? {}),
      now(),
    ],
  );

  List<Map<String, Object?>> events(int userId) => [
    for (final r in _db.select(
      'SELECT name, params, at FROM events WHERE user_id = ? ORDER BY id',
      [userId],
    ))
      {
        'name': r['name'],
        'params': jsonDecode(r['params'] as String),
        'at': r['at'],
      },
  ];

  List<Map<String, Object?>> crashes(int userId) => [
    for (final r in _db.select(
      'SELECT error, reason, fatal, context, at FROM crashes WHERE user_id = ? ORDER BY id',
      [userId],
    ))
      {
        'error': r['error'],
        'reason': r['reason'],
        'fatal': r['fatal'] == 1,
        'context': jsonDecode(r['context'] as String),
        'at': r['at'],
      },
  ];

  int logCount(int userId) =>
      _one('SELECT COUNT(*) AS n FROM logs WHERE user_id = ?', [userId])!['n']!
          as int;

  // ------------------------------------------------------------------ helpers

  Map<String, Object?>? _one(String sql, List<Object?> args) {
    final rows = _db.select(sql, args);
    return rows.isEmpty ? null : Map.of(rows.first);
  }

  static String _escapeLike(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  static Map<String, Object?> _taskJson(Map<String, Object?> r) => {
    'id': r['id'],
    'title': r['title'],
    'notes': r['notes'],
    'status': r['status'],
    'position': (r['position'] as num).toDouble(),
    'createdAt': r['created_at'],
    'updatedAt': r['updated_at'],
    'doneAt': r['done_at'],
    'itemCount': r['item_count'],
    'doneCount': r['done_count'],
  };

  static Map<String, Object?> _itemJson(Map<String, Object?> r) => {
    'id': r['id'],
    'text': r['text'],
    'done': r['done'] == 1,
  };
}
