import Foundation

struct Connection:Decodable {
    var id:String,upload:Int64,download:Int64,chains:[String]?,providerChains:[String]?,start:String?
}
struct Snapshot:Decodable {
    var uploadTotal:Int64,downloadTotal:Int64,connections:[Connection]?
}
struct Mark:Codable {
    var high:Bytes,key:Key,last:Double
}
struct Checkpoint:Codable {
    var identity="",time:Double=0
    var total=Bytes()
    var marks=[String:Mark]()
}
struct Slice:Hashable {
    var minute:Int64,key:Key
}
struct Ledger {
    var state=Checkpoint()
    var pending=[Slice:Bytes]()
    var events=[(Int,String,String)]()
    var dirty=false
    var lastSave=0.0
    var active=0
    var clipCount=0
    var regression:Bytes?
    var lastClock:Double=0
    let parser:ISO8601DateFormatter = {
        let p=ISO8601DateFormatter();p.formatOptions=[.withInternetDateTime,.withFractionalSeconds];return p
    }()
    init(_ db:Store)throws {
        let s=try db.meta("checkpoint")
        if !s.isEmpty {state=try JSONDecoder().decode(Checkpoint.self,from:Data(s.utf8))}
    }
    mutating func event(_ t:Double,_ kind:String,_ msg:String){
        events.append((Int(t),kind,msg))
        dirty=true
    }
    mutating func add(_ minute:Int64,_ key:Key,_ value:Bytes){
        guard value.sum>0 else{return}
        let sl=Slice(minute:minute,key:key)
        pending[sl]=(pending[sl] ?? Bytes())+value
        dirty=true
    }
    mutating func accept(_ s:Snapshot,_ session:String,_ cat:Catalog,_ now:Double)throws {
        let end=Bytes(up:s.uploadTotal,down:s.downloadTotal)
        guard end.up>=0,end.down>=0,end.up<Int64.max/4,end.down<Int64.max/4 else{throw StoreError(-91)}
        let first=state.identity.isEmpty
        let changed=state.identity != session
        let reset = !changed && (end.up<state.total.up || end.down<state.total.down)
        // Do not lower a watermark on a single stale response. Confirm a reset with a second sample.
        if reset && regression == nil {
            regression=end
            return
        }
        let priorReset=regression
        regression=nil
        let gap=now-state.time
        let minute=Int64(now)/60*60
        if first {event(now,"start","已建立基线，旧流量不计入")}
        else if changed {event(now,"gap","内核已更换，旧内核最后一次采样后的流量未知。间隔 \(max(0,Int(gap))) 秒")}
        else if reset {event(now,"gap","累计计数回退，重新建立基线")}
        else if gap>10 || gap < -1 {event(now,"resume","间隔 \(Int(gap)) 秒，按累计量恢复，部分连接可能无法归属")}
        let baseline=first || reset
        if changed || reset {state.marks.removeAll(keepingCapacity:false)}
        let delta:Bytes
        if first {delta=Bytes()}
        else if reset {delta=(end-(priorReset ?? end)).positive}
        else if changed {delta=end}
        else {delta=end-state.total}
        // Negative timestamp marks an interval crossing local midnight with no reliable daily split.
        let split = !first && gap>10 && !Calendar.current.isDate(Date(timeIntervalSince1970:now),inSameDayAs:Date(timeIntervalSince1970:state.time))
        let bucket=split ? -minute:minute
        add(bucket,.total,delta)
        var budget=delta
        let rows=s.connections ?? []
        active=rows.count
        var didClip=false
        for c in rows {
            guard !c.id.isEmpty,c.id.utf8.count<160,c.upload>=0,c.download>=0,c.upload<Int64.max/4,c.download<Int64.max/4 else{continue}
            let value=Bytes(up:c.upload,down:c.download)
            var m:Mark
            if let old=state.marks[c.id] {m=old}
            else {
                let key=cat.resolve(c.chains ?? [])
                var skip=baseline
                if !changed && !baseline && value.sum>0 {
                    if let str=c.start,let start=parser.date(from:str) {
                        if start.timeIntervalSince1970 < state.time-0.5 {skip=true}
                    }else if gap>10 {skip=true}
                }
                m=Mark(high:skip ? value:Bytes(),key:key,last:now)
                dirty=true
            }
            m.last=now
            let want=(value-m.high).positive
            // Totals are read before JSON encodes each live counter. A connection can be slightly ahead.
            let spend=want.cap(budget)
            if spend != want {didClip=true}
            m.high=m.high+spend
            budget=budget-spend
            add(bucket,m.key,spend)
            state.marks[c.id]=m
        }
        clipCount=didClip ? clipCount+1:0
        if clipCount==8 {event(now,"check","连接与内核计数持续不一致，已限制归属字节数至内核增量")}
        add(bucket,.unknown,budget) // residual including short connections
        if state.marks.count>rows.count+512 || now-lastClock>5 || now<lastClock {
            state.marks=state.marks.filter{now-$0.value.last<15 && $0.value.last<=now+2}
            lastClock=now
        }
        state.time=now;state.identity=session;state.total=end
    }
    mutating func flush(_ db:Store,_ now:Double,_ status:String,_ warning:String,_ version:String,force:Bool=false)throws{
        if !force && now>=lastSave && now-lastSave < (dirty ? 5:25) {return}
        let raw=try JSONEncoder().encode(state)
        try db.transaction {
            for (s,b) in pending {
                try db.run("INSERT INTO usage VALUES(?,?,?,?,?) ON CONFLICT(t,uid,node) DO UPDATE SET up=up+excluded.up,down=down+excluded.down",[s.minute,s.key.uid,s.key.node,b.up,b.down])
            }
            for (t,k,n) in events {try db.run("INSERT INTO events VALUES(?,?,?)",[t,k,n])}
            if state.time>0,try db.meta("since").isEmpty {try db.put("since",String(Int(state.time)))}
            try db.put("checkpoint",String(decoding:raw,as:UTF8.self))
            try db.put("last",String(Int(state.time)))
            try db.put("status",status);try db.put("warning",warning)
            try db.put("version",version);try db.put("active",String(active))
        }
        lastSave=now;pending.removeAll(keepingCapacity:true);events.removeAll();dirty=false
    }
}
