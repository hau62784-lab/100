import Foundation

struct StopItem: Hashable, Sendable { let order: Order; let pickup: Bool; var place: Place { pickup ? order.pickup : order.drop } }
struct Stop: Hashable, Sendable { let point: Point; var items: [StopItem] }
struct Leg: Identifiable, Hashable, Sendable { let id: Int; let stop: Stop; let km: Double; let drive: Double; let service: Double; let arrival: Double }
struct RouteResult: Sendable {
    let legs:[Leg]; let algorithm:String; let start:Point?; let saved:Double
    var km:Double { legs.reduce(0){$0+$1.km} }
    var drive:Double { legs.reduce(0){$0+$1.drive} }
    var service:Double { legs.reduce(0){$0+$1.service} }
    var total:Double { drive+service }
}
enum RouteSolver {
    static let exactLimit=20
    static func minutes(_ km:Double)->Double { km/(17+11*(1-exp(-km/5)))*60+0.6 }
    static func nodes(_ orders:[Order],strict:Bool)->[Stop] {
        var out:[Stop]=[]
        for o in orders {
            for pickup in [true,false] {
                if pickup ? o.pickupDone : o.dropDone { continue }
                let item=StopItem(order:o,pickup:pickup), p=item.place.point
                if let i=out.firstIndex(where:{ (!strict || $0.items.first?.pickup == pickup) && $0.point.km(to:p)<=0.04 }) { out[i].items.append(item) }
                else { out.append(Stop(point:p,items:[item])) }
            }
        }
        return out
    }
    static func requirements(_ nodes:[Stop],strict:Bool)->[Set<Int>] {
        var req=Array(repeating:Set<Int>(),count:nodes.count), picks=[String:Int]()
        guard strict else { return req }
        for (i,n) in nodes.enumerated() { for it in n.items where it.pickup { picks[it.order.key]=i } }
        for (i,n) in nodes.enumerated() { for it in n.items where !it.pickup { if let p=picks[it.order.key],p != i { req[i].insert(p) } } }
        return req
    }
    // Compact table: omit the last-node bit from each mask. 20*2^19 Doubles = 80 MiB.
    static func exact(_ d:[[Double]], first:[Double], req:[Set<Int>]) throws -> [Int] {
        let n=first.count; if n==0 { return [] }; precondition(n<=exactLimit)
        let size=1<<n, full=size-1, stride=1<<(n-1)
        let rm=req.map{ $0.reduce(0){$0 | (1<<$1)} }
        let low=(0..<n).map{(1<<$0)-1}
        @inline(__always) func index(_ mask:Int,_ j:Int)->Int { j*stride + (mask & low[j]) + ((mask>>(j+1))<<j) }
        var dp=Array(repeating:Double.infinity,count:n*stride)
        for j in 0..<n where rm[j]==0 { dp[index(1<<j,j)]=first[j] }
        for mask in 1..<size {
            if mask & 2047 == 0 { try Task.checkCancellation() }
            var remaining=mask
            while remaining != 0 {
                let j=remaining.trailingZeroBitCount; remaining &= remaining-1
                let v=dp[index(mask,j)]; if !v.isFinite { continue }
                var candidates=full ^ mask
                while candidates != 0 {
                    let k=candidates.trailingZeroBitCount; candidates &= candidates-1
                    if rm[k] & mask != rm[k] { continue }
                    let ix=index(mask | (1<<k),k), cost=v+d[j][k]
                    if cost<dp[ix] { dp[ix]=cost }
                }
            }
        }
        guard var last=(0..<n).min(by:{dp[index(full,$0)]<dp[index(full,$1)]}),dp[index(full,last)].isFinite else { throw DataError.invalid }
        var mask=full, path=[Int]()
        while true {
            path.append(last); mask &= ~(1<<last); if mask==0 { break }
            let tail=last
            guard let p=(0..<n).filter({mask & (1<<$0) != 0}).min(by:{dp[index(mask,$0)]+d[$0][tail]<dp[index(mask,$1)]+d[$1][tail]}) else { throw DataError.invalid }
            last=p
        }
        return Array(path.reversed())
    }
    static func cost(_ p:[Int],_ d:[[Double]],_ first:[Double])->Double { guard let f=p.first else {return 0}; return zip(p,p.dropFirst()).reduce(first[f]){$0+d[$1.0][$1.1]} }
    static func feasible(_ p:[Int],_ req:[Set<Int>])->Bool { var seen=Set<Int>(); for i in p { if !req[i].isSubset(of:seen) {return false}; seen.insert(i) }; return true }
    static func heuristic(_ d:[[Double]],first:[Double],req:[Set<Int>]) throws ->[Int] {
        let n=first.count; var best=[Int](), bestCost=Double.infinity
        let starts=(0..<n).filter{req[$0].isEmpty}.sorted{first[$0]<first[$1]}
        for f in starts {
            try Task.checkCancellation(); var p=[f], remaining=Set(0..<n); remaining.remove(f); var seen=Set([f])
            while let last=p.last,!remaining.isEmpty {
                guard let k=remaining.filter({req[$0].isSubset(of:seen)}).min(by:{d[last][$0] == d[last][$1] ? $0<$1 : d[last][$0]<d[last][$1]}) else {break}
                p.append(k); remaining.remove(k); seen.insert(k)
            }
            if p.count==n {let c=cost(p,d,first); if c<bestCost {best=p;bestCost=c}}
        }
        guard best.count==n else {throw DataError.invalid}
        let deadline=Date().addingTimeInterval(1)
        func improve(_ initial:[Int]) throws -> [Int] {
            var p=initial, c=cost(p,d,first)
            while Date()<deadline {
                try Task.checkCancellation(); var changed=false
                search: for i in 0..<n-1 { for j in i+1..<n {
                    if Date()>=deadline {return p}; var q=p; q.replaceSubrange(i...j,with:p[i...j].reversed())
                    let v=cost(q,d,first); if v<c-1e-9 && feasible(q,req) {p=q;c=v;changed=true;break search}
                }}
                if changed {continue}
                relocate: for len in 1...min(3,n-1) {for i in 0...n-len {
                    let part=Array(p[i..<i+len]); var rest=p;rest.removeSubrange(i..<i+len)
                    for k in 0...rest.count where k != i { if Date()>=deadline {return p}; var q=rest;q.insert(contentsOf:part,at:k);let v=cost(q,d,first);if v<c-1e-9 && feasible(q,req){p=q;c=v;changed=true;break relocate} }
                }}
                if !changed {break}
            }
            return p
        }
        best=try improve(best); bestCost=cost(best,d,first)
        var rng:UInt64=7
        func next(_ max:Int)->Int {rng=rng &* 6364136223846793005 &+ 1;return Int((rng>>32)%UInt64(max))}
        if n>=6 {for _ in 0..<800 {if Date()>=deadline {break};try Task.checkCancellation();let a=1+next(n-3),b=a+1+next(n-a-2),c=b+1+next(n-b-1);let q=Array(best[..<a])+Array(best[b..<c])+Array(best[a..<b])+Array(best[c...]);if feasible(q,req){let p=try improve(q),v=cost(p,d,first);if v<bestCost {best=p;bestCost=v}}}}
        return best
    }
    static func solve(_ orders:[Order],strict:Bool,start:Point?,reverse:Bool=false) throws -> RouteResult {
        let nd=nodes(orders,strict:strict), n=nd.count
        if n==0 {return RouteResult(legs:[],algorithm:"Held-Karp",start:start,saved:0)}
        guard n<=500 else {throw DataError.tooLarge}
        let req=requirements(nd,strict:strict)
        let k=nd.map{a in nd.map{a.point.km(to:$0.point)*1.3}}
        let d=k.enumerated().map{i,row in row.enumerated().map{j,v in i==j ? 0 : minutes(v)}}
        let startK=nd.map{node in start.map{p in p.km(to:node.point)*1.3} ?? 0}
        let first=startK.map{start == nil ? 0 : minutes($0)}
        var path=try n<=exactLimit ? exact(d,first:first,req:req) : heuristic(d,first:first,req:req)
        func pickCount(_ path:[Int])->Int {var seen=Set<String>(), count=0;for i in path {for it in nd[i].items where it.pickup {seen.insert(it.order.key)};for it in nd[i].items where !it.pickup {if it.order.pickupDone || seen.contains(it.order.key){count+=1}}};return count}
        if !strict && start==nil {let rp=Array(path.reversed());if pickCount(rp)>pickCount(path){path=rp};if reverse{path.reverse()}}
        var legs=[Leg](), elapsed=0.0, prev:Int?=nil
        for (j,i) in path.enumerated() {let km=prev.map{k[$0][i]} ?? startK[i], drive=prev.map{d[$0][i]} ?? first[i];let svc=(nd[i].items.map{$0.pickup ? $0.order.pickupService : $0.order.dropService}.max() ?? 0)+1.5*Double(nd[i].items.count-1);elapsed+=drive;legs.append(Leg(id:j,stop:nd[i],km:km,drive:drive,service:svc,arrival:elapsed));elapsed+=svc;prev=i}
        return RouteResult(legs:legs,algorithm:n<=exactLimit ? "Held-Karp" : "Multi-start · 2-opt · Or-opt · ILS",start:start,saved:max(0,cost(Array(0..<n),d,first)-cost(path,d,first)))
    }
}
