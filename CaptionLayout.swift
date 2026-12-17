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
  static func font(_ size: CGFloat, family: String = "Rounded") -> NSFont {
    if family == "System" { return NSFont.systemFont(ofSize: size, weight: .medium) }
    if family == "Mono" { return NSFont.monospacedSystemFont(ofSize: size, weight: .medium) }
    if family != "Rounded",
       let custom = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) {
      return custom
    }
    let plain = NSFont.systemFont(ofSize: size, weight: .medium)
    guard let rounded = plain.fontDescriptor.withDesign(.rounded) else { return plain }
    return NSFont(descriptor: rounded, size: size) ?? plain
  }

  private struct Wrap {
    var text = ""
    var ends = [Int]()
  }
  private var wraps = [Wrap(), Wrap()]
  private(set) var currentFont = font(23)
  private var currentFamily = "Rounded"
  private var currentWidth: CGFloat = 0

  // Wrap from the beginning so a new word never reflows the previous line.
  mutating func rows(
    lines: [String], pending: [String], width: CGFloat, size: CGFloat,
    height: CGFloat, combined: Bool, recent: Int, family: String = "Rounded", limit: Int = 3
  ) -> [CaptionRow] {
    let available = max(1, width - (combined ? 66 : 36))
    if currentFont.pointSize != size || currentWidth != available || family != currentFamily {
      wraps = [Wrap(), Wrap()]
      currentWidth = available
      currentFamily = family
      currentFont = Self.font(size, family: family)
    }
    let font = currentFont
    let active = lines.filter { !$0.isEmpty }.count
    let lineHeight = ceil(font.ascender - font.descender + font.leading) + 2
    let budget = max(active, min(limit, Int((height - 16) / lineHeight)))
    var groups = [[CaptionRow](), [CaptionRow]()]
    for i in lines.indices {
      let string = lines[i] as NSString
      let split = string.length - pending[i].utf16.count
      if !lines[i].utf8.elementsEqual(wraps[i].text.utf8) {
        // Recheck the last word and its preceding break on append. Corrections
        // and shifts of the retained transcript start a fresh wrap.
        if lines[i].utf8.starts(with: wraps[i].text.utf8) {
          wraps[i].ends.removeLast(min(2, wraps[i].ends.count))
        } else {
          wraps[i].ends.removeAll(keepingCapacity: true)
        }
        wraps[i].text = lines[i]
        guard string.length > 0 else { continue }
        let typesetter = CTTypesetterCreateWithAttributedString(
          NSAttributedString(string: lines[i], attributes: [.font: font]))
        var offset = wraps[i].ends.last ?? 0
        while offset < string.length {
          var length = CTTypesetterSuggestLineBreak(typesetter, offset, available)
          if length < 1 { length = string.rangeOfComposedCharacterSequence(at: offset).length }
          offset += length
          wraps[i].ends.append(offset)
        }
      }
      // Only materialize text that can appear in the panel.
      let ends = wraps[i].ends
      for index in ends.indices.reversed() {
        let end = ends[index]
        let offset = index == 0 ? 0 : ends[index - 1]
        let length = end - offset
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
        if groups[i].count == budget { break }
      }
      groups[i].reverse()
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
