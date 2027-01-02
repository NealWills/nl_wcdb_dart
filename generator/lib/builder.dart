import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

import 'src/nl_wcdb_dart_generator.dart';

Builder nlWcdbModelBuilder(BuilderOptions options) =>
    PartBuilder([NlWcdbModelGenerator()], '.nlwcdb.dart');
