import Foundation

/// Presentation-only positions. Keep a stable slot per hour so a newly empty hour
/// can shrink to zero, even when yesterday and today have disjoint connections.
struct PlotSlot:Identifiable {
    let id:Int
    let time:Date
    var proxy:Int64=0,local:Int64=0,unknown:Int64=0
    var total:Int64 {proxy+local+unknown}
}
struct PlotSeries {
    var slots=[PlotSlot]()
    var maximum:Int64=0
    var isHourly=false
    init(){}
    init(_ report:Report,hourly:Bool) {
        isHourly=hourly
        guard !report.bars.isEmpty else{return}
        let calendar=Calendar.current
        let start=report.domain.lowerBound
        let unit:Calendar.Component = hourly ? .hour:.day
        let end=report.domain.upperBound
        let count=calendar.dateComponents([unit],from:start,to:end).value(for:unit) ?? 0
        // Keep the native chart for long, partial, or irregular intervals.
        guard count>0,count<=93,start.plus(count,unit)==end,
              end.seconds-start.seconds==count*(hourly ? 3600:86400) else{return}
        var series=(0..<count).map{PlotSlot(id:$0,time:start.plus($0,unit))}
        for point in report.bars {
            let index=(point.t.seconds-start.seconds)/(hourly ? 3600:86400)
            guard series.indices.contains(index),series[index].time==point.t else{return}
            switch point.category {
            case "代理":series[index].proxy+=point.value
            case "直连":series[index].local+=point.value
            case "未归属":series[index].unknown+=point.value
            default:return
            }
        }
        slots=series
        maximum=series.map(\.total).max() ?? 0
    }
}

