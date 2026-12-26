import Foundation

func deltaText(_ value:Int64)->String {(value<0 ? "−":"")+sizeText(abs(value))}
func oneDecimal(_ value:Double)->String {String(format:"%.1f",value)}
struct Bill:Identifiable {
    let t:Int,used:Int64,total:Int64
    var id:Int {t}
    var minute:Int {t/60*60}
    var local:Int64=0,unknown:Int64=0
    var gap=false
}
struct Balance {
    let from:Int,to:Int
    var increase:Int64?
    var local:Int64?
    var missing:Int64=0
    var gap=false
    var reason=""
    var diff:Int64? {
        guard let increase,let local else{return nil}
        return increase-local
    }
    var share:Double? {
        guard let increase,increase>0,let local else{return nil}
        return Double(local)/Double(increase)
    }
    var note:String {
        if !reason.isEmpty {return reason}
        let hint=(diff ?? 0)<0 ? "本机用量高于套餐增量，可能有上报延迟或计费倍率差异。":"差额可能来自其他设备、计费倍率或上报延迟，无法归到个人。"
        return (gap ? "期间有采集中断。":"")+"全机未归属 "+sizeText(missing)+"。"+hint
    }
}
enum Choice:Equatable {
    case recent,days(Int),pair(Int,Int)
    var title:String {
        switch self {
        case .recent:return "最近两次"
        case .days(let d):return "近 \(d) 天"
        case .pair:return "自选记录"
        }
    }
}
extension Subscription {
    var remaining:Int64 {max(0,quota-used)}
    var ratio:Double {quota>0 ? Double(used)/Double(quota):0}
    mutating func loadBills(_ db:Store,_ since:Int,_ last:Int)throws {
        self.since=since;self.last=last
        let q=try db.run("SELECT t,used,total FROM quota WHERE uid=? ORDER BY t DESC LIMIT 366",[id])
        bills=q.map{ Bill(t:int($0[0]),used:i64($0[1]),total:i64($0[2])) }
        guard let top=bills.first else{return}
        used=top.used;quota=top.total;updated=top.t
        // Each minute contributes to at most one adjacent interval. Wider ranges sum these.
        for i in bills.indices.dropLast() {
            let a=bills[i+1].minute,b=bills[i].minute
            guard b>a,b<=last,b>=since,since>0 else{continue}
            let stats=try db.run("SELECT uid,sum(up+down) FROM usage WHERE t>=? AND t<? AND uid IN (?,?) GROUP BY uid",[a,b,id,unresolved])
            for r in stats {
                if r[0]==id {bills[i].local=i64(r[1])} else {bills[i].unknown=i64(r[1])}
            }
            bills[i].gap = !(try db.run("SELECT 1 FROM events WHERE kind IN ('gap','stop','resume') AND t>=? AND t<? LIMIT 1",[a,b])).isEmpty
        }
    }
    func indices(_ pick:Choice)->(Int,Int)? {
        guard bills.count>1 else{return nil}
        switch pick {
        case .recent:return (1,0)
        case .days(let n):
            let target=at(updated).plus(-n).seconds
            guard let i=bills.indices.dropFirst().min(by:{abs(bills[$0].t-target)<abs(bills[$1].t-target)}),
                  abs(bills[i].t-target)<=43200 else {return nil}
            return (i,0)
        case .pair(let a,let b):
            guard let i=bills.firstIndex(where:{$0.t==a}),let j=bills.firstIndex(where:{$0.t==b}),i>j else{return nil}
            return (i,j)
        }
    }
    func balance(_ i:Int,_ j:Int)->Balance {
        let a=bills[i],b=bills[j]
        var result=Balance(from:a.minute,to:b.minute)
        let rows=j..<i
        if rows.contains(where:{ bills[$0].total != bills[$0+1].total || bills[$0].used < bills[$0+1].used }) {
            result.reason="套餐额度变更或用量已重置，暂停跨周期对账。"
            return result
        }
        result.increase=b.used-a.used
        if a.minute>=b.minute {result.reason="两次更新在同一分钟，暂时无法对账。";return result}
        if a.t<since || since==0 {result.reason="起点早于本机开始采集的时间。请选取开始采集后的两次更新。";return result}
        if b.minute>last {result.reason="本机采集尚未覆盖终点，请稍后刷新。";return result}
        result.local=rows.reduce(Int64(0)){$0+bills[$1].local}
        result.missing=rows.reduce(Int64(0)){$0+bills[$1].unknown}
        result.gap=rows.contains(where:{bills[$0].gap})
        return result
    }
    func compare(_ pick:Choice)->Balance? {
        guard let (i,j)=indices(pick) else{return nil}
        return balance(i,j)
    }
    // Use a measured span, never invent daily usage between irregular cache updates.
    func rate(reset:Int)->(daily:Double,days:Double)? {
        guard let b=bills.first,b.t<=Date().seconds else {return nil}
        let limit=at(b.t).plus(-7).seconds
        let start=reset>0 ? nextReset(reset,after:at(b.t),previous:true).seconds:0
        var base=b
        for s in bills.dropFirst() {
            if s.t<max(start,limit) || s.used>base.used || s.total != b.total {break}
            base=s
        }
        let days=Double(b.t-base.t)/86400
        guard days>=0.95 else{return nil}
        return (Double(b.used-base.used)/days,days)
    }
}

func nextReset(_ day:Int,after now:Date=Date(),previous:Bool=false)->Date {
    func date(_ start:Date)->Date {min(start.plus(max(0,day-1)),start.plus(1,.month).plus(-1))}
    let x=now.monthStart
    let candidate=date(x)
    if previous {return candidate<=now ? candidate:date(x.plus(-1,.month))}
    return candidate>now ? candidate:date(x.plus(1,.month))
}
struct Budget {
    var remainingDays:Int?
    var rate:Double?
    var span:Double=0
    var available:Double?
    var projected:Double?
    var stale=false
    init(_ s:Subscription,reset:Int,now:Date=Date()) {
        let days=Calendar.current.dateComponents([.day],from:now.midnight,to:nextReset(reset,after:now)).day ?? 0
        let validity=reset>0 ? nextReset(reset,after:now,previous:true).seconds:0
        stale=s.updated<max(now.plus(-7).seconds,validity) || s.updated>now.seconds
        guard !stale else{return}
        if reset>0,days>0 {
            remainingDays=days;available=Double(s.remaining)/Double(days)
        }
        if let estimate=s.rate(reset:reset) {
            rate=estimate.daily;span=estimate.days
            if let left=remainingDays {
                projected=Double(s.remaining)-Double(left)*estimate.daily
            }
        }
    }
}
