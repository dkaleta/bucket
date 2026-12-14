import Darwin
import Foundation
import Matter

struct SocketRouteError: LocalizedError {
    let diagnostic: String
    var errorDescription: String? { diagnostic }

    static func matches(_ error: NSError) -> Bool {
        if error.domain == NSPOSIXErrorDomain {
            return error.code == EHOSTUNREACH || error.code == ENETUNREACH
        }
        guard error.domain == MTRErrorDomain else { return false }
        if error.code == MTRError.Code.timeout.rawValue { return SocketRouteIssue.current == .missingIPv6 }
        guard error.code == MTRError.Code.generalError.rawValue else { return false }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain, matches(underlying) { return true }
        // Matter can wrap a Darwin errno in its POSIX range without NSUnderlyingErrorKey.
        // Do not treat every generic MTR error (code 1) as a connection failure.
        guard let raw = (error.userInfo["errorCode"] as? NSNumber)?.intValue else { return false }
        return [EHOSTUNREACH, ENETUNREACH].contains { raw == (0x02000000 | Int($0)) }
    }
}

enum SocketRouteIssue: Equatable {
    case missingIPv6, unreachable

    static var current: Self {
        // Ignore tunnel and loopback addresses. An Internet path alone says
        // nothing about whether the Mac can reach the local Thread router.
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return .unreachable }
        defer { freeifaddrs(first) }
        var hasLAN = false
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard entry.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                  String(cString: entry.ifa_name).hasPrefix("en"), let address = entry.ifa_addr else { continue }
            if address.pointee.sa_family == AF_INET6 { return .unreachable }
            if address.pointee.sa_family == AF_INET { hasLAN = true }
        }
        return hasLAN ? .missingIPv6 : .unreachable
    }

    var title: String {
        self == .missingIPv6 ? "Socket offline · Local IPv6 unavailable" : "Socket offline · No route to device"
    }

    var message: String {
        switch self {
        case .missingIPv6:
            "The Eve socket needs local IPv6. Check Wi-Fi or Ethernet settings and whether a VPN disables IPv6. Sync resumes automatically when the connection returns."
        case .unreachable:
            "Check that your Mac is on your home network and the Thread border router is online. The app will retry automatically."
        }
    }
}
