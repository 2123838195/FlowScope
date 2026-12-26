import SwiftUI

struct PlanView:View {
    @ObservedObject var model:Model
    @State var compare:Choice = .recent
    @State var history=false
    @State var picking=false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var revision=0
    var plans:[Subscription]{model.data.subs}
    var plan:Subscription? {model.plan}
    var body:some View {
        details
            .environment(\.reportMotion,revision)
    }
    @ViewBuilder var details:some View {
        if let s=plan {
            let n=min(4,max(1,plans.count))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:n),spacing:12) {
                ForEach(plans){sub in
                    Button{
                        if sub.id != s.id {compare = .recent;model.planID=sub.id;revision+=1}
                    }label:{PlanTile(s:sub,selected:sub.id==s.id)}.buttonStyle(.plain).hoverTint(sub.id != s.id,radius:14).help(sub.title)
                }
            }
            if s.quota>0 {
                HStack(alignment:.top,spacing:14) {
                    balance(s).panel().frame(maxWidth:.infinity)
                    Estimate(s:s).id(s.id).transition(.opacity).frame(width:278)
                        .animation(reduce ? nil:Motion.page,value:s.id)
                }
                History(s:s,history:$history,choice:chosen)
                HStack {
                    Text(s.title+"  ·  更新于 "+stamp(s.updated,"yyyy/MM/dd HH:mm"))
                    Spacer()
                    Text("含所有共享设备的用量")
                }.font(.caption).foregroundStyle(subtle)
            }else{
                VStack(alignment:.leading,spacing:10){
                    Header(s.title)
                    Text("本地订阅缓存中没有这个套餐的额度。可在 Clash 更新订阅后再查看。").foregroundStyle(subtle)
                }.panel()
            }
        }else {Text("还没有订阅记录").foregroundStyle(subtle).panel()}
    }
    private var chosen:Binding<Choice> {
        Binding(get:{compare},set:{if $0 != compare {compare=$0;revision+=1}})
    }
    func balance(_ s:Subscription)->some View {
        let b=s.compare(compare)
        return VStack(alignment:.leading,spacing:12){
            HStack {
                Header("同期对账");Spacer()
                Menu {
                    Button("最近两次"){chosen.wrappedValue = .recent}
                    ForEach([3,7],id:\.self){n in
                        Button("近 \(n) 天"){chosen.wrappedValue = .days(n)}.disabled(s.indices(.days(n))==nil)
                    }
                    Divider()
                    Button("自选两次记录…"){picking=true}
                }label:{Text(compare.title)}.frame(width:102).disabled(s.bills.count<2)
                .popover(isPresented:$picking){
                    PickBills(s:s,selection:chosen)
                }
            }
            if let b {
                Text(stamp(b.from)+" – "+stamp(b.to)+"  ·  按分钟对齐").font(.system(size:12)).foregroundStyle(subtle).monospacedDigit()
            }else{
                Text("等待可比较的订阅更新").font(.system(size:12)).foregroundStyle(subtle)
            }
            HStack(spacing:8){
                amount("套餐新增",b?.increase,sky)
                amount("本机已确认",b?.local,ocean)
                amount("差额",b?.diff,subtle)
            }.padding(.vertical,2)
            Meter(ratio:b?.share ?? 0,tint:ocean,track:b?.local==nil ? edge:Color.secondary.opacity(0.4))
            HStack {
                Text("本机占套餐增量").foregroundStyle(subtle)
                Text(b?.share.map{oneDecimal($0*100)+"%"} ?? "—").pulseNumber(b?.share ?? 0).foregroundStyle(accent).fontWeight(.semibold)
                Spacer(minLength:0)
                if let b,b.local != nil {
                    Button {
                        model.selection = .pick(.interval(b.from,b.to),at(b.to-1))
                        model.select(.nodes,s.id)
                    } label:{Text("查看同期节点  ›").fontWeight(.medium)}
                        .buttonStyle(.plain).foregroundStyle(accent)
                }
            }.font(.system(size:12))
            Divider()
            Text(b?.note ?? "需要两次相隔至少一分钟的订阅更新。可在 Clash 中更新订阅，流量簿会自动读取新记录。")
                .font(.system(size:12)).foregroundStyle(b?.gap==true ? warningInk:subtle)
                .lineSpacing(3).fixedSize(horizontal:false,vertical:true).frame(minHeight:34,alignment:.topLeading)
        }
    }
    func amount(_ title:String,_ value:Int64?,_ c:Color)->some View {
        VStack(alignment:.leading,spacing:7){
            Legend(color:c,label:title)
            Text(value.map(deltaText) ?? "—").pulseNumber(Double(value ?? 0)).font(.system(size:17,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.67)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct PlanTile:View {
    @Environment(\.accessibilityReduceMotion) var reduce
    let s:Subscription,selected:Bool
    @AppStorage var threshold:Int
    init(s:Subscription,selected:Bool) {
        self.s=s;self.selected=selected
        _threshold=AppStorage(wrappedValue:0,"limit."+s.id)
    }
    var warn:Bool {threshold>0 && s.ratio*100>=Double(threshold)}
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:4) {
                Image(systemName:s.present ? "square.stack.3d.up":"archivebox")
                Text(s.title).fontWeight(.medium).truncationMode(.middle)
                Spacer(minLength:0)
                if s.quota>0 {
                    HStack(spacing:2){
                        if warn{Image(systemName:"bell.fill")}
                        Text(oneDecimal(s.ratio*100)+"%")
                    }.foregroundStyle(warn ? warningInk:subtle).font(.system(size:11,weight:.semibold)).fixedSize()
                }
            }.foregroundStyle(selected ? accent:ink)
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text("剩余").font(.system(size:12)).foregroundStyle(subtle)
                Text(s.quota>0 ? sizeText(s.remaining):"—").font(.system(size:21,weight:.semibold,design:.rounded))
            }.monospacedDigit()
            Meter(ratio:s.ratio,tint:warn || s.ratio>=0.8 ? amber:(selected ? ocean:sky))
            Text(s.quota>0 ? "已用 "+sizeText(s.used)+" / "+sizeText(s.quota):"服务商未提供额度")
                .font(.system(size:11.5)).foregroundStyle(subtle).monospacedDigit()
        }.lineLimit(1).minimumScaleFactor(0.7).panel(13,selected:selected).contentShape(Rectangle())
            .animation(reduce ? nil:Motion.page,value:selected)
    }
}
struct PickBills:View {
    let s:Subscription
    @Binding var selection:Choice
    @State var a:Int=0
    @State var b:Int=0
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Header("选择两次订阅更新")
            Picker("起点",selection:$a){
                ForEach(s.bills){v in Text(stamp(v.t,"yyyy/MM/dd HH:mm:ss")).tag(v.t)}
            }
            Picker("终点",selection:$b){
                ForEach(s.bills){v in Text(stamp(v.t,"yyyy/MM/dd HH:mm:ss")).tag(v.t)}
            }
            let result=s.compare(.pair(a,b))
            Text(result == nil ? "请将起点设在终点之前。":result?.local == nil ? result?.reason ?? "":"按分钟对齐，包含起点，不含终点。")
                .font(.caption).foregroundStyle(subtle).fixedSize(horizontal:false,vertical:true)
            HStack{
                Spacer()
                Button("取消"){dismiss()}
                Button("对账"){selection = .pair(a,b);dismiss()}
                    .buttonStyle(.borderedProminent).tint(selectedDay).disabled(result?.local==nil)
            }
        }.padding(18).frame(width:300).onAppear{
            if let (i,j)=s.indices(selection) ?? s.indices(.recent){a=s.bills[i].t;b=s.bills[j].t}
        }
    }
}
struct Estimate:View {
    let s:Subscription
    @State var show=false
    @AppStorage var reset:Int
    @AppStorage var threshold:Int
    init(s:Subscription){
        self.s=s
        _reset=AppStorage(wrappedValue:0,"reset."+s.id)
        _threshold=AppStorage(wrappedValue:0,"limit."+s.id)
    }
    func remaining(_ v:Budget)->String {
        if v.stale {return "待更新"}
        if s.remaining==0 {return "0 天"}
        guard let rate=v.rate,rate>0 else{return "—"}
        let n=Double(s.remaining)/rate
        return n>9999 ? "超过 9999 天":n<1 ? "不足 1 天":"\(Int(n)) 天"
    }
    func hint(_ v:Budget)->String {
        if v.stale {return "缓存已过期，请先在 Clash 更新订阅"}
        if let x=v.projected {
            return x<0 ? "预计重置前还差 "+sizeText(Int64(min(-x,9e18))):"预计重置时剩余 "+sizeText(Int64(min(x,9e18)))
        }
        return reset==0 ? "设置重置日后可计算每日可用量":"需要同一周期内相隔约一天的记录"
    }
    var body:some View {
        let v=Budget(s,reset:reset)
        let warn=(v.projected ?? 0)<0 || v.stale
        return VStack(alignment:.leading,spacing:10){
            HStack {
                Header("用量预估");Spacer()
                Button{show=true}label:{Label("设置",systemImage:"slider.horizontal.3")}
                    .buttonStyle(.plain).foregroundStyle(accent).font(.system(size:12))
                    .popover(isPresented:$show) {
                        PlanSettings(name:s.title,reset:reset,threshold:threshold){r,t in reset=r;threshold=t}
                    }
            }
            HStack(alignment:.firstTextBaseline,spacing:6){
                Text("预计可用").fontWeight(.medium)
                Text(remaining(v)).font(.system(size:22,weight:.semibold,design:.rounded))
            }.padding(.top,2)
            Text(v.rate.map{"近 "+oneDecimal(v.span)+" 天日均 "+sizeText(Int64(min($0,9e18)))} ?? "暂无足够的近期用量记录")
                .font(.system(size:11.5)).foregroundStyle(subtle)
            HStack {
                Text("下次重置").foregroundStyle(subtle);Spacer()
                if reset>0 {
                    let d=nextReset(reset)
                    Text(calendarFormat(d,"M 月 d 日")+(v.remainingDays.map{"  ·  \($0) 天后"} ?? ""))
                }else{Button("设置重置日"){show=true}.buttonStyle(.plain).foregroundStyle(accent)}
            }
            HStack{
                Text("每日可用").foregroundStyle(subtle);Spacer()
                Text(v.available.map{sizeText(Int64(min($0,9e18)))} ?? "—")
            }
            HStack{
                Text("用量提醒").foregroundStyle(subtle);Spacer()
                Button(threshold>0 ? "用到 \(threshold)% 时标记":"未设置"){show=true}.buttonStyle(.plain).foregroundStyle(accent)
            }
            HStack(spacing:6){
                Image(systemName:warn ? "exclamationmark.circle":v.projected != nil ? "checkmark":"info.circle")
                Text(hint(v)).minimumScaleFactor(0.82)
            }.font(.system(size:11.5)).foregroundStyle(warn ? warningInk:subtle)
                .padding(8).frame(maxWidth:.infinity,alignment:.leading).background(soft,in:RoundedRectangle(cornerRadius:7))
        }.font(.system(size:12.5)).lineLimit(1).frame(minHeight:212).panel()
    }
}
struct PlanSettings:View {
    let name:String
    @State var reset:Int
    @State var threshold:Int
    let save:(Int,Int)->Void
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Header(name+" · 套餐设置")
            Picker("流量重置日",selection:$reset){
                Text("未设置").tag(0)
                ForEach(1...31,id:\.self){i in Text("每月 \(i) 日").tag(i)}
            }
            Picker("用量提醒",selection:$threshold){
                Text("关闭").tag(0)
                ForEach([50,70,80,85,90,95],id:\.self){i in Text("\(i)%").tag(i)}
            }
            Text("短月按月末重置。估算使用最近一次订阅更新前 7 天内的实际记录。达到提醒比例后，套餐卡片会显示铃铛，仅在面板内提示。")
                .font(.system(size:12)).foregroundStyle(subtle).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            HStack{
                Spacer()
                Button("取消"){dismiss()}
                Button("应用"){save(reset,threshold);dismiss()}.buttonStyle(.borderedProminent).tint(selectedDay)
            }
        }.padding(18).frame(width:320).lineLimit(nil)
    }
}
struct History:View {
    @Namespace private var pickerID
    @Environment(\.accessibilityReduceMotion) var reduce
    let s:Subscription
    @Binding var history:Bool
    @Binding var choice:Choice
    var body:some View {
        VStack(spacing:13) {
            HStack {
                Header(history ? "订阅更新记录":"分段用量对比")
                Spacer()
                if !history {
                    Legend(color:sky,label:"套餐新增")
                    Legend(color:ocean,label:"本机已确认")
                }
                HStack(spacing:0){
                    Button{history=false}label:{Label("趋势",systemImage:"chart.bar").segment(!history,pickerID)}
                    Button{history=true}label:{Label("记录",systemImage:"clock.arrow.circlepath").segment(history,pickerID)}
                }.buttonStyle(.plain).shell().animation(reduce ? nil:Motion.segment,value:history)
            }
            Group {
                if history {list.transition(.opacity)}else{trend.transition(.opacity)}
            }.animation(reduce ? nil:Motion.date,value:history)
             .animation(reduce ? nil:Motion.bars,value:s.id)
        }.panel()
    }
    func select(_ i:Int) {
        if i+1<s.bills.count {choice = .pair(s.bills[i+1].t,s.bills[i].t)}
    }
    var list:some View {
        LazyVStack(spacing:10) {
            line(["订阅更新","累计已用 / 额度","套餐新增","本机已确认","差额"]).foregroundStyle(subtle)
            ForEach(s.bills.indices,id:\.self){i in
                let bill=s.bills[i]
                let pair=i+1<s.bills.count ? s.balance(i+1,i):nil
                Divider()
                Button{select(i)}label:{
                    line([stamp(bill.t,"yyyy/MM/dd HH:mm"),sizeText(bill.used)+" / "+sizeText(bill.total),
                        pair?.increase.map(sizeText) ?? "—",pair?.local.map(sizeText) ?? "—",pair?.diff.map(deltaText) ?? "—"])
                        .foregroundStyle(s.indices(choice)?.1==i ? accent:ink)
                }.buttonStyle(.plain).disabled(pair==nil).help(pair?.note ?? "最早一条记录")
            }
        }
    }
    func line(_ fields:[String])->some View {
        HStack(spacing:10) {
            Text(fields[0]).frame(width:135,alignment:.leading)
            Text(fields[1]).frame(width:160,alignment:.trailing)
            ForEach(2..<5,id:\.self){i in Text(fields[i]).frame(maxWidth:.infinity,alignment:.trailing)}
        }.font(.system(size:12)).lineLimit(1).minimumScaleFactor(0.72).monospacedDigit().contentShape(Rectangle())
    }
    var trend:some View {
        let pairs=Array(s.bills.indices.dropLast().prefix(7).reversed())
        let high:Int64=pairs.map{i -> Int64 in let v=s.balance(i+1,i);return max(v.local ?? 0,v.increase ?? 0)}.max() ?? 0
        return Group {
            if pairs.isEmpty {
                VStack(spacing:8){
                    Image(systemName:"chart.bar").font(.system(size:22))
                    Text("再更新一次订阅，就能看到套餐增量。")
                }.foregroundStyle(subtle).frame(height:132)
            } else {
                HStack(spacing:12) {
                    ForEach(pairs,id:\.self){i in
                        column(i,high,pairs.count)
                    }
                }.padding(.top,4)
                Text("每组柱对应两次订阅更新。点击查看对账，横线表示没有可比记录。")
                    .font(.caption).foregroundStyle(subtle).frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    private func column(_ i:Int,_ high:Int64,_ count:Int)->some View {
        let v=s.balance(i+1,i)
        let title=stamp(v.from)+" – "+stamp(v.to)
        let label="套餐新增 "+(v.increase.map(sizeText) ?? "—")+"   本机已确认 "+(v.local.map(sizeText) ?? "—")
        return Button {select(i)}label:{
                            VStack(spacing:6) {
                                Text(v.increase.map(sizeText) ?? "周期变化").font(.system(size:11.5,weight:.medium))
                                HStack(alignment:.bottom,spacing:4){
                                    bar(v.increase,high,sky)
                                    bar(v.local,high,ocean)
                                }.frame(height:88,alignment:.bottom)
                                Text(stamp(v.to,count>5 ? "M/d":"M/d HH:mm")).font(.caption)
                                    .foregroundStyle(s.indices(choice)?.1==i ? accent:subtle)
                            }.frame(maxWidth:.infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).hoverTint().help(title+"\n"+label+"\n"+v.note)
    }
    @ViewBuilder func bar(_ value:Int64?,_ high:Int64,_ color:Color)->some View {
        if let n=value {
            RoundedRectangle(cornerRadius:3).fill(color).frame(width:18,height:max(2,88*Double(n)/Double(max(high,1))))
        }else{Text("—").foregroundStyle(subtle).frame(width:18)}
    }
}
