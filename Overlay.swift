import SwiftUI

// Route title and caption drags before SwiftUI hit testing. Keep the
// perimeter native for resizing and pass the control cluster through.
final class CaptionPanel: NSPanel {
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
        VStack(spacing:6) {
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
                        Text(wiz.lines[i]).font(.system(size:wiz.size,weight:.medium,design:.rounded))
                            .truncationMode(.head).lineLimit(nil).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
        .padding(.horizontal,22).padding(.vertical,32)
        .background(RoundedRectangle(cornerRadius:28).fill(.black.opacity(wiz.shade)))
        .glassEffect(.regular,in:.rect(cornerRadius:28))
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
        .onHover { wiz.hover = $0 }
        .environment(\.colorScheme,.dark)
    }
}
