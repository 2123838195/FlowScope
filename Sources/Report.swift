import Foundation

func sizeText(_ n:Int64)->String {
    var value=Double(max(0,n)),i=0
    while value>=1024 && i<5{value/=1024;i+=1}
    return String(format:i==0 || value>=100 ? "%.0f":value>=10 ? "%.1f":"%.2f",value)+" "+["B","KiB","MiB","GiB","TiB","PiB"][i]
}
func pct(_ value:Double)->String{String(format:"%.2f%%",value*100)}
func stamp(_ time:Int,_ pattern:String="MM/dd HH:mm")->String {
    time==0 ? "暂无记录":calendarFormat(Date(timeIntervalSince1970:Double(time)),pattern)
}
func int(_ s:String)->Int{Int(s) ?? 0}
func i64(_ s:String)->Int64{Int64(s) ?? 0}
struct Subscription:Identifiable {
    var id:String,title:String,active:Bool,present:Bool,n:Int
    var bytes=Bytes()
    var used:Int64=0,quota:Int64=0,updated=0
    var bills=[Bill]()
    var since=0,last=0
}
struct NodeRow:Identifiable {
    var uid:String,nid:String,sub:String,name:String,bytes:Bytes,present:Bool
    var id:String{uid+"|"+nid}
}
struct Item:Identifiable{
    let id:String,t:Date,category:String,value:Int64
}
struct Report {
    var last=0,start=0,active=0,warning="",version="",state="",failure=""
    var subs=[Subscription](),nodes=[NodeRow](),events=[[String]](),bars=[Item]()
    var total=Bytes(),proxies=Bytes(),local=Bytes(),unknown=Bytes(),undated=Bytes()
    var discontinuities=0
    var peak:Peak?
    var domain=Date()...Date().addingTimeInterval(1)
    var coverage:Double?{total.sum>0 ? 1-Double(unknown.sum)/Double(total.sum):nil}
    var health:String{
        if !failure.isEmpty{return failure}
        if state=="off" {return "等待内核启动"}
        if state=="error" || !warning.isEmpty {return "需要检查"}
        if last==0 {return "等待首次采集"}
        if Int(Date().timeIntervalSince1970)-last>40{return "采集已中断"}
        return "正在采集"
    }
    static func load(period:Period,day:Date,focus:String?,includeBills:Bool=true,onlyPlans:Bool=false,database:URL=base.appendingPathComponent(dbName))throws->Report {
        var out=Report()
        if FileManager.default.fileExists(atPath:base.appendingPathComponent("fault").path){out.failure="存储或配置异常"}
        guard FileManager.default.fileExists(atPath:database.path) else {return out}
        let db=try Store(database,read:true)
        let first=period.from(day),end=period.to(day)
        try db.transaction({
            out.last=int(try db.meta("last"));out.start=int(try db.meta("since"))
            out.active=int(try db.meta("active"));out.warning=try db.meta("warning")
            out.version=try db.meta("version");out.state=try db.meta("status")
            let subs=try db.run("SELECT uid,label,active,present,n FROM subs ORDER BY present DESC,active DESC,seq")
            for s in subs {
                var item=Subscription(id:s[0],title:s[1],active:s[2]=="1",present:s[3]=="1",n:int(s[4]))
                if includeBills {try item.loadBills(db,out.start,out.last)}
                out.subs.append(item)
            }
            if onlyPlans {return}
            let totals=try db.run("""
            SELECT u.uid,u.node,sum(u.up),sum(u.down),n.label,n.present
            FROM usage u LEFT JOIN nodeinfo n ON u.uid=n.uid AND u.node=n.nid
            WHERE u.t>=? AND u.t<? GROUP BY u.uid,u.node ORDER BY sum(u.up+u.down) DESC
            """,[first,end])
            for r in totals {
                let b=Bytes(up:i64(r[2]),down:i64(r[3]))
                switch r[0] {
                case hiddenTotal:out.total=b
                case direct:out.local=b
                case unresolved:out.unknown=b
                default:
                    out.proxies=out.proxies+b
                    if let j=out.subs.firstIndex(where:{$0.id==r[0]}) {
                        out.subs[j].bytes=out.subs[j].bytes+b
                        out.nodes.append(NodeRow(uid:r[0],nid:r[1],sub:out.subs[j].title,name:r[4],bytes:b,present:r[5]=="1"))
                    }
                }
            }
            let missing=try db.run("SELECT sum(up),sum(down) FROM usage WHERE t<0 AND uid=? AND t<=? AND t>?",[hiddenTotal,-first,-end])[0]
            out.undated=Bytes(up:i64(missing[0]),down:i64(missing[1]))
            out.events=try db.run("SELECT t,kind,note FROM events WHERE t>=? AND t<? ORDER BY t DESC,rowid DESC LIMIT 60",[first,end])
            out.discontinuities=int(try db.run("SELECT count(*) FROM events WHERE kind IN ('gap','resume','stop') AND t>=? AND t<?",[first,end])[0][0])
            let from=period == .all ? min(out.start>0 ? out.start:first,end-1):first
            let lower=Date(timeIntervalSince1970:Double(from))
            out.domain=Calendar.current.startOfDay(for:lower)...Date(timeIntervalSince1970:Double(end))
            let unit=period == .day ? "%Y-%m-%d %H:00:00":"%Y-%m-%d 00:00:00"
            var params:[Any]=[first,end,hiddenTotal]
            if let focus {params.append(focus)}
            let points=try db.run("""
            SELECT CAST(strftime('%s',strftime('\(unit)',t,'unixepoch','localtime'),'utc') AS INTEGER) AS tick,
            CASE uid WHEN '@direct' THEN '直连' WHEN '@unknown' THEN '未归属' ELSE '代理' END AS cat,sum(up+down)
            FROM usage WHERE t>=? AND t<? AND uid!=? \(focus==nil ? "":"AND uid=?")
            GROUP BY tick,cat ORDER BY tick,cat
            """,params)
            out.bars=points.map{Item(id:$0[0]+$0[1],t:Date(timeIntervalSince1970:Double(int($0[0]))),category:$0[1],value:i64($0[2]))}
            let totalsByTime=Dictionary(grouping:out.bars,by:{$0.t}).mapValues{$0.reduce(Int64(0)){$0+$1.value}}
            if let high=totalsByTime.max(by:{$0.value==$1.value ? $0.key>$1.key:$0.value<$1.value}) {
                out.peak=Peak(day:high.key,value:high.value)
            }
        },read:true)
        if out.total != out.proxies+out.local+out.unknown {out.warning="统计未对齐，请检查数据库"}
        return out
    }
    static func quote(_ s:String)->String{
            let t=(s.first.map{"=+-@\t\r".contains($0)} ?? false) ? "'"+s:s
            return "\""+t.replacingOccurrences(of:"\"",with:"\"\"")+"\""
        }
    static func exportPlan(_ s:Subscription,to url:URL)throws {
        var rows=["\u{feff}订阅,订阅更新,累计已用字节,额度字节,对账起点,对账终点,套餐新增字节,本机确认字节,差额字节,同期全机未归属字节,说明"]
        for i in s.bills.indices {
            let bill=s.bills[i]
            let v=i+1<s.bills.count ? s.balance(i+1,i):nil
            let time="yyyy/MM/dd HH:mm:ss"
            var row=[s.title,stamp(bill.t,time),String(bill.used),String(bill.total),v.map{stamp($0.from,time)} ?? "",v.map{stamp($0.to,time)} ?? ""].map(quote)
            row.append(v?.increase.map(String.init) ?? "")
            row.append(v?.local.map(String.init) ?? "")
            row.append(v?.diff.map(String.init) ?? "")
            row.append(v?.local == nil ? "":String(v?.missing ?? 0))
            row.append(quote(v?.note ?? "最早记录"))
            rows.append(row.joined(separator:","))
        }
        try Data(rows.joined(separator:"\r\n").utf8).write(to:url,options:.atomic)
    }
    static func export(to url:URL,period:Period,day:Date,uid:String?,database:URL=base.appendingPathComponent(dbName))throws{
        let db=try Store(database,read:true)
        let first=period.from(day),end=period.to(day)
        var args:[Any]=[first,end,hiddenTotal]
        if let uid{args.append(uid)}
        let rows=try db.run("""
        SELECT CASE WHEN u.t<0 THEN '跨日待拆分' ELSE date(u.t,'unixepoch','localtime') END AS d,
        CASE u.uid WHEN '@direct' THEN '直连' WHEN '@unknown' THEN '未归属' ELSE s.label END,n.label,
        sum(u.up),sum(u.down),sum(u.up+u.down),s.seq
        FROM usage u LEFT JOIN subs s ON u.uid=s.uid LEFT JOIN nodeinfo n ON u.node=n.nid AND u.uid=n.uid
        WHERE abs(u.t)>=? AND abs(u.t)<? AND u.uid!=? \(uid==nil ? "":"AND u.uid=?")
        GROUP BY d,u.uid,u.node ORDER BY d,s.seq,sum(u.up+u.down) DESC
        """,args)
        let content="\u{feff}日期,订阅,节点,上传字节,下载字节,合计字节,订阅编号\r\n"+rows.map{$0.map(quote).joined(separator:",")}.joined(separator:"\r\n")
        try Data(content.utf8).write(to:url,options:.atomic)
    }
}
