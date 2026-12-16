class JumpToLine {
  private const string SYNTAX =
    "^\\s*(?:(?<colon>:)[ \\t]*)?(?<sign>[+-]?)(?<number>[0-9]+(?:\\.[0-9]+)?)(?<percent>%)?(?:\\s*:\\s*(?<column>[0-9]+))?\\s*$";

  public static bool parse (string input, FoldPosition current, int line_count, out FoldPosition target) {
    target = current;
    if (line_count < 1)
      return false;
    try {
      MatchInfo match;
      var syntax = new Regex (SYNTAX, RegexCompileFlags.DOLLAR_ENDONLY);
      if (!syntax.match (input, 0, out match))
        return false;

      string sign = match.fetch_named ("sign");
      string number = match.fetch_named ("number");
      bool percent = match.fetch_named ("percent") != "";
      string column = match.fetch_named ("column");
      if ((number.contains (".") && !percent) || (percent && column != "")
          || (match.fetch_named ("colon") != "" && (percent || column != "")))
        return false;

      double value = double.parse (sign + number);
      double amount = percent ? Math.floor (value / 100 * line_count + 0.5) : value;
      double destination = sign == "" ? amount - 1 : current.line + amount;
      target.line = (int) destination.clamp (0, line_count - 1);
      if (column != "")
        target.column = (int) double.parse (column).clamp (0, int.MAX);
      return true;
    } catch (RegexError error) {
      assert_not_reached ();
    }
  }
}
