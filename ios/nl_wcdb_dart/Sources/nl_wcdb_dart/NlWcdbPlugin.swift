import Flutter
import WCDBSwift
import WCDB_Private

public class NlWcdbPlugin: NSObject, FlutterPlugin {
  private struct WcdbFailure: Error {
    let message: String
  }

  private let queue = DispatchQueue(label: "com.aoi.nl_wcdb_dart")
  private var databases: [Int: Database] = [:]
  private var nextId = 1

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "nl_wcdb", binaryMessenger: registrar.messenger())
    let instance = NlWcdbPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    queue.async { [weak self] in
      guard let self = self else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "wcdb_error", message: "plugin deallocated", details: nil))
        }
        return
      }
      let reply: Any?
      do {
        switch call.method {
        case "open":
          reply = try self.openDatabase(arguments)
        case "execute":
          try self.execute(arguments)
          reply = nil
        case "query":
          reply = try self.query(arguments)
        case "insertMany":
          try self.insertMany(arguments)
          reply = nil
        case "repair":
          try self.repair(arguments)
          reply = nil
        case "backup":
          try self.backup(arguments)
          reply = nil
        case "close":
          self.closeDatabase(arguments)
          reply = nil
        default:
          reply = FlutterMethodNotImplemented
        }
      } catch let failure as WcdbFailure {
        reply = FlutterError(
          code: "wcdb_error", message: failure.message, details: nil)
      } catch let error as WCDBError {
        reply = FlutterError(
          code: "wcdb_error",
          message: error.message ?? error.description,
          details: nil)
      } catch {
        reply = FlutterError(
          code: "wcdb_error", message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async {
        result(reply)
      }
    }
  }

  private func openDatabase(_ arguments: [String: Any]) throws -> Int {
    guard let path = arguments["path"] as? String else {
      throw WcdbFailure(message: "open requires a string path")
    }
    let database = Database(at: path)
    if let cipherKey = arguments["cipherKey"] as? String {
      database.setCipher(key: cipherKey.data(using: .utf8))
    }
    let id = nextId
    nextId += 1
    databases[id] = database
    return id
  }

  private func database(_ arguments: [String: Any]) throws -> Database {
    guard let id = arguments["id"] as? Int, let database = databases[id] else {
      throw WcdbFailure(message: "database is closed or id is invalid")
    }
    return database
  }

  private func execute(_ arguments: [String: Any]) throws {
    let database = try self.database(arguments)
    let sql = arguments["sql"] as? String ?? ""
    let values = arguments["arguments"] as? [Any] ?? []
    let handle = try database.getHandle(writeHint: true)
    let statement = handle.getRawStatement()
    defer {
      // WCDB asserts isPrepared() in reset/clearBindings; a failed prepare
      // must not reach them.
      if WCDBHandleStatementCheckPrepared(statement) {
        WCDBHandleStatementReset(statement)
        WCDBHandleStatementClearBindings(statement)
      }
    }
    try prepare(statement, sql: sql)
    try bind(statement, values: values)
    try stepToCompletion(statement)
  }

  private func query(_ arguments: [String: Any]) throws -> [[String: Any]] {
    let database = try self.database(arguments)
    let sql = arguments["sql"] as? String ?? ""
    let values = arguments["arguments"] as? [Any] ?? []
    let handle = try database.getHandle(writeHint: false)
    let statement = handle.getRawStatement()
    defer {
      // WCDB asserts isPrepared() in reset/clearBindings; a failed prepare
      // must not reach them.
      if WCDBHandleStatementCheckPrepared(statement) {
        WCDBHandleStatementReset(statement)
        WCDBHandleStatementClearBindings(statement)
      }
    }
    try prepare(statement, sql: sql)
    try bind(statement, values: values)
    let columnCount = WCDBHandleStatementGetColumnCount(statement)
    var columnNames: [String] = []
    for index in 0..<columnCount {
      columnNames.append(
        String(cString: WCDBHandleStatementGetColumnName(statement, index)!))
    }
    var rows: [[String: Any]] = []
    var stepped = WCDBHandleStatementStep(statement)
    while stepped && !WCDBHandleStatementIsDone(statement) {
      var row: [String: Any] = [:]
      for index in 0..<columnCount {
        row[columnNames[Int(index)]] = columnValue(statement, index: index)
      }
      rows.append(row)
      stepped = WCDBHandleStatementStep(statement)
    }
    if !stepped {
      throw statementError(statement)
    }
    return rows
  }

  private func insertMany(_ arguments: [String: Any]) throws {
    let database = try self.database(arguments)
    guard let table = arguments["table"] as? String,
      let columns = arguments["columns"] as? [String],
      let rows = arguments["rows"] as? [[Any]]
    else {
      throw WcdbFailure(message: "insertMany requires table, columns and rows")
    }
    if rows.isEmpty {
      return
    }
    guard !columns.isEmpty, rows.allSatisfy({ $0.count == columns.count }) else {
      throw WcdbFailure(
        message: "insertMany row width must match the column count")
    }
    let columnList = columns.joined(separator: ", ")
    let placeholders = [String](repeating: "?", count: columns.count)
      .joined(separator: ", ")
    let sql = "INSERT INTO \(table) (\(columnList)) VALUES (\(placeholders))"
    // run(transaction:) joins an already-open transaction on this handle,
    // so a batch inside a Dart-side transaction is not double-begun.
    try database.run(transaction: { handle in
      let statement = handle.getRawStatement()
      defer {
        // WCDB asserts isPrepared() in reset/clearBindings; a failed prepare
        // must not reach them.
        if WCDBHandleStatementCheckPrepared(statement) {
          WCDBHandleStatementReset(statement)
          WCDBHandleStatementClearBindings(statement)
        }
      }
      try self.prepare(statement, sql: sql)
      for row in rows {
        try self.bind(statement, values: row)
        try self.stepToCompletion(statement)
        WCDBHandleStatementReset(statement)
        WCDBHandleStatementClearBindings(statement)
      }
    })
  }

  private func repair(_ arguments: [String: Any]) throws {
    let database = try self.database(arguments)
    if database.checkIfCorrupted() {
      _ = try database.retrieve(with: nil)
      try database.deposit()
    }
  }

  private func backup(_ arguments: [String: Any]) throws {
    let database = try self.database(arguments)
    try database.backup()
  }

  private func closeDatabase(_ arguments: [String: Any]) {
    if let id = arguments["id"] as? Int,
      let database = databases.removeValue(forKey: id)
    {
      database.close()
    }
  }

  private func prepare(_ statement: CPPHandleStatement, sql: String) throws {
    guard WCDBHandleStatementPrepareSQL(statement, sql) else {
      throw statementError(statement)
    }
  }

  private func bind(_ statement: CPPHandleStatement, values: [Any]) throws {
    for (offset, value) in values.enumerated() {
      let index = Int32(offset + 1)
      switch value {
      case is NSNull:
        WCDBHandleStatementBindNull(statement, index)
      case let number as NSNumber
      where CFGetTypeID(number) == CFBooleanGetTypeID():
        throw WcdbFailure(message: "unsupported argument type: Bool")
      case let integer as Int:
        WCDBHandleStatementBindInteger(statement, index, Int64(integer))
      case let double as Double:
        WCDBHandleStatementBindDouble(statement, index, double)
      case let text as String:
        WCDBHandleStatementBindText(statement, index, text)
      case let blob as FlutterStandardTypedData:
        bindBlob(statement, index: index, data: blob.data)
      default:
        throw WcdbFailure(
          message: "unsupported argument type: \(type(of: value))")
      }
    }
  }

  private func bindBlob(
    _ statement: CPPHandleStatement, index: Int32, data: Data
  ) {
    if data.isEmpty {
      var empty: UInt8 = 0
      withUnsafePointer(to: &empty) { pointer in
        WCDBHandleStatementBindBlob(statement, index, pointer, 0)
      }
      return
    }
    data.withUnsafeBytes { buffer in
      WCDBHandleStatementBindBlob(
        statement, index,
        buffer.baseAddress!.assumingMemoryBound(to: UInt8.self),
        UInt64(buffer.count))
    }
  }

  private func stepToCompletion(_ statement: CPPHandleStatement) throws {
    while WCDBHandleStatementStep(statement) {
      if WCDBHandleStatementIsDone(statement) {
        return
      }
    }
    throw statementError(statement)
  }

  private func columnValue(
    _ statement: CPPHandleStatement, index: Int32
  ) -> Any {
    let type = WCDBHandleStatementGetColumnType(statement, index)
    switch type {
    case WCDBColumnValueTypeInterger:
      return WCDBHandleStatementGetInteger(statement, index)
    case WCDBColumnValueTypeFloat:
      return WCDBHandleStatementGetDouble(statement, index)
    case WCDBColumnValueTypeString:
      return String(cString: WCDBHandleStatementGetText(statement, index)!)
    case WCDBColumnValueTypeBLOB:
      let size = Int(WCDBHandleStatementGetColumnSize(statement, index))
      if size == 0 {
        return FlutterStandardTypedData(bytes: Data())
      }
      let pointer = WCDBHandleStatementGetBlob(statement, index)!
      return FlutterStandardTypedData(bytes: Data(bytes: pointer, count: size))
    default:
      return NSNull()
    }
  }

  private func statementError(_ statement: CPPHandleStatement) -> WcdbFailure {
    let error = WCDBHandleStatementGetError(statement)
    let message = String(cString: WCDBErrorGetMsg(error))
    return WcdbFailure(message: message)
  }
}
