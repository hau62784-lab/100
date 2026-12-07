import SwiftUI
import CoreLocation
import Foundation

@MainActor final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var point: Point?
    @Published var message = "Chưa có GPS"
    private let manager=CLLocationManager()
    override init(){super.init();manager.delegate=self;manager.desiredAccuracy=kCLLocationAccuracyBest}
    func request(){if manager.authorizationStatus == .notDetermined {manager.requestWhenInUseAuthorization()} else if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {manager.requestLocation()} else {message="Chưa cấp quyền vị trí"}}
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let status = self.manager.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0,
              abs(l.timestamp.timeIntervalSinceNow) < 60 else { return }
        let p = Point(lat: l.coordinate.latitude, lon: l.coordinate.longitude)
        guard p.valid else { return }
        Task { @MainActor [weak self] in
            self?.point = p
            self?.message = "Đã xác định GPS"
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.message = "Không lấy được GPS"
        }
    }
}
struct Snapshot: Codable, Sendable {let orders:[Order];let downloaded:Date;let modified:Date?;let skipped:Int;let manual:Bool}
struct RouteInput: Equatable {let orders:[Order];let strict:Bool;let start:Point?;let reverse:Bool}
@MainActor final class Store: ObservableObject {
    @Published var account="both" {didSet{UserDefaults.standard.set(account,forKey:"account");if oldValue != account {selectedOrder=nil;recalculate(); if started {Task{await refresh()}}}}}
    @Published var snapshots:[String:Snapshot]=[:]
    @Published var problems:[String:String]=[:]
    @Published var busy=false
    @Published var calculating=false
    @Published var route:RouteResult?
    @Published var routeError=""
    @Published var selectedOrder:Order?
    @Published var strict=true {didSet{UserDefaults.standard.set(strict,forKey:"strict");reverse=false;recalculate()}}
    @Published var useGPS=false {didSet{UserDefaults.standard.set(useGPS,forKey:"gps");if useGPS {location.request()};recalculate()}}
    @Published var reverse=false {didSet{if oldValue != reverse {recalculate()}}}
    @Published var autoSync=false {didSet{UserDefaults.standard.set(autoSync,forKey:"autoSync")}}
    @Published var keepAwake=true {didSet{UserDefaults.standard.set(keepAwake,forKey:"awake");UIApplication.shared.isIdleTimerDisabled=keepAwake}}
    @Published var appearance="system" {didSet{UserDefaults.standard.set(appearance,forKey:"appearance")}}
    @Published var url1="https://phau.io.vn/autopick-data/orders-tk1-latest.json" {didSet{UserDefaults.standard.set(url1,forKey:"url1")}}
    @Published var url2="https://phau.io.vn/autopick-data/orders-tk2-latest.json" {didSet{UserDefaults.standard.set(url2,forKey:"url2")}}
    let location=LocationProvider()
    private var started=false
    private var pendingRefresh=false
    private var worker:Task<RouteResult,Error>?
    private var watcher:Task<Void,Never>?
    private var input:RouteInput?
    private var generation=0
    private let session:URLSession = {let c=URLSessionConfiguration.ephemeral;c.timeoutIntervalForRequest=20;c.timeoutIntervalForResource=35;c.urlCache=nil;c.requestCachePolicy = .reloadIgnoringLocalCacheData;return URLSession(configuration:c)}()
    init(){let u=UserDefaults.standard;account=u.string(forKey:"account") ?? "both";if !["tk1","tk2","both"].contains(account){account="both"};strict=u.object(forKey:"strict") as? Bool ?? true;useGPS=u.bool(forKey:"gps");autoSync=u.bool(forKey:"autoSync");keepAwake=u.object(forKey:"awake") as? Bool ?? true;appearance=u.string(forKey:"appearance") ?? "system";url1=u.string(forKey:"url1") ?? url1;url2=u.string(forKey:"url2") ?? url2;for a in ["tk1","tk2"]{if let d=try? Data(contentsOf:cacheURL(a)),let s=try? JSONDecoder().decode(Snapshot.self,from:d){if !s.manual{snapshots[a]=s}else{try? FileManager.default.removeItem(at:cacheURL(a))}}}}
    var accounts:[String]{account=="both" ? ["tk1","tk2"]:[account]}
    var orders:[Order]{let a=snapshots["tk1"]?.orders ?? [],b=snapshots["tk2"]?.orders ?? [];return account=="both" ? OrderParser.combined(a,b): account=="tk1" ? a:b}
    var routeOrders:[Order]{selectedOrder.map{[$0]} ?? orders}
    private func cacheURL(_ a:String)->URL{let folder=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Snapshots",isDirectory:true);try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication]);return folder.appendingPathComponent(a+".json")}
    private func persist(_ s:Snapshot,_ a:String){do{let url=cacheURL(a);try JSONEncoder().encode(s).write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);var values=URLResourceValues();values.isExcludedFromBackup=true;var mutable=url;try mutable.setResourceValues(values)}catch{problems[a]="Không lưu được bản sao cục bộ"}}
    func start() async {guard !started else{return};started=true;UIApplication.shared.isIdleTimerDisabled=keepAwake;if useGPS{location.request()};recalculate();await refresh()}
    func refresh() async {
        guard !busy else{pendingRefresh=true;return};busy=true;defer{busy=false;if pendingRefresh{pendingRefresh=false;Task{await refresh()}}}
        let wanted=accounts, urls=["tk1":url1,"tk2":url2]
        for a in wanted {
            if snapshots[a]?.manual==true {continue}
            do {guard let raw=urls[a],let url=URL(string:raw),url.scheme?.lowercased()=="https",url.host != nil else{throw DataError.badURL}
                let (data,response)=try await session.data(from:url);guard let http=response as? HTTPURLResponse else{throw DataError.invalid};guard (200...299).contains(http.statusCode) else{throw DataError.http(http.statusCode)}
                let parsed=try await Task.detached(priority:.utility){try OrderParser.parse(data,account:a)}.value
                let df=DateFormatter();df.locale=Locale(identifier:"en_US_POSIX");df.timeZone=TimeZone(secondsFromGMT:0);df.dateFormat="EEE, dd MMM yyyy HH:mm:ss zzz"
                let stamp=http.value(forHTTPHeaderField:"Last-Modified").flatMap{df.date(from:$0)}
                let snap=Snapshot(orders:parsed.orders,downloaded:Date(),modified:stamp,skipped:parsed.skipped,manual:false)
                if snapshots[a]?.manual != true { snapshots[a]=snap;problems[a]=nil;persist(snap,a) }
            }catch{problems[a]=error.localizedDescription}
        }
        if let s=selectedOrder {selectedOrder=orders.first(where:{$0.key==s.key})};recalculate()
    }
    func restoreHost(_ a:String){snapshots[a]=nil;try? FileManager.default.removeItem(at:cacheURL(a));problems[a]=nil;recalculate();Task{await refresh()}}
    func recalculate(force:Bool=false){let new=RouteInput(orders:routeOrders,strict:strict,start:useGPS ? location.point:nil,reverse:reverse);if !force && input==new{return};input=new;generation+=1;let token=generation;worker?.cancel();watcher?.cancel();route=nil;routeError="";calculating=true
        let task=Task.detached(priority:.userInitiated){try RouteSolver.solve(new.orders,strict:new.strict,start:new.start,reverse:new.reverse)};worker=task
        watcher=Task{do{let r=try await task.value;guard token==generation else{return};route=r;calculating=false}catch{guard token==generation else{return};calculating=false;routeError=error is CancellationError ? "Đã hủy tính toán":error.localizedDescription;input=nil}}
    }
    func cancel(){generation+=1;worker?.cancel();watcher?.cancel();calculating=false;input=nil;routeError="Đã hủy tính toán"}
    func show(_ o:Order?){selectedOrder=o;recalculate()}
}
