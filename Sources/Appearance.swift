import SwiftUI

func shade(_ light:Int, _ dark:Int)->Color {
    Color(nsColor:NSColor(name:nil) { appearance in
        let n=appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light
        return NSColor(srgbRed:CGFloat(n>>16)/255,green:CGFloat(n>>8 & 255)/255,blue:CGFloat(n & 255)/255,alpha:1)
    })
}
let ink=shade(0x212121,0xe7e7e7)
let subtle=shade(0x696969,0xa2a2a2)
let canvas=shade(0xf7f7f7,0x1e1e1e)
let sidebarColor=shade(0xefefef,0x242424)
let paper=shade(0xffffff,0x1e1e1e)
let raised=shade(0xffffff,0x292929)
let toggleColor=shade(0xffffff,0x464646)
let soft=Color.primary.opacity(0.052)
let edge=Color.primary.opacity(0.098)
let accent=shade(0x285ab4,0x88b1ff)
let ocean=shade(0x3269d1,0x407aea)
let sky=shade(0x31a89f,0x52c6b6)
let amber=shade(0xc1700b,0xee972a)
let warningInk=shade(0xa5570d,0xffac45)
let selectedDay=shade(0x2455b0,0x2455b0)

extension View {
    func panel(_ padding:CGFloat=16,selected:Bool=false)->some View{
        self.padding(padding).frame(maxWidth:.infinity,alignment:.leading)
            .background(paper,in:RoundedRectangle(cornerRadius:14,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).stroke(selected ? ocean:edge,lineWidth:selected ? 1.4:1))
    }
    func shell()->some View {
        self.padding(3).background(soft,in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).stroke(edge,lineWidth:0.65))
    }
    func segment(_ chosen:Bool,_ space:Namespace.ID)->some View {
        self.font(.system(size:12.5,weight:chosen ? .semibold:.medium))
            .foregroundStyle(chosen ? accent:shade(0x585858,0xb1b1b1))
            .padding(.horizontal,10).frame(height:26).contentShape(Rectangle())
            .background {
                if chosen {
                    RoundedRectangle(cornerRadius:6).fill(toggleColor)
                        .overlay(RoundedRectangle(cornerRadius:6).stroke(edge,lineWidth:0.7))
                        .matchedGeometryEffect(id:"selection",in:space)
                        .transition(.identity)
                }
            }.hoverTint(!chosen,radius:6)
    }
}
struct Meter:View {
    var ratio:Double
    var tint=ocean
    var track=Color.primary.opacity(0.085)
    @Environment(\.reportMotion) var revision
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        GeometryReader {g in
            Capsule().fill(track).overlay(alignment:.leading){
                Capsule().fill(tint).frame(width:g.size.width*min(1,max(0,ratio)))
                    .animation(reduce ? nil:Motion.meter,value:revision)
            }
        }.frame(height:6)
    }
}
struct ToolButton:View {
    var icon:String,title:String
    var size:CGFloat=14
    var action:()->Void
    var body:some View {
        Button(action:action){
            Image(systemName:icon).font(.system(size:size,weight:.medium))
                .frame(width:28,height:26).contentShape(Rectangle())

        }.buttonStyle(.plain).hoverTint(radius:6).accessibilityLabel(title).help(title)
    }
}
struct AppMark:View {
    @Environment(\.colorScheme) var scheme
    static let day=load(false),night=load(true)
    static func load(_ dark:Bool)->NSImage {
        if let url=Bundle.main.url(forResource:dark ? "ReturnDark":"ReturnLight",withExtension:"png"),
           let pic=NSImage(contentsOf:url) {return pic}
        return NSImage(size:NSSize(width:48,height:48))
    }
    var body:some View {
        Image(nsImage:scheme == .dark ? Self.night:Self.day).resizable().interpolation(.high)
            .frame(width:46,height:46).accessibilityHidden(true)
    }
}
struct Legend:View {
    let color:Color
    let label:String
    var body:some View {
        HStack(spacing:5){
            Circle().fill(color).frame(width:8,height:8)
            Text(label).foregroundStyle(subtle)
        }.font(.system(size:11.5,weight:.medium))
    }
}
