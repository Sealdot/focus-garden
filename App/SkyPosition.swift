#if os(macOS)
import Foundation

/// A coarse cell is sufficient for both the sky and the weather request.
/// Only this representation leaves the location callback.
struct SkySite: Equatable {
    let latitude, longitude: Double

    init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = (latitude * 10).rounded() / 10
        self.longitude = (longitude * 10).rounded() / 10
    }
}

/// Low-precision ephemeris for the desktop, evaluated in UTC. The Sun follows
/// https://aa.usno.navy.mil/faq/sun_approx. For the Moon use the leading
/// periodic terms of Meeus, Astronomical Algorithms, ch. 47 (degrees and km).
struct SkyPosition: Equatable {
    struct Body: Equatable {
        let east, north, up: Double
        let angularDiameter: Double // degrees
        let facingNorth: Bool
        var altitude: Double { atan2(up, hypot(east, north)) * 180 / .pi }
        var visible: Bool { altitude >= -0.57 - angularDiameter / 2 } // refraction at the horizon

        // Orthographic projection onto a small east-to-west strip above the ears.
        var x: Int { 72 + Int(((facingNorth ? 48 : -48) * east).rounded()) }
        var y: Int { 79 - Int((10 * max(0, up)).rounded()) }
        var diameter: Int { Int((14.5 * angularDiameter / 0.533).rounded()) }
    }

    let sun, moon: Body
    let illumination: Double
    let waxing: Bool
    let lightAngle: Double // radians counterclockwise from the right edge of the disk

    init(at date: Date, site: SkySite?, timeZone: TimeZone = .autoupdatingCurrent) {
        let rad = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86400 - 10957.5
        func angle(_ degrees: Double) -> Double { degrees.truncatingRemainder(dividingBy: 360) * rad }
        let obliquity = angle(23.439 - 0.00000036 * days)
        let anomaly = angle(357.529 + 0.98560028 * days)
        let solarLon = angle(280.459 + 0.98564736 * days + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly))
        let solarAU = 1.00014 - 0.01671 * cos(anomaly) - 0.00014 * cos(2 * anomaly)

        let mean = angle(218.31645 + 13.17639648 * days)
        let m = angle(134.96340 + 13.06499295 * days) // lunar mean anomaly
        let d = angle(297.85019 + 12.19074912 * days) // elongation
        let f = angle(93.27210 + 13.22935024 * days)  // argument of latitude
        let lonCorrection = 6.289 * sin(m) + 1.274 * sin(2*d - m) + 0.658 * sin(2*d)
            + 0.214 * sin(2*m) - 0.186 * sin(anomaly) - 0.114 * sin(2*f)
            + 0.059 * sin(2*d - 2*m) + 0.057 * sin(2*d - anomaly - m) + 0.053 * sin(2*d + m)
        let lunarLon = mean + angle(lonCorrection)
        let lunarLat = angle(5.128 * sin(f) + 0.280 * sin(m + f) + 0.277 * sin(m - f)
            + 0.173 * sin(2*d - f) + 0.055 * sin(2*d + f - m) + 0.046 * sin(2*d - f - m))
        let lunarKm = 385001 - 20905 * cos(m) - 3699 * cos(2*d - m) - 2956 * cos(2*d)
            - 570 * cos(2*m) + 246 * cos(2*m - 2*d) - 205 * cos(anomaly - 2*d)

        // Without a fix, show a clock-based arc on the equator at the local
        // time meridian. No city is inferred and the phase is still date-based.
        let latitude = (site?.latitude ?? 0) * rad
        let longitude = site?.longitude ?? Double(timeZone.secondsFromGMT(for: date)) / 240
        let sidereal = angle(280.46061837 + 360.98564736629 * days + longitude)
        func horizontal(lon: Double, lat: Double, distance: Double, radius: Double) -> Body {
            let x = cos(lon) * cos(lat)
            let y = sin(lon) * cos(lat) * cos(obliquity) - sin(lat) * sin(obliquity)
            let z = sin(lon) * cos(lat) * sin(obliquity) + sin(lat) * cos(obliquity)
            let meridian = x * cos(sidereal) + y * sin(sidereal)
            let east = y * cos(sidereal) - x * sin(sidereal)
            let north = z * cos(latitude) - meridian * sin(latitude)
            // Subtract the observer's displacement for lunar parallax and apparent size.
            let up = meridian * cos(latitude) + z * sin(latitude) - 6371 / distance
            let scale = sqrt(east * east + north * north + up * up)
            return Body(east: east / scale, north: north / scale, up: up / scale,
                        angularDiameter: 2 * asin(radius / (distance * scale)) / rad, facingNorth: latitude < 0)
        }
        sun = horizontal(lon: solarLon, lat: 0, distance: solarAU * 149597871, radius: 696000)
        moon = horizontal(lon: lunarLon, lat: lunarLat, distance: lunarKm, radius: 1737.4)
        illumination = (1 - cos(lunarLat) * cos(lunarLon - solarLon)) / 2
        waxing = sin(lunarLon - solarLon) > 0

        // Project sunlight onto the plane tangent to the Moon at the local
        // horizon orientation. This also turns the lit edge in the southern sky.
        let right = moon.north * sun.east - moon.east * sun.north
        let above = sun.up * (1 - moon.up * moon.up)
            - moon.up * (moon.east * sun.east + moon.north * sun.north)
        lightAngle = site == nil ? (waxing ? 0 : .pi) : atan2(above, right)
    }
}
#endif
