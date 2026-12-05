import Foundation

enum CommandLineTool {
    static func find(_ name: String) -> URL? {
        let environment = ProcessInfo.processInfo.environment
        let searchPath = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let home = URL.homeDirectory
        let defaults = [
            home.appending(path: ".local/bin").path,
            home.appending(path: ".npm-global/bin").path,
            home.appending(path: ".cargo/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ]
        return (searchPath + defaults)
            .filter { $0.hasPrefix("/") }
            .lazy
            .map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
