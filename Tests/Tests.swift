import Foundation
func expect(_ v:Bool,_ msg:String){if !v {fatalError(msg)};print("PASS",msg)}
@main enum Tests {
 static func main() throws {
    let dir=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
    let folder=dir.appendingPathComponent("profiles")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:dir)}
    let db=try Store(dir.appendingPathComponent(dbName))
    try db.setup()
    if ProcessInfo.processInfo.environment["FLOWSCOPE_LIVE_TESTS"]=="1" {
      let live=try Catalog.build(defaultClash,db)
      print("Local profiles",live.count,"matched",live.activeNodes,"issues",live.warning)
    }
    func config(_ current:String,_ name:String="Tokyo",_ b:Bool=true)throws -> Catalog {
        let profiles="current: "+current+"\nitems:\n- {type: remote, uid: A, file: A.yaml, name: abc123456789abcdef123456789}\n"+(b ? "- {type: remote, uid: B, file: B.yaml, name: bravo}\n":"")
        try Data(profiles.utf8).write(to:dir.appendingPathComponent("profiles.yaml"))
        for id in ["A","B"] {
            let body="proxies:\n  - {name: '"+name+"', server: "+id+", port: 40, type: http}\n"
            try Data(body.utf8).write(to:folder.appendingPathComponent(id+".yaml"))
            if id==current {try Data(body.utf8).write(to:dir.appendingPathComponent("clash-verge.yaml"))}
        }
        return try Catalog.build(dir,db)
    }
    let a=try config("A"),b=try config("B")
    let key=a.resolve(["Tokyo","Group"])
    expect(key.uid != b.resolve(["Tokyo"]).uid && key != .unknown,"same name across subscriptions")
    expect(try db.run("SELECT label FROM subs WHERE uid=?",[key.uid])[0][0].hasPrefix("订阅"),"opaque name masked")
    let c=try config("A","New Tokyo",false)
    expect(c.resolve(["New Tokyo"])==key,"unique endpoint renamed")
    expect(try db.run("SELECT present FROM subs WHERE uid=?",[b.current])[0][0]=="0","removed profile archived")
    expect(try config("B").count==2,"added profile discovered")
    var ledger=try Ledger(db)
    var t=Date().timeIntervalSince1970
    func send(_ total:Int64,_ rows:[(String,Int64,String)],_ cat:Catalog,_ id:String="one")throws{
        t+=0.25
        let conns=rows.map{Connection(id:$0.0,upload:$0.1,download:$0.1*2,chains:[$0.2],providerChains:nil,start:nil)}
        try ledger.accept(Snapshot(uploadTotal:total,downloadTotal:total*2,connections:conns),id,cat,t)
    }
    func save()throws {try ledger.flush(db,t,"ok","","test",force:true)}
    func amount(_ k:String)throws->Int64 {
        let v=try db.run("SELECT COALESCE(SUM(up+down),0) FROM usage WHERE uid=?",[k])
        return Int64(v[0][0])!
    }
    try send(500,[("x",200,"Tokyo")],a)
    try save()
    expect(try amount(hiddenTotal)==0,"first frame excluded")
    for _ in 0..<100 {try send(600,[("x",300,"Tokyo")],a)}
    try save()
    expect(try amount(key.uid)==300,"100 identical inputs")
    try send(750,[("x",350,"Tokyo"),("y",50,"Tokyo"),("z",20,"DIRECT")],b)
    try save()
    expect(try amount(key.uid)==450 && amount(b.current)==150 && amount(direct)==60 && amount(unresolved)==90,"subscription switch, DIRECT, unseen traffic")
    try send(800,[("y",100,"Tokyo")],b)
    ledger=try Ledger(db)
    try send(800,[("y",100,"Tokyo")],b)
    try save()
    expect(try amount(b.current)==300,"lost in-memory batch recovered once")
    ledger=try Ledger(db)
    try send(800,[("y",100,"Tokyo")],b)
    try save()
    expect(try amount(b.current)==300,"relaunch after commit")
    try send(810,[("y",115,"Tokyo")],b)
    try send(815,[("y",115,"Tokyo")],b)
    try save()
    expect(try amount(b.current)==345,"non-atomic snapshot reconciled")
    try send(780,[],a)
    try send(815,[("y",115,"Tokyo")],b)
    try save()
    expect(try amount(hiddenTotal)==315*3,"ignore one stale snapshot without lowering watermark")
    try send(0,[],a);try send(0,[],a)
    try send(100,[("z",100,"Tokyo")],a)
    try send(180,[("z",180,"Tokyo")],a,"two")
    try save()
    expect(try amount(hiddenTotal)==(315+100+180)*3,"reset and new session")
    let old=try amount(hiddenTotal)
    do {
        try db.transaction {
            try db.run("UPDATE usage SET up=1")
            throw StoreError(1)
        }
    }catch{}
    expect(try amount(hiddenTotal)==old,"rollback")
    let backup=dir.appendingPathComponent("backup.sqlite")
    try db.backup(to:backup)
    let r=try Store(backup,read:true)
    let counts=try r.run("SELECT SUM(CASE WHEN uid='@total' THEN up ELSE -up END), SUM(CASE WHEN uid='@total' THEN down ELSE -down END) FROM usage")
    expect(counts[0]==["0","0"],"backup, per-direction reconciliation")
 }
}
