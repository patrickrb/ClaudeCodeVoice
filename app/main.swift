// Voice Controls: a menu bar app for Claude's spoken replies.
// Global hotkeys (Carbon RegisterEventHotKey: no Accessibility permission needed)
// drive ~/.local/bin/tts. Shortcuts are stored in ~/.claude/tts/hotkeys.json.
import AppKit
import Carbon.HIToolbox
import SwiftUI

let home = FileManager.default.homeDirectoryForCurrentUser
let ttsDir = home.appendingPathComponent(".claude/tts")
let python = ttsDir.appendingPathComponent("venv/bin/python")
let ttsScript = home.appendingPathComponent(".local/bin/tts")
let hotkeysFile = ttsDir.appendingPathComponent("hotkeys.json")
let confFile = ttsDir.appendingPathComponent("config")
let agentLabel = "local.voicecontrols"
let agentURL = home.appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")

let voices: [(String, String)] = [
    ("af_heart", "American woman, warm"), ("af_bella", "American woman, bright"),
    ("af_nicole", "American woman, soft"), ("am_michael", "American man, steady"),
    ("am_fenrir", "American man, deep"), ("am_puck", "American man, lively"),
    ("bf_emma", "British woman"), ("bm_george", "British man, formal"),
    ("bm_fable", "British man, light"),
]

// MARK: - Actions and shortcuts

enum Action: String, CaseIterable, Identifiable, Codable {
    case full, podcast, summary, stop, skip, pause, replay, faster, slower, mute
    var id: String { rawValue }
    var title: String {
        switch self {
        case .full: "Read Full Reply"
        case .podcast: "Podcast About This Reply"
        case .summary: "Read Summary"
        case .stop: "Stop"
        case .skip: "Skip to Next Line"
        case .pause: "Pause / Resume"
        case .replay: "Replay Last Reply"
        case .faster: "Faster"
        case .slower: "Slower"
        case .mute: "Mute / Unmute"
        }
    }
    var command: [String] {
        switch self {
        case .full: ["full"]
        case .podcast: ["podcast"]
        case .summary: ["summary"]
        case .stop: ["stop"]
        case .skip: ["skip"]
        case .pause: ["pause"]
        case .replay: ["replay"]
        case .faster: ["faster"]
        case .slower: ["slower"]
        case .mute: ["toggle"]
        }
    }
    var hotKeyID: UInt32 { UInt32(Action.allCases.firstIndex(of: self)! + 1) }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt  // NSEvent.ModifierFlags raw value
    var key: String      // what to show

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }
    var display: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + key
    }
    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }
}

let ctrlOpt = NSEvent.ModifierFlags([.control, .option]).rawValue

final class HotKeys {
    static let shared = HotKeys()
    var handler: ((UInt32) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var installed = false

    func install(_ handler: @escaping (UInt32) -> Void) {
        self.handler = handler
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKeys.shared.handler?(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }

    func register(id: UInt32, _ s: Shortcut) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(s.keyCode, s.carbonModifiers,
                                         EventHotKeyID(signature: OSType(0x5643_544C), id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        return true
    }
}

final class ShortcutStore: ObservableObject {
    static let defaults: [Action: Shortcut] = [
        .full: Shortcut(keyCode: UInt32(kVK_ANSI_F), modifiers: ctrlOpt, key: "F"),
        .podcast: Shortcut(keyCode: UInt32(kVK_ANSI_D), modifiers: ctrlOpt, key: "D"),
        .stop: Shortcut(keyCode: UInt32(kVK_ANSI_S), modifiers: ctrlOpt, key: "S"),
        .skip: Shortcut(keyCode: UInt32(kVK_ANSI_N), modifiers: ctrlOpt, key: "N"),
        .pause: Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: ctrlOpt, key: "P"),
        .replay: Shortcut(keyCode: UInt32(kVK_ANSI_R), modifiers: ctrlOpt, key: "R"),
        .faster: Shortcut(keyCode: UInt32(kVK_ANSI_Equal), modifiers: ctrlOpt, key: "="),
        .slower: Shortcut(keyCode: UInt32(kVK_ANSI_Minus), modifiers: ctrlOpt, key: "-"),
        .mute: Shortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: ctrlOpt, key: "M"),
    ]
    @Published var map: [Action: Shortcut] = [:]
    @Published var problems: [Action: String] = [:]
    var onChange: (() -> Void)?

    init() {
        let raw = (try? Data(contentsOf: hotkeysFile)).flatMap { try? JSONDecoder().decode([String: Shortcut?].self, from: $0) } ?? [:]
        for a in Action.allCases {
            if let saved = raw[a.rawValue] { map[a] = saved } else { map[a] = Self.defaults[a] }  // null = cleared
        }
        save()
    }

    func save() {
        let raw: [String: Shortcut?] = Dictionary(uniqueKeysWithValues: Action.allCases.map { ($0.rawValue, map[$0]) })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(raw) { try? data.write(to: hotkeysFile) }
    }

    func apply() {
        HotKeys.shared.unregisterAll()
        var problems: [Action: String] = [:]
        for a in Action.allCases {
            guard let s = map[a] else { continue }
            if !HotKeys.shared.register(id: a.hotKeyID, s) {
                problems[a] = "\(s.display) is already used by another app"
            }
        }
        self.problems = problems
        let ok = Action.allCases.filter { map[$0] != nil && problems[$0] == nil }.map { "\($0.rawValue)=\(map[$0]!.display)" }
        let line = "\(Date()) registered: \(ok.joined(separator: " ")); failed: \(problems.values.sorted())\n"
        try? line.write(to: ttsDir.appendingPathComponent("voicecontrols.log"), atomically: true, encoding: .utf8)
        onChange?()
    }

    func set(_ a: Action, _ s: Shortcut?) {
        if let s {
            for (other, existing) in map where other != a && existing == s { map[other] = nil }
        }
        map[a] = s
        save()
        apply()
    }

    @Published var recording: Action?
    private var monitor: Any?

    func beginRecording(_ action: Action) {
        finishRecording()
        recording = action
        HotKeys.shared.unregisterAll()  // so pressing an existing shortcut records it instead of firing it
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let action = self.recording else { return e }
            let mods = e.modifierFlags.intersection([.control, .option, .shift, .command])
            if mods.isEmpty && e.keyCode == UInt16(kVK_Escape) { self.finishRecording(); return nil }
            if mods.isEmpty && (e.keyCode == UInt16(kVK_Delete) || e.keyCode == UInt16(kVK_ForwardDelete)) {
                self.map[action] = nil
                self.save()
                self.finishRecording()
                return nil
            }
            if mods.intersection([.control, .option, .command]).isEmpty {
                NSSound.beep()  // needs ⌃, ⌥ or ⌘ so it can't clash with typing
                return nil
            }
            let new = Shortcut(keyCode: UInt32(e.keyCode), modifiers: mods.rawValue, key: keyName(e))
            for (other, existing) in self.map where other != action && existing == new { self.map[other] = nil }
            self.map[action] = new
            self.save()
            self.finishRecording()
            return nil
        }
    }

    func finishRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = nil
        apply()
    }

    func reset() {
        map = Self.defaults
        save()
        apply()
    }
}

// MARK: - Shortcut settings window

func keyName(_ e: NSEvent) -> String {
    let special: [UInt16: String] = [
        49: "Space", 36: "↩", 48: "⇥", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
    if let s = special[e.keyCode] { return s }
    return (e.charactersIgnoringModifiers ?? "?").uppercased()
}

struct RecorderButton: View {
    let action: Action
    @ObservedObject var store: ShortcutStore

    var body: some View {
        let recording = store.recording == action
        Button(action: { recording ? store.finishRecording() : store.beginRecording(action) }) {
            Text(recording ? "Press keys…" : (store.map[action]?.display ?? "None"))
                .font(.system(.body, design: .rounded))
                .frame(minWidth: 110)
        }
        .tint(recording ? .accentColor : nil)
    }
}

struct ShortcutsView: View {
    @ObservedObject var store: ShortcutStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Click a shortcut, then press the new keys. Esc cancels, Delete clears. These work in any app.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Action.allCases) { a in
                    GridRow {
                        Text(a.title)
                        RecorderButton(action: a, store: store)
                        if let p = store.problems[a] {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .help(p)
                        }
                    }
                }
            }
            if !store.problems.isEmpty {
                Text(store.problems.values.sorted().joined(separator: "\n"))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            HStack {
                Button("Restore Defaults") { store.reset() }
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

// MARK: - Menu bar

struct VoiceState {
    var speaking = false, paused = false
    var phase: String?
    var auto = "summary", voice = "af_heart", pace = "1.1", host = "am_michael", expert = "af_heart"
    var muted: Bool { auto == "off" }
}

func alive(_ url: URL) -> Bool {
    guard let s = try? String(contentsOf: url, encoding: .utf8),
          let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
    return kill(pid, 0) == 0
}

func readState() -> VoiceState {
    var st = VoiceState()
    let fm = FileManager.default
    st.speaking = alive(ttsDir.appendingPathComponent("speaking.pid"))
    st.paused = st.speaking && fm.fileExists(atPath: ttsDir.appendingPathComponent("paused").path)
        && alive(ttsDir.appendingPathComponent("afplay.pid"))
    if let text = try? String(contentsOf: confFile, encoding: .utf8) {
        for line in text.split(separator: "\n") {
            let kv = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { continue }
            switch kv[0] {
            case "AUTO": st.auto = kv[1]
            case "VOICE": st.voice = kv[1]
            case "SPEED": st.pace = kv[1]
            case "PODCAST_HOST": st.host = kv[1]
            case "PODCAST_EXPERT": st.expert = kv[1]
            default: break
            }
        }
    }
    if st.speaking, let phase = try? String(contentsOf: ttsDir.appendingPathComponent("phase"), encoding: .utf8),
       !phase.isEmpty {
        st.phase = phase
    }
    return st
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var item: NSStatusItem!
    let store = ShortcutStore()
    let menu = NSMenu()
    var window: NSWindow?
    var timer: Timer?
    var iconName = ""
    var titleClear: DispatchWorkItem?

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        menu.delegate = self
        item.menu = menu
        HotKeys.shared.install { [weak self] id in
            if let a = Action.allCases.first(where: { $0.hotKeyID == id }) { self?.perform(a) }
        }
        store.apply()
        refreshIcon()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshIcon() }
    }

    func refreshIcon() {
        let s = readState()
        let name = s.phase != nil ? "ellipsis.circle" : s.paused ? "pause.circle"
            : s.speaking ? "speaker.wave.2.fill" : s.muted ? "speaker.slash" : "speaker.wave.2"
        guard name != iconName else { return }
        iconName = name
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Voice Controls")
        img?.isTemplate = true
        item.button?.image = img
    }

    func flashTitle(_ text: String) {
        titleClear?.cancel()
        item.button?.title = " " + text
        let clear = DispatchWorkItem { [weak self] in self?.item.button?.title = "" }
        titleClear = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: clear)
    }

    func runTTS(_ args: [String], then: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = python
            p.arguments = [ttsScript.path] + args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
            DispatchQueue.main.async {
                self.refreshIcon()
                then?()
            }
        }
    }

    func perform(_ a: Action) {
        runTTS(a.command) { [weak self] in
            guard let self else { return }
            let s = readState()
            switch a {
            case .faster, .slower: self.flashTitle("\(s.pace)×")
            case .mute: self.flashTitle(s.muted ? "Muted" : "On")
            case .pause: self.flashTitle(s.paused ? "Paused" : "")
            default: break
            }
        }
    }

    // Rebuilt every time it opens, so it always shows the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let s = readState()
        menu.removeAllItems()
        let state = s.phase ?? (s.paused ? "Paused" : s.speaking ? "Speaking" : "Idle")
        let autoDesc = ["summary": "summaries on", "full": "full replies on", "off": "muted"][s.auto] ?? s.auto
        menu.addItem(disabled("\(state) · \(autoDesc) · pace \(s.pace)"))
        menu.addItem(.separator())
        add(.summary)
        add(.full)
        add(.podcast)
        menu.addItem(.separator())
        add(.stop, enabled: s.speaking)
        add(.skip, enabled: s.speaking && s.phase == nil)
        add(.pause, title: s.paused ? "Resume" : "Pause", enabled: s.speaking && s.phase == nil)
        add(.replay)
        menu.addItem(.separator())
        add(.faster)
        add(.slower)
        menu.addItem(voiceMenu("Voice", current: s.voice, command: "voice"))
        let pod = NSMenuItem(title: "Podcast Voices", action: nil, keyEquivalent: "")
        let podSub = NSMenu()
        podSub.addItem(voiceMenu("Host", current: s.host, command: "host"))
        podSub.addItem(voiceMenu("Expert", current: s.expert, command: "expert"))
        pod.submenu = podSub
        menu.addItem(pod)
        menu.addItem(.separator())
        let autoItem = NSMenuItem(title: "When a Reply Arrives", action: nil, keyEquivalent: "")
        let autoSub = NSMenu()
        for (mode, title) in [("summary", "Read a Summary"), ("full", "Read It in Full"), ("off", "Stay Quiet")] {
            let mi = NSMenuItem(title: title, action: #selector(pickMode(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode
            mi.state = mode == s.auto ? .on : .off
            autoSub.addItem(mi)
        }
        autoItem.submenu = autoSub
        menu.addItem(autoItem)
        add(.mute, title: "Mute Spoken Replies", state: s.muted)
        menu.addItem(.separator())
        menu.addItem(plain("Keyboard Shortcuts…", #selector(showShortcuts), key: ","))
        let login = plain("Open at Login", #selector(toggleLogin))
        login.state = FileManager.default.fileExists(atPath: agentURL.path) ? .on : .off
        menu.addItem(login)
        menu.addItem(plain("Quit Voice Controls", #selector(quit), key: "q"))
    }

    func voiceMenu(_ title: String, current: String, command: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (v, desc) in voices {
            let mi = NSMenuItem(title: desc, action: #selector(pickVoice(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = [command, v]
            mi.state = v == current ? .on : .off
            sub.addItem(mi)
        }
        item.submenu = sub
        return item
    }

    @objc func pickMode(_ sender: NSMenuItem) {
        if let m = sender.representedObject as? String { runTTS(["mode", m]) }
    }

    func disabled(_ title: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mi.isEnabled = false
        return mi
    }

    func plain(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        mi.target = self
        return mi
    }

    func add(_ a: Action, title: String? = nil, enabled: Bool = true, state: Bool = false) {
        let mi = NSMenuItem(title: title ?? a.title, action: enabled ? #selector(menuAction(_:)) : nil, keyEquivalent: "")
        mi.target = self
        mi.representedObject = a.rawValue
        mi.state = state ? .on : .off
        if let sc = store.map[a], sc.key.count == 1 {
            mi.keyEquivalent = sc.key.lowercased()
            mi.keyEquivalentModifierMask = sc.flags
        }
        menu.addItem(mi)
    }

    @objc func menuAction(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let a = Action(rawValue: raw) { perform(a) }
    }

    @objc func pickVoice(_ sender: NSMenuItem) {
        if let args = sender.representedObject as? [String] { runTTS(args) }
    }

    @objc func showShortcuts() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ShortcutsView(store: store)))
            w.title = "Voice Controls Shortcuts"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            window = w
        }
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc func toggleLogin() {
        let fm = FileManager.default
        if fm.fileExists(atPath: agentURL.path) {
            try? fm.removeItem(at: agentURL)
        } else {
            let plist: [String: Any] = [
                "Label": agentLabel,
                "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
                "RunAtLoad": true,
            ]
            try? fm.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: agentURL)
            }
        }
    }

    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
