import Foundation
import IOBluetooth

/// IOBluetooth bildirimleri ObjC hedef/seçici ister; bu NSObject köprüsü onları @MainActor DeviceMonitor'a iletir.
/// IOBluetooth bildirimleri ana run loop'ta teslim edilir.
final class BluetoothBridge: NSObject {
    private weak var monitor: DeviceMonitor?
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]

    @MainActor init(monitor: DeviceMonitor) {
        self.monitor = monitor
        super.init()
    }

    @MainActor func registerConnect() {
        guard connectNotification == nil else { return }
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    @MainActor func watchDisconnect(of device: IOBluetoothDevice) {
        let id = DeviceMonitor.deviceID(device)
        guard disconnectNotifications[id] == nil else { return }
        if let note = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:))) {
            disconnectNotifications[id] = note
        }
    }

    @MainActor func forgetDisconnect(id: String) {
        disconnectNotifications.removeValue(forKey: id)?.unregister()
    }

    @MainActor func unregisterAll() {
        connectNotification?.unregister(); connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
    }

    @objc func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        onMain { [weak self] in self?.monitor?.handleConnect(device) }
    }

    @objc func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        onMain { [weak self] in self?.monitor?.handleDisconnect(device) }
    }

    private func onMain(_ body: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { body() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
        }
    }
}
