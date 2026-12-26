import Foundation
@main enum ReportTests {
 static func main()throws{
   let dir=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
   try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
   defer{try? FileManager.default.removeItem(at:dir)}
   let target=dir.appendingPathComponent("test.sqlite")
   let db=try Store(target)
   try db.setup()
   let now=Int(Date().timeIntervalSince1970)
   let t=now/60*60-86400
   try db.put("last",String(now));try db.put("since",String(t-100))
   try db.run("INSERT INTO subs VALUES('q','Test',1,1,1,1)")
   try db.run("INSERT INTO nodeinfo VALUES('q','s','=SUM(1)','abc',1)")
   try db.run("INSERT INTO quota VALUES('q',?,100,20000),('q',?,2300,20000)",[t,t+180])
   try db.run("INSERT INTO usage VALUES(?,'q','s',200,300),(?,'@unknown','',50,50),(?,'@total','',250,350)",[t,t,t])
   let r=try Report.load(period:.week,day:Date(),focus:nil,database:target)
   precondition(r.total.sum==600 && r.proxies.sum==500 && r.unknown.sum==100 && r.bars.count==2 && r.nodes.count==1)
   precondition(r.subs[0].compare(.recent)?.local==500 && r.subs[0].compare(.recent)?.diff==1700)
   let csv=dir.appendingPathComponent("test.csv")
   try Report.export(to:csv,period:.all,day:Date(),uid:nil,database:target)
   let s=try String(contentsOf:csv,encoding:.utf8)
   precondition(s.contains("'=SUM(1)") && s.contains("500") && s.contains("未归属"))
   print("PASS shared comparison, trend, split totals and CSV sanitization")
   let today=Date().midnight
   let nowDay=Selection.pick(.day)
   precondition(!nowDay.canStep(1) && nowDay.stepping(-1).day==today.plus(-1))
   for period in [Period.day,.week,.thirty,.month,.custom(today.plus(-13))] {
     let s=Selection.pick(period)
     precondition(s.stepping(-1).stepping(1)==s)
     precondition(!s.canStep(1))
   }
   let month=Selection.pick(.month)
   let prior=month.stepping(-1)
   precondition(prior.a==today.monthStart.plus(-1,.month) && prior.b==today.monthStart.plus(-1))
   let feb=Calendar.current.date(from:DateComponents(year:2024,month:2,day:4))!
   let leap=Selection.pick(.month,feb)
   precondition(leap.a.plus(28)==leap.b && nextReset(31,after:feb)==leap.b)
   precondition(nextReset(31,after:leap.b)==leap.b.plus(31))
   let dec=Selection.pick(.month,Calendar.current.date(from:DateComponents(year:2024,month:1,day:1))!).stepping(-1)
   precondition(calendarFormat(dec.b,"yyyy-MM-dd")=="2023-12-31")
   let all=Selection.pick(.all)
   precondition(!all.canStep(-1) && !all.canStep(1))
   print("PASS month / leap day / year rollover / short months / custom shifts / future lock")
   let exact=Period.interval(t,t+180)
   try db.run("INSERT INTO usage VALUES(?,'q','s',500,600),(?,'@total','',500,600)",[t+180,t+180])
   let x=try Report.load(period:exact,day:Date(),focus:"q",database:target)
   precondition(x.subs[0].bytes.sum==500 && x.peak?.value==500)
   precondition(x.subs[0].compare(.recent)?.local==500)
   let calendar=try CalendarReadout.fetch(at(t).monthStart,"q",database:target)
   precondition(calendar.values.reduce(0,+)==1600)
   try Report.export(to:csv,period:exact,day:Date(),uid:"q",database:target)
   let detail=try String(contentsOf:csv,encoding:.utf8)
   precondition(detail.contains("500") && !detail.contains("1100"))
   try Report.exportPlan(x.subs[0],to:csv)
   let out=try String(contentsOf:csv,encoding:.utf8)
   precondition(out.contains(",2200,500,1700,100,"))
   try db.run("INSERT INTO quota VALUES('q',?,2600,20000),('q',?,2700,20000)",[t+360,t+380])
   try db.run("INSERT INTO events VALUES(?,'gap','test')",[t+300])
   let y=try Report.load(period:.all,day:Date(),focus:nil,database:target)
   let q=y.subs[0]
   let combined=q.compare(.pair(t,t+380))
   precondition(q.compare(.recent)?.local==nil && combined?.local==1600 && combined?.increase==2600 && combined?.gap==true)
   precondition(q.balance(2,1).diff == -800)
   precondition(q.indices(.days(3))==nil)
   try db.run("INSERT INTO quota VALUES('q',?,5,20000),('q',?,2900,20000)",[t+480,t+600])
   let z=try Report.load(period:.week,day:Date(),focus:nil,database:target)
   precondition(z.subs[0].compare(.pair(t,t+600))?.increase==nil)
   var plan=q
   plan.bills=[Bill(t:today.seconds,used:5000,total:10000),Bill(t:today.plus(-3).seconds,used:2000,total:10000)]
   plan.updated=today.seconds;plan.used=5000;plan.quota=10000
   precondition(plan.indices(.days(3))?.0==1 && plan.rate(reset:0) != nil)
   precondition(Budget(plan,reset:0,now:today.plus(8)).stale)
   precondition(Budget(plan,reset:0,now:today).rate != nil)
   print("PASS quota CSV / node boundaries / irregular updates / gaps / same minute / reset / forecast")

   var demo=Report()
   let stub=at(1_735_689_600).midnight
   demo.domain=stub...stub.plus(24,.hour)
   demo.bars=[Item(id:"a",t:stub,category:"代理",value:512),
              Item(id:"b",t:stub,category:"直连",value:128),
              Item(id:"c",t:stub.plus(23,.hour),category:"未归属",value:5)]
   let plot=PlotSeries(demo,hourly:true)
   precondition(plot.slots.count==24 && plot.maximum==640 && plot.slots[23].unknown==5)
   precondition(plot.slots[1].total==0 && plot.slots.reduce(Int64(0)){$0+$1.total}==645)
   demo.bars.removeLast()
   demo.domain=stub...stub.plus(7)
   let week=PlotSeries(demo,hourly:false)
   if demo.domain.upperBound.seconds-stub.seconds==7*86400 {
     precondition(week.slots.count==7 && week.slots.last?.total==0 && week.maximum==640)
   }
   demo.domain=stub...stub.plus(100)
   precondition(PlotSeries(demo,hourly:false).slots.isEmpty)
   demo.domain=stub...stub.plus(5,.hour)
   precondition(PlotSeries(demo,hourly:false).slots.isEmpty)
   print("PASS hourly and daily plot positions / totals / gaps / native fallback")

   guard ProcessInfo.processInfo.environment["FLOWSCOPE_LIVE_TESTS"]=="1" else{return}
   for p in Period.allCases {
     let l=try Report.load(period:p,day:Date(),focus:nil)
     precondition(l.total==l.proxies+l.local+l.unknown)
     let graph=PlotSeries(l,hourly:p == .day)
     if !graph.slots.isEmpty {
       precondition(graph.slots.reduce(Int64(0)){$0+$1.total}==l.total.sum)
     }
     print("PASS local",p.rawValue)
   }
 }
}
