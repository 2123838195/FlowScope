import Foundation

extension Date {
    var midnight:Date { Calendar.current.startOfDay(for:self) }
    var monthStart:Date { Calendar.current.dateInterval(of:.month,for:self)!.start }
    func plus(_ n:Int,_ unit:Calendar.Component = .day)->Date {
        Calendar.current.date(byAdding:unit,value:n,to:self) ?? self
    }
    var seconds:Int { Int(timeIntervalSince1970) }
}
func at(_ t:Int)->Date {Date(timeIntervalSince1970:TimeInterval(t))}

// Every query, including CSV and drill-downs, uses [start, end).
enum Period:Equatable,Hashable {
    case day,week,month,thirty,all,custom(Date),interval(Int,Int)
    static let allCases:[Period] = [.day,.week,.month,.thirty,.all]
    var rawValue:String {
        switch self {
        case .day:return "单日"
        case .week:return "近 7 天"
        case .thirty:return "近 30 天"
        case .month:return "整月"
        case .all:return "全部"
        case .custom:return "自定范围"
        case .interval:return "同期"
        }
    }
    func from(_ day:Date)->Int {
        switch self {
        case .day:return day.midnight.seconds
        case .week,.thirty:return day.midnight.plus(self == .week ? -6:-29).seconds
        case .month:return day.monthStart.seconds
        case .all:return 0
        case .custom(let start):return start.midnight.seconds
        case .interval(let a,_):return a
        }
    }
    func to(_ day:Date)->Int {
        switch self {
        case .all:return Date().midnight.plus(1).seconds
        case .month:return min(day.monthStart.plus(1,.month),Date().midnight.plus(1)).seconds
        case .interval(_,let b):return b
        default:return day.midnight.plus(1).seconds
        }
    }
}
struct Selection:Equatable,Hashable {
    var period:Period = .day
    var day:Date = Date().midnight
    var follow=true
    var a:Date {at(period.from(day))}
    var b:Date {at(period.to(day)-1).midnight}
    var today:Bool {Calendar.current.isDateInToday(day)}
    var month:Bool {period == .month && day.monthStart == Date().monthStart}
    var more:Bool {period != .day && period != .month}
    var custom:Bool {if case .custom=period{return true};return false}
    var interval:Bool {if case .interval=period{return true};return false}
    var label:String {
        let c=Calendar.current
        let year=c.component(.year,from:day)==c.component(.year,from:Date())
        switch period {
        case .all:return "全部记录"
        case .day:return calendarFormat(day,year ? "M 月 d 日 EEE":"yyyy/MM/dd")
        case .month:return calendarFormat(day,"yyyy 年 M 月")
        case .interval:return "同期 · "+stamp(period.from(day),"M/d")+" – "+stamp(period.to(day),"M/d")
        default:
            let same=c.component(.year,from:a)==c.component(.year,from:b)
            return calendarFormat(a,year && same ? "M/d":"yy/M/d")+" – "+calendarFormat(b,same ? "M/d":"yy/M/d")
        }
    }
    var detail:String {
        if interval {return stamp(period.from(day),"yyyy/M/d HH:mm")+" 至 "+stamp(period.to(day),"yyyy/M/d HH:mm")+"（不含终点）"}
        if period == .all {return "全部记录"}
        return calendarFormat(a,"yyyy/M/d")+(a==b ? "":" 至 "+calendarFormat(b,"yyyy/M/d"))
    }
    static func pick(_ p:Period,_ date:Date=Date())->Selection {
        let today=Date().midnight
        var d=min(date.midnight,today)
        if p == .month {d=min(d.monthStart.plus(1,.month).plus(-1),today)}
        var s=Selection(period:p,day:d,follow:d==today)
        if s.custom || s.interval {s.follow=false}
        return s
    }
    func canStep(_ n:Int)->Bool {
        period != .all && !interval && (n<0 ? a > at(0).midnight:b < Date().midnight)
    }
    func stepping(_ n:Int)->Selection {
        guard canStep(n) else {return self}
        if period == .month {return .pick(.month,day.monthStart.plus(n,.month))}
        return .pick(custom ? .custom(a.plus(n)):period,day.plus(n))
    }
}

struct Peak:Identifiable {
    let day:Date, value:Int64
    var id:Date {day}
}
struct CalendarReadout {
    static func fetch(_ month:Date,_ uid:String?,database:URL=base.appendingPathComponent(dbName))throws->[Int:Int64] {
        let db=try Store(database,read:true)
        var args:[Any]=[month.plus(-7).seconds,month.plus(42).seconds]
        if let uid {args.append(uid)}else{args += [hiddenTotal,direct,unresolved]}
        let rows=try db.run("""
        SELECT strftime('%Y%m%d',t,'unixepoch','localtime') AS d,sum(up+down)
        FROM usage WHERE t>=? AND t<? AND \(uid == nil ? "uid NOT IN (?,?,?)":"uid=?") GROUP BY d
        """,args)
        var result=[Int:Int64]()
        for r in rows {result[int(r[0])]=i64(r[1])}
        return result
    }
}
