import Foundation
@main enum Stress {
    static func main()throws{
        let file=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:file)}
        let db=try Store(file);try db.setup()
        var cat=Catalog();cat.mapping["Node"]=Key(uid:"profile",node:"node")
        var cursor=Date().timeIntervalSince1970
        for count in [200,1000] {
            var ledger=try Ledger(db)
            var payloads=[Data]()
            for i in 0...40 {
                let segment=(0..<count).map{j in
                    "{\"id\":\"\(j)\",\"upload\":\(i),\"download\":\(2*i),\"chains\":[\"Node\",\"Group\"],\"metadata\":{\"ignored\":\""+String(repeating:"x",count:480)+"\"}}"
                }.joined(separator:",")
                let message="{\"uploadTotal\":\(count*i),\"downloadTotal\":\(count*2*i),\"connections\":[\(segment)]}"
                payloads.append(Data(message.utf8))
            }
            let interval=count>240 ? 0.5:0.25
            let start=clock()
            for frame in payloads {
                let s=try JSONDecoder().decode(Snapshot.self,from:frame)
                cursor+=interval
                try ledger.accept(s,"test-\(count)",cat,cursor)
                try ledger.flush(db,cursor,"ok","","test")
            }
            try ledger.flush(db,cursor,"ok","","test",force:true)
            let seconds=Double(clock()-start)/Double(CLOCKS_PER_SEC)
            print(count,"connections / 41 frames including SQLite commits, ms/frame",seconds*1000/41,"modeled core %",seconds/(41*interval)*100)
        }
        let r=try db.run("SELECT uid,sum(up+down) FROM usage GROUP BY uid")
        precondition(r.count==2 && r[0][1]==r[1][1] && r[0][1]=="144000")
        print("PASS 144000 synthetic bytes exactly reconciled")
    }
}
