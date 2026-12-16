import AppKit
import CoreText

struct CaptionRow: Identifiable, Equatable {
  struct ID: Hashable {
    let source: Int
    let offset: Int
  }
  let id: ID
  let text: String
  let pending: String
  let showsIcon: Bool
}

struct CaptionLayout {
  static func font(_ size: CGFloat) -> NSFont {
    let plain = NSFont.systemFont(ofSize: size, weight: .medium)
    guard let rounded = plain.fontDescriptor.withDesign(.rounded) else { return plain }
    return NSFont(descriptor: rounded, size: size) ?? plain
  }

  // Wrap from the beginning so a new word never reflows the previous line.
  static func rows(
    lines: [String], pending: [String], width: CGFloat, size: CGFloat,
    height: CGFloat, combined: Bool, recent: Int
  ) -> [CaptionRow] {
    let font = font(size)
    let available = max(1, width - (combined ? 66 : 36))
    let active = lines.filter { !$0.isEmpty }.count
    let lineHeight = ceil(font.ascender - font.descender + font.leading) + 2
    let budget = max(active, min(3, Int((height - 16) / lineHeight)))
    var groups = [[CaptionRow](), [CaptionRow]()]
    for i in lines.indices where !lines[i].isEmpty {
      let string = lines[i] as NSString
      let split = string.length - pending[i].utf16.count
      let typesetter = CTTypesetterCreateWithAttributedString(
        NSAttributedString(string: lines[i], attributes: [.font: font]))
      var offset = 0
      while offset < string.length {
        var length = CTTypesetterSuggestLineBreak(typesetter, offset, available)
        if length < 1 { length = string.rangeOfComposedCharacterSequence(at: offset).length }
        let end = offset + length
        let part = string.substring(with: NSRange(location: offset, length: length))
          .trimmingCharacters(in: .whitespacesAndNewlines)
        let draft =
          end > split
          ? string.substring(
            with: NSRange(
              location: max(offset, split),
              length: end - max(offset, split))
          ).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if !part.isEmpty {
          groups[i].append(
            CaptionRow(
              id: .init(source: i, offset: offset), text: part, pending: draft, showsIcon: false))
        }
        offset = end
      }
    }
    // Reserve one row for each active speaker. Give overflow to the latest.
    let other = 1 - recent
    let latestCount = min(groups[recent].count, budget - (groups[other].isEmpty ? 0 : 1))
    var result = [CaptionRow]()
    for i in groups.indices {
      let count = i == recent ? latestCount : budget - latestCount
      for (index, row) in groups[i].suffix(count).enumerated() {
        result.append(
          CaptionRow(
            id: row.id, text: row.text, pending: row.pending,
            showsIcon: combined && index == 0))
      }
    }
    return result
  }
}
