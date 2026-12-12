import Foundation

/// Launch-to-milestone timings, printed only in Debug builds (read via `devicectl ... --console`).
enum Perf {
    nonisolated(unsafe) private static var seen: Set<String> = []
    static let start = Date()

    static func mark(_ event: String, once: Bool = true) {
        #if DEBUG
        if once && !seen.insert(event).inserted { return }
        print(String(format: "[perf] %7.3fs %@", Date().timeIntervalSince(start), event))
        #endif
    }
}
