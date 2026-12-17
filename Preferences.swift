import SwiftUI
import ServiceManagement
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    let key: UInt32
    let modifiers: UInt32
    let letter: String
    var label: String {
        [(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }.map { $0.1 }.joined() + letter
    }
    static let initial = Shortcut(key:UInt32(kVK_ANSI_C), modifiers:UInt32(controlKey | optionKey), letter:"C")
}

@MainActor final class Preferences: ObservableObject {
    static var savedColor: NSColor {
        guard let rgb = UserDefaults.standard.array(forKey:"ink") as? [Double], rgb.count == 3 else { return .white }
        return NSColor(srgbRed:rgb[0], green:rgb[1], blue:rgb[2], alpha:1)
    }

    @Published var page = 0
    @Published var follow = UserDefaults.standard.bool(forKey:"follow")
    @Published var autoStart = UserDefaults.standard.bool(forKey:"autoStart")
    @Published var automatic = UserDefaults.standard.bool(forKey:"automaticUpdates")
    @Published var login = SMAppService.mainApp.status
    @Published var loginError = ""
    @Published var available: String?
    @Published var checkMessage = ""
    @Published var checking = false
    @Published var keys = [Shortcut?](repeating:nil,count:3)
    @Published var recording: Int?
    @Published var keyMessage = ""
    let actions = ["Start or stop captions", "Pause or resume", "Cycle audio source"]
    private var refs = [EventHotKeyRef?](repeating:nil,count:3)
    private var monitor: Any?
    private var timer: Timer?
    private var request: Task<Void,Never>?
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.5.0"
    let families = ["Rounded","System","Mono"] + NSFontManager.shared.availableFontFamilies
        .filter { !["Rounded","System","Mono"].contains($0) }.sorted()

    func configure() {
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,event,_ in
            var hot = EventHotKeyID()
            guard let event, GetEventParameter(event,EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&hot) == noErr,
                hot.signature == 0x57697a31 else { return OSStatus(eventNotHandledErr) }
            let id = hot.id
            Task { @MainActor in
                guard let wiz = NSApp.delegate as? Wiz else { return }
                if let target = wiz.preferences.recording {
                    if (1...3).contains(id) {
                        wiz.preferences.bind(target,wiz.preferences.keys[Int(id)-1])
                    }
                    return
                }
                switch id {
                case 1: wiz.toggle()
                case 2: wiz.pauseResume()
                case 3: wiz.cycleSource()
                default: break
                }
            }
            return noErr
        },1,&spec,nil,nil)
        let stored = UserDefaults.standard.data(forKey:"shortcuts").flatMap { try? JSONDecoder().decode([Shortcut?].self,from:$0) }
        let bindings: [Shortcut?] = stored?.count == 3 ? stored! : [.initial,nil,nil]
        for (i,key) in bindings.enumerated() { bind(i,key,persist:false) }
        scheduleChecks()
    }

    func suffix(_ i:Int) -> String { keys[i].map { "     " + $0.label } ?? "" }

    func bind(_ i:Int, _ key:Shortcut?, persist:Bool = true) {
        cancelRecording()
        if key == keys[i] { keyMessage = ""; return }
        var ref: EventHotKeyRef?
        if let key {
            guard !keys.contains(key),
                RegisterEventHotKey(key.key,key.modifiers,EventHotKeyID(signature:0x57697a31,id:UInt32(i+1)),
                                    GetApplicationEventTarget(),0,&ref) == noErr else {
                keyMessage = "\(key.label) is already in use. Choose another shortcut."
                return
            }
        }
        if let old = refs[i] { UnregisterEventHotKey(old) }
        refs[i] = ref
        keys[i] = key
        if persist {
            keyMessage = ""
            UserDefaults.standard.set(try? JSONEncoder().encode(keys),forKey:"shortcuts")
        }
    }

    func cancelRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    func record(_ i:Int) {
        cancelRecording()
        recording = i
        keyMessage = ""
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == kVK_Escape { self.cancelRecording(); return nil }
            let flags = event.modifierFlags
            var mask: UInt32 = 0
            for (flag,value) in [(NSEvent.ModifierFlags.control, controlKey),(.option,optionKey),(.command,cmdKey),(.shift,shiftKey)] {
                if flags.contains(flag) { mask |= UInt32(value) }
            }
            guard mask & UInt32(controlKey | optionKey | cmdKey) != 0,
                  let letter = event.charactersIgnoringModifiers?.uppercased(), letter.count == 1,
                  letter.range(of:"^[A-Z0-9]$",options:.regularExpression) != nil else {
                self.keyMessage = "Use Control, Option or Command with a letter or number."
                return nil
            }
            self.bind(i,Shortcut(key:UInt32(event.keyCode),modifiers:mask,letter:letter))
            return nil
        }
    }

    func setLogin(_ enabled:Bool) {
        loginError = ""
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = "Move Wiz to Applications and check Login Items in System Settings. " + error.localizedDescription }
        login = SMAppService.mainApp.status
    }

    func scheduleChecks() {
        timer?.invalidate()
        guard automatic else {
            request?.cancel()
            checking = false
            checkMessage = ""
            return
        }
        check()
        timer = Timer.scheduledTimer(withTimeInterval:86400,repeats:true) { [weak self] _ in
            Task { @MainActor in if self?.automatic == true { self?.check() } }
        }
    }

    static func newer(_ tag:String, than current:String) -> Bool {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return version.range(of:"^[0-9]+[.][0-9]+[.][0-9]+$",options:.regularExpression) != nil
            && version.compare(current,options:.numeric) == .orderedDescending
    }

    func check() {
        guard !checking else { return }
        checking = true
        checkMessage = "Checking GitHub…"
        request = Task {
            struct Release: Decodable { let tag_name:String }
            let session = URLSession(configuration:.ephemeral)
            defer { session.invalidateAndCancel() }
            do {
                let url = URL(string:"https://api.github.com/repos/Deeri1/Wiz/releases/latest")!
                let (data,response) = try await session.data(for:URLRequest(url:url,timeoutInterval:15))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let tag = try JSONDecoder().decode(Release.self,from:data).tag_name
                try Task.checkCancellation()
                available = Self.newer(tag,than:version) ? tag : nil
                checkMessage = available == nil ? "Wiz is up to date." : "Wiz \(tag) is available."
            } catch {
                guard !Task.isCancelled else { return }
                checkMessage = "Couldn’t check GitHub. Try again later."
            }
            checking = false
        }
    }
}
