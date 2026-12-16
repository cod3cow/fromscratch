import Foundation

enum JumpToLine {
  private static let syntax = try! NSRegularExpression(
    pattern: #"^\s*(?:(?<colon>:)[ \t]*)?(?<sign>[+-]?)(?<number>[0-9]+(?:\.[0-9]+)?)(?<percent>%)?(?:\s*:\s*(?<column>[0-9]+))?\s*$"#)

  static func parse(_ input: String, current: FoldPosition, lineCount: Int) -> FoldPosition? {
    let text = input as NSString
    let whole = NSRange(location: 0, length: text.length)
    guard let match = syntax.firstMatch(in: input, range: whole), match.range == whole else { return nil }

    func field(_ name: String) -> String? {
      let range = match.range(withName: name)
      return range.location == NSNotFound ? nil : text.substring(with: range)
    }

    let signed = field("sign") ?? ""
    guard let number = field("number"), let value = Double(signed + number), lineCount > 0 else { return nil }
    let percent = field("percent") != nil
    let column = field("column")
    if (number.contains(".") && !percent) || (percent && column != nil)
      || (field("colon") != nil && (percent || column != nil))
    {
      return nil
    }

    let amount = percent ? floor(value / 100 * Double(lineCount) + 0.5) : value
    let destination = signed.isEmpty ? amount - 1 : Double(current.line) + amount
    let line = Int(min(max(destination, 0), Double(lineCount - 1)))
    let columnNumber = column.flatMap(Double.init).map { $0 >= Double(Int.max) ? Int.max : Int($0) }
    return FoldPosition(line: line, column: columnNumber ?? current.column)
  }
}
