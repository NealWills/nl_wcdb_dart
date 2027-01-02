import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

class ItemModel implements NlWcdbModel {
  ItemModel({
    this.id = 0,
    this.name = '',
    this.score = 0.0,
    this.active = false,
    this.createdAt,
  });

  int id;
  String name;
  double score;
  bool active;
  DateTime? createdAt;
}

class ItemDefinition extends NlWcdbModelDefinition<ItemModel> {
  const ItemDefinition();

  @override
  String get tableName => 'item';

  @override
  List<NlWcdbColumn> get columns => const <NlWcdbColumn>[
    NlWcdbColumn('id', NlWcdbColumnType.integer, primaryKey: true, autoIncrement: true),
    NlWcdbColumn('name', NlWcdbColumnType.text, notNull: true),
    NlWcdbColumn('score', NlWcdbColumnType.real),
    NlWcdbColumn('active', NlWcdbColumnType.integer),
    NlWcdbColumn('created_at', NlWcdbColumnType.integer),
  ];

  @override
  List<NlWinqCreateIndex> get indexes => <NlWinqCreateIndex>[
    NlWinqCreateIndex('idx_item_name', 'item', <String>['name']),
  ];

  @override
  Map<String, Object?> toMap(ItemModel model) => <String, Object?>{
    if (model.id != 0) 'id': model.id,
    'name': model.name,
    'score': model.score,
    'active': model.active ? 1 : 0,
    'created_at': model.createdAt?.millisecondsSinceEpoch,
  };

  @override
  ItemModel fromMap(Map<String, Object?> row) => ItemModel(
    id: (row['id'] as num?)?.toInt() ?? 0,
    name: row['name'] as String? ?? '',
    score: (row['score'] as num?)?.toDouble() ?? 0.0,
    active: (row['active'] as int? ?? 0) != 0,
    createdAt: row['created_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
  );
}

class UnregisteredModel implements NlWcdbModel {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('nl_wcdb');
  final List<MethodCall> log = <MethodCall>[];
  Object? Function(MethodCall call)? reply;

  setUp(() {
    log.clear();
    reply = (MethodCall call) => call.method == 'open' ? 1 : null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          log.add(call);
          return reply?.call(call);
        });
    NlWcdbModels.register(const ItemDefinition());
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<NlWcdbDatabase> openDatabase() => NlWcdb.open('/tmp/model.db');

  group('conditions', () {
    const NlWcdbNumColumnRef<int> id = NlWcdbNumColumnRef<int>('id');
    const NlWcdbTextColumnRef name = NlWcdbTextColumnRef('name');
    const NlWcdbColumnRef<bool> active = NlWcdbColumnRef<bool>('active');
    const NlWcdbDateTimeColumnRef createdAt = NlWcdbDateTimeColumnRef('created_at');

    test('equality uses equals and binds the value', () {
      final NlWcdbCondition condition = id.equals(5);
      expect(condition.sql, 'id = ?');
      expect(condition.arguments, <Object?>[5]);
      expect(id.notEquals(5).sql, 'id <> ?');
    });

    test('null checks carry no arguments', () {
      expect(id.isNull().sql, 'id IS NULL');
      expect(id.isNull().arguments, isEmpty);
      expect(id.isNotNull().sql, 'id IS NOT NULL');
    });

    test('inList binds every value; empty list matches nothing', () {
      final NlWcdbCondition condition = id.inList(<int>[1, 2, 3]);
      expect(condition.sql, 'id IN (?, ?, ?)');
      expect(condition.arguments, <Object?>[1, 2, 3]);
      expect(id.inList(<int>[]).sql, '0 = 1');
    });

    test('numeric comparisons and between', () {
      expect(id.greaterThan(3).sql, 'id > ?');
      expect(id.greaterThanOrEqual(3).sql, 'id >= ?');
      expect(id.lessThan(3).sql, 'id < ?');
      expect(id.lessThanOrEqual(3).sql, 'id <= ?');
      final NlWcdbCondition between = id.between(1, 9);
      expect(between.sql, 'id BETWEEN ? AND ?');
      expect(between.arguments, <Object?>[1, 9]);
    });

    test('like binds the pattern', () {
      final NlWcdbCondition condition = name.like('a%');
      expect(condition.sql, 'name LIKE ?');
      expect(condition.arguments, <Object?>['a%']);
    });

    test('bool binds as 0/1 and DateTime as epoch milliseconds', () {
      expect(active.equals(true).arguments, <Object?>[1]);
      expect(active.equals(false).arguments, <Object?>[0]);
      final DateTime moment = DateTime.fromMillisecondsSinceEpoch(1234);
      expect(createdAt.equals(moment).arguments, <Object?>[1234]);
      expect(createdAt.greaterThan(moment).arguments, <Object?>[1234]);
      expect(createdAt.lessThan(moment).sql, 'created_at < ?');
    });

    test('and/or combine fragments and arguments in order', () {
      final NlWcdbCondition condition = id.greaterThan(1) & name.equals('a');
      expect(condition.sql, '(id > ?) AND (name = ?)');
      expect(condition.arguments, <Object?>[1, 'a']);
      final NlWcdbCondition or = id.equals(1) | id.equals(2);
      expect(or.sql, '(id = ?) OR (id = ?)');
      expect(or.arguments, <Object?>[1, 2]);
    });

    test('order terms render asc and desc', () {
      expect(id.asc().sql, 'id ASC');
      expect(id.desc().sql, 'id DESC');
    });
  });

  group('registry', () {
    test('definitionOf returns the registered definition', () {
      expect(NlWcdbModels.definitionOf<ItemModel>().tableName, 'item');
    });

    test('definitionOf throws for an unregistered model', () {
      expect(
        () => NlWcdbModels.definitionOf<UnregisteredModel>(),
        throwsStateError,
      );
    });
  });

  group('model API', () {
    test('createTableOf sends if-not-exists DDL and indexes', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.createTableOf<ItemModel>();
      expect(
        log.map((MethodCall call) => call.arguments['sql']).toList(),
        <String>[
          'CREATE TABLE IF NOT EXISTS item ('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'name TEXT NOT NULL, '
              'score REAL, '
              'active INTEGER, '
              'created_at INTEGER)',
          'CREATE INDEX IF NOT EXISTS idx_item_name ON item(name)',
        ],
      );
    });

    test('insert encodes the model and omits an unset autoincrement id', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.insertModel(
        ItemModel(
          name: 'a',
          score: 1.5,
          active: true,
          createdAt: DateTime.fromMillisecondsSinceEpoch(999),
        ),
      );
      final MethodCall call =
          log.where((MethodCall c) => c.method == 'insertMany').single;
      expect(call.arguments['table'], 'item');
      expect(call.arguments['columns'], <String>[
        'name',
        'score',
        'active',
        'created_at',
      ]);
      expect(call.arguments['rows'], <Object?>[
        <Object?>['a', 1.5, 1, 999],
      ]);
    });

    test('insert keeps an explicit id', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.insertModel(ItemModel(id: 7, name: 'a'));
      final MethodCall call =
          log.where((MethodCall c) => c.method == 'insertMany').single;
      expect(call.arguments['columns'], contains('id'));
      expect((call.arguments['rows'] as List<Object?>).first, contains(7));
    });

    test('insertAll sends one batch call', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.insertAll(<ItemModel>[
        ItemModel(name: 'a'),
        ItemModel(name: 'b'),
      ]);
      final MethodCall call =
          log.where((MethodCall c) => c.method == 'insertMany').single;
      expect((call.arguments['rows'] as List<Object?>).length, 2);
    });

    test('objects builds typed SQL and decodes models', () async {
      final NlWcdbDatabase db = await openDatabase();
      reply = (MethodCall call) {
        if (call.method == 'open') {
          return 1;
        }
        if (call.method == 'query' &&
            (call.arguments['sql'] as String).startsWith('SELECT')) {
          return <Object?>[
            <Object?, Object?>{
              'id': 3,
              'name': 'a',
              'score': 2.5,
              'active': 1,
              'created_at': 1234,
            },
          ];
        }
        return null;
      };
      const NlWcdbNumColumnRef<int> id = NlWcdbNumColumnRef<int>('id');
      final List<ItemModel> models = await db.objects<ItemModel>(
        where: id.greaterThan(0),
        orderBy: <NlWcdbOrder>[id.asc()],
        limit: 10,
        offset: 5,
      );
      final MethodCall call = log.last;
      expect(
        call.arguments['sql'],
        'SELECT * FROM item WHERE id > ? ORDER BY id ASC LIMIT 10 OFFSET 5',
      );
      expect(call.arguments['arguments'], <Object?>[0]);
      expect(models.single.id, 3);
      expect(models.single.active, isTrue);
      expect(models.single.createdAt, DateTime.fromMillisecondsSinceEpoch(1234));
    });

    test('update encodes values and forwards the condition', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      const NlWcdbNumColumnRef<int> id = NlWcdbNumColumnRef<int>('id');
      await db.updateModel(ItemModel(id: 3, name: 'b', active: true), where: id.equals(3));
      final MethodCall call =
          log.where((MethodCall c) => c.method == 'execute').last;
      expect(
        call.arguments['sql'],
        'UPDATE item SET id = ?, name = ?, score = ?, active = ?, created_at = ? '
        'WHERE id = ?',
      );
      expect(call.arguments['arguments'], <Object?>[3, 'b', 0.0, 1, null, 3]);
    });

    test('delete forwards the condition', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      const NlWcdbNumColumnRef<int> id = NlWcdbNumColumnRef<int>('id');
      await db.deleteModel<ItemModel>(where: id.equals(3));
      final MethodCall call =
          log.where((MethodCall c) => c.method == 'execute').last;
      expect(call.arguments['sql'], 'DELETE FROM item WHERE id = ?');
      expect(call.arguments['arguments'], <Object?>[3]);
    });

    test('WINQ insert still resolves alongside the model insert', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.insert(NlWinqInsert('item', <String, Object?>{'name': 'x'}));
      final MethodCall call =
          log.where((MethodCall c) => c.method == 'execute').last;
      expect(call.arguments['sql'], 'INSERT INTO item (name) VALUES (?)');
    });
  });
}
