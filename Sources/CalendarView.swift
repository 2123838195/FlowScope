import SwiftUI

struct DateBar:View {
    @Binding var selection:Selection
    let focus:String?
    let since:Int
    @Namespace private var pickerID
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var show=false
    @State private var custom=false
    var body:some View {
        HStack(spacing:10){
            HStack(spacing:0) {
                step(-1)
                Button {
                    custom=selection.custom
                    show=true
                } label:{
                    HStack(spacing:7){
                        Image(systemName:"calendar").foregroundStyle(subtle)
                        RollDate(value:selection)
                    }.frame(width:153,height:26).contentShape(Rectangle())
                }.buttonStyle(.plain).hoverTint().accessibilityLabel(selection.label).help(selection.detail)
                .popover(isPresented:$show,arrowEdge:.bottom){
                    CalendarPanel(selection:$selection,focus:focus,since:since,custom:custom)
                }
                step(1)
            }.shell()
            HStack(spacing:1){
                Button {selection = .pick(.day)}label:{Text("今日").segment(selection.period == .day && selection.today,pickerID)}
                Button {selection = .pick(.month)}label:{Text("本月").segment(selection.month,pickerID)}
                Menu {
                    Button("昨天"){selection = .pick(.day,Date().plus(-1))}
                    Button("近 7 天"){selection = .pick(.week)}
                    Button("近 30 天"){selection = .pick(.thirty)}
                    Button("上个月"){selection = .pick(.month,Date().monthStart.plus(-1))}
                    Divider()
                    Button("全部记录"){selection = .pick(.all)}
                    Button("自定范围…"){custom=true;show=true}
                } label:{
                    HStack(spacing:5){
                        Text(selection.more ? selection.period.rawValue:"更多")
                        Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold))
                    }.segment(selection.more,pickerID)
                }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
            }.buttonStyle(.plain).shell()
            .animation(reduce ? nil:Motion.segment,value:selection.period)
            .animation(reduce ? nil:Motion.segment,value:selection.today)
            .animation(reduce ? nil:Motion.segment,value:selection.month)
        }.fixedSize()
    }
    func step(_ n:Int)->some View {
        let m=selection.period == .month
        return ToolButton(icon:n<0 ? "chevron.left":"chevron.right",
                          title:n<0 ? (m ? "上个月":"前一天"):(m ? "下个月":"后一天"),size:12){
            selection=selection.stepping(n)
        }.disabled(!selection.canStep(n))
    }
}

struct CalendarPanel:View {
    @Binding var selection:Selection
    var focus:String?,since:Int
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var page:Date
    @State var choosingMonths:Bool
    @State var range:Bool
    @State var start:Date?
    @State var end:Date?
    @State var hover:Date?
    @State var readings:[Int:Int64]?
    @Environment(\.dismiss) private var dismiss
    init(selection:Binding<Selection>,focus:String?,since:Int,custom:Bool) {
        _selection=selection;self.focus=focus;self.since=since
        let s=selection.wrappedValue
        _page=State(initialValue:s.day.monthStart)
        _range=State(initialValue:custom)
        _choosingMonths=State(initialValue:!custom && s.period == .month)
        let empty=custom || s.period == .all
        _start=State(initialValue:empty ? nil:s.a)
        _end=State(initialValue:empty ? nil:s.b)
    }
    var year:Date {Calendar.current.dateInterval(of:.year,for:page)!.start}
    var today:Date {Date().midnight}
    var first:Date {page.plus(-((Calendar.current.component(.weekday,from:page)+5)%7))}
    var preview:Date {hover ?? (selection.day.monthStart==page ? selection.day:min(today,page.plus(1,.month).plus(-1)))}
    var readout:String {
        if since<=0 || preview.plus(1).seconds<=since {return "尚无记录"}
        guard let readings else{return "—"}
        return sizeText(readings[int(calendarFormat(preview,"yyyyMMdd"))] ?? 0)
    }
    func change(_ n:Int) {hover=nil;page=page.plus(n*(choosingMonths ? 12:1),.month)}
    func apply(_ p:Period,_ d:Date=Date()){selection = .pick(p,d);dismiss()}
    func clear(){start=nil;end=nil;range=true;choosingMonths=false;hover=nil}
    var body:some View {
        VStack(spacing:11){
            HStack {
                Button {withAnimation(reduce ? nil:Motion.date){choosingMonths.toggle()}} label:{
                    HStack(spacing:5) {
                        Text(calendarFormat(page,choosingMonths ? "yyyy 年":"yyyy 年 M 月")).font(.system(size:15,weight:.semibold))
                        Image(systemName:choosingMonths ? "chevron.up":"chevron.down").font(.caption).foregroundStyle(subtle)
                    }
                }.buttonStyle(.plain)
                Spacer()
                ToolButton(icon:"chevron.left",title:choosingMonths ? "上一年":"上个月",size:12){change(-1)}
                    .disabled(page <= at(0).monthStart || (choosingMonths && Calendar.current.component(.year,from:page)<=1970))
                ToolButton(icon:"chevron.right",title:choosingMonths ? "下一年":"下个月",size:12){change(1)}
                    .disabled((choosingMonths ? year.plus(1,.year):page.plus(1,.month))>today)
            }
            if range {rangeLabel}
            if choosingMonths {monthGrid.transition(.opacity)}
            else {
                dayGrid.id(page).transition(.opacity)
                    .animation(reduce ? nil:Motion.date,value:page)
                if !range {
                    HStack(spacing:7){
                        Image(systemName:"chart.bar.xaxis").foregroundStyle(accent)
                        Text(calendarFormat(preview,"MM/dd")+"   "+(focus==nil ? "本机代理":"此订阅"))
                        Spacer()
                        Text(readout).fontWeight(.semibold).foregroundStyle(accent)
                    }.font(.system(size:12)).monospacedDigit().padding(9)
                        .background(soft,in:RoundedRectangle(cornerRadius:8))
                }
            }
            Divider()
            HStack {
                if range {
                    Button("取消"){dismiss()}.buttonStyle(.plain)
                    Spacer()
                    if let a=start,let b=end {
                        Text("共 \((Calendar.current.dateComponents([.day],from:a,to:b).day ?? 0)+1) 天")
                            .font(.caption).foregroundStyle(subtle)
                    }
                    Button("应用"){
                        if let a=start,let b=end {apply(a==b ? .day:.custom(a),b)}
                    }.buttonStyle(.borderedProminent).tint(selectedDay).disabled(end==nil)
                } else {
                    Button {clear()}label:{Label("自定范围",systemImage:"calendar")}.buttonStyle(.plain)
                    Spacer()
                    let m=selection.period == .month && choosingMonths
                    Button(m ? "回到本月":"回到今日"){apply(m ? .month:.day)}.buttonStyle(.plain).foregroundStyle(accent)
                }
            }.frame(height:25)
        }.padding(16).frame(width:322)
            .task(id:page){
                readings=nil
                let m=page,id=focus
                let result=await Task.detached(priority:.utility){try? CalendarReadout.fetch(m,id)}.value
                if !Task.isCancelled {readings=result}
            }
    }
    var rangeLabel:some View {
        HStack {
            if let start {
                Text(calendarFormat(start,"yy/MM/dd"))
                Image(systemName:"arrow.right").foregroundStyle(subtle)
                Text(end.map{calendarFormat($0,"yy/MM/dd")} ?? "选择结束日期")
                Spacer()
                Button("重选"){clear()}.buttonStyle(.plain).foregroundStyle(accent)
            } else {Text("选择开始日期");Spacer()}
        }.font(.system(size:12,weight:.medium)).padding(8).background(soft,in:RoundedRectangle(cornerRadius:7))
    }
    var monthGrid:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:8){
            ForEach(0..<12,id:\.self){i in
                let d=year.plus(i,.month),active=d==selection.day.monthStart
                Button {
                    if !range && selection.period == .month {apply(.month,d)}
                    else {page=d;choosingMonths=false}
                }label:{
                    Text("\(i+1) 月").frame(maxWidth:.infinity).frame(height:36)
                        .foregroundStyle(active ? .white:Color.primary)
                        .background(active ? selectedDay:soft,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain).disabled(d>today)
            }
        }.padding(.vertical,6)
    }
    var dayGrid:some View {
        let firstDay=first
        return Grid(horizontalSpacing:0,verticalSpacing:3){
            GridRow {
                ForEach(["一","二","三","四","五","六","日"],id:\.self){d in
                    Text(d).font(.system(size:11)).foregroundStyle(subtle).frame(width:41,height:24)
                }
            }
            ForEach(0..<6,id:\.self){w in
                GridRow {
                    ForEach(0..<7,id:\.self){i in
                        cell(firstDay.plus(w*7+i))
                    }
                }
            }
        }.onHover{if !$0 {hover=nil}}
    }
    func choose(_ d:Date){
        if range {
            if let a=start,end==nil {start=min(a,d);end=max(a,d)}else{start=d;end=nil}
            page=d.monthStart
        }else{
            let p=selection.period
            apply(p == .week || p == .thirty ? p:.day,d)
        }
    }
    func cell(_ d:Date)->some View {
        let active=d==start || d==end
        let inside=(start ?? d)>d || (end ?? d)<d ? false:start != nil && end != nil && start != end
        let muted=page != d.monthStart
        let color:Color=active ? .white:(d==today ? accent:(muted ? subtle:ink))
        return Button {choose(d)}label:{
            Text(String(Calendar.current.component(.day,from:d)))
                .font(.system(size:13,weight:active || d==today ? .semibold:.regular))
                .foregroundStyle(color)
                .frame(width:31,height:31)
                .background(active ? selectedDay:hover==d ? edge:Color.clear,in:Circle())
                .animation(reduce ? nil:Motion.hover,value:hover==d)
                .frame(width:41).background {
                    if inside {
                        Rectangle().fill(ocean.opacity(0.12)).padding(.leading,d==start ? 20:0).padding(.trailing,d==end ? 20:0)
                    }
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(d>today || d<at(0).midnight)
            .onHover{if $0 && d<=today {hover=d}else if hover==d {hover=nil}}
            .accessibilityLabel(calendarFormat(d,"yyyy年M月d日"))
    }
}
