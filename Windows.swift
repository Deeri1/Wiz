import SwiftUI
import ServiceManagement

private final class HistoryText: NSTextView {
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "c": copy(nil); return true
            case "a": selectAll(nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with:event)
    }
}

@MainActor final class Transcript: NSObject, NSWindowDelegate {
    private var committed = 0
    private var boundary = 0
    private var scheduled = false
    func windowWillClose(_ notification:Notification) {
        text?.string = ""
        committed = 0
        boundary = 0
    }
    private var window: NSWindow?
    private var text: NSTextView?
    func show(_ wiz:Wiz) {
        if window == nil {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:550,height:410),
                styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.title = "Caption history"
            window.subtitle = "Current session · Kept in memory"
            window.minSize = NSSize(width:340,height:220)
            let scroll = HistoryText.scrollableTextView()
            let view = scroll.documentView as! NSTextView
            view.isEditable = false
            view.font = .systemFont(ofSize:16)
            view.textContainerInset = NSSize(width:18,height:16)
            view.usesFindBar = true
            view.allowsUndo = false
            window.contentView = scroll
            window.center()
            self.window = window
            text = view
        }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
        render(wiz)
        text?.scrollToEndOfDocument(nil)
    }

    func refresh(_ wiz:Wiz) {
        if wiz.history.isEmpty { committed = 0; boundary = 0 }
        guard window?.isVisible == true, !scheduled else { return }
        scheduled = true
        Task { @MainActor in
            scheduled = false
            render(wiz)
        }
    }

    // Completed captions are immutable. Replace just the live tail so a
    // long session doesn't reformat the entire document on every word.
    private func render(_ wiz:Wiz) {
        guard window?.isVisible == true, let text, let storage = text.textStorage else { return }
        let bottom = text.visibleRect.maxY >= text.bounds.maxY - 8
        let selection = text.selectedRange()
        let origin = text.visibleRect.origin
        var suffix = ""
        for line in wiz.history.dropFirst(committed) {
            if committed > 0 { suffix += "\n" }
            suffix += line
            committed += 1
        }
        let start = boundary
        boundary += suffix.utf16.count
        let drafts = wiz.drafts.filter { !$0.isEmpty }
        if !drafts.isEmpty {
            if committed > 0 { suffix += "\n" }
            suffix += drafts.joined(separator:"\n")
        } else if committed == 0 { suffix = "Captions will appear here when speech begins." }
        let range = NSRange(location:start,length:storage.length-start)
        storage.replaceCharacters(in:range,with:NSAttributedString(string:suffix,attributes:[
            .font:NSFont.systemFont(ofSize:16),.foregroundColor:NSColor.textColor]))
        if NSMaxRange(selection) <= storage.length { text.setSelectedRange(selection) }
        if bottom && selection.length == 0 { text.scrollToEndOfDocument(nil) }
        else { text.scroll(origin) }
    }
}

extension Wiz {
    @objc func showHistory() { transcript.show(self) }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:500,height:530),
                styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.title = "Wiz Settings"
            window.contentView = NSHostingView(rootView:SettingsView(wiz:self, prefs:preferences))
            window.center()
            NotificationCenter.default.addObserver(self,selector:#selector(cancelShortcut),
                name:NSWindow.didResignKeyNotification,object:window)
            settingsWindow = window
        }
        if preferences.available != nil { preferences.page = 2 }
        preferences.login = SMAppService.mainApp.status
        NSApp.activate(ignoringOtherApps:true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    @objc func cancelShortcut() { preferences.cancelRecording() }

    var pointerScreen:NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }
    @objc func moveDisplay(_ sender:NSMenuItem) {
        guard let screen = sender.representedObject as? NSScreen else { return }
        preferences.follow = false
        UserDefaults.standard.set(false,forKey:"follow")
        place(on:screen)
        preview()
    }
    @objc func spaceChanged() {
        if preferences.follow, let screen = pointerScreen { place(on:screen) }
        else { displaysChanged() }
    }
    @objc func displaysChanged() {
        if let screen = panel.screen ?? pointerScreen { place(on:screen) }
    }
    func place(on screen:NSScreen) {
        let area = screen.visibleFrame
        var rect = panel.frame
        rect.size.width = min(rect.width,area.width)
        if panel.screen != screen {
            rect.origin = NSPoint(x:area.midX-rect.width/2,y:area.minY+58)
        }
        rect.origin.x = max(area.minX,min(rect.minX,area.maxX-rect.width))
        rect.origin.y = max(area.minY,min(rect.minY,area.maxY-rect.height))
        if rect != panel.frame { panel.setFrame(rect,display:true) }
    }
}
