import Foundation
import SQLite3

let home = FileManager.default.homeDirectoryForCurrentUser
let base = home.appendingPathComponent("Library/Application Support/FlowScope")
let defaultClash = home.appendingPathComponent("Library/Application Support/io.github.clash-verge-rev.clash-verge-rev")
let socketDefault = "/tmp/verge/verge-mihomo.sock"
let dbName = "FlowScope.sqlite"
let appID = "local.flowscope.mac"
let hiddenTotal = "@total", direct = "@direct", unresolved = "@unknown"
let sqliteCopy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
struct StoreError:Error { var code:Int32; init(_ code:Int32){self.code=code} }
final class Store {
    private var pointer:OpaquePointer?
    let url:URL
    init(_ url:URL, read:Bool=false) throws {
        self.url=url
        let flags = read ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE)
        let r = sqlite3_open_v2(url.path,&pointer,flags,nil)
        guard r == SQLITE_OK else {sqlite3_close(pointer);pointer=nil;throw StoreError(r)}
        sqlite3_busy_timeout(pointer,1200)
        try run("PRAGMA trusted_schema=OFF")
        if read {try run("PRAGMA query_only=ON")}
    }
    deinit {sqlite3_close(pointer)}
    @discardableResult func run(_ sql:String,_ args:[Any]=[]) throws -> [[String]] {
        var stmt:OpaquePointer?
        let r=sqlite3_prepare_v2(pointer,sql,-1,&stmt,nil)
        guard r==SQLITE_OK else{throw StoreError(r)}
        defer {sqlite3_finalize(stmt)}
        guard args.count==Int(sqlite3_bind_parameter_count(stmt)) else{throw StoreError(SQLITE_MISUSE)}
        for (i,a) in args.enumerated() {
            let idx=Int32(i+1)
            let b:Int32
            switch a {
            case let v as Int64: b=sqlite3_bind_int64(stmt,idx,v)
            case let v as Int: b=sqlite3_bind_int64(stmt,idx,Int64(v))
            case let v as Double: b=sqlite3_bind_double(stmt,idx,v)
            case let v as String: b=sqlite3_bind_text(stmt,idx,v,-1,sqliteCopy)
            default: throw StoreError(SQLITE_MISMATCH)
            }
            guard b==SQLITE_OK else{throw StoreError(b)}
        }
        var rows=[[String]]()
        while true {
            let s=sqlite3_step(stmt)
            if s==SQLITE_DONE {return rows}
            guard s==SQLITE_ROW else{throw StoreError(s)}
            rows.append((0..<sqlite3_column_count(stmt)).map{ i in
                sqlite3_column_text(stmt,i).map{String(cString:$0)} ?? ""
            })
        }
    }
    func transaction(_ body:() throws->Void,read:Bool=false)throws {
        try run(read ? "BEGIN":"BEGIN IMMEDIATE")
        do {try body();try run("COMMIT")}catch{_ = try? run("ROLLBACK");throw error}
    }
    func meta(_ key:String)throws->String {
        try run("SELECT value FROM meta WHERE key=?",[key]).first?.first ?? ""
    }
    func put(_ key:String,_ value:String)throws {
        try run("INSERT OR REPLACE INTO meta VALUES(?,?)",[key,value])
    }
    func backup(to dest:URL)throws {
        guard !FileManager.default.fileExists(atPath:dest.path) else{throw StoreError(SQLITE_BUSY)}
        let to=try Store(dest)
        guard let b=sqlite3_backup_init(to.pointer,"main",pointer,"main") else{throw StoreError(SQLITE_ERROR)}
        let rc=sqlite3_backup_step(b,-1)
        let end=sqlite3_backup_finish(b)
        guard rc==SQLITE_DONE,end==SQLITE_OK,try to.run("PRAGMA quick_check").first?.first=="ok" else{throw StoreError(SQLITE_ERROR)}
    }
    func setup()throws {
        let version=try run("PRAGMA user_version").first?.first
        guard version=="0" || version=="1" else{throw StoreError(SQLITE_SCHEMA)}
        try run("PRAGMA journal_mode=WAL")
        try run("PRAGMA synchronous=FULL")
        try run("PRAGMA wal_autocheckpoint=512")
        if version=="1"{return}
        try transaction {
            try run("CREATE TABLE meta(key TEXT PRIMARY KEY,value TEXT NOT NULL) WITHOUT ROWID")
            try run("CREATE TABLE usage(t INTEGER,uid TEXT,node TEXT,up INTEGER NOT NULL,down INTEGER NOT NULL,PRIMARY KEY(t,uid,node)) WITHOUT ROWID")
            try run("CREATE TABLE subs(uid TEXT PRIMARY KEY,label TEXT,present INTEGER,active INTEGER,n INTEGER,seq INTEGER) WITHOUT ROWID")
            try run("CREATE TABLE nodeinfo(uid TEXT,nid TEXT,label TEXT,fingerprint TEXT,present INTEGER,PRIMARY KEY(uid,nid)) WITHOUT ROWID")
            try run("CREATE TABLE quota(uid TEXT,t INTEGER,used INTEGER,total INTEGER,PRIMARY KEY(uid,t)) WITHOUT ROWID")
            try run("CREATE TABLE events(t INTEGER,kind TEXT,note TEXT)")
            try run("CREATE INDEX event_time ON events(t)")
            try run("PRAGMA user_version=1")
        }
    }
}
struct Bytes:Codable,Equatable {
    var up:Int64=0,down:Int64=0
    var sum:Int64 {up+down}
    static func +(a:Self,b:Self)->Self {Self(up:a.up+b.up,down:a.down+b.down)}
    static func -(a:Self,b:Self)->Self {Self(up:a.up-b.up,down:a.down-b.down)}
    func cap(_ b:Self)->Self {Self(up:min(up,b.up),down:min(down,b.down))}
    var positive:Self {Self(up:max(up,0),down:max(down,0))}
}
func calendarFormat(_ date:Date,_ pattern:String)->String{
    let fmt=DateFormatter();fmt.locale=Locale(identifier:"zh_CN");fmt.dateFormat=pattern;return fmt.string(from:date)
}
