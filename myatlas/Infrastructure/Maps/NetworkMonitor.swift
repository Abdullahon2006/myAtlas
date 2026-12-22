#if os(iOS)
import Combine
import Foundation
import Network

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var isConnected: Bool = true
    @Published private(set) var isExpensive: Bool = false

    var isOffline: Bool {
        !isConnected
    }

    private nonisolated let monitor = NWPathMonitor()
    private nonisolated let queue = DispatchQueue(label: "com.myatlas.network-monitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let expensive = path.isExpensive
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isConnected != connected {
                    self.isConnected = connected
                }
                if self.isExpensive != expensive {
                    self.isExpensive = expensive
                }
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
#endif
