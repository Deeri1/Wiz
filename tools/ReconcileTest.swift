import Foundation

@main struct Test {
  static func main() {
    var r = Reconciler()
    func fast(_ text: String, _ end: Double) -> Caption? {
      r.update(text, fast: true, final: false, start: 0, end: end)
    }
    func review(_ text: String, _ end: Double, _ final: Bool) -> Caption? {
      r.update(text, fast: false, final: final, start: 0, end: end)
    }
    precondition(fast("life captions", 0.9)?.pending == "life captions")
    precondition(fast("life captions today", 1.3)?.text == "life captions today")
    let correction = review("Live captions", 1.0, false)!
    precondition(correction.text == "Live captions today" && correction.pending == "today")
    let sentence = review("Live captions.", 1.0, true)!
    precondition(sentence.commit == "Live captions." && sentence.draft == "today")
    precondition(fast("Live captions. Today we", 1.6)?.text == "Today we")
    precondition(review("Live captions.", 1.0, true) == nil)
    precondition(review("Today we begin.", 2.0, true)?.draft == "")
    precondition(fast("Live captions. Today we begin now", 2.2)?.text == "now")
    r = Reconciler()
    precondition(review("Welcome back.", 1.0, true)?.commit == "Welcome back.")
    precondition(fast("Welcome back everyone", 1.3)?.text == "everyone")
    r = Reconciler()
    _ = fast("I can not wait", 0.9)
    _ = fast("I can not wait for tomorrow", 1.7)
    precondition(review("I cannot wait.", 1.0, true)?.draft == "for tomorrow")
    r = Reconciler()
    _ = fast("test your computer", 3.6)
    _ = review("Test your computer.", 3.96, true)
    precondition(fast("test on your computer", 5.52) == nil)
    precondition(r.update(".", fast: true, final: true, start: 5.52, end: 5.52) == nil)
    print("Reconciliation checks passed")
  }
}
