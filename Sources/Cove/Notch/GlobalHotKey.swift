import AppKit
import Carbon.HIToolbox

/// Carbon RegisterEventHotKey ile genel kısayol. Erişilebilirlik izni gerektirmez;
/// kısayol başka uygulamaya gitmez (yalnız bu tuş birleşimi tutulur).
@MainActor
final class GlobalHotKey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handlerInstalled = false
    private static let signature: OSType = 0x436F_7665   // "Cove"

    private let id: UInt32
    private let keyCode: UInt32
    private let modifiers: UInt32
    private var ref: EventHotKeyRef?

    var isRegistered: Bool { ref != nil }

    /// `modifiers`: Carbon değiştiricileri (ör. `UInt32(optionKey)`)
    init(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.id = id; self.keyCode = keyCode; self.modifiers = modifiers
        Self.actions[id] = action
    }

    func register() {
        guard ref == nil else { return }
        Self.installHandler()
        var hotRef: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &hotRef)
        if status == noErr { ref = hotRef }
    }

    func unregister() {
        guard let ref else { return }
        UnregisterEventHotKey(ref)
        self.ref = nil
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard status == noErr, hk.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
            let id = hk.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { GlobalHotKey.actions[id]?() }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
