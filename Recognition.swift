import Foundation

enum Recognition: String, CaseIterable {
  case fast = "Fast"
  case balanced = "Balanced"
  case accurate = "Accurate"
  static var selected: Recognition {
    let defaults = UserDefaults.standard
    if let raw = defaults.string(forKey: "recognition"), let mode = Recognition(rawValue: raw) {
      return mode
    }
    if defaults.object(forKey: "standardRecognition") != nil {
      return defaults.bool(forKey: "standardRecognition") ? .accurate : .fast
    }
    return .balanced
  }
}

struct Caption {
  var checked: String
  var pending: String = ""
  var commit: String = ""
  var draft: String = ""
  var text: String { [checked, pending].filter { !$0.isEmpty }.joined(separator: " ") }
  static func single(_ text: String, final: Bool) -> Self {
    Self(checked: text, commit: final ? text : "", draft: final ? "" : text)
  }
}

// One reconciler per input. Partial results describe a whole phrase, while
// the two engines can finalize at different sentence boundaries.
struct Reconciler {
  private struct Word {
    let text: String
    let key: String
    let end: Double
  }
  private var words = [Word]()
  private var segmentStart = 0
  private var consumed = 0
  private var through = 0.0
  private var lastCommit = [String]()
  private var checked = ""
  private var checkedEnd = 0.0

  private func key(_ text: String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }

  mutating func update(_ text: String, fast: Bool, final: Bool, start: Double, end: Double)
    -> Caption?
  {
    guard !text.isEmpty else { return nil }
    if fast {
      guard !key(text).isEmpty else { return nil }
      let parts = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
      let previous = words[segmentStart...]
      let old = Array(previous)
      words.removeSubrange(segmentStart...)
      for (i, part) in parts.enumerated() {
        let t = i < old.count ? old[i].end : end
        words.append(Word(text: part, key: key(part), end: t))
      }
      if end <= through + 0.03 { consumed = words.count }
      // If review finished ahead of dictation, a subsequent fast
      // phrase can still begin with words that were already saved.
      if start < through - 0.03 && !lastCommit.isEmpty {
        let limit = min(lastCommit.count, words.count)
        if limit > 0 {
          // Dictation may insert a word into an already reviewed sentence.
          // Re-anchor at its last matching phrase before showing the tail.
          outer: for n in (1...limit).reversed() {
            let low = max(n, consumed)
            let high = min(words.count, consumed + lastCommit.count)
            if low > high { continue }
            for endIndex in low...high {
              if lastCommit.suffix(n).elementsEqual(words[(endIndex - n)..<endIndex].map(\.key)),
                n > 1 || words[endIndex - 1].end <= through + 0.25 || endIndex == consumed + 1
              {
                consumed = endIndex
                break outer
              }
            }
          }
        }
      }
      if end > through { lastCommit.removeAll() }
      if start >= through - 0.03 && segmentStart < consumed {
        consumed = segmentStart
      }
      if final {
        words.removeFirst(min(consumed, words.count))
        segmentStart = words.count
        consumed = 0
      }
      guard end > through + 0.03 else { return nil }
    } else {
      guard end > through else { return nil }
      checked = text
      checkedEnd = end
    }
    let offset = min(consumed, words.count)
    let cut = checked.isEmpty ? offset : boundary(from: offset)
    let tail = words.dropFirst(cut).map(\.text).joined(separator: " ")
    let commit = !fast && final
    let frame = Caption(
      checked: checked, pending: tail, commit: commit ? checked : "",
      draft: commit ? tail : [checked, tail].filter { !$0.isEmpty }.joined(separator: " "))
    if commit {
      lastCommit =
        cut < words.count
        ? [] : checked.split(whereSeparator: { $0.isWhitespace }).suffix(12).map { key(String($0)) }
      consumed = cut
      through = end
      checked = ""
      checkedEnd = 0
    }
    return frame.text.isEmpty ? nil : frame
  }

  // Match the reviewed phrase to a prefix, allowing insertions, omissions
  // and substitutions. Prefer the closest audio boundary on equal costs.
  private func boundary(from offset: Int) -> Int {
    let target = checked.split(whereSeparator: { $0.isWhitespace }).map { key(String($0)) }
    let source = words.dropFirst(offset).prefix(target.count + 8)
    let n = source.count
    guard n > 0 else { return offset }
    let timed = source.prefix { $0.end <= checkedEnd + 0.18 }.count
    var row = Array(0...n)
    for word in target {
      var next = [row[0] + 1]
      for (j, token) in source.enumerated() {
        next.append(min(row[j] + (word == token.key ? 0 : 1), row[j + 1] + 1, next[j] + 1))
      }
      row = next
    }
    let best =
      (0...n).min { a, b in
        row[a] == row[b] ? abs(a - timed) < abs(b - timed) : row[a] < row[b]
      } ?? timed
    return offset + best
  }
}
