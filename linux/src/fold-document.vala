struct FoldPosition {
  public int line;
  public int column;
}

class FoldBlock : Object {
  public int line;
  public int last_line;
  public int line_start;
  public int start;
  public int end;

  public FoldBlock (int line, int last_line, int line_start, int start, int end) {
    this.line = line;
    this.last_line = last_line;
    this.line_start = line_start;
    this.start = start;
    this.end = end;
  }
}

class FoldDocument : Object {
  private struct Heading {
    int line;
    int start;
    int end;
    int depth;
  }

  private FoldBlock?[] blocks = { null };
  private int[] starts = { 0 };
  private int[] ends = {};

  public FoldDocument (Gtk.TextBuffer buffer) {
    Gtk.TextIter begin, end;
    buffer.get_bounds (out begin, out end);
    var note = buffer.get_text (begin, end, true);
    var stack = new Heading[32];
    int size = 0;
    Heading last_nonblank = { -1, 0, 0, 0 };
    int byte_index = 0;
    int offset = 0;
    int depth = 0;
    bool content = false;
    unichar character;

    // Match CodeMirror's CR, LF and CRLF boundaries. GTK visual lines can also break at U+2029.
    while (note.get_next_char (ref byte_index, out character)) {
      if (character == '\r' || character == '\n') {
        ends += offset;
        if (content)
          record_heading (ref stack, ref size, ref last_nonblank, offset, depth);
        offset++;
        if (character == '\r' && note[byte_index] == '\n') {
          byte_index++;
          offset++;
        }
        starts += offset;
        blocks += null;
        depth = 0;
        content = false;
        continue;
      }

      if (!content) {
        if (character == '\t')
          depth += 4 - depth % 4;
        else if (is_indent_space (character))
          depth++;
        else
          content = true;
      }
      offset++;
    }
    ends += offset;
    if (content)
      record_heading (ref stack, ref size, ref last_nonblank, offset, depth);
    while (size > 0)
      add_block (stack[--size], last_nonblank);
  }

  public int line_count { get { return blocks.length; } }

  public int line_start (int line) {
    return starts[line];
  }

  public int line_end (int line) {
    return ends[line];
  }

  public FoldPosition position_at (Gtk.TextBuffer buffer, int offset) {
    int line = line_at (offset);
    int column = utf16_length (buffer, starts[line], int.min (offset, ends[line]));
    return { line, column };
  }

  public Gtk.TextIter iter_at (Gtk.TextBuffer buffer, FoldPosition position) {
    Gtk.TextIter iter;
    buffer.get_iter_at_offset (out iter, starts[position.line]);
    int column = 0;
    while (iter.get_offset () < ends[position.line]) {
      int width = iter.get_char () > 0xFFFF ? 2 : 1;
      if (width > position.column - column)
        break;
      column += width;
      iter.forward_char ();
    }
    return iter;
  }

  public int line_at (int offset) {
    int lower = 0;
    int upper = starts.length;
    while (lower < upper) {
      int middle = lower + (upper - lower) / 2;
      if (starts[middle] <= offset)
        lower = middle + 1;
      else
        upper = middle;
    }
    return int.max (0, lower - 1);
  }

  public unowned FoldBlock? block_at (int line) {
    return line >= 0 && line < blocks.length ? blocks[line] : null;
  }

  public int toggle_target (int line, HashTable<int, Gtk.TextMark> folded) {
    if (block_at (line) != null)
      return line;
    for (int preceding = line - 1; preceding >= 0; preceding--) {
      var block = block_at (preceding);
      if (block != null && block.last_line >= line && !folded.contains (preceding))
        return preceding;
    }
    return -1;
  }

  public static int utf16_column (Gtk.TextBuffer buffer, FoldBlock block) {
    return utf16_length (buffer, block.line_start, block.start);
  }

  private static int utf16_length (Gtk.TextBuffer buffer, int start_offset, int end_offset) {
    Gtk.TextIter iter, end;
    buffer.get_iter_at_offset (out iter, start_offset);
    buffer.get_iter_at_offset (out end, end_offset);
    int length = 0;
    while (iter.compare (end) < 0) {
      length += iter.get_char () > 0xFFFF ? 2 : 1;
      iter.forward_char ();
    }
    return length;
  }

  private void record_heading (ref Heading[] stack, ref int size, ref Heading last, int end, int depth) {
    while (size > 0 && stack[size - 1].depth >= depth)
      add_block (stack[--size], last);
    if (size == stack.length)
      stack.resize (stack.length * 2);
    int line = starts.length - 1;
    Heading heading = { line, starts[line], end, depth };
    stack[size++] = heading;
    last = heading;
  }

  private void add_block (Heading heading, Heading last) {
    if (last.line > heading.line)
      blocks[heading.line] = new FoldBlock (heading.line, last.line, heading.start, heading.end, last.end);
  }

  public static bool is_indent_space (unichar c) {
    return c == '\t' || c == 0x0B || c == 0x0C || c == 0x20 || c == 0xA0 || c == 0x1680
      || (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029
      || c == 0x202F || c == 0x205F || c == 0x3000 || c == 0xFEFF;
  }
}
