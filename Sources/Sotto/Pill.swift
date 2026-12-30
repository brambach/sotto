import Accessibility
import AppKit
import SwiftUI

@MainActor
final class Pill {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 232, height: 84),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let face = Face()
    private var feedback = PillFeedback()
    private var pending: Task<Void, Never>?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: CapsuleView(face: face))
        host.sizingOptions = []
        panel.contentView = host
    }

    func show(on display: NSScreen? = nil, style: GlassStyle = .system, rms: @escaping @MainActor () -> Float) {
        let screen = display ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let screen {
            let frame = screen.visibleFrame
            let y = max(screen.frame.minY, frame.minY + 18 - (panel.frame.height - 32) / 2)
            panel.setFrameOrigin(NSPoint(x: round(frame.midX - panel.frame.width / 2), y: y))
        }
        face.style = style
        face.meter.start(rms)
        update(.show)
    }

    #if SCREENSHOTS
    func previewAccessibility() { face.accessibilityPreview = true }

    func previewSlowTranscription() {
        face.meter.stop()
        update(.previewSlow)
    }
    #endif

    func transcribing() {
        face.meter.stop()
        update(.release)
    }

    // The editor may never confirm. Dictation still plays the cue if it does.
    func awaitConfirmation() { update(.posted) }
    func pasted() { update(.confirmed) }

    func hide(failure: String? = nil) {
        face.meter.stop()
        update(.hide(failure))
    }

    private func update(_ event: PillFeedback.Event) {
        let previous = feedback.timer
        feedback.handle(event, at: .now)
        if face.state != feedback.state {
            face.state = feedback.state
            if face.state == .idle {
                panel.orderOut(nil)
            } else {
                panel.orderFrontRegardless()
                if face.state != .listening, NSWorkspace.shared.isVoiceOverEnabled {
                    AccessibilityNotification.Announcement(face.state.label).post()
                }
            }
        }

        guard previous !== feedback.timer else { return }
        pending?.cancel()
        pending = nil
        guard let timer = feedback.timer else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(until: timer.deadline, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.update(.elapsed(timer))
        }
    }
}

struct PillFeedback {
    typealias Instant = ContinuousClock.Instant

    enum State: Equatable {
        case idle, listening, processing, error(String)

        var width: CGFloat {
            switch self {
            case .idle, .listening, .processing: 96
            case .error: 166
            }
        }
        var label: String {
            switch self {
            case .idle: ""
            case .listening: "Listening"
            case .processing: "Transcribing"
            case .error(let message): message
            }
        }
    }

    enum Event {
        case show, release, posted, confirmed, hide(String?), elapsed(Transition)
        #if SCREENSHOTS
        case previewSlow
        #endif
    }

    final class Transition {
        let deadline: Instant
        let next: State

        init(_ next: State, at deadline: Instant) {
            self.next = next
            self.deadline = deadline
        }
    }

    private(set) var state = State.idle
    private(set) var timer: Transition?
    private var visibleUntil: Instant?

    mutating func handle(_ event: Event, at now: Instant) {
        switch event {
        case .show:
            state = .listening
            timer = nil
        case .release:
            guard state == .listening else { return }
            state = .idle
            timer = Transition(.processing, at: now + .milliseconds(500))
        case .posted:
            guard state == .processing || timer?.next == .processing else { return }
            finish(at: now)
        case .confirmed:
            // A late confirmation can only finish a paste that's already been posted.
            guard state == .processing, timer?.next == .idle else { return }
            finish(at: now)
        case .hide(let failure?):
            state = .error(failure)
            timer = Transition(.idle, at: now + .milliseconds(2100))
        case .hide(nil):
            finish(at: now)
        case .elapsed(let fired):
            guard fired === timer, now >= fired.deadline else { return }
            state = fired.next
            timer = nil
            // Count from the actual reveal in case the main thread was busy.
            if state == .processing { visibleUntil = now + .milliseconds(300) }
        #if SCREENSHOTS
        case .previewSlow:
            state = .processing
            visibleUntil = nil
            timer = nil
        #endif
        }
    }

    private mutating func finish(at now: Instant) {
        if state == .processing, let visibleUntil, now < visibleUntil {
            // A reply just after the threshold shouldn't flash the dots for a frame.
            if timer == nil { timer = Transition(.idle, at: visibleUntil) }
        } else {
            state = .idle
            timer = nil
        }
    }
}

@MainActor @Observable
private final class Face {
    #if SCREENSHOTS
    var accessibilityPreview = false
    #else
    let accessibilityPreview = false
    #endif
    var style = GlassStyle.system
    let meter = VoiceMeter()
    var state = PillFeedback.State.idle
}

private struct CapsuleView: View {
    let face: Face
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let state = face.state
        let still = reduceMotion || face.accessibilityPreview
        let opaque = reduceTransparency || face.accessibilityPreview
        ZStack {
            switch state {
            case .listening, .idle:
                MeterHost(view: face.meter, still: still, opaque: opaque || contrast == .increased)
                    .frame(width: 136, height: 72)
            case .processing:
                Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
                    #if !SCREENSHOTS
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !still)
                    #endif
            case .error(let message):
                Label(message, systemImage: "exclamationmark.circle")
            }
        }
        .font(.system(.callout, weight: .medium))
        .fixedSize()
        .frame(width: state.width, height: 32)
        .sottoGlass(face.style, in: Capsule(), opaque: opaque)
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        .opacity(state == .idle ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.label)
        .accessibilityHidden(state == .idle)
    }
}

private struct MeterHost: NSViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    let view: VoiceMeter
    let still: Bool
    let opaque: Bool

    func makeNSView(context: Context) -> VoiceMeter { view }
    func updateNSView(_ view: VoiceMeter, context: Context) {
        view.configure(still: still, opaque: opaque, dark: scheme == .dark)
    }
}

// Only layer bounds and opacity change while the mic is live. Neither the glass
// nor SwiftUI needs to do layout for each sample.
@MainActor
private final class VoiceMeter: NSView {
    private let glow = CALayer()
    private let bars = (0..<11).map { _ in CALayer() }
    private let peaks: [CGFloat] = [15, 10, 13, 7, 5, 2.5]
    private var levels = [CGFloat](repeating: 0, count: 6)
    private var timer: Timer?
    private var input: (@MainActor () -> Float)?
    private var still = false

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 136, height: 72))
        wantsLayer = true
        glow.frame = bounds
        glow.contents = Self.rim()
        layer?.addSublayer(glow)
        for (index, bar) in bars.enumerated() {
            bar.position = CGPoint(x: CGFloat(index - 5) * 5 + 68, y: 36)
            bar.cornerRadius = 1.25
            bar.opacity = 1 - Float(abs(index - 5)) * 0.035
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    func start(_ rms: @escaping @MainActor () -> Float) {
        input = rms
        levels = levels.map { _ in 0 }
        updateTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        input = nil
    }

    func configure(still: Bool, opaque: Bool, dark: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ink = (dark ? NSColor.white : NSColor.black).cgColor
        for bar in bars { bar.backgroundColor = ink }
        CATransaction.commit()
        glow.isHidden = opaque
        guard self.still != still else { return }
        self.still = still
        updateTimer()
    }

    private func updateTimer() {
        timer?.invalidate()
        guard input != nil else { return }
        tick()
        guard !still else { return }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let rms = CGFloat(input?() ?? 0)
        let level = min(1, max(0, (20 * log10(max(0.0001, rms)) + 52) / 33))
        let envelope = levels[0] + (level - levels[0]) * (level > levels[0] ? 0.64 : 0.23)
        levels.insert(envelope, at: 0)
        levels.removeLast()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.opacity = still ? 0.12 : Float(0.035 + 0.24 * envelope)
        for (i, bar) in bars.enumerated() {
            let distance = abs(i - 5)
            let amplitude = still ? 0.72 : levels[distance]
            let height = 2.5 + amplitude * peaks[distance]
            bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: height)
        }
        CATransaction.commit()
    }

    // Rasterize the feathered light once at Retina resolution. The system draws the material.
    private static func rim() -> CGImage? {
        let palette = [0x8ac6d5, 0x99bce8, 0xb5b2db]
        let width = 272, height = 144
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for row in 0..<height {
            let y = (Double(row) + 0.5) / 2 - 36
            for col in 0..<width {
                let x = (Double(col) + 0.5) / 2 - 68
                let d = hypot(max(0, abs(x) - 32), y) - 15.4
                let light = 0.7 * exp(-d * d / 0.55) + 0.24 * exp(-d * d / 6)
                let alpha = min(1, light * (0.68 + 0.3 * sin(x / 15 + y / 14)))
                let position = min(1.99, max(0, (x + 48 + y * 0.55) / 48))
                let i = Int(position)
                let fraction = position - Double(i)
                let base = (row * width + col) * 4
                for channel in 0..<3 {
                    let bit = 16 - 8 * channel
                    let a = Double(palette[i] >> bit & 255)
                    let b = Double(palette[i + 1] >> bit & 255)
                    pixels[base + channel] = UInt8((a + fraction * (b - a)) * alpha)
                }
                pixels[base + 3] = UInt8(255 * alpha)
            }
        }
        return context.makeImage()
    }
}
