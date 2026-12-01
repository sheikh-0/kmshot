import AppKit
import Carbon.HIToolbox

/// How a finished recording is saved.
enum VideoFormat: String, CaseIterable {
    case gif, mp4, mov

    var label: String {
        switch self {
        case .gif: return "GIF (animated image)"
        case .mp4: return "MP4 (H.264 video)"
        case .mov: return "MOV (H.264 video)"
        }
    }

    var shortLabel: String { rawValue.uppercased() }
    var fileExtension: String { rawValue }
}

/// A global keyboard shortcut in Carbon terms, plus the key's display name.
struct Shortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String

    var display: String { Self.symbols(for: modifiers) + key }

    /// A global shortcut needs ⌘, ⌃ or ⌥; Shift alone would swallow typing.
    var isUsableGlobally: Bool { modifiers & UInt32(cmdKey | controlKey | optionKey) != 0 }

    /// Modifier symbols in Apple's canonical order: ⌃⌥⇧⌘.
    static func symbols(for carbon: UInt32) -> String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { carbon & UInt32($0.0) != 0 }
            .map(\.1)
            .joined()
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }

    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// Display name for a key, or nil for keys that can't be shown (e.g. bare modifiers).
    static func keyName(keyCode: Int, characters: String?) -> String? {
        if let named = namedKeys[keyCode] { return named }
        guard let characters, let scalar = characters.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              !CharacterSet.whitespacesAndNewlines.contains(scalar) else { return nil }
        return characters.uppercased()
    }
}

/// User preferences, persisted in UserDefaults. Posts `didChange` on writes.
enum Settings {
    static let didChange = Notification.Name("KMshotSettingsDidChange")

    private enum Key {
        static let delay = "captureDelaySeconds"
        static let format = "videoFormat"
        static let folder = "saveFolderPath"
        static let screenshot = "screenshotShortcut"
        static let recording = "recordingShortcut"
    }

    private static var defaults: UserDefaults { .standard }

    static var captureDelay: Int {
        get { clampDelay(defaults.object(forKey: Key.delay) as? Int ?? Config.defaultCaptureDelay) }
        set { write(clampDelay(newValue), Key.delay) }
    }

    static var videoFormat: VideoFormat {
        get { defaults.string(forKey: Key.format).flatMap(VideoFormat.init(rawValue:)) ?? Config.defaultVideoFormat }
        set { write(newValue.rawValue, Key.format) }
    }

    static var saveFolder: URL {
        get {
            defaults.string(forKey: Key.folder).map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? Config.defaultSaveFolder
        }
        set { write(newValue.path, Key.folder) }
    }

    static var screenshotShortcut: Shortcut {
        get { shortcut(Key.screenshot) ?? Config.defaultScreenshotShortcut }
        set { write(try? JSONEncoder().encode(newValue), Key.screenshot) }
    }

    static var recordingShortcut: Shortcut {
        get { shortcut(Key.recording) ?? Config.defaultRecordingShortcut }
        set { write(try? JSONEncoder().encode(newValue), Key.recording) }
    }

    static func clampDelay(_ seconds: Int) -> Int { min(max(seconds, 0), Config.maxCaptureDelay) }

    private static func shortcut(_ key: String) -> Shortcut? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }

    private static func write(_ value: Any?, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

/// Names and locations of recording files.
enum RecordingFiles {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter
    }()

    /// "KMshot 2026-12-01 at 14.03.22", like Screenshot.app's naming.
    static func baseName(for date: Date) -> String { "KMshot \(formatter.string(from: date))" }

    /// First free "<base>.<ext>", "<base> (2).<ext>", ... in `folder`.
    static func uniqueURL(in folder: URL, baseName: String, fileExtension: String,
                          exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        var candidate = folder.appendingPathComponent("\(baseName).\(fileExtension)")
        var n = 2
        while exists(candidate) {
            candidate = folder.appendingPathComponent("\(baseName) (\(n)).\(fileExtension)")
            n += 1
        }
        return candidate
    }

    /// Scratch file for the raw recording; deleted after export or discard.
    static func temporaryRecordingURL() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KMshot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recording-\(UUID().uuidString).mov")
    }
}
