import 'package:flutter/services.dart';

/// Rejects INSERT/REPLACE statements that bind NULL into a primary key column.
///
/// SQLite silently auto-assigns a rowid for a NULL INTEGER PRIMARY KEY, which
/// hides caller mistakes; this guard surfaces them as a PlatformException with
/// code `null_primary_key` before the statement reaches the native side.
/// Both positional `?` and numbered `?NNN` placeholders are mapped; schema
/// lookups are cached per table by the caller and invalidated on DDL.
class NlWcdbInsertGuard {
  NlWcdbInsertGuard._();

  static final RegExp _head = RegExp(r'^\s*(INSERT|REPLACE)\b', caseSensitive: false);
  static final RegExp _into = RegExp(r'\bINTO\s+', caseSensitive: false);
  static final RegExp _values = RegExp(r'\bVALUES\s*', caseSensitive: false);
  static final RegExp _numbered = RegExp(r'^\?(\d+)$');

  static Future<void> checkNullPrimaryKey(
    Future<List<Map<String, Object?>>> Function(String sql) query,
    String sql,
    List<Object?> arguments,
    Map<String, List<Map<String, Object?>>> schemaCache,
  ) async {
    final RegExpMatch? head = _head.firstMatch(sql);
    if (head == null) {
      return;
    }
    final RegExpMatch? into = _into.firstMatch(sql.substring(head.end));
    if (into == null) {
      return;
    }
    final String afterInto = sql.substring(head.end + into.end);
    final (String table, int next) = _readIdentifier(afterInto);
    if (table.isEmpty) {
      return;
    }
    int cursor = next;
    while (cursor < afterInto.length && afterInto[cursor] == ' ') {
      cursor++;
    }
    List<String>? columnList;
    if (cursor < afterInto.length && afterInto[cursor] == '(') {
      final (String group, int after) = _readParenGroup(afterInto, cursor);
      columnList = _splitTopLevel(group)
          .map((String name) => _unquote(name.trim()))
          .toList();
      cursor = after;
    }
    final RegExpMatch? values = _values.firstMatch(afterInto.substring(cursor));
    if (values == null) {
      return;
    }
    final List<String> rows = _parenGroups(afterInto.substring(cursor + values.end));
    if (rows.isEmpty) {
      return;
    }
    final List<Map<String, Object?>> schema =
        schemaCache[table] ?? await query('PRAGMA table_info($table)');
    schemaCache[table] = schema;
    final List<Map<String, Object?>> primaryKeys = _primaryKeys(schema);
    if (primaryKeys.isEmpty) {
      return;
    }
    final List<String> allColumns = schema
        .map((Map<String, Object?> row) => row['name']! as String)
        .toList();
    int priorPlaceholders = 0;
    for (int rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      final List<String> tokens = _splitTopLevel(rows[rowIndex]);
      for (final Map<String, Object?> pk in primaryKeys) {
        final String pkName = pk['name']! as String;
        final int position = columnList != null
            ? columnList.indexOf(pkName)
            : allColumns.indexOf(pkName);
        if (position < 0 || position >= tokens.length) {
          continue;
        }
        final String token = tokens[position].trim();
        final RegExpMatch? numbered = _numbered.firstMatch(token);
        if (token == '?' || numbered != null) {
          final int argumentIndex = numbered != null
              ? int.parse(numbered.group(1)!) - 1
              : priorPlaceholders +
                  tokens
                      .sublist(0, position)
                      .where((String t) => t.trim() == '?')
                      .length;
          if (argumentIndex >= 0 &&
              argumentIndex < arguments.length &&
              arguments[argumentIndex] == null) {
            throw _failure(table, pkName, rowIndex);
          }
        } else if (token.toUpperCase() == 'NULL') {
          throw _failure(table, pkName, rowIndex);
        }
      }
      priorPlaceholders += tokens.where((String t) => t.trim() == '?').length;
    }
  }

  /// Row-based variant for structured batches (insertMany): columns and
  /// values are known, so no SQL parsing is needed.
  static Future<void> checkNullPrimaryKeyRows(
    Future<List<Map<String, Object?>>> Function(String sql) query,
    String table,
    List<String> columns,
    List<List<Object?>> rows,
    Map<String, List<Map<String, Object?>>> schemaCache,
  ) async {
    final List<Map<String, Object?>> schema =
        schemaCache[table] ?? await query('PRAGMA table_info($table)');
    schemaCache[table] = schema;
    for (final Map<String, Object?> pk in _primaryKeys(schema)) {
      final String pkName = pk['name']! as String;
      final int position = columns.indexOf(pkName);
      if (position < 0) {
        continue;
      }
      for (int rowIndex = 0; rowIndex < rows.length; rowIndex++) {
        if (rows[rowIndex][position] == null) {
          throw _failure(table, pkName, rowIndex);
        }
      }
    }
  }

  static List<Map<String, Object?>> _primaryKeys(
    List<Map<String, Object?>> schema,
  ) {
    return schema
        .where((Map<String, Object?> row) => (row['pk'] as int? ?? 0) > 0)
        .toList()
      ..sort((Map<String, Object?> a, Map<String, Object?> b) =>
          (a['pk'] as int).compareTo(b['pk'] as int));
  }

  static PlatformException _failure(String table, String column, int rowIndex) {
    return PlatformException(
      code: 'null_primary_key',
      message:
          'insert failed: primary key column "$column" of table "$table" '
          'is null (row ${rowIndex + 1})',
    );
  }

  static (String, int) _readIdentifier(String input) {
    int cursor = 0;
    while (cursor < input.length && input[cursor] == ' ') {
      cursor++;
    }
    if (cursor >= input.length) {
      return ('', cursor);
    }
    final String quote = input[cursor];
    if (quote == '"' || quote == '`' || quote == '[') {
      final String close = quote == '[' ? ']' : quote;
      final int end = input.indexOf(close, cursor + 1);
      if (end < 0) {
        return ('', cursor);
      }
      return (input.substring(cursor + 1, end), end + 1);
    }
    int end = cursor;
    while (end < input.length && !_isIdentifierBreak(input[end])) {
      end++;
    }
    String name = input.substring(cursor, end);
    if (end < input.length && input[end] == '.') {
      final (String qualified, int after) = _readIdentifier(input.substring(end + 1));
      if (qualified.isNotEmpty) {
        name = qualified;
        end = end + 1 + after;
      }
    }
    return (name, end);
  }

  static bool _isIdentifierBreak(String char) {
    return char == ' ' || char == '(' || char == ')' || char == ',' || char == ';';
  }

  static String _unquote(String name) {
    if (name.length >= 2 &&
        ((name.startsWith('"') && name.endsWith('"')) ||
            (name.startsWith('`') && name.endsWith('`')) ||
            (name.startsWith('[') && name.endsWith(']')))) {
      return name.substring(1, name.length - 1);
    }
    return name;
  }

  static (String, int) _readParenGroup(String input, int start) {
    int depth = 0;
    String? quote;
    for (int cursor = start; cursor < input.length; cursor++) {
      final String char = input[cursor];
      if (quote != null) {
        if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == "'" || char == '"') {
        quote = char;
      } else if (char == '(') {
        depth++;
      } else if (char == ')') {
        depth--;
        if (depth == 0) {
          return (input.substring(start + 1, cursor), cursor + 1);
        }
      }
    }
    return (input.substring(start + 1), input.length);
  }

  static List<String> _parenGroups(String input) {
    final List<String> groups = <String>[];
    int cursor = 0;
    while (cursor < input.length) {
      if (input[cursor] == '(') {
        final (String group, int after) = _readParenGroup(input, cursor);
        groups.add(group);
        cursor = after;
      } else {
        cursor++;
      }
    }
    return groups;
  }

  static List<String> _splitTopLevel(String input) {
    final List<String> parts = <String>[];
    final StringBuffer current = StringBuffer();
    int depth = 0;
    String? quote;
    for (int cursor = 0; cursor < input.length; cursor++) {
      final String char = input[cursor];
      if (quote != null) {
        current.write(char);
        if (char == quote) {
          quote = null;
        }
        continue;
      }
      if (char == "'" || char == '"') {
        quote = char;
        current.write(char);
      } else if (char == '(') {
        depth++;
        current.write(char);
      } else if (char == ')') {
        depth--;
        current.write(char);
      } else if (char == ',' && depth == 0) {
        parts.add(current.toString());
        current.clear();
      } else {
        current.write(char);
      }
    }
    parts.add(current.toString());
    return parts;
  }
}
