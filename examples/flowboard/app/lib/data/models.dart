/// A board column.
enum Status {
  todo('To do'),
  doing('Doing'),
  done('Done');

  const Status(this.label);

  /// Shown on screen.
  final String label;

  static Status parse(String name) => Status.values.byName(name);
}

final class User {
  const User({required this.id, required this.name, required this.email});

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as int,
    name: json['name'] as String,
    email: json['email'] as String,
  );

  final int id;
  final String name;
  final String email;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'email': email};
}

final class Item {
  const Item({required this.id, required this.text, required this.done});

  factory Item.fromJson(Map<String, dynamic> json) => Item(
    id: json['id'] as int,
    text: json['text'] as String,
    done: json['done'] as bool,
  );

  final int id;
  final String text;
  final bool done;

  Item copyWith({bool? done}) =>
      Item(id: id, text: text, done: done ?? this.done);
}

final class Task {
  const Task({
    required this.id,
    required this.title,
    required this.notes,
    required this.status,
    required this.position,
    required this.itemCount,
    required this.doneCount,
    this.items,
  });

  factory Task.fromJson(Map<String, dynamic> json) => Task(
    id: json['id'] as int,
    title: json['title'] as String,
    notes: json['notes'] as String,
    status: Status.parse(json['status'] as String),
    position: (json['position'] as num).toDouble(),
    itemCount: json['itemCount'] as int,
    doneCount: json['doneCount'] as int,
    items: (json['items'] as List<dynamic>?)
        ?.map((e) => Item.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  final int id;
  final String title;
  final String notes;
  final Status status;
  final double position;
  final int itemCount;
  final int doneCount;

  /// The checklist, when loaded (task detail).
  final List<Item>? items;

  /// Share of the checklist ticked, 0 when there is none.
  double get progress => itemCount == 0 ? 0 : doneCount / itemCount;

  Task copyWith({
    String? title,
    String? notes,
    Status? status,
    double? position,
    List<Item>? items,
  }) {
    final list = items ?? this.items;
    return Task(
      id: id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      position: position ?? this.position,
      itemCount: list?.length ?? itemCount,
      doneCount: list?.where((i) => i.done).length ?? doneCount,
      items: list,
    );
  }
}

final class Stats {
  const Stats({
    required this.donePerDay,
    required this.split,
    required this.focusToday,
    required this.focusWeek,
  });

  factory Stats.fromJson(Map<String, dynamic> json) => Stats(
    donePerDay: [
      for (final d in json['donePerDay'] as List<dynamic>)
        (
          day: DateTime.parse((d as Map<String, dynamic>)['day'] as String),
          count: d['count'] as int,
        ),
    ],
    split: {
      for (final e in (json['split'] as Map<String, dynamic>).entries)
        Status.parse(e.key): e.value as int,
    },
    focusToday: json['focusToday'] as int,
    focusWeek: json['focusWeek'] as int,
  );

  final List<({DateTime day, int count})> donePerDay;
  final Map<Status, int> split;
  final int focusToday;
  final int focusWeek;

  int get total => split.values.fold(0, (a, b) => a + b);
}
