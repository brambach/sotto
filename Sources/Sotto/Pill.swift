import AppKit
import SwiftUI

private enum PillLayout {
    static let width: CGFloat = 152
    static let height: CGFloat = 42
    static let margin: CGFloat = 32
    static let size = NSSize(width: width + 2 * margin, height: height + 2 * margin)
}

@MainActor
final class Pill {
    let panel = NSPanel(contentRect: NSRect(origin: .zero, size: PillLayout.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let meter = Meter()
    private var dismissal: Task<Void, Never>?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: PillFace(meter: meter).environment(\.colorScheme, .dark))
        host.sizingOptions = []
        panel.contentView = host
    }

    func show(on display: NSScreen? = nil, rms: @escaping @MainActor () -> Float) {
        dismissal?.cancel()
        let screen = display ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let screen {
            let frame = screen.visibleFrame
            let y = max(screen.frame.minY, frame.minY + 21 - PillLayout.margin)
            panel.setFrameOrigin(NSPoint(x: round(frame.midX - panel.frame.width / 2), y: y))
        }
        meter.start(rms)
        panel.orderFrontRegardless()
        withAnimation(.spring(duration: 0.32, bounce: 0.23)) { meter.visible = true }
    }

    func transcribing() { meter.working = true }

    func hide(failure: String? = nil) {
        if let failure {
            meter.failure = failure
            dismissal = Task {
                try? await Task.sleep(for: .seconds(1.7))
                if !Task.isCancelled { hide() }
            }
            return
        }
        withAnimation(.easeOut(duration: 0.17)) { meter.visible = false }
        dismissal = Task {
            try? await Task.sleep(for: .milliseconds(170))
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            meter.stop()
        }
    }
}

@Observable @MainActor
private final class Meter {
    var failure: String?
    var visible = false
    var working = false
    var heights = [Double](repeating: 0, count: 19)
    var sweep = -4.0
    private var timer: Timer?
    private var history = [Double](repeating: 0, count: 24)

    func start(_ rms: @escaping @MainActor () -> Float) {
        stop()
        failure = nil
        working = false
        history = history.map { _ in 0 }
        heights = heights.map { _ in 0 }
        sweep = -4
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(Double(rms())) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick(_ rms: Double) {
        let time = ProcessInfo.processInfo.systemUptime
        let level = min(1, max(0, (20 * log10(max(0.0001, rms)) + 52) / 33))
        history.insert(level, at: 0)
        history.removeLast()
        if working { sweep = (sweep + 4 + 0.42).truncatingRemainder(dividingBy: 27) - 4 }
        for i in heights.indices {
            let d = abs(i - 9)
            let pulse = 0.68 + 0.22 * cos(time * 13 - Double(d) * 1.35) + 0.10 * sin(Double(i) * 7.9 - time * 8)
            let goal = working ? 0 : history[2 * d] * (1 - Double(d) * 0.071) * pulse
            heights[i] += (goal - heights[i]) * (goal > heights[i] ? 0.48 : 0.21)
        }
    }
}

private struct PillFace: View {
    let meter: Meter
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.displayScale) var displayScale
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<19, id: \.self) { i in
                let distance = Double(i) - meter.sweep
                let light = meter.working && !reduceMotion ? exp(-distance * distance / 8) : 0
                Capsule()
                    .fill(LinearGradient(colors: [.white, Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 3, height: 3 + 24 * meter.heights[i] + 2 * light)
                    .opacity(meter.working ? 0.44 + 0.56 * light : 1 - Double(abs(i - 9)) * 0.028)
            }
        }
        .opacity(meter.failure == nil ? 1 : 0)
        .frame(width: PillLayout.width, height: PillLayout.height)
        .overlay {
            if let failure = meter.failure { Label(failure, systemImage: "exclamationmark.circle").foregroundStyle(.white) }
        }
        .background(.black.opacity(0.43), in: Capsule())
        .glassEffect(.regular.tint(.black.opacity(0.6)), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1 / displayScale))
        .shadow(color: .black.opacity(0.27), radius: 10, y: 4)
        .scaleEffect(meter.visible || reduceMotion ? 1 : 0.79)
        .opacity(meter.visible ? 1 : 0)
        .padding(PillLayout.margin)
    }
}
