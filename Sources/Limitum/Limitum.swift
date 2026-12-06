import AppKit
import Foundation
import IOKit.ps
import LimitumCore
import Observation

@main
enum Limitum {
    @MainActor
    static func main() {
        switch CommandLine.arguments.dropFirst().first {
        case "--capture-claude":
            do {
                let maximumBytes = 1_048_576
                if let data = try FileHandle.standardInput.read(upToCount: maximumBytes + 1),
                   !data.isEmpty, data.count <= maximumBytes {
                    try ClaudeUsage().captureStatusLine(data)
                }
            } catch {
                FileHandle.standardError.write(Data("Limitum couldn’t save the Claude quota reading.\n".utf8))
                exit(EXIT_FAILURE)
            }
        case "--check":
            printStatus("Claude", ClaudeUsage().read())
            printStatus("Codex", CodexUsage().read())
        default:
            let app = NSApplication.shared
            let delegate = LimitumDelegate()
            app.setActivationPolicy(.accessory)
            app.delegate = delegate
            withExtendedLifetime(delegate) { app.run() }
        }
    }

    private static func printStatus(_ provider: String, _ result: QuotaResult) {
        switch result {
        case .reading(let reading):
            let now = Date.now
            let value = reading.blockedUntil(at: now).map {
                "limit reached, resets \($0.formatted(date: .abbreviated, time: .shortened))"
            } ?? "\(reading.menuValue(at: now)) remaining"
            print("\(provider): \(value) via \(reading.source.rawValue)")
        case .notConfigured(let reason), .unavailable(let reason), .failed(let reason, _):
            print("\(provider): \(reason)")
        }
    }
}

@MainActor
private final class LimitumDelegate: NSObject, NSApplicationDelegate {
    private let model = UsageModel()
    private var statusItem: NSStatusItem?
    private var powerSourceObserver: CFRunLoopSource?
    private lazy var quotaMenu = QuotaMenu(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
        updatePowerSource()
        powerSourceObserver = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let delegate = Unmanaged<LimitumDelegate>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { delegate.updatePowerSource() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let powerSourceObserver {
            CFRunLoopAddSource(CFRunLoopGetMain(), powerSourceObserver, .commonModes)
        }
        observeMenuBar()
        model.refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let powerSourceObserver { CFRunLoopSourceInvalidate(powerSourceObserver) }
    }

    private func observeMenuBar() {
        let display = withObservationTracking {
            quotaMenu.updateWhileOpen()
            return model.display
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeMenuBar() }
        }

        guard !display.providers.isEmpty else {
            if let statusItem, statusItem.isVisible {
                quotaMenu.cancelTrackingWithoutAnimation()
                statusItem.isVisible = false
            }
            return
        }
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            statusItem?.menu = quotaMenu
        }

        let button = statusItem?.button
        let size = NSFont.menuBarFont(ofSize: 0).pointSize
        button?.attributedTitle = NSAttributedString(
            string: display.menuTitle,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)]
        )
        button?.setAccessibilityLabel(display.accessibilityTitle)
        statusItem?.isVisible = true
    }

    @objc private func didWake(_ notification: Notification) {
        updatePowerSource()
        model.refresh()
    }

    private func updatePowerSource() {
        let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let source = snapshot.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeUnretainedValue() as String? }
        model.setExternalPower(source == kIOPMACPowerKey)
    }
}
