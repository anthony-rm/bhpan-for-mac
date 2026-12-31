import AppKit
import Carbon.HIToolbox

final class GlobalHotkey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    /// Maps the config preset name to a Carbon key code + modifier mask.
    static func spec(for preset: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        switch preset {
        case "opt+cmd+b": return (UInt32(kVK_ANSI_B), UInt32(cmdKey | optionKey))
        case "opt+cmd+space": return (UInt32(kVK_Space), UInt32(cmdKey | optionKey))
        case "ctrl+cmd+b": return (UInt32(kVK_ANSI_B), UInt32(cmdKey | controlKey))
        default: return nil
        }
    }

    func register(preset: String, action: @escaping () -> Void) {
        unregister()
        guard let spec = Self.spec(for: preset) else { return }
        self.action = action
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let helper = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
            helper.fire()
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
        guard status == noErr else {
            unregister()
            return
        }
        let hotKeyID = EventHotKeyID(signature: OSType(0x4248504E), id: 1)
        let registered = RegisterEventHotKey(spec.keyCode, spec.modifiers, hotKeyID,
                                             GetApplicationEventTarget(), 0, &hotKeyRef)
        if registered != noErr {
            unregister()
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        action = nil
    }

    fileprivate func fire() {
        action?()
    }
}
