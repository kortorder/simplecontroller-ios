import Foundation
import Network

@MainActor
protocol BridgeTransporting: AnyObject {
    var onReady: (() -> Void)? { get set }
    var onMessage: ((Data) -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    func open(host: String, port: UInt16)
    func send(_ data: Data)
    func close(afterSending stop: Data?)
}

/// Connected UDP restricts replies to the configured peer. This is not authentication.
@MainActor
final class UDPBridgeTransport: BridgeTransporting {
    var onReady: (() -> Void)?
    var onMessage: ((Data) -> Void)?
    var onFailure: ((String) -> Void)?

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "simplecontroller.bridge", qos: .userInteractive)

    func open(host: String, port: UInt16) {
        close()
        guard let networkPort = NWEndpoint.Port(rawValue: port) else { return }
        let link = NWConnection(host: NWEndpoint.Host(host), port: networkPort, using: .udp)
        connection = link
        link.stateUpdateHandler = { [weak self, weak link] state in
            Task { @MainActor in
                guard let self, let link, self.connection === link else { return }
                switch state {
                case .ready:
                    self.onReady?()
                case .failed(let error):
                    self.onFailure?(error.localizedDescription)
                case .waiting(let error):
                    self.onFailure?(error.localizedDescription)
                default:
                    break
                }
            }
        }
        link.start(queue: queue)
        receive(on: link)
    }

    func send(_ data: Data) {
        guard let link = connection else { return }
        link.send(content: data, completion: .contentProcessed { [weak self, weak link] error in
            guard let error else { return }
            Task { @MainActor in
                guard let self, let link, self.connection === link else { return }
                self.onFailure?(error.localizedDescription)
            }
        })
    }

    /// Repeated stop is best effort; the bridge lease remains essential after radio loss.
    func close(afterSending stop: Data? = nil) {
        guard let old = connection else { return }
        connection = nil
        old.stateUpdateHandler = nil
        guard let stop else { old.cancel(); return }
        for _ in 0..<3 {
            old.send(content: stop, completion: .idempotent)
        }
        queue.asyncAfter(deadline: .now() + 0.2) { old.cancel() }
    }

    private func receive(on link: NWConnection) {
        link.receiveMessage { [weak self, weak link] data, _, _, error in
            Task { @MainActor in
                guard let self, let link, self.connection === link else { return }
                if let error {
                    self.onFailure?(error.localizedDescription)
                    return
                }
                if let data { self.onMessage?(data) }
                // A callback may have closed or replaced the connection.
                if self.connection === link { self.receive(on: link) }
            }
        }
    }
}

import Darwin
import dnssd

@MainActor
protocol PicoDiscovering: AnyObject {
    func permitsLegacyHost(_ host: String) -> Bool
    func find(id: String, completion: @escaping (String?) -> Void)
    func cancel()
}

/// Resolve only the paired phone Pico using system Bonjour. DNS-SD is a local
/// addressing aid. The bridge still requires its normal neutral handshake.
@MainActor
final class BonjourPicoDiscovery: PicoDiscovering {
    private var active: PicoLookup?
    private var silentNetwork: PicoSubnet?

    // Only total silence on a stable local network can indicate pre-Bonjour
    // firmware. A conflict, denied permission or partial answer is not silence.
    func permitsLegacyHost(_ host: String) -> Bool {
        guard let network = silentNetwork, let address = IPv4Address(host) else { return false }
        let ip = address.rawValue.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return network.isHost(ip) && ip != network.local
    }

    func find(id: String, completion: @escaping (String?) -> Void) {
        cancel()
        guard let lookup = PicoLookup(id: id) else { completion(nil); return }
        active = lookup
        lookup.start()
        // Keep the DNS-SD callback context alive through teardown, even if
        // the owner disappears. Never report an obsolete request's result.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, lookup] in
            let silent = lookup.silentNetwork
            let address = lookup.finish()
            guard let self, self.active === lookup else { return }
            self.active = nil
            self.silentNetwork = silent
            completion(address)
        }
    }

    func cancel() {
        silentNetwork = nil
        active?.cancel()
        active = nil
    }
}

private struct PicoSubnet: Equatable {
    let index: UInt32
    let local: UInt32
    let mask: UInt32

    static func ipv4(_ address: UnsafePointer<sockaddr>?) -> UInt32? {
        guard let address, address.pointee.sa_family == AF_INET,
              address.pointee.sa_len >= MemoryLayout<sockaddr_in>.size else { return nil }
        return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
        }
    }

    // Darwin can omit trailing zero octets in an interface netmask (a /22
    // mask can have sa_len == 7). Never read beyond the reported size.
    static func netmask(_ address: UnsafePointer<sockaddr>?) -> UInt32? {
        guard let address, address.pointee.sa_family == AF_INET || address.pointee.sa_family == 0,
              let offset = MemoryLayout<sockaddr_in>.offset(of: \.sin_addr) else { return nil }
        let length = Int(address.pointee.sa_len)
        guard length > offset, length <= MemoryLayout<sockaddr_in>.size else { return nil }
        let bytes = UnsafeRawBufferPointer(start: address, count: length)
        return (offset..<(offset + 4)).reduce(0) { ($0 << 8) | UInt32($1 < length ? bytes[$1] : 0) }
    }

    static func current(_ path: NWPath) -> Self? {
        let wifi = path.availableInterfaces.filter { $0.type == .wifi }
        guard path.status == .satisfied, path.usesInterfaceType(.wifi), !wifi.isEmpty else { return nil }
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let head = first else { return nil }
        defer { freeifaddrs(head) }
        var network: Self?
        var next = first
        while let node = next {
            let item = node.pointee
            next = item.ifa_next
            // Auxiliary Wi-Fi interfaces may coexist with the main IPv4 path.
            guard item.ifa_flags & UInt32(IFF_UP | IFF_LOOPBACK | IFF_POINTOPOINT) == UInt32(IFF_UP),
                  let local = ipv4(item.ifa_addr), let mask = netmask(item.ifa_netmask),
                  let interface = wifi.first(where: { $0.name == String(cString: item.ifa_name) }) else { continue }
            let subnet = Self(index: UInt32(interface.index), local: local, mask: mask)
            guard network == nil, subnet.isHost(local) else { return nil }
            network = subnet
        }
        return network
    }

    func isHost(_ ip: UInt32) -> Bool {
        let host = ~mask
        let first = ip >> 24
        return mask != 0 && host >= 3 && host & (host &+ 1) == 0 &&
            first != 0 && first != 127 && first < 224 &&
            ip & mask == local & mask && ip & host != 0 && ip & host != host
    }
}

/// One independent request, with both DNS-SD references serviced and disposed
/// on the main queue. Keep watching for conflicting answers until the deadline.
@MainActor
private final class PicoLookup {
    let instance: String
    let host: String
    private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private var network: PicoSubnet?
    private var service: DNSServiceRef?
    private var addresses: DNSServiceRef?
    private var candidate: UInt32?
    private var servicePending = false
    private var addressPending = false
    private var invalid = false

    init?(id: String) {
        let bytes = id.utf8
        guard bytes.count == 12, bytes.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
              id != "000000000000", let first = UInt8(id.prefix(2), radix: 16), first & 1 == 0 else { return nil }
        instance = "SCX2-" + id
        host = "scx2-" + id.lowercased() + ".local."
    }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated {
                guard let self, !self.invalid else { return }
                if let previous = self.network {
                    if previous != PicoSubnet.current(path) { self.cancel() }
                } else if let current = PicoSubnet.current(path) {
                    self.resolve(on: current)
                }
            }
        }
        monitor.start(queue: .main)
    }

    func resolve(on subnet: PicoSubnet) {
        guard !invalid, network == nil else { return }
        network = subnet
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = DNSServiceResolve(&service, 0, subnet.index, instance, "_scx2._udp", "local.",
            { ref, flags, index, error, name, target, port, _, _, context in
                guard let context else { return }
                MainActor.assumeIsolated {
                    let query = Unmanaged<PicoLookup>.fromOpaque(context).takeUnretainedValue()
                    guard !query.invalid, let ref, query.service == ref else { return }
                    guard error == 0, index == query.network?.index, let name, let target,
                          String(cString: name) == query.instance + "._scx2._udp.local.",
                          String(cString: target).lowercased() == query.host, UInt16(bigEndian: port) == 42736
                    else { query.invalid = true; return }
                    query.servicePending = flags & kDNSServiceFlagsMoreComing != 0
                    if query.addresses == nil { query.resolveAddress(on: index) }
                }
            }, context)
        guard status == 0, let service else { service = nil; cancel(); return }
        if DNSServiceSetDispatchQueue(service, .main) != 0 { cancel() }
    }

    private func resolveAddress(on index: UInt32) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = DNSServiceGetAddrInfo(&addresses, 0, index, DNSServiceProtocol(kDNSServiceProtocol_IPv4), host,
            { ref, flags, index, error, name, address, _, context in
                guard let context else { return }
                MainActor.assumeIsolated {
                    let query = Unmanaged<PicoLookup>.fromOpaque(context).takeUnretainedValue()
                    guard !query.invalid, let ref, query.addresses == ref else { return }
                    guard error == 0, let name, String(cString: name).lowercased() == query.host,
                          flags & kDNSServiceFlagsAdd != 0, let ip = PicoSubnet.ipv4(address),
                          let network = query.network, index == network.index,
                          network.isHost(ip), ip != network.local, query.candidate == nil || query.candidate == ip
                    else { query.invalid = true; return }
                    query.addressPending = flags & kDNSServiceFlagsMoreComing != 0
                    query.candidate = ip
                }
            }, context)
        guard status == 0, let addresses else { addresses = nil; invalid = true; return }
        if DNSServiceSetDispatchQueue(addresses, .main) != 0 { invalid = true }
    }

    var silentNetwork: PicoSubnet? {
        guard !invalid, service != nil, addresses == nil, !servicePending,
              let network, network == PicoSubnet.current(monitor.currentPath) else { return nil }
        return network
    }

    func finish() -> String? {
        defer { cancel() }
        guard !invalid, !servicePending, !addressPending,
              let network, network == PicoSubnet.current(monitor.currentPath),
              let ip = candidate else { return nil }
        return [24, 16, 8, 0].map { String((ip >> $0) & 255) }.joined(separator: ".")
    }

    func cancel() {
        invalid = true
        monitor.pathUpdateHandler = nil
        monitor.cancel()
        if let service { DNSServiceRefDeallocate(service); self.service = nil }
        if let addresses { DNSServiceRefDeallocate(addresses); self.addresses = nil }
    }
}
