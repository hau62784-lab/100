import Foundation

struct Point: Codable, Hashable, Sendable {
    let lat: Double, lon: Double
    var valid: Bool { lat.isFinite && lon.isFinite && abs(lat) <= 90 && abs(lon) <= 180 && (lat != 0 || lon != 0) }
    func km(to b: Point) -> Double {
        let r = Double.pi / 180, a = lat*r, c = b.lat*r
        let x = pow(sin((b.lat-lat)*r/2),2) + cos(a)*cos(c)*pow(sin((b.lon-lon)*r/2),2)
        return 12742.0176 * asin(sqrt(max(0,min(1,x))))
    }
}
struct Place: Codable, Hashable, Sendable {
    let point: Point
    let name: String, address: String
    let phones: [String]
}
struct Order: Codable, Hashable, Identifiable, Sendable {
    let id: String, account: String, code: String, externalCode: String
    let fee: Double, cod: Double, distance: Double?
    let pickup: Place, drop: Place
    let pickupDone: Bool, dropDone: Bool
    let pickupService: Double, dropService: Double
    let note: String
    var key: String { account + ":" + id }
}
enum DataError: LocalizedError {
    case invalid, tooLarge, http(Int), badURL
    var errorDescription: String? { switch self {
    case .invalid: return "JSON không hợp lệ hoặc thiếu trường orders."
    case .tooLarge: return "Dữ liệu vượt giới hạn an toàn."
    case .http(let code): return "Máy chủ trả HTTP \(code)."
    case .badURL: return "URL HTTPS không hợp lệ."
    }}
}
struct Parsed: Sendable { let orders: [Order]; let skipped: Int }
enum OrderParser {
    typealias J = [String:Any]
    static func str(_ x: Any?) -> String? {
        if let x = x as? String { return x }; if let x = x as? NSNumber { return x.stringValue }; return nil
    }
    static func num(_ x: Any?) -> Double? { guard let s = str(x), let n = Double(s), n.isFinite else { return nil }; return n }
    static func place(_ d: J, _ fallback: String) -> Place? {
        guard let a = num(d["latitude"]), let b = num(d["longitude"]) else { return nil }
        let p = Point(lat:a,lon:b); guard p.valid else { return nil }
        let phones = (d["contact_phones"] as? [Any] ?? []).compactMap(str).filter{ !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        return Place(point:p,name:str(d["contact_name"]) ?? fallback,address:str(d["address"]) ?? "Chưa có địa chỉ",phones:phones)
    }
    static func parse(_ data: Data, account: String) throws -> Parsed {
        guard data.count <= 12_000_000 else { throw DataError.tooLarge }
        let clean = data.starts(with:[0xEF,0xBB,0xBF]) ? Data(data.dropFirst(3)) : data
        guard let root = try JSONSerialization.jsonObject(with:clean) as? J,
              let groups = ((root["data"] as? J)?["orders"] ?? root["orders"]) as? [Any] else { throw DataError.invalid }
        var out:[Order] = []; var skipped = 0
        for raw in groups {
            guard let group = raw as? J else { skipped += 1; continue }
            var entries: [(J,J)] = []
            if let ds = group["delivery_orders"] as? [Any] {
                for entry in ds { if let e = entry as? J, let d = e["delivery_order"] as? J { entries.append((d,e["order"] as? J ?? [:])) } else { skipped += 1 } }
            } else if let d = group["delivery_order"] as? J {
                entries.append((d,group["order"] as? J ?? (group["orders"] as? [J])?.first ?? [:]))
            } else if group["pickup_address_info"] != nil && group["dropoff_address_info"] != nil { entries.append((group,[:])) }
            else { skipped += 1 }
            for (d,nested) in entries {
                guard let p = place(d["pickup_address_info"] as? J ?? [:],"Điểm lấy hàng"), let q = place(d["dropoff_address_info"] as? J ?? [:],"Điểm giao hàng") else { skipped += 1; continue }
                let id = str(d["delivery_order_id"]) ?? str(nested["order_id"]) ?? "local-\(account)-\(out.count)"
                let code = str(d["ref_order_code"]) ?? str(d["delivery_order_code"]) ?? str(nested["order_code"]) ?? "Đơn \(id)"
                let existingExternal = str(nested["external_order_code"]) ?? str(nested["external_delivery_order_code"]) ?? ""
                let category = num(nested["order_category"]) ?? num(d["ref_order_category"])
                let foodCode = [str(d["ref_order_code"]), str(nested["order_code"])]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty }
                let ext = category == 0 ? (foodCode ?? existingExternal) : existingExternal
                let fee = entries.count > 1 ? (num(d["shipping_fee"]) ?? 0) : (num(group["total_earnings_amount"]) ?? num(d["shipping_fee"]) ?? 0)
                let note = str(d["delivery_note"]) ?? ""
                let dist = num(d["delivery_distance"]).flatMap { $0 >= 0 ? $0 / 1000 : nil }
                out.append(Order(id:id,account:account,code:code,externalCode:ext,fee:fee,cod:num(nested["cod_amount"]) ?? 0,distance:dist,pickup:p,drop:q,pickupDone:(num(d["pickup_time"]) ?? 0)>0,dropDone:(num(d["complete_time"]) ?? 0)>0,pickupService:max(0,num(d["pickup_service_minutes"]) ?? 5),dropService:max(0,num(d["dropoff_service_minutes"]) ?? 4),note:note.isEmpty ? str((nested["note"] as? J)?["customer_note"]) ?? "" : note))
            }
        }
        return Parsed(orders:out,skipped:skipped)
    }
    static func combined(_ a:[Order], _ b:[Order]) -> [Order] { var seen=Set<String>(); return (a+b).filter{ seen.insert($0.id).inserted } }
}
