import MapKit
import UIKit

enum WidgetMapRenderer {
    /// Route snapshot with high-contrast casing + colored GTFS curve + monitored vehicle beacon.
    static func snapshot(
        polyline: [CoordinateDTO],
        vehicle: VehiclePositionDTO,
        size: CGSize
    ) async -> UIImage? {
        let coords = polyline.map(\.clLocation)
        let center = vehicle.currentCoord.clLocation

        var region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.035, longitudeDelta: 0.035)
        )

        if coords.count >= 2 {
            let lats = coords.map(\.latitude)
            let lons = coords.map(\.longitude)
            if let minLat = lats.min(), let maxLat = lats.max(),
               let minLon = lons.min(), let maxLon = lons.max() {
                region = MKCoordinateRegion(
                    center: CLLocationCoordinate2D(
                        latitude: (minLat + maxLat) / 2,
                        longitude: (minLon + maxLon) / 2
                    ),
                    span: MKCoordinateSpan(
                        latitudeDelta: max(0.018, (maxLat - minLat) * 1.45),
                        longitudeDelta: max(0.018, (maxLon - minLon) * 1.45)
                    )
                )
            }
        }

        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        options.scale = 2.0 // Keep bitmap memory low (<30MB WidgetKit budget on iPhone 11 Pro)
        options.mapType = .mutedStandard
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)

        let snapshotter = MKMapSnapshotter(options: options)
        guard let snap = try? await snapshotter.start() else { return nil }

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2.0
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        return renderer.image { _ in
            snap.image.draw(at: .zero)

            if coords.count >= 2 {
                let path = UIBezierPath()
                for (i, c) in coords.enumerated() {
                    let pt = snap.point(for: c)
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                UIColor.white.withAlphaComponent(0.9).setStroke()
                path.lineWidth = 6.0
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()

                UIColor(hex: vehicle.accentHex).setStroke()
                path.lineWidth = 3.5
                path.stroke()
            }

            let vPt = snap.point(for: center)
            let halo = UIBezierPath(arcCenter: vPt, radius: 10, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            UIColor.systemGreen.withAlphaComponent(0.32).setFill()
            halo.fill()

            let dot = UIBezierPath(arcCenter: vPt, radius: 5.5, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            UIColor.systemGreen.setFill()
            dot.fill()
            UIColor.white.setStroke()
            dot.lineWidth = 1.8
            dot.stroke()
        }
    }

    /// Jabodetabek-wide dark map snapshot plotting ALL realtime fleet modes (KRL, MRT, TJ, JAK, LRT).
    static func snapshotFleet(
        vehicles: [VehiclePositionDTO],
        size: CGSize
    ) async -> UIImage? {
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: -6.248, longitude: 106.822),
            span: MKCoordinateSpan(latitudeDelta: 0.21, longitudeDelta: 0.24)
        )

        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        options.scale = 2.0
        options.mapType = .mutedStandard
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)

        let snapshotter = MKMapSnapshotter(options: options)
        guard let snap = try? await snapshotter.start() else { return nil }

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2.0
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        return renderer.image { _ in
            snap.image.draw(at: .zero)

            for v in vehicles {
                let pt = snap.point(for: v.currentCoord.clLocation)
                let color = UIColor(hex: v.accentHex)

                let halo = UIBezierPath(arcCenter: pt, radius: 7.0, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                color.withAlphaComponent(0.28).setFill()
                halo.fill()

                let dot = UIBezierPath(arcCenter: pt, radius: 4.0, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                color.setFill()
                dot.fill()
                UIColor.white.withAlphaComponent(0.9).setStroke()
                dot.lineWidth = 1.2
                dot.stroke()
            }
        }
    }
}

private extension UIColor {
    convenience init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
