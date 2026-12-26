import Foundation
import Darwin

enum MeterError:Error {case socket(Int32), invalid}
struct Version:Decodable {var version:String}
func fetch(_ name:String,_ path:String)throws->(Data,String) {
    var p:UnsafeMutablePointer<UInt8>?
    var identity=[CChar](repeating:0,count:192)
    let n=fsfetch(path,"http://localhost/"+name,&p,&identity,Int32(identity.count))
    guard n>0,let p else{throw MeterError.socket(n)}
    return (Data(bytes:p,count:Int(n)),String(cString:identity))
}
func readVersion(_ path:String)->String {
    guard let response=try? fetch("version",path),
          let v=try? JSONDecoder().decode(Version.self,from:response.0) else{return "未知"}
    return String(v.version.prefix(64))
}
struct Relaxed:Decodable {let uploadTotal:Int64, downloadTotal:Int64}
func parseFrame(_ d:Data)throws->(Snapshot,Bool){
    let decoder=JSONDecoder()
    if let snap=try? decoder.decode(Snapshot.self,from:d),snap.connections != nil {return (snap,true)}
    let sum=try decoder.decode(Relaxed.self,from:d)
    let fields=try JSONSerialization.jsonObject(with:d) as? [String:Any]
    return (Snapshot(uploadTotal:sum.uploadTotal,downloadTotal:sum.downloadTotal,connections:nil),fields?["connections"] is NSNull)
}
func now()->Double {Date().timeIntervalSince1970}
func uptime()->Double {Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))/1e9}
func pauseFor(_ seconds:Double){
    let until=uptime()+seconds
    while fsquit()==0 {
        let remain=until-uptime()
        if remain<=0{break}
        usleep(useconds_t(min(0.5,remain)*1e6))
    }
}
func notifyIfEnabled(_ folder:URL) {
    let flag=folder.appendingPathComponent("alerts")
    let stamp=folder.appendingPathComponent("last-alert")
    guard FileManager.default.fileExists(atPath:flag.path) else{return}
    if let d=try? stamp.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
       Date().timeIntervalSince(d)<3600 {return}
    let ui=URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("FlowScope")
    let p=Process();p.executableURL=ui;p.arguments=["--notice"]
    p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
    try? Data().write(to:stamp,options:.atomic)
    try? p.run()
}
@main enum Worker {
    static func main(){
        umask(0o077)
        fssignals()
        let args=CommandLine.arguments
        let lab=args.count==5 && args[1]=="--test"
        let root=lab ? URL(fileURLWithPath:args[2]) : base
        let config=lab ? URL(fileURLWithPath:args[3]) : defaultClash
        let pinned=lab ? args[4]:nil
        do {try run(root,config,pinned)}
        catch {
            let msg="采集器发生存储或配置错误，正在等待恢复"
            try? Data(msg.utf8).write(to:root.appendingPathComponent("fault"),options:.atomic)
            notifyIfEnabled(root);exit(75)
        }
    }
    static func run(_ root:URL,_ config:URL,_ pinned:String?)throws {
        let manager=FileManager.default
        var path=pinned ?? Catalog.path(config)
        if !manager.fileExists(atPath:path){return}
        try manager.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let lock=fslock(root.appendingPathComponent(".lock").path)
        if lock == -2{return}
        guard lock>=0 else{throw StoreError(-1)}
        defer{close(lock);fsreset()}
        var firstFrame:(Data,String)?
        do {firstFrame=try fetch("connections",path)}
        catch MeterError.socket(-1){return}
        catch {fsreset()}
        let db=try Store(root.appendingPathComponent(dbName))
        try db.setup()
        var cat=try Catalog.build(config,db)
        var stamps=cat.files.map(fileStamp)
        var ledger=try Ledger(db)
        let recovered=try db.meta("status")=="ok"
        if recovered {ledger.event(now(),"recover","采集器重新接入，沿用上次提交的检查点")}
        var version=readVersion(path)
        var lastCheck=0.0,firstFailure=0.0,errors=0,checks=0,head=true
        var lastBeat=0.0
        let fault=root.appendingPathComponent("fault")
        var reason=""
        var warningSince=0.0
        while fsquit()==0 {
            let tick=uptime()
            if tick-lastBeat>1 {
                if fspulse()==0{break}
                lastBeat=tick
            }
            if tick-lastCheck>=0.20 || errors>0 {
                let latest=cat.files.enumerated().map{idx,url in
                    idx<2 || checks%4==0 ? fileStamp(url):stamps[idx]
                }
                checks+=1
                if latest != stamps || (cat.warning != "" && checks%30==0) || (cat.files.isEmpty && checks%5==0) {
                    var fresh=try Catalog.build(config,db)
                    if fresh.files.isEmpty{fresh.files=cat.files}
                    if fresh.current != cat.current{ledger.event(now(),"switch","检测到生效订阅改变，已建立的连接沿用原归属")}
                    cat=fresh
                    stamps=cat.files.map(fileStamp)
                    if pinned==nil && path != cat.socket {path=cat.socket;fsreset();firstFrame=nil}
                }
                lastCheck=tick
            }
            do {
                let data:(Data,String)
                if let firstFrame {data=firstFrame}else {data=try fetch("connections",path)}
                firstFrame=nil
                let t=now()
                let (snap,full)=try parseFrame(data.0)
                if ledger.state.identity != data.1 && !head {version=readVersion(path)}
                if errors>0 {ledger.event(t,"resume","已重新连接内核");version=readVersion(path)}
                try ledger.accept(snap,data.1,cat,t)
                let warning = !full ? "接口明细格式已变化，仅核对总量":ledger.clipCount>=8 ? "连接计数与总量不一致，明细可能不完整":cat.warning
                try ledger.flush(db,t,"ok",warning,version,force:head || errors>0 || reason != warning)
                if head || errors>0 {try? manager.removeItem(at:fault)}
                if warning.isEmpty {warningSince=0}
                else if warningSince==0 {warningSince=tick}
                else if tick-warningSince>60 {notifyIfEnabled(root);warningSince=tick}
                reason=warning;head=false;errors=0
                // Each request finishes before another starts. Back off under high concurrency.
                let spacing=ledger.active>1000 ? 1.0:ledger.active>240 ? 0.5:0.25
                pauseFor(max(0.06,spacing-(uptime()-tick)))
            }catch let e as StoreError where e.code != -91 {throw e}
            catch {
                fsreset();firstFrame=nil
                errors+=1
                if errors==1 {firstFailure=tick}
                let gone:Bool
                if case MeterError.socket(-1)=error {gone=true}else{gone=false}
                if gone && errors>=3 {
                    ledger.event(now(),"stop","内核已断开，最后一次采样之后的尾段未知")
                    try ledger.flush(db,now(),"off","",version,force:true)
                    return
                }
                if errors%15==0 {notifyIfEnabled(root)}
                if tick-firstFailure>5 && (errors==5 || errors%15==0) {
                    ledger.event(now(),"gap","接口超时、格式变化或身份不可用，等待重试")
                    try ledger.flush(db,now(),"error","无法核实内核数据，正在重连",version,force:true)
                }
                pauseFor(errors==1 ? 0.5:errors==2 ? 1.0:errors==3 ? 2:4)
            }
        }
        try ledger.flush(db,now(),"off",reason,version,force:true)
    }
}
