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
        rect.size.height = min(heightLimit, ceil(height) + 18) + (hovered ? 27 : 0)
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
    private func caption(_ index:Int) -> Text {
        let line = wiz.lines[index]
        let tail = wiz.pending[index]
        guard !tail.isEmpty, line.hasSuffix(tail) else { return Text(line) }
        let prefix = String(line.dropLast(tail.count))
        return Text("\(Text(prefix))\(Text(tail).foregroundStyle(.white.opacity(0.69)))")
    }

    private var captions: some View {
        VStack(spacing:4) {
            if wiz.lines.allSatisfy({$0.isEmpty}) {
                Text(wiz.hint).foregroundStyle(.secondary).font(.system(size:17,weight:.medium))
            }
            ForEach(0..<2,id:\.self) { i in
                if !wiz.lines[i].isEmpty {
                    HStack(alignment:.firstTextBaseline,spacing:10) {
                        if wiz.mode == 2 {
                            Image(systemName:i == 0 ? "speaker.wave.2.fill":"mic.fill")
                                .foregroundStyle(i == 0 ? Color.mint : Color.orange).font(.body).frame(width:20)
                        }
                        caption(i)
                            .contentTransition(.interpolate)
                            .animation(.easeOut(duration:0.12),value:wiz.pending[i].isEmpty)
                            .font(.system(size:wiz.size,weight:.medium,design:.rounded))
                            .truncationMode(.head).lineLimit(wiz.mode == 2 ? 3 : 5).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
        }
    }
    var body: some View {
        captions
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
        .background {
            captions.fixedSize(horizontal:false,vertical:true).hidden()
        .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { height in
            wiz.panel.fit(height, hovered:wiz.hover)
        }
        }.clipped()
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
            wiz.hover = inside
            wiz.panel.fit(wiz.panel.measuredHeight, hovered:inside)
        }
        .environment(\.colorScheme,.dark)
    }
}
