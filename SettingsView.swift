import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var wiz: Wiz
    @ObservedObject var prefs: Preferences
    private let defaults = UserDefaults.standard

    var body: some View {
        VStack(spacing:0) {
            Picker("Settings",selection:$prefs.page) {
                Text("Appearance").tag(0)
                Text("Shortcuts").tag(1)
                Text("General").tag(2)
            }
            .labelsHidden().pickerStyle(.segmented).fixedSize().padding(.vertical,16)
            .onChange(of:prefs.page) { prefs.cancelRecording() }
            if prefs.page == 0 { sample }
            Form {
                switch prefs.page {
                case 0: appearance
                case 1: shortcuts
                default: general
                }
            }
            .formStyle(.grouped)
        }
        .frame(width:500,height:562)
    }

    private var sample: some View {
        ZStack {
            LinearGradient(colors:[Color(red:0.05,green:0.16,blue:0.32),.teal,.indigo],
                           startPoint:.bottomLeading,endPoint:.topTrailing)
            Text("A little more clarity.")
                .font(Font(CaptionLayout.font(wiz.size,family:wiz.family)))
                .foregroundStyle(Color(nsColor:wiz.ink))
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal,16).padding(.vertical,9)
                .background(RoundedRectangle(cornerRadius:19).fill(.black.opacity(wiz.shade)))
                .glassEffect(.regular,in:.rect(cornerRadius:19))
                .environment(\.colorScheme,.dark)
                .padding(.horizontal,18)
        }
        .frame(height:96).clipShape(.rect(cornerRadius:20)).padding(.horizontal,20)
    }

    private func setInk(_ color:NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        wiz.ink = rgb.withAlphaComponent(1)
        defaults.set([rgb.redComponent,rgb.greenComponent,rgb.blueComponent],forKey:"ink")
        wiz.layoutCaptions()
    }
    private func setFamily(_ family:String) {
        wiz.family = family
        defaults.set(family,forKey:"family")
        wiz.layoutCaptions()
    }
    private func setLimit(_ count:Int) {
        wiz.limit = count
        defaults.set(count,forKey:"lineLimit")
        defaults.removeObject(forKey:"heightLimit")
        wiz.panel.heightLimit = 1000
        wiz.layoutCaptions()
    }
    private func setTimeout(_ seconds:Int) {
        wiz.timeout = seconds
        defaults.set(seconds,forKey:"timeout")
        if wiz.running { for i in wiz.lines.indices { wiz.scheduleExpiry(i) } }
    }
    private func setShade(_ value:Double) {
        wiz.shade = value
        defaults.set(value,forKey:"shade")
    }

    @ViewBuilder private var appearance: some View {
        Section {
            HStack {
                Text("Glass opacity")
                Spacer()
                Slider(value:Binding(get:{wiz.shade},set:setShade),in:0...1) {
                    Text("Glass opacity")
                }.labelsHidden().frame(width:190)
                Text(wiz.shade,format:.percent.precision(.fractionLength(0)))
                    .monospacedDigit().frame(width:48,alignment:.trailing)
            }
            Picker("Font",selection:Binding(get:{wiz.family},set:setFamily)) {
                ForEach(prefs.families,id:\.self) { family in Text(family).tag(family) }
            }.pickerStyle(.menu)
            Stepper("Text size     \(Int(wiz.size)) pt",value:Binding(get:{wiz.size},set:{wiz.adjust($0-wiz.size)}),in:14...40)
            ColorPicker("Text color",selection:Binding(get:{Color(nsColor:wiz.ink)},set:{setInk(NSColor($0))}),supportsOpacity:false)
        }
        Section {
            Picker("Maximum lines",selection:Binding(get:{wiz.limit},set:setLimit)) {
                ForEach(1...6,id:\.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.segmented)
            Picker("Hide after silence",selection:Binding(get:{wiz.timeout},set:setTimeout)) {
                ForEach([1,2,3,5,8,10,15,30,0],id:\.self) { n in
                    Text(n == 0 ? "Never" : n == 1 ? "1 second" : "\(n) seconds").tag(n)
                }
            }
        } footer: {
            Text("When both sources are active, each keeps at least one line.")
        }
        HStack {
            Button("Restore defaults") {
                setShade(0.48); setFamily("Rounded"); setInk(.white)
                wiz.adjust(23-wiz.size); setLimit(3); setTimeout(5)
            }
            Spacer()
            Button(wiz.running ? "Show captions" : "Preview overlay") { wiz.preview() }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        Section {
            ForEach(prefs.actions.indices,id:\.self) { i in
                HStack {
                    Text(prefs.actions[i])
                    Spacer()
                    Button(prefs.recording == i ? "Press keys…" : prefs.keys[i]?.label ?? "Record shortcut") {
                        if prefs.recording == i { prefs.cancelRecording() } else { prefs.record(i) }
                    }
                    Button { prefs.bind(i,nil) } label: { Image(systemName:"xmark.circle.fill") }
                        .buttonStyle(.plain).disabled(prefs.keys[i] == nil)
                        .help("Clear shortcut").accessibilityLabel("Clear "+prefs.actions[i])
                }
            }
        } header: { Text("Global shortcuts") } footer: {
            Text("Click a shortcut, then press Control, Option or Command with a letter or number. Press Escape to cancel.")
        }
        if !prefs.keyMessage.isEmpty { Text(prefs.keyMessage).foregroundStyle(.orange) }
        Button("Restore defaults") {
            prefs.bind(1,nil); prefs.bind(2,nil); prefs.bind(0,.initial)
        }
    }

    @ViewBuilder private var general: some View {
        Section("Startup") {
            Toggle("Open Wiz at login",isOn:Binding(get:{prefs.login == .enabled || prefs.login == .requiresApproval},set:prefs.setLogin))
            if prefs.login == .requiresApproval || !prefs.loginError.isEmpty {
                Text(prefs.loginError.isEmpty ? "Approve Wiz in Login Items." : prefs.loginError)
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
            Toggle("Start captions when Wiz opens",isOn:$prefs.autoStart)
                .onChange(of:prefs.autoStart) { defaults.set(prefs.autoStart,forKey:"autoStart") }
        }
        Section {
            Toggle("Follow the pointer’s display",isOn:$prefs.follow)
                .onChange(of:prefs.follow) {
                    defaults.set(prefs.follow,forKey:"follow")
                    if prefs.follow { wiz.spaceChanged() }
                }
        } footer: {
            Text("Moves captions when you start a session or change Spaces, including full-screen apps.")
        }
        Section {
            Toggle("Automatically check for updates",isOn:$prefs.automatic)
                .onChange(of:prefs.automatic) {
                    defaults.set(prefs.automatic,forKey:"automaticUpdates")
                    prefs.scheduleChecks()
                }
            HStack {
                Button("Check now") { prefs.check() }.disabled(prefs.checking)
                Text(prefs.checkMessage).foregroundStyle(.secondary)
                Spacer()
                if prefs.available != nil {
                    Link("View release",destination:URL(string:"https://github.com/Deeri1/Wiz/releases/latest")!)
                }
            }
        } header: { Text("Wiz "+prefs.version) } footer: {
            Text("Checks GitHub at launch and once a day when enabled. Audio and transcripts stay on your Mac.")
        }
    }
}
