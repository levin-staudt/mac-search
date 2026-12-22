import Carbon
import LauncherCore

@MainActor
final class HotKey {
    private var handler: EventHandlerRef?
    private var reference: EventHotKeyRef?
    private var registered: Shortcut?
    var onPress: () -> Void = {}

    func register(_ shortcut: Shortcut) -> Bool {
        if let registered, registered.keyCode == shortcut.keyCode, registered.modifiers == shortcut.modifiers {
            return true
        }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                      key.signature == 0x41505348 else { return OSStatus(eventNotHandledErr) }
                MainActor.assumeIsolated {
                    Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().onPress()
                }
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }
        var newKey: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x41505348, id: UInt32(shortcut.keyCode))
        guard RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), id,
                                  GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &newKey) == noErr else { return false }
        if let reference { UnregisterEventHotKey(reference) }
        registered = shortcut
        reference = newKey
        return true
    }

    func stop() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        registered = nil
        reference = nil
        handler = nil
    }
}
