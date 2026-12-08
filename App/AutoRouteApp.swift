import SwiftUI
import UniformTypeIdentifiers
import Combine
import UIKit

let accent = Color(red:0.93,green:0.31,blue:0.18)
let mint = Color(red:0.10,green:0.60,blue:0.55)
let moneyGreen = Color(red:0.13,green:0.66,blue:0.27)
let amber = Color(red:0.84,green:0.48,blue:0.07)
let pickupPinColor = UIColor(red:0.93,green:0.31,blue:0.18,alpha:1)
let deliveryPinColor = UIColor(red:0.10,green:0.65,blue:0.60,alpha:1)
struct LargeActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    var color: Color? = nil
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 5)
            .foregroundColor(color == nil ? .primary : .white)
            .background(color ?? (scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)), in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}
func money(_ n:Double)->String{n.formatted(.number.locale(Locale(identifier:"vi_VN")).precision(.fractionLength(0)))+"đ"}
func km(_ n:Double)->String{n.formatted(.number.locale(Locale(identifier:"vi_VN")).precision(.fractionLength(1)))+" km"}
func duration(_ n:Double)->String{let m=max(0,Int(n.rounded()));return m>=60 ? "\(m/60)h \(m%60)p":"\(m)p"}
struct Panel:ViewModifier{ @Environment(\.colorScheme) var scheme;func body(content:Content)->some View{content.padding(13).frame(maxWidth:.infinity,alignment:.leading).background(scheme == .dark ? Color(red:0.09,green:0.14,blue:0.22):Color.white,in:RoundedRectangle(cornerRadius:15))}}
extension View{func panel()->some View{modifier(Panel())}}
struct Background:ViewModifier{@Environment(\.colorScheme)var scheme;func body(content:Content)->some View{content.background((scheme == .dark ? Color(red:0.035,green:0.075,blue:0.13):Color(red:0.94,green:0.96,blue:0.98)).ignoresSafeArea())}}
@main struct AutoRouteApp:App{
    @StateObject private var store=Store()
    var body:some Scene{WindowGroup{RootView().environmentObject(store).preferredColorScheme(store.appearance=="dark" ? .dark:store.appearance=="light" ? .light:nil)}}
}
struct RootView:View{
    @EnvironmentObject var store:Store
    @Environment(\.scenePhase) var phase
    @State private var tab=1
    @State private var imageRequest:ImageRequest?
    let timer=Timer.publish(every:30,on:.main,in:.common).autoconnect()
    var body:some View{TabView(selection:$tab){
        NavigationView{OrdersView(onRoute:{o in store.show(o);tab=1},onImage:{phone in imageRequest=ImageRequest(phone:phone)})}.navigationViewStyle(.stack).tabItem{Label("Đơn hàng",systemImage:"shippingbox")}.tag(0)
        NavigationView{RouteScreen(onImage:{phone in imageRequest=ImageRequest(phone:phone)})}.navigationViewStyle(.stack).tabItem{Label("Lộ trình",systemImage:"map")}.tag(1)
        NavigationView{ToolsView(onImage:{imageRequest=ImageRequest()})}.navigationViewStyle(.stack).tabItem{Label("Tiện ích",systemImage:"square.grid.2x2")}.tag(2)
        NavigationView{SettingsView()}.navigationViewStyle(.stack).tabItem{Label("Cài đặt",systemImage:"gearshape")}.tag(3)
    }.tint(accent).task{await store.start()}.onReceive(store.location.$point){_ in DispatchQueue.main.async{if store.useGPS{store.recalculate()}}}.onReceive(timer){_ in if store.autoSync && phase == .active{Task{await store.refresh()}}}.onChange(of:phase){p in if p == .active{UIApplication.shared.isIdleTimerDisabled=store.keepAwake;if store.useGPS{store.location.request()}}else{UIApplication.shared.isIdleTimerDisabled=false}}.sheet(item:$imageRequest){request in NavigationView{StoredImageViewer(initialPhone:request.phone)}.navigationViewStyle(.stack)}}
}
struct ImageRequest:Identifiable{let id=UUID();var phone:String=""}
struct AccountBar:View{
    @EnvironmentObject var store:Store
    var body:some View{VStack(alignment:.leading,spacing:7){Picker("Tài khoản",selection:$store.account){Text("TK1").tag("tk1");Text("TK2").tag("tk2");Text("Gộp 2 TK").tag("both")}.pickerStyle(.segmented)
        ForEach(store.accounts,id:\.self){a in
            if let s=store.snapshots[a]{HStack(alignment:.top,spacing:5){Image(systemName:s.manual ? "doc.text":"clock");Text(a.uppercased()+" · "+(s.manual ? "JSON nhập thủ công":s.modified.map{$0.formatted(date:.abbreviated,time:.shortened)} ?? "Đã tải \(s.downloaded.formatted(date:.omitted,time:.shortened)) · không rõ ngày file"));Spacer();if s.skipped>0{Text("Bỏ \(s.skipped) mục")}}.font(.caption2).foregroundColor(s.modified.map{Date().timeIntervalSince($0)>600} == true ? amber:.secondary)}
            if let e=store.problems[a]{Label(a.uppercased()+": "+e,systemImage:"exclamationmark.triangle").font(.caption).foregroundColor(amber)}
        }
        if store.busy{ProgressView("Đang đồng bộ…").font(.caption)}
    }}
}
struct RefreshButton:View{@EnvironmentObject var store:Store;var body:some View{Button{Task{await store.refresh()}}label:{Image(systemName:"arrow.clockwise")}.disabled(store.busy).accessibilityLabel("Đồng bộ")}}
struct CoordinateCopyButton: View {
    let point: Point
    let color: Color
    let role: String
    var showsTitle = false
    @State private var copied = false
    @State private var feedbackID = UUID()

    var body: some View {
        Button {
            guard point.valid else { return }
            UIPasteboard.general.string = "\(point.lat),\(point.lon)"
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let id = UUID()
            feedbackID = id
            withAnimation(.easeInOut(duration: 0.15)) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard feedbackID == id else { return }
                withAnimation(.easeInOut(duration: 0.15)) { copied = false }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 16, weight: .semibold))
                if showsTitle {
                    Text(copied ? "Đã copy" : "Copy")
                        .font(.caption.weight(.semibold))
                }
            }
            .foregroundColor(copied ? moneyGreen : color)
            .padding(.horizontal, showsTitle ? 10 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .background((copied ? moneyGreen : color).opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!point.valid)
        .opacity(point.valid ? 1 : 0.4)
        .accessibilityLabel(copied ? "Đã sao chép tọa độ \(role)" : "Sao chép tọa độ \(role)")
        .onChange(of: point) { _ in
            feedbackID = UUID()
            copied = false
        }
    }
}

struct OrderCard: View {
    let order: Order
    let onRoute: () -> Void
    let onImage: (String) -> Void
    @State private var phone = ""
    @Environment(\.openURL) private var openURL
    var phones: [String] {
        var seen = Set<String>()
        return (order.pickup.phones + order.drop.phones).filter { seen.insert($0).inserted }
    }
    var chosen: String { phones.contains(phone) ? phone : order.drop.phones.first ?? phones.first ?? "" }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            VStack(alignment: .leading, spacing: 12) {
                place(order.pickup, pick: true)
                place(order.drop, pick: false)
            }
            distanceLabel
            if !order.note.isEmpty { Text(order.note).font(.subheadline).foregroundColor(.secondary).textSelection(.enabled) }
            Divider()
            if !phones.isEmpty { phoneMenu }
            actions
        }.panel()
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(!order.externalCode.isEmpty && order.externalCode == order.code ? "Mã vận đơn: " + order.code : order.code).font(.subheadline.weight(.semibold)).textSelection(.enabled)
                Spacer()
                Text(order.account.uppercased()).font(.caption.weight(.semibold)).foregroundColor(.secondary)
            }
            if !order.externalCode.isEmpty && order.externalCode != order.code {
                Text("Mã vận đơn: " + order.externalCode).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
            }
            HStack(alignment: .center) {
                Text(money(order.fee)).font(.title.bold()).foregroundColor(moneyGreen).lineLimit(1).minimumScaleFactor(0.6)
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("COD").font(.caption).foregroundColor(.secondary)
                    Text(money(order.cod)).font(.headline).foregroundColor(amber).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
    }
    private var distanceLabel: some View {
        let distance = order.distance ?? order.pickup.point.km(to: order.drop.point) * 1.3
        return HStack(spacing: 6) {
            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
            Text("Khoảng cách").foregroundColor(.secondary)
            Text(km(distance)).fontWeight(.semibold)
            if order.distance == nil { Text("ước tính").foregroundColor(.secondary) }
        }.font(.subheadline)
    }
    private var phoneMenu: some View {
        Menu {
            ForEach(phones, id: \.self) { p in
                Button { phone = p } label: {
                    if chosen == p { Label(phoneLabel(p), systemImage: "checkmark") }
                    else { Text(phoneLabel(p)) }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "phone").foregroundColor(mint).font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(phoneRole(chosen)).font(.caption).foregroundColor(.secondary)
                    Text(chosen).font(.headline).foregroundColor(.primary).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                Image(systemName: "chevron.down").foregroundColor(.secondary)
            }.padding(10).frame(maxWidth: .infinity, minHeight: 58)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        }.accessibilityLabel("Chọn số điện thoại")
    }
    private var actions: some View {
        VStack(spacing: 8) {
            if !phones.isEmpty {
                HStack(spacing: 8) {
                    Button(action: call) { Label("Gọi điện", systemImage: "phone.fill") }.buttonStyle(LargeActionStyle(color: mint))
                    Button { UIPasteboard.general.string = chosen } label: { Label("Sao chép", systemImage: "doc.on.doc") }.buttonStyle(LargeActionStyle())
                }
            }
            HStack(spacing: 8) {
                Button(action: onRoute) { Label("Xem tuyến", systemImage: "map") }.buttonStyle(LargeActionStyle())
                Button { onImage(chosen) } label: { Label("Xem ảnh", systemImage: "photo") }.buttonStyle(LargeActionStyle(color: accent))
            }
            Button { UIPasteboard.general.string = order.externalCode.isEmpty ? order.code : order.externalCode } label: {
                Label("Sao chép mã đơn", systemImage: "doc.on.doc")
            }.buttonStyle(LargeActionStyle())
        }
    }
    private func call() {
        let digits = chosen.filter { $0.isNumber || $0 == "+" }
        if !digits.isEmpty, let url = URL(string: "tel:" + digits) { openURL(url) }
    }
    private func phoneRole(_ p: String) -> String {
        let a = order.pickup.phones.contains(p), b = order.drop.phones.contains(p)
        return a && b ? "Liên hệ" : a ? "Cửa hàng" : "Khách hàng"
    }
    private func phoneLabel(_ p: String) -> String { phoneRole(p) + " · " + p }
    private func place(_ p: Place, pick: Bool) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(pick ? "1" : "2").font(.subheadline.bold()).foregroundColor(.white)
                .frame(width: 30, height: 30).background(pick ? accent : mint, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(p.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(p.address).font(.subheadline).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            CoordinateCopyButton(point: p.point, color: pick ? accent : mint,
                                 role: pick ? "điểm lấy" : "điểm giao")
        }
    }
}
struct OrdersView:View{
    @EnvironmentObject var store:Store;let onRoute:(Order?)->Void;let onImage:(String)->Void;@State private var search=""
    var shown:[Order]{if search.isEmpty{return store.orders};return store.orders.filter{[$0.code,$0.externalCode,$0.pickup.name,$0.drop.address,$0.pickup.address].joined(separator:" ").localizedCaseInsensitiveContains(search)}}
    var body:some View{ScrollView{LazyVStack(spacing:12){AccountBar();VStack(alignment:.leading,spacing:8){HStack{VStack(alignment:.leading){Text("Tổng tiền công").font(.caption).foregroundColor(.secondary);Text(money(store.orders.reduce(0){$0+$1.fee})).font(.title2.bold()).foregroundColor(moneyGreen).lineLimit(1).minimumScaleFactor(0.6)};Spacer();VStack(alignment:.trailing){Text("Tổng COD").font(.caption).foregroundColor(.secondary);Text(money(store.orders.reduce(0){$0+$1.cod})).font(.title2.bold()).foregroundColor(amber).lineLimit(1).minimumScaleFactor(0.6)}};Divider();Text("\(store.orders.count) đơn · \(RouteSolver.nodes(store.orders,strict:store.strict).count) điểm dừng").font(.subheadline)}.panel();Button{onRoute(nil)}label:{Label("Xem lộ trình tối ưu",systemImage:"point.topleft.down.curvedto.point.bottomright.up")}.buttonStyle(LargeActionStyle(color:accent))
        TextField("Tìm mã đơn, địa chỉ…",text:$search).textFieldStyle(.roundedBorder)
        if shown.isEmpty{Text(store.busy ? "Đang tải…":"Không có đơn phù hợp").foregroundColor(.secondary).padding(24)}
        ForEach(shown,id:\.key){o in OrderCard(order:o,onRoute:{onRoute(o)},onImage:onImage)}
    }.padding()}.modifier(Background()).navigationTitle("Đơn hàng").toolbar{ToolbarItem(placement:.navigationBarTrailing){RefreshButton()}}.refreshable{await store.refresh()}}
}
struct RouteScreen:View{
    @EnvironmentObject var store:Store;let onImage:(String)->Void;@State private var full=false;@State private var fit=0;@State private var selected:Int?;@State private var selectedLeg:Leg?;@State private var showSegments=false
    var body:some View{ScrollView{VStack(spacing:12){AccountBar();if let o=store.selectedOrder{HStack{VStack(alignment:.leading){Text("Lộ trình riêng").font(.headline);Text(o.code).font(.caption)};Spacer();Button("Tất cả đơn"){store.show(nil)}}.panel()}
        map(height:310)
        HStack{Label("Lấy",systemImage:"circle.fill").foregroundColor(accent);Label("Giao",systemImage:"circle.fill").foregroundColor(mint);Label("Gộp",systemImage:"circle.fill").foregroundColor(amber);Spacer();Button{fit+=1}label:{Image(systemName:"scope")};Button{full=true}label:{Image(systemName:"arrow.up.left.and.arrow.down.right")}}.font(.caption).padding(.horizontal,4)
        Text("Đường nét đứt biểu thị thứ tự điểm, không phải tuyến đường bộ.").font(.caption2).foregroundColor(.secondary)
        if let r=store.route{HStack{metric(km(r.km),"Quãng đường");metric(duration(r.drive),"Di chuyển");metric(duration(r.total),"Tổng thời gian")};HStack{Label(r.algorithm,systemImage:"cpu").font(.subheadline).foregroundColor(mint);Spacer();Text("\(r.legs.count) điểm").font(.caption)}.panel()}
        VStack(alignment:.leading,spacing:10){Picker("Chế độ",selection:$store.strict){Text("Lấy trước – giao sau").tag(true);Text("Tự do").tag(false)}.pickerStyle(.segmented);Toggle("Xuất phát từ GPS",isOn:$store.useGPS);if store.useGPS{HStack{Text(store.location.message).font(.caption).foregroundColor(.secondary);Spacer();Button("Cập nhật GPS"){store.location.request()}.font(.caption)}};if !store.strict && !store.useGPS{Toggle("Đảo chiều",isOn:$store.reverse)};Text("Khoảng cách và thời gian ước tính theo mô hình PHP gốc.").font(.caption2).foregroundColor(.secondary)}.panel()
        if store.calculating{HStack{ProgressView();Text("Đang tối ưu…");Spacer();Button("Hủy"){store.cancel()}}.panel()}else{Button{store.recalculate(force:true)}label:{Label("Tối ưu lộ trình",systemImage:"point.topleft.down.curvedto.point.bottomright.up")}.buttonStyle(LargeActionStyle(color:accent))}
        if !store.routeError.isEmpty{Text(store.routeError).foregroundColor(amber).font(.caption)}
        if let r = store.route {
            HStack {
                Text("Thứ tự di chuyển (\(r.legs.count))").font(.headline)
                Spacer()
                Button { UIPasteboard.general.string = routeText(r) } label: {
                    Image(systemName: "doc.on.doc").frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Sao chép lộ trình")
                Button { showSegments = true } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                        .frame(width: 44, height: 44)
                        .foregroundColor(mint)
                        .background(mint.opacity(0.12), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Google Maps toàn tuyến")
            }
            if r.legs.isEmpty {
                Text("Không còn điểm cần di chuyển").foregroundColor(.secondary).padding()
            } else {
                LazyVStack(spacing: 9) {
                    ForEach(r.legs) { leg in legRow(leg) }
                }
                Button { showSegments = true } label: {
                    Label("Dẫn đường Google Maps", systemImage: "location.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(mint, in: Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain)
            }
        }
    }.padding()}.modifier(Background()).navigationTitle("Lộ trình").toolbar{ToolbarItem(placement:.navigationBarTrailing){RefreshButton()}}.fullScreenCover(isPresented:$full){VStack{HStack{Text("Lộ trình").font(.headline);Spacer();Button("Đóng"){full=false}}.padding();RouteMap(route:store.route,showGPS:store.useGPS,fitToken:fit,selected:selected,onSelect:{i in selected=i});Text("Sơ đồ thứ tự điểm · không phải đường bộ").font(.caption).padding()}.background(.background)}.sheet(item:$selectedLeg){l in NavigationView{StopDetail(leg:l,onImage:onImage)}.navigationViewStyle(.stack)}.sheet(isPresented:$showSegments){NavigationView{NavigationSheet(route:store.route)}.navigationViewStyle(.stack)}}
    func map(height:CGFloat)->some View{RouteMap(route:store.route,showGPS:store.useGPS,fitToken:fit,selected:selected,onSelect:{i in selected=i;if let l=store.route?.legs.first(where:{$0.id==i}){selectedLeg=l}}).frame(height:height).clipShape(RoundedRectangle(cornerRadius:16))}
    func metric(_ value:String,_ label:String)->some View{VStack(spacing:5){Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.65);Text(label).font(.caption2).foregroundColor(.secondary)}.frame(maxWidth:.infinity).panel()}
    func legRow(_ l: Leg) -> some View {
        let stopColor = l.stop.items.allSatisfy(\.pickup) ? accent : l.stop.items.allSatisfy { !$0.pickup } ? mint : amber
        return HStack(alignment: .top, spacing: 11) {
            Button {
                selected = l.id
                selectedLeg = l
            } label: {
                HStack(alignment: .top, spacing: 9) {
                    Text("\(l.id + 1)")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundColor(.white)
                        .frame(width: 30, height: 30)
                        .background(stopColor, in: Circle())
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(l.stop.items.enumerated()), id: \.offset) { index, it in
                            if index > 0 { Divider() }
                            VStack(alignment: .leading, spacing: 4) {
                                Text((it.pickup ? "Lấy" : "Giao") + " · " + it.order.account.uppercased())
                                    .font(.caption.weight(.semibold)).foregroundColor(it.pickup ? accent : mint)
                                Text(it.place.name).font(.subheadline.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(it.place.address).font(.caption).foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Mã vận đơn: " + (it.order.externalCode.isEmpty ? "Chưa có" : it.order.externalCode))
                                    .font(.caption2).foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityHint("Mở chi tiết điểm dừng")
                .layoutPriority(1)
            VStack(spacing: 8) {
                VStack(spacing: 3) {
                    Text(km(l.km)).font(.caption.weight(.semibold)).monospacedDigit()
                    Text("+\(duration(l.arrival))").font(.caption2).foregroundColor(.secondary).monospacedDigit()
                }.fixedSize(horizontal: true, vertical: false)
                Button {
                    NavigationLinks.google([l.stop.point], fromGPS: true)
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(mint)
                        .frame(width: 48, height: 48)
                        .background(mint.opacity(0.14), in: Circle())
                        .contentShape(Circle())
                }.buttonStyle(.plain).accessibilityLabel("Mở Google Maps xe máy")
            }.frame(minWidth: 52)
        }.panel()
    }
}
func routeText(_ r: RouteResult) -> String {
    var lines: [String] = []
    for leg in r.legs {
        var stops: [String] = []
        for item in leg.stop.items {
            let action = item.pickup ? "Lấy" : "Giao"
            let address = item.place.address
            let account = item.order.account.uppercased()
            stops.append("\(action) · \(address) (\(account))")
        }
        let description = stops.joined(separator: " / ")
        let distance = km(leg.km)
        lines.append("\(leg.id + 1). \(description) · \(distance)")
    }
    return lines.joined(separator: "\n")
}
struct StopDetail: View {
    let leg: Leg
    let onImage: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(Array(leg.stop.items.enumerated()), id: \.offset) { _, item in
                    let place = item.place
                    let color = item.pickup ? accent : mint
                    let role = item.pickup ? "Điểm lấy" : "Điểm giao"
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: item.pickup ? "shippingbox.fill" : "mappin")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .frame(width: 30, height: 30)
                                .background(color, in: Circle())
                            VStack(alignment: .leading, spacing: 4) {
                                Text(role + " · " + item.order.account.uppercased())
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(color)
                                Text(place.name).font(.headline)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(place.address).font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                Text("Mã vận đơn: " + (item.order.externalCode.isEmpty ? "Chưa có" : item.order.externalCode))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Tọa độ").font(.caption).foregroundColor(.secondary)
                                Text(place.point.valid ? "\(place.point.lat), \(place.point.lon)" : "Chưa có tọa độ")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            CoordinateCopyButton(point: place.point, color: color, role: role.lowercased(), showsTitle: true)
                        }
                        .padding(.leading, 39)
                        if !place.phones.isEmpty {
                            Divider()
                            ForEach(place.phones, id: \.self) { phone in
                                HStack(spacing: 8) {
                                    Text(phone).font(.subheadline.weight(.medium))
                                        .textSelection(.enabled)
                                    Spacer(minLength: 4)
                                    Button {
                                        let digits = phone.filter { $0.isNumber || $0 == "+" }
                                        if !digits.isEmpty, let url = URL(string: "tel:" + digits) { openURL(url) }
                                    } label: {
                                        Image(systemName: "phone.fill")
                                            .foregroundColor(mint)
                                            .frame(width: 44, height: 44)
                                            .background(mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Gọi điện")
                                    Button {
                                        dismiss()
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onImage(phone) }
                                    } label: {
                                        Image(systemName: "photo")
                                            .foregroundColor(accent)
                                            .frame(width: 44, height: 44)
                                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Xem ảnh")
                                }
                            }
                        }
                    }
                    .panel()
                }
                Button {
                    NavigationLinks.google([leg.stop.point], fromGPS: true)
                } label: {
                    Label("Google Maps · Xe máy", systemImage: "location.fill")
                }
                .buttonStyle(LargeActionStyle(color: mint))
            }
            .padding()
        }
        .modifier(Background())
        .navigationTitle("Điểm \(leg.id + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
    }
}
struct NavigationSheet: View {
    let route: RouteResult?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            if let r = route, !r.legs.isEmpty {
                Section("Google Maps · Xe máy") {
                    ForEach(r.legs) { leg in
                        Button {
                            NavigationLinks.google([leg.stop.point], fromGPS: true)
                        } label: {
                            HStack {
                                Text("\(leg.id + 1). " + (leg.stop.items.first?.place.name ?? "Điểm dừng"))
                                Spacer()
                                Image(systemName: "location.fill")
                            }.frame(minHeight: 48)
                        }
                    }
                }
                Section("Theo chặng") {
                    let chunks = segments(r.legs.map { $0.stop.point })
                    ForEach(chunks.indices, id: \.self) { i in
                        Button {
                            NavigationLinks.google(chunks[i], fromGPS: i == 0)
                        } label: {
                            Label("Chặng \(i + 1) · \(chunks[i].count) điểm", systemImage: "map")
                                .frame(minHeight: 48)
                        }
                    }
                    Text("Google Maps nhận yêu cầu xe máy; tùy khu vực và phiên bản, ứng dụng có thể yêu cầu chọn lại.").font(.caption).foregroundColor(.secondary)
                }
            }
        }.navigationTitle("Dẫn đường").toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
        }
    }
    func segments(_ p: [Point]) -> [[Point]] {
        guard p.count > 1 else { return p.isEmpty ? [] : [p] }
        var out: [[Point]] = []
        var i = 0
        while i < p.count - 1 {
            let end = min(p.count, i + 4)
            out.append(Array(p[i..<end]))
            i = end - 1
        }
        return out
    }
}
