import SwiftUI
import AVFoundation
import Carbon.HIToolbox

@MainActor final class Wiz:NSObject,NSApplicationDelegate,NSMenuDelegate,NSWindowDelegate,ObservableObject {
    let names = ["Mac audio","Microphone","Mac + microphone"]
    var recognition = Recognition.selected
    var filterMicrophone = UserDefaults.standard.bool(forKey:"filterMicrophone")
    private let routes = RouteMonitor()
    private var microphoneUID = UserDefaults.standard.string(forKey:"microphoneUID")
    private var microphoneName = UserDefaults.standard.string(forKey:"microphoneName") ?? "Selected microphone"
    private var resumeOnWake = false
    private var recent = 0
    private var context = ["",""]
    @Published var rows = [CaptionRow]()
    var clickThrough = UserDefaults.standard.bool(forKey:"clickThrough")
    var pending = ["",""]
    @Published var hover = false
    @Published var mode = UserDefaults.standard.integer(forKey:"source")
    @Published var size = UserDefaults.standard.double(forKey:"font").nonzero ?? 23
    @Published var shade = UserDefaults.standard.double(forKey:"shade").nonzero ?? 0.48
    var lines = ["",""] { didSet { layoutCaptions() } }
    @Published var status = ""
    @Published var hint = ""
    var history = [String]()
    var drafts = ["",""]
    var hasText:Bool { !history.isEmpty || drafts.contains { !$0.isEmpty } }
    var channels = [Channel]()
    private var desktopRestart: Task<Void,Never>?
    private var activeInput: AudioDeviceID?
    private var desktopRoute: AudioRoute?
    var session = 0
    var setup:Task<Void,Never>?
    var expiry = [Task<Void,Never>?](repeating:nil,count:2)
    var running:Bool { setup != nil }
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let panel = CaptionPanel(contentRect:NSRect(x:0,y:0,width:680,height:162),styleMask:[.borderless,.resizable,.nonactivatingPanel],backing:.buffered,defer:false)
    var shortcut:EventHotKeyRef?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector:#selector(sleeping), name:NSWorkspace.willSleepNotification,object:nil)
        workspace.addObserver(self, selector:#selector(waking), name:NSWorkspace.didWakeNotification,object:nil)
        panel.ignoresMouseEvents = clickThrough
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.minSize = NSSize(width:360,height:38)
        panel.delegate = self
        panel.isMovableByWindowBackground = true
        let host = NSHostingView(rootView:Overlay(wiz:self))
        host.sizingOptions = []
        panel.contentView = host
        positionPanel()
        panel.setFrameAutosaveName("WizOverlay")
        panel.setFrameUsingName("WizOverlay")
        panel.heightLimit = UserDefaults.standard.double(forKey:"heightLimit").nonzero ?? 190
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        updateIcon()
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,_ in
            Task { @MainActor in (NSApp.delegate as? Wiz)?.toggle() }
            return noErr
        },1,&spec,nil,nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_C),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x57697a31,id:1),GetApplicationEventTarget(),0,&shortcut)
        if CommandLine.arguments.contains("--preview") || !UserDefaults.standard.bool(forKey:"introduced") {
            preview()
            lines = ["Press Control–Option–C to start captions, or use the captions bubble in the menu bar.", ""]
            UserDefaults.standard.set(true,forKey:"introduced")
        }
    }
    func updateIcon() {
        item.button?.image = NSImage(systemSymbolName:running ? "captions.bubble.fill":"captions.bubble",accessibilityDescription:"Wiz")
        item.button?.toolTip = running ? "Wiz • "+status : "Wiz • Captions off"
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ title:String,_ action:Selector,_ tag:Int = -1,_ checked:Bool = false) -> NSMenuItem {
            let entry = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            entry.target = self
            entry.tag = tag
            entry.state = checked ? .on:.off
            return entry
        }
        menu.addItem(.sectionHeader(title:"Wiz  ·  English  ·  On device"))
        _ = add((running ? "Stop":"Start")+" captions"+(shortcut == nil ? "":"     ⌃⌥C"),#selector(toggle))
        if hasText { _ = add("Save transcript…",#selector(save)) }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title:"Audio source"))
        for i in names.indices { _ = add(names[i],#selector(selectSource),i,mode==i) }
        let inputItem = add("Microphone input",#selector(noop))
        inputItem.submenu = microphoneMenu()
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title:"Recognition"))
        for (i,choice) in Recognition.allCases.enumerated() {
            _ = add(choice.rawValue,#selector(selectRecognition),i,recognition == choice)
        }
        menu.addItem(.separator())
        if mode != 0 {
            _ = add("Filter non-speech on mic",#selector(toggleDetection),-1,filterMicrophone)
        }
        if !running && panel.isVisible {
            _ = add("Hide preview",#selector(hidePreview))
        } else {
            _ = add(running ? "Show captions":"Preview overlay",#selector(preview))
        }
        _ = add("Click-through",#selector(toggleClickThrough),-1,clickThrough)
        _ = add("Reset position and size",#selector(reset))
        _ = add("Smaller text",#selector(changeSize),-2)
        _ = add("Larger text",#selector(changeSize),2)
        _ = add("Glass opacity",#selector(noop))
        let sub = NSMenu()
        menu.items.last!.submenu = sub
        for (i,title) in ["Light","Medium","Dark"].enumerated() {
            let e = sub.addItem(withTitle:title,action:#selector(changeShade),keyEquivalent:"")
            e.tag = [20,48,78][i]
            e.target = self
            e.state = Int(round(shade*100)) == e.tag ? .on:.off
        }
        menu.addItem(.separator())
        _ = add("Audio permissions…",#selector(privacy))
        _ = add("Quit Wiz",#selector(quit))
    }
    @objc func toggleClickThrough() {
        clickThrough.toggle()
        UserDefaults.standard.set(clickThrough,forKey:"clickThrough")
        panel.ignoresMouseEvents = clickThrough
        hover = false
        panel.fit(panel.measuredHeight,hovered:false)
        if !running && panel.isVisible { preview() }
    }

    @objc private func sleeping() {
        guard running else { return }
        stop()
        resumeOnWake = true
    }

    @objc private func waking() {
        if resumeOnWake { start(clear:false) }
    }

    private func layoutCaptions() {
        let next = CaptionLayout.rows(lines:lines,pending:pending,width:panel.frame.width,
            size:size,height:panel.heightLimit,combined:mode == 2,recent:recent)
        if rows != next { rows = next }
    }
    private var lastWidth: CGFloat = 0
    func windowDidResize(_ notification:Notification) {
        guard panel.frame.width != lastWidth else { return }
        lastWidth = panel.frame.width
        layoutCaptions()
    }

    @objc func noop() {}
    @objc func privacy() { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!) }
    @objc func quit() { stop(); NSApp.terminate(nil) }
    @objc func changeShade(_ sender:NSMenuItem) {
        shade = Double(sender.tag)/100
        UserDefaults.standard.set(shade,forKey:"shade")
    }
    @objc func changeSize(_ sender:NSMenuItem) { adjust(Double(sender.tag)) }
    func adjust(_ amount:Double) {
        size = min(40,max(14,size+amount))
        UserDefaults.standard.set(size,forKey:"font")
        layoutCaptions()
    }
    private var initialHeight: CGFloat = 0
    func windowWillStartLiveResize(_ notification: Notification) {
        initialHeight = panel.frame.height
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        if abs(initialHeight - panel.frame.height) > 1 {
            panel.heightLimit = max(52, panel.frame.height - (hover ? 27 : 0))
            UserDefaults.standard.set(panel.heightLimit,forKey:"heightLimit")
        }
        layoutCaptions()
        panel.fit(panel.measuredHeight, hovered:hover)
    }
    @objc func reset() {
        panel.heightLimit = 190
        UserDefaults.standard.removeObject(forKey:"heightLimit")
        positionPanel()
    }
    func positionPanel() {
        guard let frame = NSScreen.main?.visibleFrame else { return }
        panel.setFrame(NSRect(x:frame.midX-340,y:frame.minY+58,width:680,height:76),display:true)
        layoutCaptions()
        panel.fit(panel.measuredHeight, hovered:hover)
    }
    @objc func hidePreview() {
        guard !running else { return }
        panel.orderOut(nil)
        hover = false
    }
    @objc func preview() {
        if !running {
            status = "Preview"
            lines = [clickThrough ? "Click-through is on. Turn it off in the Wiz menu to move captions." :
                "Drag these captions anywhere on your screen. Resize from an edge or corner.",""]
        }
        panel.orderFrontRegardless()
    }
    func microphoneMenu() -> NSMenu {
        let menu = NSMenu()
        let devices = Microphone.available()
        let systemID = AudioRoute.current(mode:1).input
        let systemName = devices.first { $0.id == systemID }?.name
        let label = systemName.map { "System Default (\($0))" } ?? "System Default"
        let automatic = menu.addItem(withTitle:label,action:#selector(selectMicrophone),keyEquivalent:"")
        automatic.target = self
        automatic.state = microphoneUID == nil ? .on : .off
        menu.addItem(.separator())
        if let microphoneUID, !devices.contains(where:{ $0.uid == microphoneUID }) {
            let offline = menu.addItem(withTitle:"\(microphoneName) (disconnected)",action:nil,keyEquivalent:"")
            offline.state = .on
        }
        if devices.isEmpty {
            menu.addItem(withTitle:"No inputs available",action:nil,keyEquivalent:"")
        }
        for device in devices {
            let choice = menu.addItem(withTitle:device.name,action:#selector(selectMicrophone),keyEquivalent:"")
            choice.representedObject = device.uid
            choice.target = self
            choice.state = device.uid == microphoneUID ? .on : .off
        }
        return menu
    }

    @objc func selectMicrophone(_ sender:NSMenuItem) {
        let uid = sender.representedObject as? String
        guard uid != microphoneUID else { return }
        microphoneUID = uid
        microphoneName = uid == nil ? "System Default" : sender.title
        UserDefaults.standard.set(uid,forKey:"microphoneUID")
        UserDefaults.standard.set(microphoneName,forKey:"microphoneName")
        if running && mode != 0 { start(clear:false) }
    }

    @objc func selectSource(_ sender:NSMenuItem) {
        guard mode != sender.tag else { return }
        let resume = running
        stop()
        mode = sender.tag
        UserDefaults.standard.set(mode,forKey:"source")
        if resume { start(clear:false) }
    }
    @objc func toggleDetection() {
        filterMicrophone.toggle()
        UserDefaults.standard.set(filterMicrophone,forKey:"filterMicrophone")
        if running { start(clear:false) }
    }
    @objc func selectRecognition(_ sender:NSMenuItem) {
        let choice = Recognition.allCases[sender.tag]
        guard recognition != choice else { return }
        let resume = running
        stop()
        recognition = choice
        UserDefaults.standard.set(choice.rawValue, forKey:"recognition")
        if resume { start(clear:false) }
    }
    @objc func toggle() { if running { stop() } else { start(clear:true) } }
    private var waitingForStart = false
    private func watchDevices(_ token:Int,clear:Bool) {
        routes.watch(mode:mode,microphoneUID:microphoneUID) { [weak self] route in
            guard let self, self.session == token else { return }
            // Changing Bluetooth profiles must not stop and reopen the microphone.
            if self.mode == 2, self.activeInput == route.input, self.channels.contains(where:{$0.engine != nil}) {
                if !self.waitingForStart { self.replaceDesktop(route, token:token) }
            } else {
                self.start(clear:self.waitingForStart && clear)
            }
        }
    }

    private func openChannel(_ i:Int, route:AudioRoute, token:Int) async throws {
        let channel = Channel(mode:recognition,source:i == 0 ? .mac : .microphone,filterMicrophone:filterMicrophone)
        channels.append(channel)
        let rate = try channel.prepareCapture(mic:i == 1,input:microphoneUID == nil ? nil : route.input)
        try await channel.listen(rate:rate,result:{ [weak self,weak channel] frame in
            guard let self, self.session == token, self.channels.contains(where:{$0 === channel}) else { return }
            self.receive(i,frame)
        },failure:{ [weak self,weak channel] error in
            guard let self, self.session == token, self.channels.contains(where:{$0 === channel}) else { return }
            self.fail(error)
        })
        try Task.checkCancellation()
        try channel.engine?.start()
        try channel.tap?.start()
    }

    private func replaceDesktop(_ route:AudioRoute, token:Int) {
        desktopRestart?.cancel()
        if let index = channels.firstIndex(where:{$0.tap != nil}) {
            channels.remove(at:index).stop()
            if !drafts[0].isEmpty { history.append(drafts[0]); drafts[0] = "" }
        }
        desktopRoute = route
        watchDevices(token,clear:false)
        guard route.output != 0 else { return }
        desktopRestart = Task {
            do { try await openChannel(0,route:route,token:token) }
            catch { if !Task.isCancelled && session == token { fail(error) } }
        }
    }

    func start(clear:Bool) {
        stop()
        let token = session
        watchDevices(token,clear:clear)
        waitingForStart = true
        status = names[mode]
        hint = "Preparing English captions…"

        panel.orderFrontRegardless()
        setup = Task { [self] in
            do {
                let route = AudioRoute.current(mode:mode,microphoneUID:microphoneUID)
                let missingMic = route.input == 0
                if route.output == 0 || (mode == 1 && missingMic) {
                    hint = mode == 1 ? "Waiting for \(microphoneName)…" : "Waiting for audio output…"
                    return
                }
                if mode != 0 && !missingMic {
                    guard await AVCaptureDevice.requestAccess(for:.audio) else { throw Problem("Allow Wiz in System Settings → Privacy & Security → Microphone.") }
                }
                try Task.checkCancellation()
                if missingMic {
                    status = "Mac audio · Mic disconnected"
                    updateIcon()
                }
                activeInput = route.input
                if mode != 0 && !missingMic {
                    try await openChannel(1,route:route,token:token)
                    if clear { history.removeAll() }
                    if mode == 2 {
                        // Let the headset enter its bidirectional profile before creating the tap.
                        try await Task.sleep(for:.milliseconds(500))
                    }
                }
                if mode != 1 {
                    let current = AudioRoute.current(mode:mode,microphoneUID:microphoneUID)
                    desktopRoute = current
                    try await openChannel(0,route:current,token:token)
                }
                waitingForStart = false
                if clear && (mode == 0 || missingMic) { history.removeAll() }
                if mode == 2 && !missingMic {
                    watchDevices(token,clear:false)
                    let latest = AudioRoute.current(mode:mode,microphoneUID:microphoneUID)
                    if latest.input != activeInput { start(clear:false); return }
                    if latest != desktopRoute { replaceDesktop(latest,token:token) }
                }
                hint = "Listening…"
                try await Task.sleep(for:.seconds(6))
                if lines == ["",""] { panel.orderOut(nil) }
            } catch { if session == token { fail(error) } }
        }
        updateIcon()
    }
    func fail(_ error:Error) {
        stop()
        let alert = NSAlert()
        alert.messageText = "Wiz couldn’t start captions"
        alert.informativeText = (error as? TapError)?.description ?? error.localizedDescription
        NSApp.activate(ignoringOtherApps:true)
        alert.runModal()
    }
    func receive(_ i:Int,_ frame:Caption) {
        let prefix = i == 0 ? "[Mac] ":"[Mic] "
        drafts[i] = frame.draft.isEmpty ? "" : prefix + frame.draft
        if !frame.commit.isEmpty { history.append(prefix + frame.commit) }
        let visible = [context[i],frame.text].filter { !$0.isEmpty }.joined(separator:" ")
        if !frame.commit.isEmpty {
            // Keep a bounded prefix for scrolling across sentence boundaries.
            context[i] = String((context[i] + " " + frame.commit).suffix(500))
                .trimmingCharacters(in:.whitespacesAndNewlines)
        }
        guard visible != lines[i] || frame.pending != pending[i] else { return }
        recent = i
        pending[i] = frame.pending
        lines[i] = visible
        if !panel.isVisible { panel.orderFrontRegardless() }
        expiry[i]?.cancel()
        expiry[i] = Task {
            do { try await Task.sleep(for:.seconds(5)) } catch { return }
            context[i] = ""
            pending[i] = ""
            lines[i] = ""
            if lines == ["",""] { panel.orderOut(nil) }
        }
    }
    func stop() {
        routes.cancel()
        desktopRestart?.cancel()
        desktopRestart = nil
        activeInput = nil
        desktopRoute = nil
        resumeOnWake = false
        session += 1
        setup?.cancel()
        setup = nil
        channels.forEach { $0.stop() }
        channels.removeAll()
        expiry.forEach { $0?.cancel() }
        history += drafts.filter { !$0.isEmpty }
        context = ["",""]
        pending = ["",""]
        drafts = ["",""]
        lines = ["",""]
        panel.orderOut(nil)
        hover = false
        updateIcon()
    }
    @objc func save() {
        let dialog = NSSavePanel()
        dialog.nameFieldStringValue = "Wiz transcript.txt"
        dialog.allowedContentTypes = [.plainText]
        NSApp.activate(ignoringOtherApps:true)
        guard dialog.runModal() == .OK,let url = dialog.url else { return }
        do { try (history+drafts.filter { !$0.isEmpty }).joined(separator:"\n").write(to:url,atomically:true,encoding:.utf8) }
        catch { NSAlert(error:error).runModal() }
    }
}
extension Double { var nonzero:Double? { self == 0 ? nil:self } }
let app = NSApplication.shared
let wiz = MainActor.assumeIsolated { Wiz() }
app.delegate = wiz
app.setActivationPolicy(.accessory)
app.run()
