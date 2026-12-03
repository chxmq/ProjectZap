import AppKit
import SwiftUI

/// Borderless floating NSPanel that hosts a SwiftUI view.
///
/// Two flavors, controlled by `resizeStorageKey`:
/// - `nil` (default) — fixed, auto-sized to its content. Used by the HUD
///   dock (full widget + compact dots). The dock is supposed to be a
///   small at-a-glance affordance, not a window the user resizes.
/// - non-nil — user-resizable from any edge via the native `.resizable`
///   style mask. The panel saves its size to UserDefaults under the
///   given key on every resize, and restores from there on next launch
///   so a once-resized Live or Ask panel stays the user's chosen size.
///
/// `.nonactivatingPanel` is preserved so resizing doesn't steal focus
/// from the app the user was actually working in.
final class FloatingPanel<Content: View>: NSPanel {
    private let resizeStorageKey: String?
    private var resizeObserver: NSObjectProtocol?

    init(size: NSSize, resizeStorageKey: String? = nil, @ViewBuilder content: () -> Content) {
        self.resizeStorageKey = resizeStorageKey

        var mask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel, .fullSizeContentView]
        if resizeStorageKey != nil {
            mask.insert(.resizable)
        }

        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: mask,
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false

        let host = NSHostingView(rootView: content())
        host.translatesAutoresizingMaskIntoConstraints = false
        contentView = host

        if let key = resizeStorageKey, let saved = Self.savedSize(for: key) {
            // User already chose a size last time — honor it. Don't shrink
            // to fitting size or we'd ignore the persisted preference.
            setContentSize(saved)
        } else {
            resizeToFitContent()
        }

        // Persist any further resize the user does. Live observation is
        // cheaper than diffing on every show/hide, and macOS only fires
        // didResize after the user actually drags an edge.
        if resizeStorageKey != nil {
            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification,
                object: self,
                queue: .main
            ) { [weak self] _ in
                self?.persistSize()
            }
        }
    }

    deinit {
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func resizeToFitContent() {
        // Once the user has picked a custom size we never auto-shrink
        // again — they explicitly resized the panel and don't want the
        // next AI response to snap it back.
        if resizeStorageKey != nil, Self.savedSize(for: resizeStorageKey!) != nil { return }
        guard let contentView else { return }
        let fittingSize = contentView.fittingSize
        guard fittingSize.width > 0, fittingSize.height > 0 else { return }
        setContentSize(fittingSize)
    }

    /// Persist the *content* size (not the full window frame). Today these
    /// are equal because the panel is `.borderless`, but the borderless
    /// style isn't load-bearing — the moment we add a titlebar / shadow
    /// inset for a future variant the saved frame size would grow by a
    /// few points each launch as we wrote `frame.size` and read back
    /// into `setContentSize`. Storing the content size keeps the two
    /// sides symmetric.
    private func persistSize() {
        guard let key = resizeStorageKey else { return }
        let content = contentRect(forFrameRect: frame).size
        UserDefaults.standard.set(
            ["w": Double(content.width), "h": Double(content.height)],
            forKey: key
        )
    }

    private static func savedSize(for key: String) -> NSSize? {
        guard let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Double],
              let w = dict["w"], let h = dict["h"], w > 80, h > 80
        else { return nil }
        return NSSize(width: w, height: h)
    }
}
