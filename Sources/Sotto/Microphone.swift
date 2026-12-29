import AVFoundation
import Accelerate
import CoreAudio
import Synchronization

// The conversion queue owns the converter. Only the PCM buffer and meter cross threads.
final class Capture: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    private let samples = Mutex(Data())
    private let level = Mutex<Float>(0)

    init(input: AVAudioFormat) throws {
        guard input.sampleRate > 0, input.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let converter = AVAudioConverter(from: input, to: mono) else {
            throw Problem("Choose a microphone in Sotto’s settings and try again.")
        }
        self.converter = converter
        output = mono
    }

    func receive(_ input: AVAudioPCMBuffer) {
        let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * 16_000 / input.format.sampleRate)) + 64
        guard let buffer = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
        let source = OneBuffer(input)
        let status = converter.convert(to: buffer, error: nil) { _, state in
            guard let data = source.take() else {
                state.pointee = .noDataNow
                return nil
            }
            state.pointee = .haveData
            return data
        }
        guard status != .error, let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        var rms: Float = 0
        vDSP_rmsqv(channel, 1, &rms, vDSP_Length(count))
        level.withLock { $0 = rms }
        samples.withLock { data in
            if data.count < 600 * 64_000 {
                data.append(UnsafeBufferPointer(start: channel, count: count))
            }
        }
    }

    func read() -> Data { samples.withLock { $0 } }
    func rms() -> Float { level.withLock { $0 } }

    // AVAudioConverter calls the provider synchronously and may request more than once.
    private final class OneBuffer: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
        func take() -> AVAudioPCMBuffer? {
            defer { buffer = nil }
            return buffer
        }
    }
}

// The HAL callback writes into preallocated slots. Only the serial queue runs
// the sample-rate converter, calculates RMS and grows the recording.
private final class InputBuffers: @unchecked Sendable {
    private let slots: [AVAudioPCMBuffer]
    private let read = Atomic<Int>(0)
    private let write = Atomic<Int>(0)
    private let queue = DispatchQueue(label: "Sotto.audio.convert", qos: .userInitiated)
    private let signal: DispatchSourceUserDataAdd
    private let receive: @Sendable (AVAudioPCMBuffer) -> Void
    let failed = Atomic<Bool>(false)

    init(format: AVAudioFormat, capacity: AVAudioFrameCount,
         receive: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        self.receive = receive
        slots = try (0..<16).map { _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
                throw Problem("Couldn’t prepare the microphone buffer.")
            }
            return buffer
        }
        signal = DispatchSource.makeUserDataAddSource(queue: queue)
        signal.setEventHandler { [weak self] in self?.drain() }
        signal.activate()
    }

    func handler(render: @escaping AURenderBlock) -> AUInputHandler {
        { [self] flags, timestamp, count, bus in
            let index = write.load(ordering: .relaxed)
            let next = (index + 1) % slots.count
            let slot = slots[index]
            guard count <= slot.frameCapacity, next != read.load(ordering: .acquiring) else {
                failed.store(true, ordering: .releasing)
                return
            }
            slot.frameLength = count
            guard render(flags, timestamp, count, bus, slot.mutableAudioBufferList, nil) == noErr else {
                failed.store(true, ordering: .releasing)
                return
            }
            write.store(next, ordering: .releasing)
            signal.add(data: 1)
        }
    }

    private func drain() {
        var index = read.load(ordering: .relaxed)
        while index != write.load(ordering: .acquiring) {
            receive(slots[index])
            index = (index + 1) % slots.count
            read.store(index, ordering: .releasing)
        }
    }

    func finish() {
        signal.cancel()
        queue.sync { drain() }
    }
}

final class HALInput {
    private let unit: AUAudioUnit
    private let input: AudioInput
    private var buffers: InputBuffers?
    let format: AVAudioFormat
    var deviceID: AudioDeviceID { unit.deviceID }
    var running: Bool { unit.isRunning }

    init(_ input: AudioInput) throws {
        self.input = input
        let description = AudioComponentDescription(componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput, componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0)
        let unit = try AUAudioUnit(componentDescription: description)
        // Select the hardware before allocating resources or starting any I/O.
        unit.isOutputEnabled = false
        unit.isInputEnabled = true
        try unit.setDeviceID(input.deviceID)
        let rate = unit.inputBusses[1].format.sampleRate
        guard unit.deviceID == input.deviceID, unit.isInputEnabled, !unit.isOutputEnabled,
              rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
            throw Problem("Couldn’t open \(input.name). Choose another microphone in Sotto.")
        }
        try unit.outputBusses[1].setFormat(format)
        self.format = format
        self.unit = unit
    }

    private var sameDevice: Bool {
        let device = AudioHardwareDevice(id: input.deviceID)
        return unit.deviceID == input.deviceID && (try? device.isAlive) == true
            && (try? device.uid) == input.id && (try? device.nominalSampleRate) == format.sampleRate
    }

    var healthy: Bool {
        running && sameDevice && buffers?.failed.load(ordering: .acquiring) == false
    }

    func start(receive: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        guard buffers == nil, sameDevice else { throw Problem("The selected microphone is unavailable.") }
        let buffers = try InputBuffers(format: format, capacity: max(4096, unit.maximumFramesToRender),
                                       receive: receive)
        self.buffers = buffers
        do {
            unit.inputHandler = buffers.handler(render: unit.renderBlock)
            try unit.allocateRenderResources()
            guard sameDevice else { throw Problem("The microphone changed. Try again.") }
            try unit.startHardware()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        guard let buffers else { return }
        unit.stopHardware()
        unit.inputHandler = nil
        unit.deallocateRenderResources()
        buffers.finish()
        self.buffers = nil
    }

    deinit { stop() }
}

protocol Recording: Actor {
    func start(uid: String?, changed: @escaping @Sendable () -> Void) throws -> Capture
    func stop() -> Data
}

actor Microphone: Recording {
    private var hardware: HALInput?
    private var capture: Capture?
    private var monitor: Task<Void, Never>?

    func start(uid: String?, changed: @escaping @Sendable () -> Void) throws -> Capture {
        guard let device = AudioInput.select(from: AudioInput.available(), uid: uid) else {
            throw Problem(uid == nil ? "Connect a wired mic or choose an input in Sotto’s settings."
                          : "Reconnect your microphone or choose another in Sotto’s settings.")
        }
        let hardware = try HALInput(device)
        let capture = try Capture(input: hardware.format)
        try hardware.start { capture.receive($0) }
        self.hardware = hardware
        self.capture = capture
        monitor = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
                if self.hardware?.healthy != true {
                    changed()
                    return
                }
            }
        }
        return capture
    }

    func stop() -> Data {
        monitor?.cancel()
        monitor = nil
        hardware?.stop()
        hardware = nil
        let data = capture?.read() ?? Data()
        capture = nil
        return data
    }
}
