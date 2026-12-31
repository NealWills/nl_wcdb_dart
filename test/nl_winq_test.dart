import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

void main() {
  group('NlWinqSelect', () {
    test('builds full select with join, where, order, limit and offset', () {
      final NlWinqSelect select = NlWinqSelect('demo')
          .columns(<String>['id', 'name'])
          .join('other', on: 'demo.id = other.demo_id')
          .where('score > ?', <Object?>[60])
          .orderBy('id', descending: true)
          .limit(10, offset: 20);

      expect(
        select.sql,
        'SELECT id, name FROM demo '
        'INNER JOIN other ON demo.id = other.demo_id '
        'WHERE score > ? ORDER BY id DESC LIMIT 10 OFFSET 20',
      );
      expect(select.arguments, <Object?>[60]);
    });

    test('defaults to all columns and no clauses', () {
      final NlWinqSelect select = NlWinqSelect('demo');
      expect(select.sql, 'SELECT * FROM demo');
      expect(select.arguments, isEmpty);
    });

    test('where replaces the previous condition', () {
      final NlWinqSelect select = NlWinqSelect('demo')
          .where('a = ?', <Object?>[1])
          .where('b = ?', <Object?>[2]);
      expect(select.sql, 'SELECT * FROM demo WHERE b = ?');
      expect(select.arguments, <Object?>[2]);
    });

    test('supports left join and multiple order terms', () {
      final NlWinqSelect select = NlWinqSelect('demo')
          .join('other', on: 'demo.id = other.id', type: 'LEFT')
          .orderBy('name')
          .orderBy('id', descending: true);
      expect(
        select.sql,
        'SELECT * FROM demo LEFT JOIN other ON demo.id = other.id '
        'ORDER BY name ASC, id DESC',
      );
    });
  });

  group('NlWinqInsert', () {
    test('builds insert with placeholders in map order', () {
      final NlWinqInsert insert = NlWinqInsert('demo', <String, Object?>{
        'id': 3,
        'name': 'carol',
        'data': null,
      });
      expect(insert.sql, 'INSERT INTO demo (id, name, data) VALUES (?, ?, ?)');
      expect(insert.arguments, <Object?>[3, 'carol', null]);
    });

    test('rejects an empty row', () {
      expect(
        () => NlWinqInsert('demo', <String, Object?>{}),
        throwsArgumentError,
      );
    });
  });

  group('NlWinqUpdate', () {
    test('binds set values before where arguments', () {
      final NlWinqUpdate update = NlWinqUpdate('demo', <String, Object?>{
        'name': 'x',
        'score': 1.5,
      }).where('id = ?', <Object?>[1]);
      expect(update.sql, 'UPDATE demo SET name = ?, score = ? WHERE id = ?');
      expect(update.arguments, <Object?>['x', 1.5, 1]);
    });

    test('rejects empty values', () {
      expect(
        () => NlWinqUpdate('demo', <String, Object?>{}),
        throwsArgumentError,
      );
    });
  });

  group('NlWinqDelete', () {
    test('builds delete with where', () {
      final NlWinqDelete delete = NlWinqDelete('demo').where(
        'id = ?',
        <Object?>[2],
      );
      expect(delete.sql, 'DELETE FROM demo WHERE id = ?');
      expect(delete.arguments, <Object?>[2]);
    });

    test('builds delete without where', () {
      expect(NlWinqDelete('demo').sql, 'DELETE FROM demo');
    });
  });

  group('NlWinqCreateTable', () {
    test('renders column constraints and defaults', () {
      final NlWinqCreateTable create = NlWinqCreateTable(
        'demo',
        <NlWinqColumn>[
          const NlWinqColumn(
            'id',
            NlWinqType.integer,
            primaryKey: true,
            autoIncrement: true,
          ),
          const NlWinqColumn('name', NlWinqType.text, notNull: true),
          const NlWinqColumn('score', NlWinqType.real, defaultValue: 0.0),
          const NlWinqColumn('tag', NlWinqType.text, unique: true),
          const NlWinqColumn('note', NlWinqType.text, defaultValue: "it's"),
          NlWinqColumn(
            'data',
            NlWinqType.blob,
            defaultValue: Uint8List.fromList(<int>[0, 15, 255]),
          ),
        ],
        ifNotExists: true,
      );
      expect(
        create.sql,
        'CREATE TABLE IF NOT EXISTS demo ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'name TEXT NOT NULL, '
        'score REAL DEFAULT 0.0, '
        'tag TEXT UNIQUE, '
        "note TEXT DEFAULT 'it''s', "
        "data BLOB DEFAULT X'000fff')",
      );
      expect(create.arguments, isEmpty);
    });

    test('rejects empty column list', () {
      expect(
        () => NlWinqCreateTable('demo', <NlWinqColumn>[]),
        throwsArgumentError,
      );
    });
  });

  group('NlWinqDropTable', () {
    test('builds drop with if exists', () {
      expect(
        NlWinqDropTable('demo', ifExists: true).sql,
        'DROP TABLE IF EXISTS demo',
      );
      expect(NlWinqDropTable('demo').sql, 'DROP TABLE demo');
    });
  });
}
