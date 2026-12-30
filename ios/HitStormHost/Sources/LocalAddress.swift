import Foundation

enum LocalAddress {
    /// The IPv4 address on Wi-Fi (`en0`), or on this phone's own hotspot (`bridge100`).
    static func current() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }

        var found: [String: String] = [:]
        for pointer in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = pointer?.pointee, let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found[String(cString: interface.ifa_name)] = String(cString: host)
        }
        // On a Mac simulator the network may be on another `en` interface.
        let wired = found.filter { $0.key.hasPrefix("en") && !$0.value.hasPrefix("169.254.") }
        return found["en0"] ?? found["bridge100"] ?? wired.min { $0.key < $1.key }?.value
    }
}
