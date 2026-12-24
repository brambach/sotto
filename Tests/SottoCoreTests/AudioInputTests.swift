import AVFoundation
import CoreAudio
import Synchronization
import Testing
@testable import Sotto

private let headset = AudioInput(id: "bt", deviceID: 10, name: "Headset", transport: kAudioDeviceTransportTypeBluetooth)
private let wireless = AudioInput(id: "le", deviceID: 11, name: "Headset", transport: kAudioDeviceTransportTypeBluetoothLE)
private let laptop = AudioInput(id: "mac", deviceID: 12, name: "Mac", transport: kAudioDeviceTransportTypeBuiltIn)
private let usb = AudioInput(id: "usb", deviceID: 13, name: "USB", transport: kAudioDeviceTransportTypeUSB)

@Test func autoSkipsBluetoothAndPrefersWiredHardware() {
    #expect(AudioInput.select(from: [headset, wireless, laptop], uid: nil) == laptop)
    #expect(AudioInput.select(from: [headset, laptop, usb], uid: nil) == usb)
    #expect(AudioInput.select(from: [usb, wireless, laptop], uid: nil) == usb)
}

@Test func autoNeverFallsBackToAnUnverifiedRoute() {
    let virtual = AudioInput(id: "v", deviceID: 14, name: "Mix", transport: kAudioDeviceTransportTypeVirtual)
    let aggregate = AudioInput(id: "a", deviceID: 15, name: "Group", transport: kAudioDeviceTransportTypeAggregate)
    let phone = AudioInput(id: "p", deviceID: 16, name: "Phone", transport: kAudioDeviceTransportTypeContinuityCaptureWired)
    #expect(AudioInput.select(from: [phone, usb, laptop], uid: nil) == usb)
    #expect(AudioInput.select(from: [headset, wireless, phone, virtual, aggregate], uid: nil) == nil)
    #expect(AudioInput.select(from: [], uid: nil) == nil)
}

@Test func manualChoiceUsesPersistentIdentity() {
    let reconnected = AudioInput(id: headset.id, deviceID: 26, name: "Renamed", transport: headset.transport)
    #expect(AudioInput.select(from: [usb, wireless, headset], uid: headset.id) == headset)
    #expect(AudioInput.select(from: [laptop, wireless, reconnected], uid: headset.id) == reconnected)
    #expect(AudioInput.select(from: [laptop, usb], uid: headset.id) == nil)
}

// Opt in on a Mac with mic permission. Count frames without keeping audio.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SOTTO_CHECK_INPUT"] == "1"))
func microphoneRouting() async throws {
    try #require(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
    let system = AudioHardwareSystem.shared
    let inputs = AudioInput.available()
    let automatic = try #require(AudioInput.select(from: inputs, uid: nil))
    let defaultID = try system.defaultInputDevice?.id
    let output = try #require(try system.defaultOutputDevice)
    let rate = try output.nominalSampleRate
    let channels = try output.outputStreamConfiguration.map(\.mNumberChannels)
    let bluetooth = inputs.filter(\.bluetooth).map { AudioHardwareDevice(id: $0.deviceID) }

    func checkRoute() throws {
        #expect(try system.defaultInputDevice?.id == defaultID)
        #expect(try system.defaultOutputDevice?.id == output.id)
        #expect(try output.nominalSampleRate == rate)
        #expect(try output.outputStreamConfiguration.map(\.mNumberChannels) == channels)
        for mic in bluetooth { #expect(try !mic.isRunningInAProcess) }
    }

    print("Auto picked \(automatic.name). Output is \(try output.name).")
    for input in inputs where input == automatic || input.transport == kAudioDeviceTransportTypeBuiltIn {
        try checkRoute()
        let stream = try HALInput(input)
        let frames = Mutex<Int>(0)
        defer { stream.stop() }
        try stream.start { buffer in frames.withLock { $0 += Int(buffer.frameLength) } }
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(100))
            #expect(stream.deviceID == input.deviceID)
            #expect(stream.healthy)
            try checkRoute()
        }
        stream.stop()
        let received = frames.withLock { $0 }
        try await Task.sleep(for: .milliseconds(150))
        #expect(received > 0)
        #expect(received == frames.withLock { $0 })
        #expect(!stream.running)
        #expect(try !AudioHardwareDevice(id: input.deviceID).isRunning)
        try checkRoute()
        print("\(input.name): \(received) frames, output \(rate) Hz \(channels), stopped")
    }
}
