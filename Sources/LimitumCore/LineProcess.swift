import Darwin
import Foundation

final class LineProcess {
    private let process = Process()
    private let input: FileHandle
    private let output: FileHandle
    private let deadline: ContinuousClock.Instant
    private var buffer = Data()

    init(
        executable: URL, arguments: [String], timeout: Duration, directory: URL? = nil
    ) throws {
        let stdin = Pipe()
        let stdout = Pipe()
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        deadline = .now + timeout

        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        // If the child exits early, a write should throw EPIPE instead of killing the menu bar app.
        _ = fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    deinit {
        try? input.close()
        if process.isRunning { process.terminate() }
        try? output.close()
    }

    func send(_ message: [String: Any]) throws {
        var bytes = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
        bytes.append(10)
        try input.write(contentsOf: bytes)
    }

    func finishSending() throws {
        try input.close()
    }

    func nextLine() throws -> Data {
        while .now < deadline {
            if let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline])
                buffer.removeSubrange(...newline)
                return line
            }
            guard buffer.count < 1_048_576 else { throw ConnectionError.invalidResponse }
            let seconds = ContinuousClock.now.duration(to: deadline).components
            let milliseconds = Double(seconds.seconds) * 1_000 + Double(seconds.attoseconds) / 1e15
            let timeout = Int32(min(max(1, milliseconds.rounded(.up)), Double(Int32.max)))

            var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = Darwin.poll(&descriptor, 1, timeout)
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw ConnectionError.noResponse }
            let bytes = output.availableData
            guard !bytes.isEmpty else { throw ConnectionError.noResponse }
            buffer.append(bytes)
        }
        throw ConnectionError.noResponse
    }

    private enum ConnectionError: Error {
        case invalidResponse
        case noResponse
    }
}
