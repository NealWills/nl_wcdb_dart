/// Referential actions for foreign key constraints.
///
/// Kept Flutter-free so the annotation library stays loadable by
/// build_runner builders running on the plain Dart VM.
enum NlWinqFkAction { cascade, setNull, setDefault, restrict, noAction }
