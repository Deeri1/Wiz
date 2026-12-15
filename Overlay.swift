import SwiftUI

final class DragSurface: NSView {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) { window?.performDrag(with:event) }
}
struct Handle:NSViewRepresentable {
    func makeNSView(context:Context) -> DragSurface { DragSurface() }
    func updateNSView(_ view:DragSurface,context:Context) {}
}

struct Overlay:View {
    @ObservedObject var wiz: Wiz
    var body: some View {
        VStack(spacing:8) {
            HStack(spacing:8) {
                Image(systemName:"waveform").foregroundStyle(.mint)
                Text("Wiz").fontWeight(.bold)
                Text(wiz.status).foregroundStyle(.secondary)
                Spacer()
                if wiz.hover {
                    Button { wiz.adjust(-2) } label:{Image(systemName:"textformat.size.smaller")}.help("Smaller text")
                    Button { wiz.adjust(2) } label:{Image(systemName:"textformat.size.larger")}.help("Larger text")
                    Button { wiz.save() } label:{Image(systemName:"square.and.arrow.down")}.help("Save transcript").disabled(!wiz.hasText)
                    Button { wiz.stop() } label:{Image(systemName:"xmark.circle.fill")}.help("Stop captions")
                }
            }.font(.system(size:13,weight:.medium)).buttonStyle(.borderless)
            .frame(height:20)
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
        }
        .padding(.horizontal,22).padding(.vertical,15)
        .background(RoundedRectangle(cornerRadius:28).fill(.black.opacity(wiz.shade)))
        .glassEffect(.regular,in:.rect(cornerRadius:28))
        .overlay(alignment:.bottomTrailing) {
            Image(systemName:"line.diagonal").font(.caption).foregroundStyle(.secondary).padding(12)
        }
        .overlay { Handle().padding(.top,wiz.hover ? 40:8).padding([.horizontal,.bottom],9) }
        .onHover { wiz.hover = $0 }
        .environment(\.colorScheme,.dark)
    }
}
