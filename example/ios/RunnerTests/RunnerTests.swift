import Flutter
import Testing

@testable import nl_wcdb_dart

struct RunnerTests {

  @Test func pluginInstantiates() {
    _ = NlWcdbPlugin()
  }

}
