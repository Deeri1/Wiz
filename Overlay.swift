import SwiftUI

// Route title and caption drags before SwiftUI hit testing. Keep the
// perimeter native for resizing and pass the control cluster through.
final class CaptionPanel: NSPanel {
    var heightLimit: CGFloat = 190
    var measuredHeight: CGFloat = 0

    func fit(_ height: CGFloat, hovered: Bool) {
        measuredHeight = height
        guard !inLiveResize, height > 0 else { return }
        var rect = frame
        rect.size.height = ceil(height) + 18 + (hovered ? 27 : 0)
        if let screen, rect.maxY > screen.visibleFrame.maxY {
            rect.origin.y = screen.visibleFrame.maxY - rect.height
        }
        if let screen { rect.origin.y = max(rect.minY, screen.visibleFrame.minY) }
        if rect != frame { setFrame(rect, display: true) }
    }

    private var anchor: NSPoint?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseUp { anchor = nil }
        if event.type == .leftMouseDragged, let anchor {
            let point = event.locationInWindow
            setFrameOrigin(NSPoint(x: frame.minX + point.x - anchor.x,
                                   y: frame.minY + point.y - anchor.y))
            return
        }
        if event.type == .leftMouseDown, let bounds = contentView?.bounds {
            let point = event.locationInWindow
            let controls = point.y >= bounds.maxY - 34 && point.x >= bounds.maxX - 145
            if !controls && bounds.insetBy(dx: 6, dy: 6).contains(point) {
                anchor = point
                return
            }
        }
        super.sendEvent(event)
    }
}

struct Overlay:View {
    @ObservedObject var wiz: Wiz
    var body: some View {
        Group {
            if wiz.captionHeight == 0 {
                Text(wiz.hint).foregroundStyle(.secondary).font(.system(size:17,weight:.medium))
                    .frame(maxWidth:.infinity)
            } else {
                CaptionHost(canvas:wiz.canvas)
                    .frame(maxWidth:.infinity)
                    .frame(height:wiz.captionHeight)
            }
        }
        .fixedSize(horizontal:false,vertical:true)
        .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { height in
            wiz.panel.fit(height, hovered:wiz.hover)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
        .clipped()
        .padding(.horizontal,16).padding(.vertical,9).padding(.top,wiz.hover ? 27 : 0)
        .background(RoundedRectangle(cornerRadius:19).fill(.black.opacity(wiz.shade)))
        .glassEffect(.regular,in:.rect(cornerRadius:19))
        .overlay(alignment:.top) {
            HStack(spacing:10) {
                HStack(spacing:7) {
                    Image(systemName:"waveform").foregroundStyle(.mint)
                    Text("Wiz").fontWeight(.bold)
                    Text(wiz.status).foregroundStyle(.secondary)
                    Spacer()
                }
                .allowsHitTesting(false)
                Button { wiz.adjust(-2) } label:{Image(systemName:"textformat.size.smaller")}.help("Smaller text")
                Button { wiz.adjust(2) } label:{Image(systemName:"textformat.size.larger")}.help("Larger text")
                Button { wiz.save() } label:{Image(systemName:"square.and.arrow.down")}.help("Save transcript").disabled(!wiz.hasText)
                Button { wiz.stop() } label:{Image(systemName:"xmark.circle.fill")}.help("Stop captions")
            }
            .font(.system(size:13,weight:.medium))
            .buttonStyle(.borderless)
            .padding(.horizontal,20)
            .frame(height:32)
            .opacity(wiz.hover ? 1:0)
            .allowsHitTesting(wiz.hover)
            .accessibilityHidden(!wiz.hover)
            .animation(.easeOut(duration:0.14),value:wiz.hover)
        }
        .overlay(alignment:.bottomTrailing) {
            Image(systemName:"line.diagonal").font(.caption).foregroundStyle(.secondary).padding(12)
                .opacity(wiz.hover ? 1:0).allowsHitTesting(false)
        }
        .onHover { inside in
            guard !wiz.clickThrough else { return }
            wiz.hover = inside
            wiz.panel.fit(wiz.panel.measuredHeight, hovered:inside)
        }
        .environment(\.colorScheme,.dark)
    }
}

// Keep the glass and toolbar outside the per-word update path.
private struct CaptionHost: NSViewRepresentable {
    let canvas: CaptionCanvas
    func makeNSView(context: Context) -> CaptionCanvas { canvas }
    func updateNSView(_ view: CaptionCanvas, context: Context) {}
}

final class CaptionCanvas: NSView {
    override var isFlipped: Bool { true }
    private var rows = [CaptionRow]()
    private var labels = [CaptionRow.ID: NSTextField]()
    private var ink = NSColor.white
    private var font = CaptionLayout.font(23)
    private var combined = false
    private var contentHeight: CGFloat = 0
    private lazy var icons = ["speaker.wave.2.fill", "mic.fill"].enumerated().map { index, symbol in
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName:symbol, accessibilityDescription:index == 0 ? "Mac" : "Mic")
        icon.contentTintColor = index == 0 ? .systemMint : .systemOrange
        icon.isHidden = true
        addSubview(icon)
        return icon
    }

    override func layout() {
        super.layout()
        for label in labels.values {
            let width = max(0, bounds.width - label.frame.minX + 2)
            if label.frame.width != width { label.frame.size.width = width }
        }
    }

    func update(_ next: [CaptionRow], font: NSFont, ink: NSColor, combined: Bool) -> CGFloat {
        let restyle = font != self.font || ink != self.ink || combined != self.combined
        guard restyle || rows != next else { return contentHeight }
        self.font = font
        self.ink = ink
        let height = ceil(font.ascender - font.descender + font.leading)
        if combined || self.combined {
            for (source, icon) in icons.enumerated() {
                let index = next.firstIndex { $0.showsIcon && $0.id.source == source }
                if icon.isHidden != (index == nil) { icon.isHidden = index == nil }
                if let index {
                    let y = CGFloat(index) * (height + 2) + floor((height - 20)/2)
                    if icon.frame.minY != y || icon.frame.isEmpty {
                        icon.frame = NSRect(x:0, y:y, width:20, height:20)
                    }
                }
            }
        }
        self.combined = combined
        let indent: CGFloat = combined ? 30 : 0
        let scroll = !restyle && !inLiveResize && next.count == rows.count
            && next.first?.id != rows.first?.id && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for old in rows where !next.contains(where: { $0.id == old.id }) {
            labels.removeValue(forKey:old.id)?.removeFromSuperview()
        }
        for (index, row) in next.enumerated() {
            let y = CGFloat(index) * (height + 2)
            let label: NSTextField
            if let existing = labels[row.id] {
                label = existing
            } else {
                label = NSTextField(labelWithString:"")
                label.maximumNumberOfLines = 1
                label.wantsLayer = true
                addSubview(label)
                labels[row.id] = label
            }
            let position = label.frame.minY
            let rect = NSRect(x:indent-2, y:y, width:max(0,bounds.width-indent+4), height:height)
            if rect != label.frame { label.frame = rect }
            let previous = rows.first { $0.id == row.id }
            if scroll && (previous == nil || position != y) {
                let slide = CABasicAnimation(keyPath:"position.y")
                slide.isAdditive = true
                slide.fromValue = previous == nil ? height + 2 : position - y
                slide.toValue = 0
                slide.duration = 0.12
                slide.timingFunction = CAMediaTimingFunction(name:.easeOut)
                label.layer?.add(slide, forKey:"scroll")
            }
            guard restyle || previous != row else { continue }
            let text = NSMutableAttributedString(string:row.text, attributes:[.font:font,.foregroundColor:ink])
            if !row.pending.isEmpty, row.text.hasSuffix(row.pending) {
                let count = row.pending.utf16.count
                text.addAttribute(.foregroundColor, value:ink.withAlphaComponent(0.69),
                                  range:NSRange(location:text.length-count,length:count))
            }
            label.attributedStringValue = text
        }
        rows = next
        contentHeight = max(0, CGFloat(rows.count) * (height + 2) - 2)
        return contentHeight
    }
}
