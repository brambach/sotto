import CoreAudio
import Foundation

struct AudioInput: Identifiable, Equatable, Sendable {
    // A UID survives reconnects. Core Audio can reuse a numeric device ID.
    let id: String
    let deviceID: AudioDeviceID
    let name: String
    let transport: UInt32

    var bluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    static func available() -> [Self] {
        let devices = (try? AudioHardwareSystem.shared.devices) ?? []
        return devices.compactMap { device -> Self? in
            guard (try? device.isAlive) == true, (try? device.isHidden) != true,
                  let channels = try? device.inputStreamConfiguration,
                  channels.contains(where: { $0.mNumberChannels > 0 }),
                  let uid = try? device.uid, !uid.isEmpty, let name = try? device.name else { return nil }
            return Self(id: uid, deviceID: device.id, name: name,
                        transport: (try? device.transportType) ?? kAudioDeviceTransportTypeUnknown)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func select(from inputs: [Self], uid: String?) -> Self? {
        if let uid { return inputs.first { $0.id == uid } }
        // Virtual and aggregate devices can conceal a Bluetooth input.
        let wired = [kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt,
                     kAudioDeviceTransportTypePCI, kAudioDeviceTransportTypeFireWire]
        return inputs.first { wired.contains($0.transport) }
            ?? inputs.first { $0.transport == kAudioDeviceTransportTypeBuiltIn }
    }
}
