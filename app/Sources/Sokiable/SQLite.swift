import Foundation
import SQLite3

/// Minimal SQLite wrapper: prepared-statement cache, text/int/nil bindings, rows as [String?].
final class SQLiteDB {
    private var db: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(path: String, readOnly: Bool) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        guard sqlite3_open_v2(path, &db, flags | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            throw NSError(domain: "SQLite", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(path): \(msg)"])
        }
    }

    deinit {
        cache.values.forEach { sqlite3_finalize($0) }
        sqlite3_close(db)
    }

    func exec(_ sql: String) {
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    @discardableResult
    func run(_ sql: String, _ args: [Any?] = []) -> Int64 {
        _ = rows(sql, args)
        return sqlite3_last_insert_rowid(db)
    }

    func rows(_ sql: String, _ args: [Any?] = []) -> [[String?]] {
        guard let st = statement(sql) else { return [] }
        defer { sqlite3_reset(st); sqlite3_clear_bindings(st) }
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            switch a {
            case let s as String: sqlite3_bind_text(st, idx, s, -1, Self.transient)
            case let n as Int: sqlite3_bind_int64(st, idx, Int64(n))
            case let n as Int64: sqlite3_bind_int64(st, idx, n)
            case let d as Double: sqlite3_bind_double(st, idx, d)
            default: sqlite3_bind_null(st, idx)
            }
        }
        var out: [[String?]] = []
        let cols = sqlite3_column_count(st)
        while sqlite3_step(st) == SQLITE_ROW {
            var row: [String?] = []
            for c in 0..<cols {
                if let p = sqlite3_column_text(st, c) { row.append(String(cString: p)) } else { row.append(nil) }
            }
            out.append(row)
        }
        return out
    }

    func scalar(_ sql: String, _ args: [Any?] = []) -> String? {
        rows(sql, args).first?.first ?? nil
    }

    private func statement(_ sql: String) -> OpaquePointer? {
        if let st = cache[sql] { return st }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else {
            NSLog("Sokiable SQL error: %@ — %@", String(cString: sqlite3_errmsg(db)), sql)
            return nil
        }
        cache[sql] = st
        return st
    }
}
