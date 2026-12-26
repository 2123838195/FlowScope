import Foundation
import CryptoKit

final class YAMLFile {
    let doc:UnsafeMutableRawPointer
    init?(_ url:URL) {
        guard let loaded=yopenfile(url.path) else{return nil}
        doc=loaded
    }
    deinit{ydispose(doc)}
    func key(_ name:String,_ i:Int32=1)->Int32 { ykey(doc,i,name) }
    func text(_ name:String,_ i:Int32=1)->String {
        yscalar(doc,key(name,i)).map{String(cString:$0)} ?? ""
    }
    func list(_ name:String)->[Int32]? {
        let i=key(name),count=ysize(doc,i)
        guard count>=0,count<=30000 else{return nil}
        return (0..<count).map{yitem(doc,i,$0)}
    }
}
func digest(_ s:String)->String{
    SHA256.hash(data:Data(s.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
}
func displaySafe(_ s:String,_ fallback:String)->String {
    let v=s.trimmingCharacters(in:.whitespacesAndNewlines)
    if v.isEmpty || v.range(of:#"://|[?&=]|[A-Za-z0-9_\-]{22,}|[\r\n]|@|\b\d{1,3}(?:\.\d{1,3}){3}\b"#,options:.regularExpression) != nil {return fallback}
    return String(v.prefix(90))
}
struct Key:Hashable,Codable{
    let uid:String,node:String
    static let local=Key(uid:direct,node:"")
    static let total=Key(uid:hiddenTotal,node:"")
    static let unknown=Key(uid:unresolved,node:"")
}
struct ProxySpec {
    var raw:String
    var finger:String
    var tag:String
    init?(_ y:YAMLFile,_ i:Int32){
        raw=y.text("name",i)
        guard !raw.isEmpty,raw.utf8.count<1024 else{return nil}
        let host=y.text("server",i),port=y.text("port",i),kind=y.text("type",i)
        finger=host.isEmpty || port.isEmpty ? "" : digest([host,port,kind].joined(separator:"\u{1f}"))
        tag=kind.lowercased()
    }
}
struct Catalog {
    var mapping=[String:Key]()
    var files=[URL]()
    var count=0
    var current=""
    var warning=""
    var socket=socketDefault
    var activeNodes=0
    
    var aliases=Set(["DIRECT","REJECT","REJECT-DROP","PASS","COMPATIBLE"])
    func resolve(_ chains:[String])->Key {
        guard let first=chains.first else{return .unknown}
        if aliases.contains(first){return .local}
        let nodes=Set(chains.compactMap{mapping[$0]})
        guard nodes.count==1,let found=mapping[first] else{return .unknown}
        return found
    }
    static func path(_ dir:URL)->String {
        for n in ["clash-verge.yaml","config.yaml"] {
            if let file=YAMLFile(dir.appendingPathComponent(n)){
                let p=file.text("external-controller-unix")
                if p.hasPrefix("/"),p.hasSuffix(".sock"),p.utf8.count<104{return p}
            }
        }
        return socketDefault
    }
    static func build(_ dir:URL,_ db:Store)throws->Catalog {
        var out=Catalog()
        let profile=dir.appendingPathComponent("profiles.yaml")
        let runtime=dir.appendingPathComponent("clash-verge.yaml")
        out.files=[profile,runtime,dir.appendingPathComponent("config.yaml")]
        out.socket=path(dir)
        guard let y=YAMLFile(profile),let rows=y.list("items"),let live=YAMLFile(runtime) else {
            out.warning="配置不可读，仅保留总量和可识别的直连"; return out
        }
        let current=y.text("current")
        var raw=[String:[(Key,String)]]()
        let liveProxies=(live.list("proxies") ?? []).compactMap{ProxySpec(live,$0)}
        let old=try db.run("SELECT uid,seq FROM subs")
        var seq=Dictionary(uniqueKeysWithValues:old.map{($0[0],Int($0[1]) ?? 0)})
        var next=(seq.values.max() ?? 0)+1
        var issues=[String]()
        try db.transaction {
            try db.run("UPDATE subs SET present=0,active=0 WHERE present=1")
            try db.run("UPDATE nodeinfo SET present=0 WHERE present=1")
            for i in rows where ["remote","local"].contains(y.text("type",i)){
                let id=y.text("uid",i)
                guard !id.isEmpty else{continue}
                let uid=digest("profile/"+id),active=id==current
                if active{out.current=uid}
                if seq[uid]==nil{seq[uid]=next;next+=1}
                let num=seq[uid]!
                let fallback="订阅 "+String(format:"%02d",num)
                let label=y.text("name",i)
                let title=label.range(of:"^[a-zA-Z0-9]{16,}$",options:.regularExpression) == nil ? displaySafe(label,fallback):fallback
                let name=y.text("file",i)
                guard !name.isEmpty,!name.contains("/"),name != ".." else{issues.append("配置路径异常");continue}
                let f=dir.appendingPathComponent("profiles").appendingPathComponent(name)
                out.files.append(f)
                var specs=[ProxySpec]()
                if let cfg=YAMLFile(f){
                    specs=(cfg.list("proxies") ?? []).compactMap{ProxySpec(cfg,$0)}
                    if cfg.key("proxy-providers")>0 && active {issues.append("动态提供者未核实的节点单列为未归属")}
                }else {issues.append("部分订阅文件不可读")}
                try db.run("INSERT OR REPLACE INTO subs VALUES(?,?,?,?,?,?)",[uid,title,1,active ? 1:0,specs.count,num])
                out.count+=1
                let extra=y.key("extra",i)
                if let t=Int64(y.text("updated",i)),t>0,t<100000000000,
                   let total=Int64(y.text("total",extra)),total>0,
                   let up=Int64(y.text("upload",extra)),let down=Int64(y.text("download",extra)),up>=0,down>=0,up<Int64.max-down {
                    try db.run("INSERT OR REPLACE INTO quota VALUES(?,?,?,?)",[uid,t,up+down,total])
                }
                let prev=try db.run("SELECT nid,label,fingerprint FROM nodeinfo WHERE uid=?",[uid])
                let reserved=Set(prev.map{$0[0]})
                let oldName=Dictionary(grouping:prev,by:{$0[1]})
                let oldFinger=Dictionary(grouping:prev.filter{!$0[2].isEmpty},by:{$0[2]})
                let grouped=Dictionary(grouping:specs,by:{$0.finger})
                let labels=Set(specs.map{$0.raw})
                var used=Set<String>()
                for s in specs {
                    let nodeTitle=displaySafe(s.raw,"节点 "+String(digest(s.raw).prefix(6)))
                    var nid=digest(uid+"|"+s.raw)
                    if reserved.contains(nid){nid=digest(uid+"|"+s.raw+"|"+s.finger+"|"+nodeTitle)}
                    if let old=oldName[nodeTitle],old.count==1 {
                        nid=old[0][0]
                    }else if !s.finger.isEmpty,grouped[s.finger]?.count==1,
                       let o=oldFinger[s.finger],o.count==1,!labels.contains(o[0][1]) {
                        nid=o[0][0]
                    }
                    if !used.insert(nid).inserted{issues.append("同名节点冲突");raw[s.raw]=[];continue}
                    try db.run("INSERT OR REPLACE INTO nodeinfo VALUES(?,?,?,?,1)",[uid,nid,nodeTitle,s.finger])
                    raw[s.raw,default:[]].append((Key(uid:uid,node:nid),s.finger))
                }
            }
        }
        // Require a unique match against both the effective file and the selected subscription.
        for s in liveProxies {
            if ["direct","reject","reject-drop"].contains(s.tag){out.aliases.insert(s.raw);continue}
            let candidates=(raw[s.raw] ?? []).filter{$0.0.uid==out.current && !$0.1.isEmpty && $0.1==s.finger}
            if candidates.count==1 {out.mapping[s.raw]=candidates[0].0}
        }
        out.activeNodes=out.mapping.count
        if out.current.isEmpty || out.activeNodes==0 {issues.append("当前配置没有可核实的静态节点")}
        out.warning=issues.joined(separator:"，")
        return out
    }
}
func fileStamp(_ url:URL)->String {
    var st=stat()
    guard lstat(url.path,&st)==0 else{return "-"}
    return "\(st.st_ino):\(st.st_mtimespec.tv_sec):\(st.st_mtimespec.tv_nsec):\(st.st_size)"
}
