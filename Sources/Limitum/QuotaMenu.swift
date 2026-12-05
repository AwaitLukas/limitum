import AppKit
import LimitumCore

@MainActor
final class QuotaMenu: NSMenu, NSMenuDelegate {
    private let model: UsageModel
    private var isTracking = false
    private lazy var refreshItem = command("Refresh Now", action: #selector(refresh), key: "r")
    private lazy var quitItem = command("Quit Limitum", action: #selector(quit), key: "q")

    init(model: UsageModel) {
        self.model = model
        super.init(title: "Limitum")
        autoenablesItems = false
        delegate = self
        updateItems()
    }

    required init(coder: NSCoder) {
        fatalError("QuotaMenu is created programmatically")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateItems()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isTracking = true
        model.refreshOnOpen()
    }

    func menuDidClose(_ menu: NSMenu) {
        isTracking = false
    }

    func updateWhileOpen() {
        if isTracking { updateItems() }
    }

    private func updateItems() {
        var updatedItems: [NSMenuItem] = []
        for provider in model.display.providers {
            updatedItems += items(for: provider)
            updatedItems.append(.separator())
        }

        refreshItem.isEnabled = !model.isRefreshing
        refreshItem.subtitle = model.isRefreshing
            ? "Refreshing usage…"
            : "Automatically every \(model.refreshIntervalMinutes) min"
        items = updatedItems + [refreshItem, quitItem]
    }

    private func items(for provider: QuotaDisplay.Provider) -> [NSMenuItem] {
        let header = NSMenuItem.sectionHeader(title: provider.name)
        header.view = labelView(provider.name, font: .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold))
        var rows = [header]
        let status = provider.status
        if let reading = status.reading {
            for window in reading.windows {
                let value = reading.isCurrent(window, at: model.now) ? "\(window.displayRemaining) left" : "Expired"
                let reset = window.resetsAt.flatMap { reset in
                    reset > model.now ? "Resets \(reset.formatted(date: .abbreviated, time: .shortened))" : nil
                }
                rows.append(information("\(window.title) · \(value)", subtitle: reset))
            }
            if !reading.hasCurrentWindow(at: model.now) {
                rows.append(information("Waiting for a new quota reading."))
            }
        }
        if let message = status.message {
            rows.append(information(message))
        } else if status.reading == nil {
            rows.append(information("Waiting for a quota reading…"))
        }
        return rows
    }

    private func information(_ title: String, subtitle: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.view = labelView(title, font: .menuFont(ofSize: 0), subtitle: subtitle)
        return item
    }

    private func labelView(_ title: String, font: NSFont, subtitle: String? = nil) -> NSView {
        // Keep read-only labels legible without enabling their menu items.
        let label = NSTextField(labelWithString: title)
        label.font = font
        label.textColor = .labelColor
        let stack = NSStackView(views: [label])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 16, bottom: 3, right: 16)
        if let subtitle {
            let detail = NSTextField(labelWithString: subtitle)
            detail.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
            detail.textColor = .secondaryLabelColor
            stack.addArrangedSubview(detail)
        }
        stack.setFrameSize(stack.fittingSize)
        stack.autoresizingMask = [.width]
        return stack
    }

    private func command(_ title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func refresh() { model.refresh() }
    @objc private func quit() { NSApp.terminate(nil) }
}
