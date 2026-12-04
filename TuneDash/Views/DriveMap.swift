import MapKit
import SwiftUI

/// The recorded route on an Apple map, with flags at the start and the end and a marker
/// at the playback position that points the way the car was heading.
///
/// A UIKit map, so the route is added once and only the marker moves while the slider is
/// dragged, however long the drive.
struct DriveMap: UIViewRepresentable {
    /// One line per track segment.
    let routes: [[CLLocationCoordinate2D]]
    let position: CLLocationCoordinate2D
    /// Degrees from true north; nil hides the arrow.
    let course: Double?
    /// Keeps the marker in the middle. Moving the map by hand turns it off.
    @Binding var following: Bool
    /// Each change zooms out to the whole route.
    let showAllRequest: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let coordinator = context.coordinator
        let map = FittingMapView()
        map.delegate = coordinator
        map.pointOfInterestFilter = .excludingAll
        map.showsCompass = true
        map.showsScale = true
        map.isPitchEnabled = false
        map.register(PositionMarkerView.self, forAnnotationViewWithReuseIdentifier: PositionMarkerView.reuseID)
        map.register(EndpointView.self, forAnnotationViewWithReuseIdentifier: EndpointView.reuseID)

        let lines = routes.filter { $0.count > 1 }
        map.addOverlays(lines.map { RouteLine(coordinates: $0, casing: true) }, level: .aboveRoads)
        map.addOverlays(lines.map { RouteLine(coordinates: $0, casing: false) }, level: .aboveRoads)
        if let first = routes.first?.first, let last = routes.last?.last {
            map.addAnnotations([Endpoint(coordinate: first, isStart: true), Endpoint(coordinate: last, isStart: false)])
        }
        coordinator.marker.coordinate = position
        map.addAnnotation(coordinator.marker)
        map.onFirstLayout = { [weak coordinator] map in coordinator?.showAll(map, animated: false) }
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if coordinator.marker.coordinate.latitude != position.latitude || coordinator.marker.coordinate.longitude != position.longitude {
            coordinator.marker.coordinate = position
        }
        coordinator.updateArrow(map)
        if showAllRequest != coordinator.showAllRequest {
            coordinator.showAllRequest = showAllRequest
            coordinator.showAll(map, animated: true)
        } else if following {
            coordinator.follow(map)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: DriveMap
        let marker = MKPointAnnotation()
        var showAllRequest: Int
        /// The camera is moving because of `follow`, not the user.
        private var isFollowing = false

        init(_ parent: DriveMap) {
            self.parent = parent
            showAllRequest = parent.showAllRequest
        }

        func showAll(_ map: MKMapView, animated: Bool) {
            let rect = map.overlays.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
            guard !rect.isNull else {
                map.setRegion(MKCoordinateRegion(center: parent.position, latitudinalMeters: 500, longitudinalMeters: 500), animated: animated)
                return
            }
            // A drive that never moved still gets a street-level view.
            let minimum = MKMapPointsPerMeterAtLatitude(parent.position.latitude) * 300
            let padded = rect.insetBy(dx: min(0, (rect.width - minimum) / 2), dy: min(0, (rect.height - minimum) / 2))
            map.setVisibleMapRect(padded, edgePadding: UIEdgeInsets(top: 48, left: 32, bottom: 32, right: 32), animated: animated)
        }

        func follow(_ map: MKMapView) {
            isFollowing = true
            map.setCenter(parent.position, animated: false)
            isFollowing = false
        }

        func updateArrow(_ map: MKMapView) {
            guard let view = map.view(for: marker) as? PositionMarkerView else { return }
            view.direction = parent.course.map { $0 - map.camera.heading }
        }

        func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            let renderer = MKPolylineRenderer(overlay: overlay)
            let casing = (overlay as? RouteLine)?.casing ?? false
            renderer.strokeColor = casing ? UIColor.black.withAlphaComponent(0.55) : UIColor(Vintage.amber)
            renderer.lineWidth = casing ? 7 : 4
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation === marker {
                let view = map.dequeueReusableAnnotationView(withIdentifier: PositionMarkerView.reuseID, for: annotation)
                (view as? PositionMarkerView)?.direction = parent.course.map { $0 - map.camera.heading }
                return view
            }
            if annotation is Endpoint {
                return map.dequeueReusableAnnotationView(withIdentifier: EndpointView.reuseID, for: annotation)
            }
            return nil
        }

        func mapView(_ map: MKMapView, regionWillChangeAnimated animated: Bool) {
            guard !isFollowing, parent.following, Self.isDragged(map) else { return }
            // Hand the map back to the user, after this update rather than during it.
            Task { @MainActor in self.parent.following = false }
        }

        func mapViewDidChangeVisibleRegion(_ map: MKMapView) {
            updateArrow(map)
        }

        /// True while one of the map's own gestures (pan, pinch, rotate) is under way.
        private static func isDragged(_ map: MKMapView) -> Bool {
            let recognizers = (map.gestureRecognizers ?? []) + map.subviews.flatMap { $0.gestureRecognizers ?? [] }
            return recognizers.contains { $0.state == .began || $0.state == .changed }
        }
    }
}

/// Calls `onFirstLayout` once the map has a size, so the route can be fitted to it.
private final class FittingMapView: MKMapView {
    var onFirstLayout: ((MKMapView) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, let action = onFirstLayout else { return }
        onFirstLayout = nil
        action(self)
    }
}

nonisolated private final class RouteLine: MKPolyline {
    /// The dark outline drawn under the line, so it stands out on any map.
    private(set) var casing = false

    convenience init(coordinates: [CLLocationCoordinate2D], casing: Bool) {
        self.init(coordinates: coordinates, count: coordinates.count)
        self.casing = casing
    }
}

private final class Endpoint: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let isStart: Bool
    var title: String? { isStart ? "Start" : "End" }

    init(coordinate: CLLocationCoordinate2D, isStart: Bool) {
        self.coordinate = coordinate
        self.isStart = isStart
    }
}

/// A small flag on a disc: green at the start, chequered at the end.
private final class EndpointView: MKAnnotationView {
    static let reuseID = "endpoint"
    private let symbol = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        layer.cornerRadius = 12
        layer.borderWidth = 2
        layer.borderColor = UIColor(Vintage.ivory).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: 1)
        symbol.frame = bounds.insetBy(dx: 5, dy: 5)
        symbol.contentMode = .scaleAspectFit
        symbol.tintColor = .white
        addSubview(symbol)
        canShowCallout = false
        displayPriority = .required
        collisionMode = .circle
        update()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var annotation: MKAnnotation? {
        didSet { update() }
    }

    private func update() {
        let isStart = (annotation as? Endpoint)?.isStart ?? true
        backgroundColor = isStart ? UIColor(red: 0.13, green: 0.55, blue: 0.27, alpha: 1) : UIColor(white: 0.1, alpha: 1)
        symbol.image = UIImage(systemName: isStart ? "flag.fill" : "flag.checkered")
        accessibilityLabel = isStart ? "Start" : "End"
        zPriority = .defaultUnselected
    }
}

/// The playback position: a ruby disc with a cream rim and an arrow pointing the way the
/// car was heading, relative to the map's own rotation.
private final class PositionMarkerView: MKAnnotationView {
    static let reuseID = "position"
    private let arrow = UIImageView(image: UIImage(systemName: "location.north.fill"))

    /// Degrees clockwise from the top of the screen; nil hides the arrow.
    var direction: Double? {
        didSet {
            arrow.isHidden = direction == nil
            arrow.transform = CGAffineTransform(rotationAngle: CGFloat((direction ?? 0) * .pi / 180))
        }
    }

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 30, height: 30)
        backgroundColor = UIColor(Vintage.ruby)
        layer.cornerRadius = 15
        layer.borderWidth = 3
        layer.borderColor = UIColor(Vintage.ivory).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.6
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 2)
        arrow.frame = bounds.insetBy(dx: 7, dy: 7)
        arrow.contentMode = .scaleAspectFit
        arrow.tintColor = .white
        addSubview(arrow)
        canShowCallout = false
        displayPriority = .required
        zPriority = .max
        collisionMode = .none
        isAccessibilityElement = true
        accessibilityLabel = "Position"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
