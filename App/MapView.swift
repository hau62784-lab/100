import SwiftUI
import MapKit

extension Point {var coordinate:CLLocationCoordinate2D{.init(latitude:lat,longitude:lon)}}
final class StopPin:NSObject,MKAnnotation {
    let coordinate:CLLocationCoordinate2D;let title:String?;let subtitle:String?;let index:Int;let kind:Int
    init(_ leg:Leg){coordinate=leg.stop.point.coordinate;index=leg.id;let items=leg.stop.items;title=items.map{$0.place.name}.joined(separator:" · ");subtitle=items.map{$0.place.address}.joined(separator:" · ");kind=items.allSatisfy(\.pickup) ? 0:items.allSatisfy{!$0.pickup} ? 1:2;super.init()}
}
struct RouteMap:UIViewRepresentable {
    let route:RouteResult?;let showGPS:Bool;let fitToken:Int;let selected:Int?;let onSelect:(Int)->Void
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIView(context:Context)->MKMapView{let m=MKMapView();m.delegate=context.coordinator;m.showsCompass=true;m.showsScale=true;m.pointOfInterestFilter = .excludingAll;m.isRotateEnabled=false;m.mapType = .standard;return m}
    func updateUIView(_ m:MKMapView,context:Context){let c=context.coordinator;c.parent=self;m.showsUserLocation=showGPS
        let legs=route?.legs ?? [];let signature=legs.map{$0.stop.point};let start=route?.start
        if c.points != signature || c.start != start || c.labels != legs.map({$0.stop}) {c.points=signature;c.start=start;c.labels=legs.map{$0.stop};m.removeAnnotations(m.annotations.filter{!($0 is MKUserLocation)});m.removeOverlays(m.overlays);m.addAnnotations(legs.map(StopPin.init));var coords=signature.map(\.coordinate);if let start=start{coords.insert(start.coordinate,at:0)};if coords.count>1{m.addOverlay(MKPolyline(coordinates:coords,count:coords.count))};c.fit(m)}
        if c.token != fitToken {c.token=fitToken;c.fit(m)}
        if c.selection != selected {c.selection=selected;if let selected=selected,let pin=m.annotations.compactMap({$0 as? StopPin}).first(where:{$0.index==selected}){m.selectAnnotation(pin,animated:true);m.setCenter(pin.coordinate,animated:true)}}
    }
    final class Coordinator:NSObject,MKMapViewDelegate {
        var parent:RouteMap;var points:[Point]=[];var labels:[Stop]=[];var start:Point?;var token = -1;var selection:Int?
        init(_ p:RouteMap){parent=p}
        func fit(_ m:MKMapView){var coords=points.map(\.coordinate);if let start=start{coords.append(start.coordinate)};guard let first=coords.first else{return};if coords.count==1 || coords.allSatisfy({$0.latitude==first.latitude && $0.longitude==first.longitude}){m.setRegion(MKCoordinateRegion(center:first,latitudinalMeters:1200,longitudinalMeters:1200),animated:true);return};let rect=coords.reduce(MKMapRect.null){r,p in let q=MKMapPoint(p);return r.union(MKMapRect(x:q.x,y:q.y,width:1,height:1))};m.setVisibleMapRect(rect,edgePadding:UIEdgeInsets(top:65,left:40,bottom:50,right:40),animated:true)}
        func mapView(_ mapView:MKMapView,viewFor annotation:MKAnnotation)->MKAnnotationView?{guard let pin=annotation as? StopPin else{return nil};let reuse="stop";let v=(mapView.dequeueReusableAnnotationView(withIdentifier:reuse) as? MKMarkerAnnotationView) ?? MKMarkerAnnotationView(annotation:pin,reuseIdentifier:reuse);v.annotation=pin;v.canShowCallout=true;v.markerTintColor=pin.kind==0 ? pickupPinColor:pin.kind==1 ? deliveryPinColor:.systemOrange;v.glyphTintColor = .white;v.glyphText="\(pin.index+1)";v.displayPriority = .required;return v}
        func mapView(_ mapView:MKMapView,rendererFor overlay:MKOverlay)->MKOverlayRenderer{if let line=overlay as? MKPolyline{let r=MKPolylineRenderer(polyline:line);r.strokeColor = .systemGray;r.lineWidth=3;r.lineDashPattern=[6,5];return r};return MKOverlayRenderer(overlay:overlay)}
        func mapView(_ mapView:MKMapView,didSelect view:MKAnnotationView){if let p=view.annotation as? StopPin{DispatchQueue.main.async{self.parent.onSelect(p.index)}}}
    }
}
enum NavigationLinks {
    static func google(_ points: [Point], fromGPS: Bool) {
        guard let last = points.last else { return }
        let current = fromGPS || points.count == 1
        var c = URLComponents(string: "https://www.google.com/maps/dir/")!
        func coordinate(_ p: Point) -> String { "\(p.lat),\(p.lon)" }
        var query = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: coordinate(last)),
            URLQueryItem(name: "travelmode", value: "two-wheeler"),
            URLQueryItem(name: "dir_action", value: "navigate")
        ]
        if !current, let first = points.first {
            query.append(URLQueryItem(name: "origin", value: coordinate(first)))
        }
        let middle = current ? Array(points.dropLast()) : Array(points.dropFirst().dropLast())
        if !middle.isEmpty {
            query.append(URLQueryItem(name: "waypoints", value: middle.map(coordinate).joined(separator: "|")))
        }
        c.queryItems = query
        if let url = c.url { UIApplication.shared.open(url) }
    }
}
