import Flutter
import Testing

@testable import nl_wcdb

struct RunnerTests {

  @Test func pluginInstantiates() {
    _ = NlWcdbPlugin()
  }

}
