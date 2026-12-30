import AppKit
import CoreAudio

enum AudioUpdate {
    case defaultsChanged
    case devicesChanged
    case serviceRestarted
}

@MainActor
protocol AudioRouting: AnyObject {
    func read() throws -> [AudioDirection: [AudioDevice]]
    func select(_ id: String, for direction: AudioDirection) throws
    func observe(_ notify: @escaping @MainActor @Sendable (AudioUpdate) -> Void) throws
    func stop()
}

/// No audio streams or taps. Only inspect devices and change the default routes.
@MainActor
final class CoreAudioRouting: AudioRouting {
    private let system = AudioHardwareSystem.shared
    private var listeners: [AudioObjectPropertySelector: AudioObjectPropertyListenerBlock] = [:]
    private var wakeObserver: NSObjectProtocol?

    func read() throws -> [AudioDirection: [AudioDevice]] {
        let input = try system.defaultInputDevice?.id
        let output = try system.defaultOutputDevice?.id
        var results: [AudioDirection: [AudioDevice]] = [:]
        for device in try system.devices {
            // A device can disappear between enumeration and property access.
            guard (try? device.isAlive) == true, (try? device.isHidden) != true,
                let id = try? device.uid, !id.isEmpty,
                let name = try? device.name, !name.isEmpty
            else { continue }
            let transport = (try? device.transportType) ?? kAudioDeviceTransportTypeUnknown
            if (try? device.canBeDefaultInputDevice) == true {
                results[.input, default: []].append(
                    AudioDevice(
                        id: id, name: name, symbol: symbol(for: .input, transport: transport),
                        isCurrent: device.id == input
                    ))
            }
            if (try? device.canBeDefaultOutputDevice) == true {
                results[.output, default: []].append(
                    AudioDevice(
                        id: id, name: name, symbol: symbol(for: .output, transport: transport),
                        isCurrent: device.id == output
                    ))
            }
        }
        return results
    }

    func select(_ id: String, for direction: AudioDirection) throws {
        // HAL object IDs can be recycled. Resolve the UID again just before switching.
        guard let device = try system.device(forUID: id), try device.isAlive else {
            throw AudioRoutingError.disconnected
        }
        switch direction {
        case .input: try system.setDefaultInputDevice(device)
        case .output: try system.setDefaultOutputDevice(device)
        case .camera: throw AudioRoutingError.disconnected
        }
    }

    func observe(_ notify: @escaping @MainActor @Sendable (AudioUpdate) -> Void) throws {
        stop()
        let changes: [(AudioObjectPropertySelector, AudioUpdate)] = [
            (kAudioHardwarePropertyDefaultInputDevice, .defaultsChanged),
            (kAudioHardwarePropertyDefaultOutputDevice, .defaultsChanged),
            (kAudioHardwarePropertyDevices, .devicesChanged),
            (kAudioHardwarePropertyServiceRestarted, .serviceRestarted),
        ]
        for (selector, event) in changes {
            var address = PropertyAddress(selector)
            let block: AudioObjectPropertyListenerBlock = { _, _ in
                Task { @MainActor in notify(event) }
            }
            let status = AudioObjectAddPropertyListenerBlock(system.id, &address, .main, block)
            guard status == noErr else {
                stop()
                throw AudioRoutingError.listener(status)
            }
            listeners[selector] = block
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in notify(.devicesChanged) }
        }
    }

    func stop() {
        for (selector, block) in listeners {
            var address = PropertyAddress(selector)
            AudioObjectRemovePropertyListenerBlock(system.id, &address, .main, block)
        }
        listeners.removeAll()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    isolated deinit { stop() }

    private func symbol(for direction: AudioDirection, transport: UInt32) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeContinuityCaptureWired,
            kAudioDeviceTransportTypeContinuityCaptureWireless:
            return "iphone"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate:
            return "waveform.circle"
        default:
            return direction == .input ? "mic" : "speaker.wave.2"
        }
    }
}
