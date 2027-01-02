import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

const String _annotationsUrl =
    'package:nl_wcdb_dart/src/nl_wcdb_dart_annotations.dart';

const TypeChecker _entityChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbEntity',
);
const TypeChecker _primaryKeyChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbPrimaryKey',
);
const TypeChecker _autoIncrementChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbAutoIncrement',
);
const TypeChecker _notNullChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbNotNull',
);
const TypeChecker _uniqueChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbUnique',
);
const TypeChecker _columnNameChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbColumnName',
);
const TypeChecker _ignoreChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbIgnore',
);
const TypeChecker _indexChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbIndex',
);
const TypeChecker _referenceChecker = TypeChecker.fromUrl(
  '$_annotationsUrl#NlWcdbReference',
);

const List<String> _fkActionNames = <String>[
  'cascade',
  'setNull',
  'setDefault',
  'restrict',
  'noAction',
];

class NlWcdbModelGenerator extends Generator {
  @override
  String? generate(LibraryReader library, BuildStep buildStep) {
    final StringBuffer buffer = StringBuffer();
    for (final ClassElement element in library.classes) {
      final DartObject? annotation = _entityChecker.firstAnnotationOf(element);
      if (annotation == null) {
        continue;
      }
      buffer.writeln(_generateModel(element, ConstantReader(annotation)));
    }
    final String output = buffer.toString().trim();
    return output.isEmpty ? null : output;
  }

  String _generateModel(ClassElement element, ConstantReader entity) {
    final String className = element.name!;
    final String tableName =
        entity.peek('name')?.stringValue ?? _snakeCase(className);
    final String baseName = '_\$$className';
    final String propsName = '${className}Props';
    final String definitionName = '${className}Definition';

    final List<_Field> fields = <_Field>[];
    for (final FieldElement field in element.fields) {
      if (field.isStatic || !field.isOriginDeclaration) {
        continue;
      }
      if (_ignoreChecker.hasAnnotationOf(field)) {
        continue;
      }
      fields.add(_readField(field));
    }
    if (fields.isEmpty) {
      throw InvalidGenerationSourceError(
        '$className has no mapped fields.',
        todo: 'Add at least one supported instance field.',
        element: element,
      );
    }

    final List<ConstructorElement> unnamedConstructors = element.constructors
        .where((ConstructorElement c) => c.name == 'new')
        .toList();
    final ConstructorElement? defaultConstructor =
        unnamedConstructors.isEmpty ? null : unnamedConstructors.first;
    if (defaultConstructor == null ||
        defaultConstructor.formalParameters.any(
          (FormalParameterElement p) => p.isRequired,
        )) {
      throw InvalidGenerationSourceError(
        '$className needs an unnamed constructor without required parameters.',
        todo: 'Add a default or optional-only constructor so fromMap can '
            'create instances.',
        element: element,
      );
    }

    final List<_Field> primaryKeys = fields
        .where((_Field f) => f.primaryKey)
        .toList();
    for (final _Field field in fields) {
      if (field.autoIncrement &&
          (field.kind != 'int' || primaryKeys.length != 1 || !field.primaryKey)) {
        throw InvalidGenerationSourceError(
          '@autoIncrement is only valid on a single integer primary key '
          'field (${field.name}).',
          todo: 'Use one @primaryKey int field with @autoIncrement.',
          element: element,
        );
      }
    }

    final List<_Index> indexes = <_Index>[];
    for (final DartObject annotation in _indexChecker.annotationsOf(element)) {
      final ConstantReader reader = ConstantReader(annotation);
      indexes.add(
        _Index(
          reader.read('name').stringValue,
          reader.read('columns').listValue.map((DartObject v) => v.toStringValue()!).toList(),
          reader.read('unique').boolValue,
        ),
      );
    }

    final StringBuffer buffer = StringBuffer();
    buffer.writeln('abstract class $baseName implements NlWcdbModel {}');
    buffer.writeln();
    buffer.writeln('final class $propsName {');
    buffer.writeln('  const $propsName._();');
    for (final _Field field in fields) {
      buffer.writeln(
        '  static ${field.refType} get ${field.name} => const ${field.refConstructor};',
      );
    }
    buffer.writeln('}');
    buffer.writeln();
    buffer.writeln(
      'class $definitionName extends NlWcdbModelDefinition<$className> {',
    );
    buffer.writeln('  const $definitionName();');
    buffer.writeln();
    buffer.writeln("  @override\n  String get tableName => '$tableName';");
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln('  List<NlWcdbColumn> get columns => const <NlWcdbColumn>[');
    for (final _Field field in fields) {
      buffer.writeln(
        '    ${field.columnDefinition(includePrimaryKey: primaryKeys.length <= 1)},',
      );
    }
    buffer.writeln('  ];');
    if (primaryKeys.length > 1) {
      buffer.writeln();
      buffer.writeln('  @override');
      buffer.writeln(
        '  List<String> get primaryKey => const <String>[${primaryKeys.map((_Field f) => "'${f.columnName}'").join(', ')}];',
      );
    }
    if (indexes.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('  @override');
      buffer.writeln('  List<NlWinqCreateIndex> get indexes => <NlWinqCreateIndex>[');
      for (final _Index index in indexes) {
        final String columns = index.columns
            .map((String c) => "'$c'")
            .join(', ');
        buffer.writeln(
          "    NlWinqCreateIndex('${index.name}', '$tableName', <String>[$columns]${index.unique ? ', unique: true' : ''}),",
        );
      }
      buffer.writeln('  ];');
    }
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln(
      '  Map<String, Object?> toMap($className model) => <String, Object?>{',
    );
    for (final _Field field in fields) {
      buffer.writeln('    ${field.toMapEntry}');
    }
    buffer.writeln('  };');
    buffer.writeln();
    buffer.writeln('  @override');
    buffer.writeln(
      '  $className fromMap(Map<String, Object?> row) => $className()',
    );
    for (final _Field field in fields) {
      buffer.writeln('    ..${field.name} = ${field.fromMapExpression}');
    }
    buffer.writeln(';');
    buffer.writeln('}');
    return buffer.toString();
  }

  _Field _readField(FieldElement field) {
    final DartType type = field.type;
    final String? kind = _columnKind(type);
    if (kind == null) {
      throw InvalidGenerationSourceError(
        'unsupported field type ${type.getDisplayString()} on ${field.name}.',
        todo: 'Use int, double, String, bool, DateTime, Uint8List or their '
            'nullable forms, or mark the field @ignore.',
        element: field,
      );
    }
    final bool nullable = type.nullabilitySuffix == NullabilitySuffix.question;
    final ConstantReader? columnName = _firstReader(_columnNameChecker, field);
    final String columnNameValue =
        columnName?.read('name').stringValue ?? _snakeCase(field.name!);
    final ConstantReader? reference = _firstReader(_referenceChecker, field);
    String? referenceDefinition;
    if (reference != null) {
      final String refTable = reference.read('table').stringValue;
      final String refColumn = reference.read('column').stringValue;
      final String? onDelete = _fkAction(reference, 'onDelete');
      final String? onUpdate = _fkAction(reference, 'onUpdate');
      final StringBuffer ref = StringBuffer(
        "NlWinqReference('$refTable', '$refColumn'",
      );
      if (onDelete != null) {
        ref.write(', onDelete: NlWinqFkAction.$onDelete');
      }
      if (onUpdate != null) {
        ref.write(', onUpdate: NlWinqFkAction.$onUpdate');
      }
      ref.write(')');
      referenceDefinition = ref.toString();
    }
    return _Field(
      name: field.name!,
      columnName: columnNameValue,
      kind: kind,
      nullable: nullable,
      primaryKey: _primaryKeyChecker.hasAnnotationOf(field),
      autoIncrement: _autoIncrementChecker.hasAnnotationOf(field),
      notNull: _notNullChecker.hasAnnotationOf(field),
      unique: _uniqueChecker.hasAnnotationOf(field),
      referenceDefinition: referenceDefinition,
    );
  }

  ConstantReader? _firstReader(TypeChecker checker, Element element) {
    final DartObject? annotation = checker.firstAnnotationOf(element);
    return annotation == null ? null : ConstantReader(annotation);
  }

  String? _fkAction(ConstantReader reader, String field) {
    final ConstantReader? value = reader.peek(field);
    if (value == null || value.isNull) {
      return null;
    }
    final int? index = value.objectValue.getField('index')?.toIntValue();
    if (index == null || index < 0 || index >= _fkActionNames.length) {
      throw InvalidGenerationSourceError(
        'cannot read foreign key action $field.',
        todo: 'Use a NlWinqFkAction value.',
      );
    }
    return _fkActionNames[index];
  }

  String? _columnKind(DartType type) {
    if (type.isDartCoreInt) {
      return 'int';
    }
    if (type.isDartCoreDouble) {
      return 'double';
    }
    if (type.isDartCoreString) {
      return 'String';
    }
    if (type.isDartCoreBool) {
      return 'bool';
    }
    final Element? element = type.element;
    final Uri? libraryUri = element?.library?.uri;
    if (element?.name == 'DateTime' && libraryUri.toString() == 'dart:core') {
      return 'DateTime';
    }
    if (element?.name == 'Uint8List' &&
        libraryUri.toString() == 'dart:typed_data') {
      return 'Uint8List';
    }
    return null;
  }

  String _snakeCase(String name) {
    final String converted = name.replaceAllMapped(
      RegExp('[A-Z]'),
      (Match match) => '_${match[0]!.toLowerCase()}',
    );
    return converted.startsWith('_') ? converted.substring(1) : converted;
  }
}

class _Index {
  const _Index(this.name, this.columns, this.unique);

  final String name;
  final List<String> columns;
  final bool unique;
}

class _Field {
  const _Field({
    required this.name,
    required this.columnName,
    required this.kind,
    required this.nullable,
    required this.primaryKey,
    required this.autoIncrement,
    required this.notNull,
    required this.unique,
    this.referenceDefinition,
  });

  final String name;
  final String columnName;
  final String kind;
  final bool nullable;
  final bool primaryKey;
  final bool autoIncrement;
  final bool notNull;
  final bool unique;
  final String? referenceDefinition;

  String get sqlType {
    switch (kind) {
      case 'int':
      case 'bool':
      case 'DateTime':
        return 'NlWinqType.integer';
      case 'double':
        return 'NlWinqType.real';
      case 'String':
        return 'NlWinqType.text';
      default:
        return 'NlWinqType.blob';
    }
  }

  String get refType {
    switch (kind) {
      case 'int':
        return 'NlWcdbNumColumnRef<int>';
      case 'double':
        return 'NlWcdbNumColumnRef<double>';
      case 'String':
        return 'NlWcdbTextColumnRef';
      case 'bool':
        return 'NlWcdbColumnRef<bool>';
      case 'DateTime':
        return 'NlWcdbDateTimeColumnRef';
      default:
        return 'NlWcdbColumnRef<Uint8List>';
    }
  }

  String get refConstructor {
    switch (kind) {
      case 'int':
        return "NlWcdbNumColumnRef<int>('$columnName')";
      case 'double':
        return "NlWcdbNumColumnRef<double>('$columnName')";
      case 'String':
        return "NlWcdbTextColumnRef('$columnName')";
      case 'bool':
        return "NlWcdbColumnRef<bool>('$columnName')";
      case 'DateTime':
        return "NlWcdbDateTimeColumnRef('$columnName')";
      default:
        return "NlWcdbColumnRef<Uint8List>('$columnName')";
    }
  }

  String columnDefinition({bool includePrimaryKey = true}) {
    final StringBuffer buffer = StringBuffer(
      "NlWcdbColumn('$columnName', $sqlType",
    );
    if (primaryKey && includePrimaryKey) {
      buffer.write(', primaryKey: true');
    }
    if (autoIncrement) {
      buffer.write(', autoIncrement: true');
    }
    if (notNull) {
      buffer.write(', notNull: true');
    }
    if (unique) {
      buffer.write(', unique: true');
    }
    if (referenceDefinition != null) {
      buffer.write(', references: $referenceDefinition');
    }
    buffer.write(')');
    return buffer.toString();
  }

  String get toMapEntry {
    final String value = switch (kind) {
      'bool' => nullable
          ? 'model.$name == null ? null : (model.$name! ? 1 : 0)'
          : 'model.$name ? 1 : 0',
      'DateTime' => nullable
          ? 'model.$name?.millisecondsSinceEpoch'
          : 'model.$name.millisecondsSinceEpoch',
      _ => 'model.$name',
    };
    if (autoIncrement) {
      final String unset = nullable ? 'model.$name != null' : 'model.$name != 0';
      return "if ($unset) '$columnName': $value,";
    }
    return "'$columnName': $value,";
  }

  String get fromMapExpression {
    final String row = "row['$columnName']";
    switch (kind) {
      case 'int':
        return nullable ? '($row as num?)?.toInt()' : '($row as num).toInt()';
      case 'double':
        return nullable
            ? '($row as num?)?.toDouble()'
            : '($row as num).toDouble()';
      case 'String':
        return nullable ? '$row as String?' : '$row as String';
      case 'bool':
        return nullable
            ? '$row == null ? null : ($row as num).toInt() != 0'
            : '($row as num).toInt() != 0';
      case 'DateTime':
        return nullable
            ? '$row == null ? null : DateTime.fromMillisecondsSinceEpoch(($row as num).toInt())'
            : 'DateTime.fromMillisecondsSinceEpoch(($row as num).toInt())';
      default:
        return nullable ? '$row as Uint8List?' : '$row as Uint8List';
    }
  }
}
