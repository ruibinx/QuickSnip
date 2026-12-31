import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32

    static let standard = Shortcut(code: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey))
    static var preferred: Shortcut {
        UserDefaults.standard.data(forKey: "shortcut")
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    static let alternatives = [
        Shortcut(code: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | optionKey)),
        Shortcut(code: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey | cmdKey))
    ]
    static let labels = [
        0:"A", 1:"S", 2:"D", 3:"F", 4:"H", 5:"G", 6:"Z", 7:"X", 8:"C", 9:"V",
        11:"B", 12:"Q", 13:"W", 14:"E", 15:"R", 16:"Y", 17:"T", 18:"1", 19:"2",
        20:"3", 21:"4", 22:"6", 23:"5", 25:"9", 26:"7", 28:"8", 29:"0", 31:"O",
        32:"U", 34:"I", 35:"P", 37:"L", 38:"J", 40:"K", 45:"N", 46:"M", 49:"空格"
    ]

    init(code: UInt32, modifiers: UInt32) {
        self.code = code
        self.modifiers = modifiers
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard Self.labels[Int(event.keyCode)] != nil,
              flags.contains(.control) || flags.contains(.option) || flags.contains(.command)
        else { return nil }
        var mask = 0
        if flags.contains(.command) { mask |= cmdKey }
        if flags.contains(.option) { mask |= optionKey }
        if flags.contains(.control) { mask |= controlKey }
        if flags.contains(.shift) { mask |= shiftKey }
        self.init(code: UInt32(event.keyCode), modifiers: UInt32(mask))
    }

    var label: String {
        var result = ""
        for (mask, text) in [(controlKey,"⌃"), (optionKey,"⌥"), (shiftKey,"⇧"), (cmdKey,"⌘")] {
            if modifiers & UInt32(mask) != 0 { result += text }
        }
        return result + (Self.labels[Int(code)] ?? "?")
    }
}

final class GlobalShortcut {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var current: Shortcut?
    var onPress: (() -> Void)?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x51534E50 else { return OSStatus(eventNotHandledErr) }
            owner.onPress?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ shortcut: Shortcut) -> Bool {
        if current == shortcut { return true }
        var next: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x51534E50, id: shortcut.code | (shortcut.modifiers << 8))
        guard handler != nil, RegisterEventHotKey(shortcut.code, shortcut.modifiers, id,
                    GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &next) == noErr else { return false }
        if let key { UnregisterEventHotKey(key) }
        key = next
        current = shortcut
        return true
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
