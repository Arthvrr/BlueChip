import AppKit
import Combine

// =========================================================================
// DIAGNOSTIC "ÉCRAN NOIR"
// Journal léger (texte) de ce qui se passe autour des changements de Space :
// blocages du fil principal (> 0,3 s), changements de Space, app cachée/affichée,
// fenêtres visibles ou masquées, ouverture du panneau de la barre des menus.
// Fichier : ~/Library/Containers/<app>/Data/Library/Application Support/BlueChip/diagnostics.log
// (menu Help > Show Diagnostics Log)
// =========================================================================

/// Non isolée : `log` est appelée depuis le thread de surveillance (hors fil principal).
nonisolated final class Diagnostics: @unchecked Sendable {
    static let shared = Diagnostics()

    private let queue = DispatchQueue(label: "bluechip.diagnostics")
    private var watchdog: Thread? = nil
    private var observers: [NSObjectProtocol] = []
    private var lastPing = Date()

    var logURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("BlueChip", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("diagnostics.log")
    }

    /// Utilisé uniquement sur `queue`
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// Écrit une ligne (thread-safe, garde le fichier sous ~300 Ko)
    func log(_ message: String) {
        let now = Date()
        queue.async { [weak self] in
            guard let self, let url = self.logURL else { return }
            let line = "\(self.formatter.string(from: now))  \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? Int, size > 300_000 {
                try? FileManager.default.removeItem(at: url)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile(); handle.write(data); try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
    }

    @MainActor func start() {
        guard observers.isEmpty else { return }
        log("=== App launched ===")

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
                self?.log("Space changed • frontmost app: \(front) • \(Self.windowsSummary())")
            }
        })

        let nc = NotificationCenter.default
        let appEvents: [(NSNotification.Name, String)] = [
            (NSApplication.didHideNotification, "App hidden"),
            (NSApplication.didUnhideNotification, "App unhidden"),
            (NSApplication.didBecomeActiveNotification, "App active"),
            (NSApplication.didResignActiveNotification, "App inactive")
        ]
        for (name, label) in appEvents {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.log("\(label) • \(Self.windowsSummary())") }
            })
        }
        let windowEvents: [(NSNotification.Name, String)] = [
            (NSWindow.didChangeOcclusionStateNotification, "Window occlusion"),
            (NSWindow.didEnterFullScreenNotification, "Window entered full screen"),
            (NSWindow.didExitFullScreenNotification, "Window exited full screen"),
            (NSWindow.didMiniaturizeNotification, "Window minimized")
        ]
        for (name, label) in windowEvents {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let w = note.object as? NSWindow, w.canBecomeMain else { return }
                    self?.log("\(label) • \(Self.describe(w))")
                }
            })
        }

        startWatchdog()
    }

    /// Détecte les blocages du fil principal : un thread de fond "ping" le main toutes les 0,25 s.
    private func startWatchdog() {
        let thread = Thread { [weak self] in
            var hangStart: Date? = nil
            while true {
                let sem = DispatchSemaphore(value: 0)
                let sent = Date()
                DispatchQueue.main.async { sem.signal() }
                if sem.wait(timeout: .now() + 0.3) == .timedOut {
                    if hangStart == nil { hangStart = sent }
                    sem.wait()
                }
                if let start = hangStart {
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    self?.log("⚠️ Main thread blocked for \(ms) ms")
                    hangStart = nil
                }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }
        thread.qualityOfService = .utility
        thread.name = "BlueChip.Watchdog"
        thread.start()
        watchdog = thread
    }

    @MainActor private static func describe(_ w: NSWindow) -> String {
        let fs = w.styleMask.contains(.fullScreen) ? "fullscreen" : "windowed"
        return "[\(w.title.isEmpty ? "main" : w.title) \(fs) visible:\(w.isVisible) onSpace:\(w.isOnActiveSpace) occluded:\(!w.occlusionState.contains(.visible))]"
    }

    @MainActor private static func windowsSummary() -> String {
        let mains = NSApp.windows.filter { $0.canBecomeMain }
        return mains.isEmpty ? "no main window" : mains.map(describe).joined(separator: " ")
    }

    @MainActor func revealLog() {
        guard let url = logURL else { return }
        if !FileManager.default.fileExists(atPath: url.path) { log("Log opened") ; try? "".write(to: url, atomically: true, encoding: .utf8) }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
