package com.aoi.nl_wcdb_dart

import android.database.Cursor
import android.os.Handler
import android.os.Looper
import com.tencent.wcdb.compat.SQLiteDatabase
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class NlWcdbPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val databases = HashMap<Int, SQLiteDatabase>()
    private var nextId = 1

    private class UnsupportedError(message: String) : Exception(message)

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "nl_wcdb")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        executor.execute {
            try {
                val value: Any? =
                    when (call.method) {
                        "open" -> openDatabase(call)
                        "execute" -> {
                            execute(call)
                            null
                        }
                        "query" -> query(call)
                        "insertMany" -> {
                            insertMany(call)
                            null
                        }
                        "repair" -> throw UnsupportedError("repair is not supported on Android")
                        "backup" -> throw UnsupportedError("backup is not supported on Android")
                        "close" -> {
                            closeDatabase(call)
                            null
                        }
                        else -> {
                            mainHandler.post { result.notImplemented() }
                            return@execute
                        }
                    }
                mainHandler.post { result.success(value) }
            } catch (e: UnsupportedError) {
                mainHandler.post { result.error("unsupported", e.message, null) }
            } catch (e: Exception) {
                mainHandler.post { result.error("wcdb_error", e.message ?: e.toString(), null) }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.execute {
            databases.values.forEach { it.close() }
            databases.clear()
        }
        executor.shutdown()
    }

    private fun openDatabase(call: MethodCall): Int {
        val path = requireNotNull(call.argument<String>("path")) { "open requires a string path" }
        val password = call.argument<String>("cipherKey")?.toByteArray(Charsets.UTF_8)
        val database = SQLiteDatabase.openDatabase(path, password, null)
        val id = nextId++
        databases[id] = database
        return id
    }

    private fun database(call: MethodCall): SQLiteDatabase {
        val id = call.argument<Int>("id")
        return databases[id]
            ?: throw IllegalStateException("database is closed or id is invalid")
    }

    private fun execute(call: MethodCall) {
        val sql = requireNotNull(call.argument<String>("sql")) { "execute requires a string sql" }
        val arguments = call.argument<List<Any?>>("arguments") ?: emptyList()
        database(call).execSQL(sql, arguments.toTypedArray())
    }

    private fun query(call: MethodCall): List<Map<String, Any?>> {
        val sql = requireNotNull(call.argument<String>("sql")) { "query requires a string sql" }
        val arguments = call.argument<List<Any?>>("arguments") ?: emptyList()
        val rows = ArrayList<Map<String, Any?>>()
        database(call).rawQuery(sql, arguments.toTypedArray()).use { cursor ->
            val columnNames = cursor.columnNames
            while (cursor.moveToNext()) {
                val row = HashMap<String, Any?>()
                for (index in columnNames.indices) {
                    row[columnNames[index]] = columnValue(cursor, index)
                }
                rows.add(row)
            }
        }
        return rows
    }

    private fun insertMany(call: MethodCall) {
        val db = database(call)
        val table =
            requireNotNull(call.argument<String>("table")) { "insertMany requires a string table" }
        val columns =
            requireNotNull(call.argument<List<String>>("columns")) { "insertMany requires columns" }
        val rows = call.argument<List<List<Any?>>>("rows") ?: emptyList()
        if (rows.isEmpty()) return
        require(columns.isNotEmpty() && rows.all { it.size == columns.size }) {
            "insertMany row width must match the column count"
        }
        val placeholders = columns.joinToString(", ") { "?" }
        val sql = "INSERT INTO $table (${columns.joinToString(", ")}) VALUES ($placeholders)"
        // A Dart-side BEGIN is invisible to the compat transaction stack;
        // inTransaction() reflects the actual sqlite state, so join it instead.
        val ownsTransaction = !db.inTransaction()
        if (ownsTransaction) db.beginTransaction()
        try {
            db.compileStatement(sql).use { statement ->
                for (row in rows) {
                    statement.bindAllArgs(row.toTypedArray())
                    statement.executeInsert()
                    statement.clearBindings()
                }
            }
            if (ownsTransaction) db.setTransactionSuccessful()
        } finally {
            if (ownsTransaction) db.endTransaction()
        }
    }

    private fun columnValue(
        cursor: Cursor,
        index: Int,
    ): Any? =
        when (cursor.getType(index)) {
            Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(index)
            Cursor.FIELD_TYPE_FLOAT -> cursor.getDouble(index)
            Cursor.FIELD_TYPE_STRING -> cursor.getString(index)
            Cursor.FIELD_TYPE_BLOB -> cursor.getBlob(index)
            else -> null
        }

    private fun closeDatabase(call: MethodCall) {
        val id = call.argument<Int>("id") ?: return
        databases.remove(id)?.close()
    }
}
