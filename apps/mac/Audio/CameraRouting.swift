import AVFoundation
import AppKit
import CoreMediaIO

/// AVFoundation identifies available cameras. Core Media I/O owns the default
/// input for apps that follow it. Neither discovery nor routing opens a stream.
@MainActor
final class CameraRouting: AudioRouting {
    private let system = CMIOObjectID(kCMIOObjectSystemObject)
    private lazy var discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera],
        mediaType: .video, position: .unspecified)
    private var listeners: [Int: CMIOObjectPropertyListenerBlock] = [:]
    private var wakeObserver: NSObjectProtocol?
    private var suspensions: [NSKeyValueObservation] = []
    private var notify: (@MainActor @Sendable (AudioUpdate) -> Void)?

    func read() throws -> [AudioDirection: [AudioDevice]] {
        let cameras = discovery.devices
        // Closing the lid can suspend a camera without removing the device.
        if let notify {
            suspensions = cameras.map { camera in
                camera.observe(\.isSuspended) { @Sendable _, _ in
                    Task { @MainActor in notify(.devicesChanged) }
                }
            }
        }
        guard !cameras.isEmpty else { return [.camera: []] }
        guard let current = value(system, kCMIOHardwarePropertyDefaultInputDevice) else {
            throw AudioRoutingError.switchFailed(.camera)
        }
        let devices = cameras.compactMap { camera -> AudioDevice? in
            guard let object = resolve(camera) else { return nil }
            return AudioDevice(
                id: camera.uniqueID, name: camera.localizedName,
                symbol: camera.isContinuityCamera ? "iphone" : "video",
                isCurrent: object == current, isConnected: !camera.isSuspended)
        }
        return [.camera: devices]
    }

    func select(_ id: String, for direction: AudioDirection) throws {
        var property = address(kCMIOHardwarePropertyDefaultInputDevice)
        var writable = DarwinBoolean(false)
        guard direction == .camera,
            CMIOObjectIsPropertySettable(system, &property, &writable) == noErr, writable.boolValue
        else { throw AudioRoutingError.switchFailed(.camera) }
        guard let camera = discovery.devices.first(where: { $0.uniqueID == id }),
            !camera.isSuspended, var object = resolve(camera)
        else { throw AudioRoutingError.disconnected }
        let size = UInt32(MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectSetPropertyData(system, &property, 0, nil, size, &object) == noErr else {
            throw AudioRoutingError.switchFailed(.camera)
        }
    }

    func observe(_ notify: @escaping @MainActor @Sendable (AudioUpdate) -> Void) throws {
        stop()
        let changes: [(Int, AudioUpdate)] = [
            (kCMIOHardwarePropertyDefaultInputDevice, .defaultsChanged),
            (kCMIOHardwarePropertyDevices, .devicesChanged),
        ]
        for (key, event) in changes {
            var property = address(key)
            let block: CMIOObjectPropertyListenerBlock = { _, _ in
                Task { @MainActor in notify(event) }
            }
            let status = CMIOObjectAddPropertyListenerBlock(system, &property, .main, block)
            guard status == noErr else {
                stop()
                throw AudioRoutingError.listener(status)
            }
            listeners[key] = block
        }
        self.notify = notify
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in notify(.devicesChanged) }
        }
    }

    func stop() {
        for (key, block) in listeners {
            var property = address(key)
            CMIOObjectRemovePropertyListenerBlock(system, &property, .main, block)
        }
        listeners.removeAll()
        suspensions.removeAll()
        notify = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    isolated deinit { stop() }

    private func address(
        _ key: Int, _ scope: Int = kCMIOObjectPropertyScopeGlobal
    ) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: UInt32(key), mScope: UInt32(scope), mElement: UInt32(kCMIOObjectPropertyElementMain))
    }

    private func value(
        _ object: CMIOObjectID, _ key: Int, _ scope: Int = kCMIOObjectPropertyScopeGlobal
    ) -> UInt32? {
        var property = address(key, scope)
        var result: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        guard CMIOObjectGetPropertyData(object, &property, 0, nil, size, &used, &result) == noErr,
            used == size
        else { return nil }
        return result
    }

    // A UID survives reconnection. The numeric object ID may have been recycled.
    private func resolve(_ camera: AVCaptureDevice) -> CMIOObjectID? {
        guard camera.isConnected, !camera.uniqueID.isEmpty else { return nil }
        var uid = camera.uniqueID as CFString
        var object = CMIOObjectID(kCMIOObjectUnknown)
        var property = address(kCMIOHardwarePropertyDeviceForUID)
        let status = withUnsafeMutablePointer(to: &uid) { input in
            withUnsafeMutablePointer(to: &object) { output in
                var translation = AudioValueTranslation(
                    mInputData: input, mInputDataSize: UInt32(MemoryLayout<CFString>.size),
                    mOutputData: output, mOutputDataSize: UInt32(MemoryLayout<CMIOObjectID>.size))
                var used: UInt32 = 0
                let size = UInt32(MemoryLayout<AudioValueTranslation>.size)
                return CMIOObjectGetPropertyData(system, &property, 0, nil, size, &used, &translation)
            }
        }
        guard status == noErr, object != kCMIOObjectUnknown,
            value(object, kCMIODevicePropertyDeviceIsAlive) == 1,
            value(object, kCMIODevicePropertyDeviceCanBeDefaultDevice, kCMIODevicePropertyScopeInput) == 1
        else { return nil }
        return object
    }
}
