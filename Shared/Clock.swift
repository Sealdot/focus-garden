import Foundation
import Darwin

struct ClockSample {
    var wall: Double
    var uptime: Double
    var boot: String

    private static let bootID: String = {
        var bytes = [CChar](repeating: 0, count: 128)
        var size = bytes.count
        if sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 {
            return String(cString: bytes)
        }
        var bootTime = timeval()
        size = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &bootTime, &size, nil, 0) == 0 { return String(bootTime.tv_sec) }
        // An unknown boot cannot share monotonic anchors across processes.
        return UUID().uuidString
    }()
    private static let scale: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom) / 1_000_000_000
    }()
    static func current() -> ClockSample {
        ClockSample(wall: Date().timeIntervalSince1970, uptime: Double(mach_continuous_time()) * scale, boot: bootID)
    }
}

struct ClockAnchor: Codable, Equatable {
    var logical: Double
    var monotonic: Double
    var boot: String
    init(_ sample: ClockSample, logical: Double? = nil) {
        self.logical = logical ?? sample.wall
        monotonic = sample.uptime
        boot = sample.boot
    }
    func time(_ s: ClockSample) -> Double {
        guard boot == s.boot, s.uptime >= monotonic else { return logical }
        return logical + (s.uptime - monotonic)
    }
}

struct ClockEvent: Codable, Equatable {
    let wall: Double
    let logical: Double
    let detail: String
}
