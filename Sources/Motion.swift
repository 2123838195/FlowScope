import SwiftUI

// Original speed from the interactive Mac preview. No animations on a clock.
enum Motion {
    static let sidebar = Animation.interpolatingSpring(duration:0.295,bounce:0)
    static let segment = Animation.interpolatingSpring(duration:0.250,bounce:0)
    static let date = Animation.timingCurve(0.25,0.74,0.30,1,duration:0.200)
    static let number = Animation.timingCurve(0.25,0.74,0.30,1,duration:0.245)
    static let chartFade = Animation.timingCurve(0.25,0.74,0.30,1,duration:0.220)
    static let bars = Animation.timingCurve(0.19,0.77,0.16,1,duration:0.320)
    static let opening = Animation.timingCurve(0.19,0.77,0.16,1,duration:0.380)
    static let meter = Animation.timingCurve(0.19,0.77,0.16,1,duration:0.310)
    static let page = Animation.timingCurve(0.25,0.74,0.30,1,duration:0.195)
    static let hover = Animation.timingCurve(0.25,0.74,0.30,1,duration:0.115)
    static let refresh = Animation.timingCurve(0.28,0.16,0.19,1,duration:0.440)
    static let arrival = AnyTransition.asymmetric(
        insertion:.opacity.combined(with:.offset(x:0,y:3)),
        removal:.opacity.animation(.easeOut(duration:0.115)))
}

// Only increment on a new user-requested range after the matching report arrives.
// Data arriving on an automatic refresh must not re-run numeric transitions.
struct ReportMotionKey: EnvironmentKey {static let defaultValue=0}
extension EnvironmentValues {
    var reportMotion:Int {
        get {self[ReportMotionKey.self]}
        set {self[ReportMotionKey.self]=newValue}
    }
}
struct NumberMotion:ViewModifier {
    let value:Double
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.reportMotion) var revision
    func body(content:Content)->some View{
        content
            .contentTransition(reduce ? .identity:.numericText(value:value))
            .animation(reduce ? nil:Motion.number,value:revision)
    }
}
extension View {
    func pulseNumber(_ value:Double)->some View {modifier(NumberMotion(value:value))}
}
struct RollDate:View {
    let value:Selection
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var outgoing:String?
    @State private var direction:CGFloat=1
    @State private var progress:CGFloat=1
    @State private var serial=0
    var body:some View {
        ZStack {
            if let outgoing,!reduce {
                Text(outgoing).offset(x:-direction*16*progress)
                    .opacity(1-min(1,Double(progress)*1.4)).accessibilityHidden(true)
            }
            Text(value.label)
                .offset(x:reduce ? 0:direction*16*(1-progress))
                .opacity(reduce ? 1:Double(progress))
        }
        .font(.system(size:13,weight:.medium)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.88)
        .frame(width:130,height:24).clipped()
        .onChange(of:value){before,next in
            guard !reduce,before.label != next.label else{return}
            serial+=1
            direction=(next.b>before.b || (next.b==before.b && next.a>before.a)) ? 1:-1
            outgoing=before.label
            progress=0
        }
        .task(id:serial) {
            guard progress==0 else{return}
            let rev=serial
            await Task.yield()
            guard !Task.isCancelled,rev==serial else{return}
            withAnimation(Motion.date){
                progress=1
            } completion:{
                if serial==rev {outgoing=nil}
            }
        }
    }
}

struct HoverTint:ViewModifier {
    var enabled:Bool
    var radius:CGFloat
    @State private var over=false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content:Content)->some View{
        content.background{
            RoundedRectangle(cornerRadius:radius).fill(soft)
                .opacity(over && enabled ? 0.75:0)
                .animation(reduce ? nil:Motion.hover,value:over)
        }.onHover{over=$0}
    }
}
extension View {
    func hoverTint(_ enabled:Bool=true,radius:CGFloat=7)->some View {
        modifier(HoverTint(enabled:enabled,radius:radius))
    }
}
struct RefreshControl:View {
    let action:()->Void
    @State private var angle=0.0
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        Button{
            if !reduce {withAnimation(Motion.refresh){angle+=360}}
            action()
        }label:{
            Image(systemName:"arrow.clockwise").font(.system(size:14,weight:.medium))
                .rotationEffect(.degrees(angle))
                .frame(width:28,height:26).contentShape(Rectangle())
        }.buttonStyle(.plain).hoverTint().foregroundStyle(accent)
            .help("刷新本地记录").accessibilityLabel("刷新本地记录")
    }
}


// Swift Charts supplies the real time/byte scales, axis labels, hit testing and
// accessible data. This inexpensive plot layer can interpolate just the heights.
struct MovingPlot:View {
    let series:PlotSeries
    let height:CGFloat
    let width:CGFloat
    let hover:Date?
    let revealed:Bool
    @Environment(\.reportMotion) var revision
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        let pitch=width/CGFloat(max(1,series.slots.count))
        let high=CGFloat(max(1,series.maximum))
        let unit=series.isHourly ? Calendar.Component.hour:.day
        let focus=hover.flatMap{Calendar.current.dateInterval(of:unit,for:$0)?.start}
        return ZStack(alignment:.bottomLeading) {
            ForEach(series.slots){slot in
                let x=CGFloat(slot.id)*pitch
                let ht=height/high
                let current=focus==slot.time
                ZStack(alignment:.bottom){
                    RoundedRectangle(cornerRadius:3).fill(soft).opacity(current ? 1:0)
                    VStack(spacing:0) {
                        Rectangle().fill(amber).frame(height:ht*CGFloat(slot.unknown))
                        Rectangle().fill(sky).frame(height:ht*CGFloat(slot.local))
                        Rectangle().fill(ocean).frame(height:ht*CGFloat(slot.proxy))
                    }.frame(width:pitch*0.63)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius:3,topTrailingRadius:3))
                    .scaleEffect(x:1,y:revealed || reduce ? 1:0,anchor:.bottom)
                    .animation(reduce ? nil:Motion.opening,value:revealed)
                    .animation(reduce ? nil:Motion.bars,value:revision)
                    .opacity(focus==nil || current ? 1:0.68)
                }.frame(width:pitch)
                .offset(x:x)
                .animation(reduce ? nil:Motion.hover,value:focus)
            }
        }.frame(width:width,alignment:.bottomLeading)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
