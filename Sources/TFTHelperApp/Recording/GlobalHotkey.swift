import Carbon
import Foundation
import TFTHelperCore

private func tfTHotKeyCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard event != nil, let userData else { return noErr }
    let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async {
        hotkey.handler?()
    }
    return noErr
}

/// Silent Carbon global hotkey (⌘⇧M) with no overlay or popup.
final class GlobalHotkey {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var handler: (() -> Void)?

    init?(
        keyCode: UInt32 = UInt32(kVK_ANSI_M),
        modifiers: UInt32 = UInt32(cmdKey | shiftKey)
    ) {
        let hotKeyID = EventHotKeyID(signature: OSType(0x54465448), id: 1)
        var hotKeyRef: EventHotKeyRef?
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard registerStatus == noErr, let hotKeyRef else { return nil }
        self.hotKeyRef = hotKeyRef

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var eventHandlerRef: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            tfTHotKeyCallback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
        guard installStatus == noErr else {
            _ = UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
            return nil
        }
        self.eventHandlerRef = eventHandlerRef
    }

    deinit {
        if let hotKeyRef {
            _ = UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            _ = RemoveEventHandler(eventHandlerRef)
        }
    }
}
