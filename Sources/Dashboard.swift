import SwiftUI
import UserNotifications
import Charts
import UniformTypeIdentifiers

struct Stat:View{
    let title:String
    let value:String
    let note:String
    let tint:Color
    init(_ t:String,_ v:String,_ n:String,_ c:Color){title=t;value=v;note=n;tint=c}
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            HStack(spacing:6){
                Circle().fill(tint).frame(width:8,height:8)
                Text(title).font(.system(size:13,weight:.medium)).foregroundStyle(.secondary)
            }
            HStack(alignment:.firstTextBaseline,spacing:4){
                let bits=value.split(separator:" ",maxSplits:1)
                Text(String(bits.first ?? "—")).font(.system(size:25,weight:.semibold,design:.rounded))
                    .pulseNumber(Double(String(bits.first ?? "").replacingOccurrences(of:"%",with:"")) ?? 0)
                if bits.count>1 {Text(String(bits[1])).font(.system(size:18,weight:.semibold,design:.rounded))}
            }.monospacedDigit()
            Text(note).font(.system(size:11)).foregroundStyle(.secondary)
        }.lineLimit(1).minimumScaleFactor(0.72).panel(15)
    }
}
struct Bars:View{
    let items:[Item]
    let bounds:ClosedRange<Date>
    let hourly:Bool
    let focused:Bool
    @ObservedObject var model:Model
    @State private var time:Date?
    @State private var detail:Peak?
    @State private var peakMode=false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var revealed=false
    var moving:Bool {model.plot.maximum>0 && model.plot.isHourly==hourly}
    var plotKind:Int {hourly ? -1:model.plot.slots.count}
    var unit:Calendar.Component{hourly ? .hour:.day}
    var selected:[Item] {
        if let t=time {return items.filter{Calendar.current.isDate($0.t,equalTo:t,toGranularity:unit)}}
        return []
    }
    var domainEnd:Date{
        let cal=Calendar.current
        let start=cal.startOfDay(for:bounds.lowerBound)
        return max(bounds.upperBound,cal.date(byAdding:.day,value:1,to:start)!)
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text(hourly ? "每小时用量":"每日用量").font(.headline)
                if let peak=model.data.peak {
                    Button {
                        peakMode=true;detail=peak
                    }label:{
                        Label("查看峰值",systemImage:"mountain.2").font(.system(size:12,weight:.medium))
                    }.buttonStyle(.plain).foregroundStyle(accent)
                }
                Spacer()
                Legend(color:ocean,label:"代理")
                if !focused {Legend(color:sky,label:"直连");Legend(color:amber,label:"未归属")}
            }
            if items.isEmpty{
                Text("这段时间还没有记录").foregroundStyle(.secondary).frame(maxWidth:.infinity).frame(height:145)
            }else{
                Chart(items){item in
                    BarMark(x:.value("时间",item.t,unit:unit),y:.value("流量",Double(item.value)),width:.ratio(0.63))
                        .foregroundStyle(by:.value("路径",item.category)).cornerRadius(3).opacity(moving ? 0:1)
                }
                .chartForegroundStyleScale(["代理":ocean,"直连":sky,"未归属":amber])
                .chartLegend(.hidden)
                .chartXScale(domain:bounds.lowerBound...domainEnd)
                .chartXAxis{
                    if hourly {AxisMarks(values:.stride(by:.hour,count:3)){v in
                        AxisValueLabel {if let d=v.as(Date.self){Text(calendarFormat(d,"HH:mm"))}}
                    }}else {AxisMarks(values:.stride(by:.day,count:max(1,Int(domainEnd.timeIntervalSince(bounds.lowerBound)/86400/7)))){v in
                        AxisValueLabel {if let d=v.as(Date.self){Text(calendarFormat(d,"M/dd"))}}
                    }}
                }
                .chartYAxis{AxisMarks(position:.leading,values:.automatic(desiredCount:4)){v in
                    AxisGridLine(stroke:StrokeStyle(lineWidth:0.6,dash:[3]))
                    AxisValueLabel {if let x=v.as(Double.self){Text(sizeText(Int64(x)))}}
                }}
                .chartOverlay {proxy in
                    GeometryReader {g in
                        if let frame=proxy.plotFrame {
                            let rect=g[frame]
                            if moving {
                                let bottom=proxy.position(forY:0.0) ?? rect.height
                                let top=proxy.position(forY:Double(model.plot.maximum)) ?? 0
                                MovingPlot(series:model.plot,height:max(0,bottom-top),width:rect.width,hover:time,revealed:revealed)
                                    .frame(width:rect.width,height:rect.height,alignment:.bottomLeading)
                                    .position(x:rect.midX,y:rect.midY)
                            }
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .onContinuousHover{phase in
                                    if case .active(let p)=phase,rect.contains(p){
                                        let hit=proxy.value(atX:p.x-rect.minX,as:Date.self)
                                        let slot=hit.flatMap{Calendar.current.dateInterval(of:unit,for:$0)?.start}
                                        if time != slot {time=slot}
                                    }else{time=nil}
                                }
                                .onTapGesture {p in
                                    if rect.contains(p),let d=proxy.value(atX:p.x-rect.minX,as:Date.self) {
                                        let value=items.filter{Calendar.current.isDate($0.t,equalTo:d,toGranularity:unit)}.reduce(Int64(0)){$0+$1.value}
                                        peakMode=false;detail=Peak(day:d,value:value)
                                    }
                                }
                            if let t=time,let x=proxy.position(forX:t) {
                                VStack(alignment:.leading,spacing:4){
                                    Text(calendarFormat(t,hourly ? "HH 时":"M 月 d 日")).fontWeight(.semibold)
                                    if selected.isEmpty{Text("0 B")}
                                    ForEach(selected){r in Text(r.category+"  "+sizeText(r.value))}
                                }.font(.caption).monospacedDigit().padding(9)
                                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:9))
                                    .overlay(RoundedRectangle(cornerRadius:9).stroke(edge))
                                    .position(x:min(rect.maxX-64,max(rect.minX+64,x+rect.minX+(x<rect.width/2 ? 74:-74))),y:rect.midY)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .frame(height:145)
                .id(plotKind).transition(.opacity)
                .task {
                    await Task.yield()
                    if !Task.isCancelled {revealed=true}
                }
            }
        }.panel()
        .animation(reduce ? nil:Motion.chartFade,value:plotKind)
        .onChange(of:model.revision){_,_ in time=nil;detail=nil;peakMode=false}
        .popover(item:$detail) {v in
            PeakDetails(peak:v,highlight:peakMode,hourly:hourly,model:model)
        }
    }
}
struct PeakDetails:View {
    let peak:Peak,highlight:Bool,hourly:Bool
    @ObservedObject var model:Model
    @Environment(\.dismiss) var dismiss
    @State var top:[NodeRow]?
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Header(highlight ? (hourly ? "高峰时段":"用量最高的一天"):"时段明细")
                Spacer()
                ToolButton(icon:"xmark",title:"关闭",size:11){dismiss()}
            }
            Text(calendarFormat(peak.day,hourly ? "M 月 d 日 EEE  HH:00":"M 月 d 日 EEE  全天")).foregroundStyle(subtle)
            Divider()
            LabeledContent(model.uid==nil ? "内核合计":"本机代理",value:sizeText(peak.value)).fontWeight(.semibold)
            Text("代理节点前三名").foregroundStyle(subtle).font(.caption)
            if let top {
                if top.isEmpty{Text("没有已确认的代理节点").foregroundStyle(subtle)}
                ForEach(top){n in
                    HStack {
                        VStack(alignment:.leading){Text(n.name).lineLimit(1).help(n.name);Text(n.sub).font(.caption).foregroundStyle(subtle)}
                        Spacer();Text(sizeText(n.bytes.sum)).fontWeight(.medium)
                    }
                }
            }else{ProgressView().controlSize(.small)}
            if !hourly {
                Button("查看这一天"){dismiss();model.selection = .pick(.day,peak.day)}
                    .buttonStyle(.borderedProminent).tint(selectedDay)
            }
        }.padding(18).frame(width:310).task{
            let a=Calendar.current.dateInterval(of:hourly ? .hour:.day,for:peak.day)!.start
            let b=a.plus(1,hourly ? .hour:.day)
            let uid=model.uid,sel=model.selection
            let range=Period.interval(max(a.seconds,sel.period.from(sel.day)),min(b.seconds,sel.period.to(sel.day)))
            top=await Task.detached(priority:.utility){
                let r=try? Report.load(period:range,day:a,focus:uid,includeBills:false)
                return Array((r?.nodes ?? []).filter{uid==nil || $0.uid==uid}.prefix(3))
            }.value
        }
    }
}
struct Header:View{
    let text:String
    var body:some View{Text(text).font(.system(size:16,weight:.semibold))}
    init(_ s:String){text=s}
}
struct HealthDot:View{
    let value:String
    var body:some View {
        HStack(spacing:6){
            Circle().fill(value=="正在采集" ? ocean:value=="等待内核启动" ? Color.gray:amber).frame(width:8,height:8)
            Text(value).font(.system(size:12,weight:.medium))
        }
    }
}
enum Page:String,CaseIterable{
    case main="本机概览",nodes="节点排行",quota="共享套餐",health="采集状态"
    var icon:String{switch self{
        case .main:return "chart.bar.xaxis"
        case .nodes:return "point.3.connected.trianglepath.dotted"
        case .quota:return "person.2"
        case .health:return "waveform.path.ecg"
    }}
}
@MainActor final class Model:ObservableObject {
    @Published var selection=Selection()
    var day:Date {selection.day}
    var period:Period {selection.period}
    @Published var saving=false
    @Published var node:NodeRow?
    @Published var planID:String?
    private var reading=false
    private var pending=false
    @Published var tab:Page = .main
    @Published var uid:String?
    @Published var data=Report()
    private(set) var plot=PlotSeries()
    private(set) var revision=0
    private var silentRange:Selection?
    // Keep the previous report intact until its replacement is ready.
    var shownPage:Page {visiblePage ?? tab}
    var shownID:String? {visiblePage==nil ? uid:visibleID}
    var shownRange:Selection {visibleRange ?? selection}
    var displayedSubscription:Subscription? {data.subs.first{$0.id==shownID}}
    var pageID:String {shownPage.rawValue+"/"+(shownID ?? "")}
    @Published var search=""
    @Published var message=""
    @Published var showAlert=false

    private var visibleRange:Selection?
    private var visibleID:String?
    private var visiblePage:Page?
    var changing:Bool {
        if visiblePage==nil {return false}
        return visiblePage != tab || visibleID != uid || (tab != .quota && visibleRange != selection)
    }
    var plan:Subscription? {data.subs.first{$0.id==planID} ?? data.subs.first{$0.quota>0} ?? data.subs.first}
    var focused:Subscription?{data.subs.first{$0.id==uid}}
    func select(_ p:Page,_ id:String?=nil){
        node=nil;tab=p;uid=id;search="";reload()
    }
    func reload(){
        if selection.follow && !selection.today {
            let next=Selection.pick(period)
            silentRange=next;selection=next
        }
        guard !reading else {pending=true;return}
        let range=selection,id=uid,page=tab
        reading=true
        Task {
            let (result,series)=await Task.detached(priority:.utility){ ()->(Report,PlotSeries) in
                let report:Report
                do {report=try Report.load(period:range.period,day:range.day,focus:id,includeBills:page == .quota,onlyPlans:page == .quota)}
                catch {var e=Report();e.failure="数据库暂不可用";return (e,PlotSeries())}
                return (report,PlotSeries(report,hourly:range.period == .day))
            }.value
            if selection==range && tab==page && uid==id {
                if visiblePage==page && visibleID==id && visibleRange != range && silentRange != range {
                    revision &+= 1
                }
                silentRange=nil;visibleRange=range;visibleID=id;visiblePage=page
                plot=series;data=result
            }
            reading=false
            if pending {pending=false;reload()}
        }
    }
    func save(_ backup:Bool){
        guard !saving else{return}
        let p=period,d=day,focus=uid
        let selectedPlan = tab == .quota && !backup ? plan:nil
        let panel=NSSavePanel()
        panel.nameFieldStringValue="流量簿-"+calendarFormat(Date(),"yyyyMMdd-HHmmss")+(backup ? ".sqlite":".csv")
        panel.title=backup ? "备份完整本地记录":selectedPlan != nil ? "导出当前套餐对账记录":"按日期和节点导出所选范围"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let dest=url.resolvingSymlinksInPath()
        if dest.deletingLastPathComponent().path == base.resolvingSymlinksInPath().path,
           dest.lastPathComponent.hasPrefix(dbName) {
            message="请另选保存位置，不能覆盖正在使用的数据库。";showAlert=true;return
        }
        saving=true
        Task {
            defer{saving=false}
            do{
                try await Task.detached(priority:.utility) {
                    if backup{
                        let f=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                        defer{try? FileManager.default.removeItem(at:f)}
                        try Store(base.appendingPathComponent(dbName),read:true).backup(to:f)
                        try Data(contentsOf:f,options:.mappedIfSafe).write(to:url,options:.atomic)
                    }else if let selectedPlan {try Report.exportPlan(selectedPlan,to:url)}
                    else{try Report.export(to:url,period:p,day:d,uid:focus)}
                }.value
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }catch {message="写入失败，请检查存储位置和数据库状态。";showAlert=true}
        }
    }
}
struct Dashboard:View{
    @StateObject var model=Model()
    @Environment(\.colorScheme) var scheme
    @State var info=false
    @Namespace private var sidebarSpace
    @State private var slow=false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var sorter=0
    @State private var notifications=FileManager.default.fileExists(atPath:base.appendingPathComponent("alerts").path)
    func alerts(_ on:Bool){
        let file=base.appendingPathComponent("alerts")
        if !on {try? FileManager.default.removeItem(at:file);notifications=false;return}
        Task{
            do {
                if try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert]){
                    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
                    try Data().write(to:file,options:.atomic);notifications=true
                }else {model.message="请先在系统设置中允许流量簿发送通知。";model.showAlert=true}
            }catch{model.message="无法启用系统通知。采集状态仍可在此查看。";model.showAlert=true}
        }
    }
    var report:Report {model.data}
    var body:some View {
        HStack(spacing:0){
            sidebar.frame(width:208)
                .animation(reduce ? nil:Motion.sidebar,value:model.tab.rawValue+"/"+(model.uid ?? ""))
            Rectangle().fill(edge).frame(width:1)
            VStack(spacing:0){
                toolbar
                Divider()
                ZStack {
                    ScrollView{
                        VStack(alignment:.leading,spacing:16){
                            if !report.warning.isEmpty || !report.failure.isEmpty || report.health=="采集已中断" {
                                Label(report.failure.isEmpty ? (report.warning.isEmpty ? "采集中断，请查看采集状态":report.warning):report.failure,systemImage:"exclamationmark.triangle.fill").foregroundStyle(warningInk)
                            }
                            if model.shownPage == .quota {PlanView(model:model)}
                            else if model.shownPage == .health {health}
                            else {traffic}
                        }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
                    }.id(model.pageID)
                        .transition(reduce ? .identity:Motion.arrival)
                }
                .animation(reduce ? nil:Motion.page,value:model.pageID)
                .environment(\.reportMotion,model.revision)
                .allowsHitTesting(!model.changing)
                .accessibilityHidden(model.changing)
                .overlay {
                    if slow && model.changing {
                        canvas.overlay{ProgressView().controlSize(.small)}
                    }
                }
                .task(id:model.changing) {
                    slow=false
                    guard model.changing else{return}
                    try? await Task.sleep(for:.milliseconds(130))
                    if !Task.isCancelled {slow=true}
                }
            }.background(canvas)
        }
        .tint(accent)
        .onChange(of:scheme,initial:true){_,mode in
            NSApp.applicationIconImage=mode == .dark ? AppMark.night:AppMark.day
        }
        .frame(minWidth:940,minHeight:650)
        .task{
            while !Task.isCancelled{
                model.reload()
                try? await Task.sleep(for:.seconds(5))
            }
        }
        .onChange(of:model.selection){_,_ in
            if model.tab != .quota {model.reload()}
        }
        .onKeyPress(keys:[.leftArrow,.rightArrow,"t"]) {key in
            guard model.tab != .quota,key.modifiers.isEmpty,
                  !(NSApp.keyWindow?.firstResponder is NSTextView) else{return .ignored}
            if key.key=="t" {model.selection = .pick(.day)}
            else {model.selection=model.selection.stepping(key.key == .leftArrow ? -1:1)}
            return .handled
        }
        .alert("流量簿",isPresented:$model.showAlert){Button("好",role:.cancel){}}message:{Text(model.message)}
    }
    func item(_ title:String,_ symbol:String,_ on:Bool,_ active:Bool=false,_ action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack(spacing:9){
                Image(systemName:symbol).font(.system(size:15)).frame(width:18)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                if active{Circle().fill(ocean).frame(width:6,height:6)}
            }.padding(.horizontal,10).frame(height:37).contentShape(Rectangle())
            .font(.system(size:14,weight:on ? .semibold:.regular))
            .foregroundStyle(on ? accent:ink)
            .background{
                if on {
                    RoundedRectangle(cornerRadius:8).fill(soft)
                        .matchedGeometryEffect(id:"sidebar",in:sidebarSpace).transition(.identity)
                }
            }.hoverTint(!on,radius:8)
        }.buttonStyle(.plain).help(title)
    }
    var sidebar:some View {
        VStack(alignment:.leading,spacing:4){
            HStack(spacing:8){
                AppMark()
                Text("流量簿").font(.system(size:20,weight:.semibold))
            }.padding(.bottom,17).padding(.top,9)
            ForEach(Page.allCases,id:\.self){p in
                item(p.rawValue,p.icon,model.tab==p && model.uid==nil){model.select(p)}
            }
            Divider().padding(.vertical,13)
            HStack {
                Text("订阅").font(.caption.bold())
                Spacer()
                HStack(spacing:4){Circle().fill(ocean).frame(width:5,height:5); Text("当前使用").font(.caption)}
            }.foregroundStyle(.secondary).padding(.horizontal,9).padding(.bottom,4)
            ScrollView{
                VStack(spacing:4){
                    ForEach(report.subs){s in
                        item(s.title,s.present ? "square.stack.3d.up":"archivebox",model.uid==s.id,s.active){model.select(.nodes,s.id)}
                    }
                }
            }
            Spacer(minLength:5)
            Divider()
            VStack(alignment:.leading,spacing:7){
                HealthDot(value:report.health)
                Text("最后同步  "+stamp(report.last,"HH:mm:ss")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }.padding(9)
        }.padding(.horizontal,12).padding(.vertical,10).background(sidebarColor)
    }
    var toolbar:some View {
        HStack(spacing:10){
            Text(model.focused?.title ?? model.tab.rawValue).font(.system(size:19,weight:.semibold)).lineLimit(1)
                .contentTransition(.opacity)
                .animation(reduce ? nil:Motion.page,value:model.focused?.title ?? model.tab.rawValue)
            Spacer(minLength:0)
            if model.tab == .quota {
                Button {info=true} label:{Label("套餐数据来源",systemImage:"info.circle").font(.system(size:12))}
                    .buttonStyle(.plain).foregroundStyle(accent)
                    .popover(isPresented:$info){
                        VStack(alignment:.leading,spacing:10){
                            Header("套餐数据来源")
                            Text("套餐用量来自 Clash 的本地订阅缓存，含所有共用设备。更新订阅后才会有新记录，刷新只会重读本机数据。")
                            Text("对账按分钟对齐，包含起点、不含终点。计费倍率、上报延迟和未归属流量都会影响差额。")
                        }.lineSpacing(4).padding(18).frame(width:320)
                    }
            }else {
                DateBar(selection:$model.selection,focus:model.uid,since:report.start)
            }
            Divider().frame(height:18)
            RefreshControl{model.reload()}
            if model.saving {ProgressView().controlSize(.small)}else{
                Menu{
                    if model.tab != .quota{Button("导出所选范围 CSV"){model.save(false)}}
                    else {Button("导出当前套餐对账 CSV"){model.save(false)}.disabled(model.plan?.bills.isEmpty ?? true)}
                    Button("备份完整数据库…"){model.save(true)}
                    Button("在访达中打开数据目录"){NSWorkspace.shared.open(base)}
                }label:{Image(systemName:"square.and.arrow.up").font(.system(size:15)).foregroundStyle(accent).frame(width:22)}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("导出与备份").accessibilityLabel("导出与备份")
            }
        }.padding(.horizontal,22).frame(height:64)
    }
    @ViewBuilder var traffic:some View {
        if model.shownRange.interval {
            Label("同期节点  ·  "+model.shownRange.detail,systemImage:"clock").foregroundStyle(subtle)
        }
        if let s=model.displayedSubscription{
            HStack(spacing:12){
                Stat("本机代理",sizeText(s.bytes.sum),s.present ? "\(s.n) 个配置节点":"已归档",ocean)
                Stat("上传",sizeText(s.bytes.up),"本机发出",sky)
                Stat("下载",sizeText(s.bytes.down),"本机接收",ocean)
            }
        }else{
            HStack(spacing:12){
                Stat("本机代理",sizeText(report.proxies.sum),"已确认订阅及节点",ocean)
                Stat("直连",sizeText(report.local.sum),"不计入代理",sky)
                Stat("未归属",sizeText(report.unknown.sum),report.coverage.map{"归属率 "+pct($0)} ?? "暂无可核对流量",amber)
                Stat("内核合计",sizeText(report.total.sum),"上传 + 下载",.secondary)
            }
        }
        if report.undated.sum>0 {Text("另有 "+sizeText(report.undated.sum)+" 跨日流量无法按天拆分，未计入上方统计。").foregroundStyle(warningInk)}
        if model.shownPage == .main || model.displayedSubscription != nil {
            Bars(items:report.bars,bounds:report.domain,hourly:model.shownRange.period == .day,focused:model.displayedSubscription != nil,model:model)
        }
        if model.shownPage == .main {subscriptions}else{nodeList}
        Text("从 "+stamp(report.start,"yyyy/MM/dd HH:mm")+" 开始记录。本机代理量仅含成功归属的连接。未归属可能同时包含代理和直连。").font(.caption).foregroundStyle(.secondary)
    }
    var subscriptions:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Header("按订阅统计")
                Spacer()
                Button("全部节点 ›"){model.select(.nodes)}.buttonStyle(.link)
            }
            gridHeader("订阅",true)
            ForEach(report.subs.sorted{$0.bytes.sum>$1.bytes.sum}){s in
                Divider()
                Button{model.select(.nodes,s.id)}label:{
                    gridRow(s.title+(s.present ? "":" · 已归档"),s.bytes,report.proxies.sum,true)
                }.buttonStyle(.plain)
            }
        }.panel()
    }
    func gridHeader(_ title:String,_ link:Bool)->some View {
        HStack{
            Text(title)
            Spacer()
            ForEach(["上传","下载","合计"],id:\.self){s in Text(s).frame(width:99,alignment:.trailing)}
            if link {Color.clear.frame(width:13,height:1)}
        }.font(.caption).foregroundStyle(.secondary)
    }
    func gridRow(_ title:String,_ b:Bytes,_ sum:Int64,_ link:Bool,_ note:String="")->some View{
        HStack{
            VStack(alignment:.leading,spacing:5){
                HStack{
                    Text(title).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(title)
                    if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                GeometryReader {g in
                    Capsule().fill(soft).overlay(alignment:.leading){
                        Capsule().fill(ocean).frame(width:g.size.width*Double(b.sum)/Double(max(1,sum)))
                            .animation(reduce ? nil:Motion.meter,value:model.revision)
                    }
                }.frame(height:4)
            }.padding(.trailing,20)
            Text(sizeText(b.up)).frame(width:99,alignment:.trailing).foregroundStyle(.secondary)
            Text(sizeText(b.down)).frame(width:99,alignment:.trailing).foregroundStyle(.secondary)
            Text(sizeText(b.sum)).fontWeight(.semibold).frame(width:99,alignment:.trailing)
            if link{Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary).frame(width:13)}
        }.monospacedDigit().contentShape(Rectangle()).hoverTint()
    }
    var nodeList:some View{
        let all=report.nodes.filter{(model.shownID==nil || model.shownID==$0.uid) && (model.search.isEmpty || $0.name.localizedCaseInsensitiveContains(model.search) || $0.sub.localizedCaseInsensitiveContains(model.search))}
        let list=sorter==0 ? all:all.sorted{sorter==1 ? $0.bytes.down>$1.bytes.down:$0.bytes.up>$1.bytes.up}
        return VStack(alignment:.leading,spacing:13){
            HStack {
                Header("节点用量 · \(list.count)")
                Spacer()
                TextField("搜索节点或订阅",text:$model.search).textFieldStyle(.roundedBorder).frame(width:165)
                Picker("",selection:$sorter){Text("按合计").tag(0);Text("按下载").tag(1);Text("按上传").tag(2)}.labelsHidden().frame(width:105)
            }
            gridHeader("实际出口节点",false)
            if list.isEmpty{Text("没有匹配的节点用量").foregroundStyle(.secondary).padding(.vertical)}
            ForEach(list){r in
                Divider()
                Button {model.node=r} label:{
                    gridRow(r.name+(r.present ? "":" · 已下线"),r.bytes,model.displayedSubscription?.bytes.sum ?? report.proxies.sum,false,model.shownID==nil ? r.sub:"")
                }.buttonStyle(.plain)
            }
        }.panel().popover(item:$model.node){n in
            VStack(alignment:.leading,spacing:11){
                Header(n.name)
                Text(n.sub+"  ·  "+model.shownRange.detail).foregroundStyle(subtle).font(.caption)
                Divider()
                LabeledContent("合计",value:sizeText(n.bytes.sum)).fontWeight(.semibold)
                LabeledContent("上传",value:sizeText(n.bytes.up))
                LabeledContent("下载",value:sizeText(n.bytes.down))
                Button("查看所属订阅"){model.node=nil;model.select(.nodes,n.uid)}
                    .buttonStyle(.borderedProminent).tint(selectedDay)
            }.padding(18).frame(width:300)
        }
    }
    var health:some View{
        VStack(alignment:.leading,spacing:16){
            HStack(spacing:12){
                Stat("连接归属率",report.coverage.map(pct) ?? "—","按可核对的字节计算",ocean)
                Stat("当前活跃连接",String(report.active),"最近一次采样",sky)
                Stat("中断与恢复记录",String(report.discontinuities),"所选时间段",amber)
            }
            VStack(alignment:.leading,spacing:11){
                Header("采集详情")
                Toggle("持续异常时发送系统通知（每小时最多一次）",isOn:Binding(get:{notifications},set:alerts)).toggleStyle(.switch)
                LabeledContent("后台状态"){HealthDot(value:report.health)}
                LabeledContent("Mihomo 版本",value:report.version)
                LabeledContent("本地订阅",value:"\(report.subs.filter{$0.present}.count) 份")
                LabeledContent("开始记录",value:stamp(report.start,"yyyy/MM/dd HH:mm:ss"))
                LabeledContent("最近保存",value:stamp(report.last,"yyyy/MM/dd HH:mm:ss"))
                LabeledContent("总量核对",value:report.last==0 ? "等待采集":report.total == report.local+report.proxies+report.unknown ? "上传与下载分别平衡":"数据待检查")
                Text("内核关闭时停止采集。短连接、末尾流量或无法确认的节点可能进入未归属。内核重启前的最后一段可能没有记录。").font(.caption).foregroundStyle(.secondary)
            }.panel()
            VStack(alignment:.leading,spacing:12){
                Header("运行记录")
                if report.events.isEmpty {Text("这段时间没有事件").foregroundStyle(.secondary)}
                ForEach(Array(report.events.enumerated()),id:\.offset){_,r in
                    HStack(alignment:.top){
                        Text(stamp(int(r[0]),"MM/dd HH:mm:ss")).monospacedDigit().foregroundStyle(.secondary)
                        Circle().fill(r[1]=="gap" ? amber:ocean).frame(width:7,height:7).padding(.top,5)
                        Text(r[2])
                    }
                }
            }.panel()
        }
    }
}
final class AppDelegate:NSObject,NSApplicationDelegate{
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func applicationDidFinishLaunching(_ notification:Notification){NSApp.activate(ignoringOtherApps:true)}
}
@main enum Entry {
    static func main(){
        if CommandLine.arguments.contains("--notice") {
            let content=UNMutableNotificationContent()
            content.title="流量簿需要检查"
            content.body="持续读取或保存异常。请打开采集状态检查记录。"
            let request=UNNotificationRequest(identifier:"flow-alert",content:content,trigger:nil)
            UNUserNotificationCenter.current().add(request){_ in exit(0)}
            RunLoop.main.run(until:Date().addingTimeInterval(5))
            return
        }
        FlowApp.main()
    }
}
struct FlowApp:App{
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body:some Scene{
        Window("流量簿",id:"dashboard"){Dashboard()}
            .defaultSize(width:1080,height:790)
            .windowResizability(.contentMinSize)
    }
}
