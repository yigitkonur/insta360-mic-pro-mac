import Foundation

// Keep a separate executable identity. Starting a second copy of the producer
// can cause Core Audio to associate the guard itself with the orphaned tap.
@main
enum TapGuard {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let uuid = UUID(uuidString: CommandLine.arguments[1]) else { exit(2) }
        try TapMicrophone.watchOwner(uuid: uuid)
    }
}
