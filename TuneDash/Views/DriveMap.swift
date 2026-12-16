import MapKit
import SwiftUI

/// The recorded route on an Apple map, with flags at the start and the end and a marker
/// at the playback position that points the way the car was heading.
///
/// While `following`, the map is the view through the windscreen: tilted, turned the way
/// the car is heading, the marker low in the middle and the road ahead above it.
///
/// A UIKit map, so the route is added once and only the marker and the camera move while
/// the slider is dragged, however long the drive.
struct DriveMap: UIViewRepresentable {
    /// One line per track segment.
    let routes: [[CLLocationCoordinate2D]]
    let position: CLLocationCoordinate2D
    /// Degrees from true north; nil hides the arrow.
    let course: Double?
    /// Which way the driver's view looks, in degrees from true north; nil keeps the
    /// current heading, as while standing, when GPS courses wander.
    let heading: Double?
    /// The driver's view. Moving the map by hand turns it off.
    @Binding var following: Bool
    /// Each change zooms out to the whole route, flat and north up.
    let showAllRequest: Int
    /// Satellite imagery with the road names over it, rather than the standard map.
    var satellite = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let coordinator = context.coordinator
        let map = FittingMapView()
        map.delegate = coordinator
        map.preferredConfiguration = Self.configuration(satellite: satellite)
        context.coordinator.satellite = satellite
        map.showsCompass = true
        map.showsScale = true
        map.isPitchEnabled = true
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
        // Keep the car in the driver's view when the map grows or shrinks.
        map.onResize = { [weak coordinator] map in
            guard let coordinator, coordinator.parent.following else { return }
            coordinator.follow(map, animated: false)
        }
        map.onFirstLayout = { [weak coordinator] map in
            guard let coordinator else { return }
            if coordinator.parent.following {
                coordinator.follow(map, animated: false)
            } else {
                coordinator.showAll(map, animated: false)
            }
        }
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if satellite != coordinator.satellite {
            coordinator.satellite = satellite
            map.preferredConfiguration = Self.configuration(satellite: satellite)
        }
        if coordinator.marker.coordinate.latitude != position.latitude || coordinator.marker.coordinate.longitude != position.longitude {
            coordinator.marker.coordinate = position
        }
        coordinator.updateArrow(map)
        if showAllRequest != coordinator.showAllRequest {
            coordinator.showAllRequest = showAllRequest
            coordinator.showAll(map, animated: true)
        } else if following, map.bounds.width > 0 {
            // Swing round into the driver's view when it's turned on; then keep up.
            coordinator.follow(map, animated: !coordinator.wasFollowing)
        }
        coordinator.wasFollowing = following
    }

    /// The standard map or satellite imagery, in 3D where Apple has it, without points of
    /// interest either way.
    private static func configuration(satellite: Bool) -> MKMapConfiguration {
        if satellite {
            let configuration = MKHybridMapConfiguration(elevationStyle: .realistic)
            configuration.pointOfInterestFilter = .excludingAll
            return configuration
        }
        let configuration = MKStandardMapConfiguration(elevationStyle: .realistic)
        configuration.pointOfInterestFilter = .excludingAll
        return configuration
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: DriveMap
        /// The kind of map showing, to swap it only when it changes.
        var satellite = false
        let marker = MKPointAnnotation()
        var showAllRequest: Int
        /// `following` at the last update, to animate into the driver's view.
        var wasFollowing = false
        /// The camera is moving because of the playback, not the user.
        private var isMoving = false
        private var hasFollowed = false

        /// The driver's view: from about this far behind and above the car, looking down
        /// at this angle from straight down, at a point this far ahead of it. Meters and
        /// degrees.
        static let viewDistance = 420.0
        static let viewPitch = 62.0
        static let lookAhead = 40.0

        init(_ parent: DriveMap) {
            self.parent = parent
            showAllRequest = parent.showAllRequest
        }

        /// Flat, north up, the whole route in view.
        func showAll(_ map: MKMapView, animated: Bool) {
            isMoving = true
            defer { isMoving = false }
            let from = map.camera.copy() as! MKMapCamera
            let flat = from.copy() as! MKMapCamera
            flat.pitch = 0
            flat.heading = 0
            map.setCamera(flat, animated: false)

            let rect = map.overlays.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
            if rect.isNull {
                map.setRegion(MKCoordinateRegion(center: parent.position, latitudinalMeters: 500, longitudinalMeters: 500), animated: false)
            } else {
                // A drive that never moved still gets a street-level view.
                let minimum = MKMapPointsPerMeterAtLatitude(parent.position.latitude) * 300
                let padded = rect.insetBy(dx: min(0, (rect.width - minimum) / 2), dy: min(0, (rect.height - minimum) / 2))
                // Clear of the bars over the top of the map, and of the buttons at the bottom.
                let insets = map.safeAreaInsets
                let padding = UIEdgeInsets(top: insets.top + 24, left: insets.left + 32, bottom: insets.bottom + 56, right: insets.right + 32)
                map.setVisibleMapRect(padded, edgePadding: padding, animated: false)
            }
            guard animated else { return }
            // Fitted while flat; now swing there from where the camera was.
            let target = map.camera.copy() as! MKMapCamera
            map.setCamera(from, animated: false)
            map.setCamera(target, animated: true)
        }

        /// The driver's view at the playback position.
        func follow(_ map: MKMapView, animated: Bool) {
            // Standing still, keep looking the same way; but on the way in, look along the
            // course if there is one rather than north.
            let fallback = animated || !hasFollowed ? parent.course : nil
            let heading = parent.heading ?? fallback ?? map.camera.heading
            hasFollowed = true
            let car = MKMapPoint(parent.position)
            let ahead = Self.lookAhead * MKMapPointsPerMeterAtLatitude(parent.position.latitude)
            let radians = heading * .pi / 180
            // Map points grow east and south.
            let centre = MKMapPoint(x: car.x + ahead * sin(radians), y: car.y - ahead * cos(radians))
            let camera = MKMapCamera(
                lookingAtCenter: centre.coordinate, fromDistance: Self.viewDistance,
                pitch: Self.viewPitch, heading: heading
            )
            isMoving = true
            map.setCamera(camera, animated: animated)
            isMoving = false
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
            guard !isMoving, parent.following, Self.isDragged(map) else { return }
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
    /// After the first layout, each time the map changes size, as when the replay's data
    /// page is pulled up over it.
    var onResize: ((MKMapView) -> Void)?
    private var laidOutSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let resized = laidOutSize != .zero && laidOutSize != bounds.size
        laidOutSize = bounds.size
        if let action = onFirstLayout {
            onFirstLayout = nil
            action(self)
        } else if resized {
            onResize?(self)
        }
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
