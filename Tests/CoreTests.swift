import Foundation
@main struct CoreTests {
 static func check(_ v: @autoclosure () -> Bool,_ msg:String){if !v(){fatalError(msg)}}
 static func main() throws {
    let samplePNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a/1sAAAAASUVORK5CYII=")!
    check(ImageEndpoint.pngPayload(from: samplePNG) == samplePNG, "preserve direct PNG bytes")
    var wrapped = Data([0xef, 0xbb, 0xbf, 10])
    wrapped.append(samplePNG)
    wrapped.append(Data("\n".utf8))
    check(ImageEndpoint.pngPayload(from: wrapped) == samplePNG, "recover original PNG from extra response bytes")
    check(ImageEndpoint.pngPayload(from: Data(samplePNG.dropLast(8))) == nil, "reject incomplete PNG")
    check(ImageEndpoint.pngPayload(from: Data("<html>error</html>".utf8)) == nil, "reject non-PNG")
    let blankPhoneURL = ImageEndpoint.requestURL(endpoint: "https://example.test/getlink.php?phone=", phone: "0000000000")
    check(blankPhoneURL?.absoluteString == "https://example.test/getlink.php?phone=0000000000", "replace blank phone")
    print("PASS: direct PNG payload and endpoint parameter")

    let endpoint = "https://example.test/getlink.php?kind=called&phone=old"
    let request = ImageEndpoint.requestURL(endpoint: endpoint, phone: "000 000 0000")
    let query = request.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }
    check(query?.filter { $0.name == "phone" }.count == 1 && query?.first { $0.name == "phone" }?.value == "0000000000", "replace phone and preserve zero")
    check(query?.first { $0.name == "kind" }?.value == "called", "preserve source parameter")
    check(ImageEndpoint.requestURL(endpoint: endpoint, phone: "+84 000 000 000")?.absoluteString.contains("phone=%2B84000000000") == true, "encode plus")
    check(ImageEndpoint.requestURL(endpoint: "http://example.test", phone: "0000000000") == nil, "reject HTTP")
    check(ImageEndpoint.requestURL(endpoint: endpoint, phone: "abc") == nil, "reject invalid phone")
    check(ImageEndpoint.imageURL(from: Data(" https://example.test/record.png?sig=abc\n".utf8))?.query == "sig=abc", "signed image link")
    check(ImageEndpoint.imageURL(from: Data("{\"link\":\"https://example.test/record.png\"}".utf8))?.host == "example.test", "JSON link")
    check(ImageEndpoint.imageURL(from: Data("<html>no image</html>".utf8)) == nil, "reject HTML")
    print("PASS: image endpoint URL construction and link parsing")

    let svgPage = Data("""
    <!DOCTYPE html><html><body><div id="p"><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1170 2532" width="1170" height="2532"><rect width="1170" height="2532" fill="#000"/></svg></div></body></html>
    """.utf8)
    check(ImageEndpoint.isHTML(svgPage), "detect html page")
    check(ImageEndpoint.isHTML(samplePNG) == false, "png is not html")
    check(ImageEndpoint.svgMarkup(from: svgPage)?.hasPrefix("<svg") == true, "extract inline svg")
    if let svg = ImageEndpoint.svgMarkup(from: svgPage) {
        check(ImageEndpoint.svgSize(svg) == ImageEndpoint.ImageSize(width: 1170, height: 2532), "svg pixel size")
    }
    let viewBoxOnly = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0,0,720,1280\"></svg>"
    check(ImageEndpoint.svgSize(viewBoxOnly) == ImageEndpoint.ImageSize(width: 720, height: 1280), "svg viewBox size")
    check(ImageEndpoint.svgMarkup(from: samplePNG) == nil, "no svg in binary")
    let base = URL(string: "https://example.test/upload/getlink.php?phone=0000000000")!
    check(ImageEndpoint.htmlImageLink(from: Data("<img src=\"https://example.test/a.png\">".utf8), relativeTo: base)?.absoluteString == "https://example.test/a.png", "absolute img link")
    check(ImageEndpoint.htmlImageLink(from: Data("<img alt='x' src='photo.php?id=1'>".utf8), relativeTo: base)?.absoluteString == "https://example.test/upload/photo.php?id=1", "relative img link")
    check(ImageEndpoint.htmlImageLink(from: Data("<img src=\"http://example.test/a.png\">".utf8), relativeTo: base) == nil, "reject insecure img link")
    print("PASS: inline SVG response parsing")

    let json="""
    {"data":{"orders":[{"total_earnings_amount":52000,"delivery_orders":[{"delivery_order":{"delivery_order_id":10,"ref_order_code":"DEMO1","shipping_fee":30000,"delivery_distance":3500,"pickup_address_info":{"latitude":10.8,"longitude":106.7,"contact_phones":["0000000000"]},"dropoff_address_info":{"latitude":"10.82","longitude":"106.72","contact_phones":["0000000001"]}},"order":{"external_order_code":"EXT1","cod_amount":100000}}]},{"total_earnings_amount":99999,"delivery_orders":[{"delivery_order":{"delivery_order_id":20,"shipping_fee":12000,"pickup_address_info":{"latitude":10.8,"longitude":106.7},"dropoff_address_info":{"latitude":10.84,"longitude":106.75}},"order":{"cod_amount":0}},{"delivery_order":{"delivery_order_id":21,"shipping_fee":13000,"pickup_time":123,"pickup_address_info":{"latitude":10.8,"longitude":106.7},"dropoff_address_info":{"latitude":10.86,"longitude":106.76}}}]}]}}
    """
    let parsed=try OrderParser.parse(Data(json.utf8),account:"tk1"),o=parsed.orders
    check(o.count==3,"parse count");check(o[0].fee==52000 && o[1].fee==12000 && o[2].fee==13000,"fee rule");check(o[0].cod==100000 && o[0].distance==3.5 && o[0].externalCode=="EXT1","fields");check(o[0].drop.phones==["0000000001"],"phones")
    // Food uses the original order code as the waybill; other categories retain their external code.
    func waybill(_ category: Int?, _ ref: String?, _ orderCode: String?, _ external: String) throws -> String {
        var delivery: [String: Any] = [
            "delivery_order_id": 123,
            "pickup_address_info": ["latitude": 10.8, "longitude": 106.7],
            "dropoff_address_info": ["latitude": 10.9, "longitude": 106.8]
        ]
        var order: [String: Any] = ["external_order_code": external]
        if let category = category { order["order_category"] = category }
        if let ref = ref { delivery["ref_order_code"] = ref }
        if let orderCode = orderCode { order["order_code"] = orderCode }
        let root = ["data": ["orders": [["delivery_orders": [["delivery_order": delivery, "order": order]]]]]]
        let result = try OrderParser.parse(JSONSerialization.data(withJSONObject: root), account: "tk1")
        return result.orders.first?.externalCode ?? ""
    }
    let foodWaybill = try waybill(0, "08126-696384454", "08126-696384454", "")
    let fallbackWaybill = try waybill(0, nil, "08126-696384454", "")
    let nonFoodWaybill = try waybill(1, "FOODLIKE", "ORDER", "EXT1")
    let unknownWaybill = try waybill(nil, "ORDER", "ORDER", "")
    check(foodWaybill == "08126-696384454", "food waybill from ref")
    check(fallbackWaybill == "08126-696384454", "food waybill fallback")
    check(nonFoodWaybill == "EXT1", "non-food external code")
    check(unknownWaybill.isEmpty, "unknown category unchanged")
    print("PASS: Food waybill mapping")
    let old="""
    {"orders":[{"delivery_order":{"delivery_order_id":5,"shipping_fee":100,"pickup_address_info":{"latitude":10,"longitude":106},"dropoff_address_info":{"latitude":11,"longitude":106},"complete_time":5},"orders":[{"cod_amount":40}]}]}
    """
    let oldParsed=try OrderParser.parse(Data(old.utf8),account:"tk2");check(oldParsed.orders.count==1 && oldParsed.orders[0].cod==40 && oldParsed.orders[0].dropDone,"old schema")
    let bad=Data("{\"data\":{}}".utf8);do{_ = try OrderParser.parse(bad,account:"tk1");fatalError("accepted invalid")}catch{}
    check(OrderParser.combined(o,o).count==3,"dedup")
    let r=try RouteSolver.solve(o,strict:true,start:nil);check(r.legs.count==4,"merge pickup and completed")
    let req=RouteSolver.requirements(RouteSolver.nodes(o,strict:true),strict:true);check(req.filter{ !$0.isEmpty }.count==2,"constraints")
    for order in o where !order.pickupDone {let a=r.legs.firstIndex{$0.stop.items.contains{ $0.order.key==order.key && $0.pickup }}!,b=r.legs.firstIndex{$0.stop.items.contains{ $0.order.key==order.key && !$0.pickup }}!;check(a<b,"precedence")}
    let d=(0..<7).map{i in (0..<7).map{j in i==j ? 0.0 : Double((i*37+j*19)%47+1)}}
    let first=[3.0,1,4,8,5,2,6];var rq=Array(repeating:Set<Int>(),count:7);rq[3]=[0,1];rq[6]=[2]
    let p=try RouteSolver.exact(d,first:first,req:rq);var brute=Double.infinity
    func rec(_ path:[Int],_ remaining:Set<Int>){if remaining.isEmpty{if RouteSolver.feasible(path,rq){brute=min(brute,RouteSolver.cost(path,d,first))};return};for i in remaining{var t=remaining;t.remove(i);rec(path+[i],t)}}
    rec([],Set(0..<7));check(abs(RouteSolver.cost(p,d,first)-brute)<1e-9,"exact vs exhaustive")
    let n=20, mat=(0..<n).map{i in (0..<n).map{j in Double(abs(i-j))}};let t=Date();let exact=try RouteSolver.exact(mat,first:Array(repeating:0,count:n),req:Array(repeating:[],count:n));check(Set(exact).count==20 && RouteSolver.cost(exact,mat,Array(repeating:0,count:n))==19,"20-point exact")
    print("PASS: parser, fee/COD, phones, dedup, merged stops, precedence, exhaustive oracle, 20-point Held-Karp (\(Date().timeIntervalSince(t)) sec)")
    let big=(0..<22).map{i in (0..<22).map{j in Double(abs(i-j))}};var br=Array(repeating:Set<Int>(),count:22);br[21]=[0];let hp=try RouteSolver.heuristic(big,first:Array(repeating:0,count:22),req:br);check(Set(hp).count==22 && RouteSolver.feasible(hp,br),"heuristic");print("PASS: 22-point heuristic")
 }
}
