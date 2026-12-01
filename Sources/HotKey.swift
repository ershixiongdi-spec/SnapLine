import Carbon.HIToolbox
import AppKit

/// 全局快捷键（Carbon 注册，不需要辅助功能权限）
final class GlobalHotKey {
    static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false
    private static var refs: [EventHotKeyRef] = []

    static let controlOptionT = UInt32(1)
    static let controlOptionS = UInt32(2)
    static let controlOptionB = UInt32(3)

    static func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(event,
                                           EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID),
                                           nil,
                                           MemoryLayout<EventHotKeyID>.size,
                                           nil,
                                           &hkID)
            guard status == noErr else { return status }
            GlobalHotKey.actions[hkID.id]?()
            return noErr
        }, 1, &spec, nil, nil)
    }

    static func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        install()
        actions[id] = action
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x50524350), id: id) // 'PRCP'
        RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        if let ref { refs.append(ref) }
    }

    // 常用键位（Carbon 虚拟键码）
    static let keyT: UInt32 = 17      // T
    static let keyS: UInt32 = 1       // S
    static let keyB: UInt32 = 11      // B
    static let modControl: UInt32 = UInt32(controlKey)
    static let modOption: UInt32 = UInt32(optionKey)
    static let modShift: UInt32 = UInt32(shiftKey)
    static let modCommand: UInt32 = UInt32(cmdKey)
}
