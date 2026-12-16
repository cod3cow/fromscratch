#!/usr/bin/env python3
from contextlib import contextmanager
from pathlib import Path
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time


def wait_until(check):
  deadline = time.monotonic() + 10
  while time.monotonic() < deadline:
    if check():
      return
    time.sleep(0.05)
  raise AssertionError("Timed out waiting for " + check.__name__)


def keys(*args):
  subprocess.run(["xdotool", *args], check=True, timeout=5)


@contextmanager
def launch(binary, directory):
  app = subprocess.Popen(
    [binary, "--portable", directory],
    env={**os.environ, "GDK_BACKEND": "x11", "GSK_RENDERER": "cairo", "GTK_A11Y": "none"},
  )
  try:
    window = subprocess.check_output(
      ["xdotool", "search", "--sync", "--onlyvisible", "--all",
       "--pid", str(app.pid), "--name", "^FromScratch$"],
      text=True,
      timeout=10,
    ).splitlines()[0]
    keys("windowfocus", "--sync", window)
    yield window
    keys("key", "ctrl+w")
    assert app.wait(timeout=10) == 0
  finally:
    if app.poll() is None:
      app.terminate()
      app.wait(timeout=10)


def append(text):
  keys("key", "ctrl+End")
  keys("type", "--delay", "0", text)


def geometry(window):
  result = subprocess.check_output(
    ["xdotool", "getwindowgeometry", "--shell", window], text=True, timeout=5,
  )
  return {key.lower(): int(value) for key, value in (line.split("=") for line in result.splitlines())}


def main():
  # The welcome-text fixture below is English.
  os.environ["LANGUAGE"] = "en"
  binary = Path(sys.argv[1]).resolve()
  shared = Path(__file__).resolve().parents[2] / "shared"
  fixture = shared / "fixtures" / "data" / "v1.6.0-dark"
  with tempfile.TemporaryDirectory(prefix="fromscratch-smoke-") as temporary:
    legacy = Path(temporary) / "legacy"
    shutil.copytree(fixture, legacy)
    note = legacy / "content.txt"
    original = note.read_bytes()

    with launch(binary, legacy):
      append(" saved")

      def autosaved_note():
        return note.read_bytes() == original + b" saved"

      wait_until(autosaved_note)

    with launch(binary, legacy):
      append(" after restart")
    assert note.read_bytes() == original + b" saved after restart"
    assert (legacy / "theme").read_bytes() == (fixture / "theme").read_bytes()

    fresh = Path(temporary) / "fresh"
    with launch(binary, fresh):
      pass
    assert not (fresh / "content.txt").exists()
    with launch(binary, fresh):
      append(" edited")
    assert (fresh / "content.txt").read_bytes() == (shared / "en.lproj/welcome.txt").read_bytes() + b" edited"

    folded = Path(temporary) / "folded"
    folded.mkdir()
    fold_file = folded / "folds"
    content = folded / "content.txt"
    original = "📌 Root\n\tChild\n\t\tHidden match\nEnd"
    content.write_text(original, encoding="utf-8")
    fold_file.write_text('{"folds":[[1,6],[0,7]]}')

    def nested_fold_only():
      return json.loads(fold_file.read_text())["folds"] == [[1, 6]]

    def all_open():
      return json.loads(fold_file.read_text())["folds"] == []

    with launch(binary, folded):
      keys("key", "ctrl+Home", "ctrl+k")
      wait_until(nested_fold_only)
      keys("key", "ctrl+f")
      keys("type", "--delay", "0", "/hidden match/i")
      keys("key", "Return")
      wait_until(all_open)
      assert content.read_text(encoding="utf-8") == original
      keys("key", "Escape", "ctrl+Home", "ctrl+k", "ctrl+a", "ctrl+c", "ctrl+End", "Return", "ctrl+v")
    assert content.read_text(encoding="utf-8") == original + "\n" + original

    replace = Path(temporary) / "replace"
    replace.mkdir()
    content = replace / "content.txt"
    fold_file = replace / "folds"
    original = "📌 Root\n\tItem 12\n\tItem 34\nEnd"
    content.write_text(original, encoding="utf-8")
    fold_file.write_text('{"folds":[[0,7]]}')

    def expect_note(text):
      def note_matches():
        return content.read_text(encoding="utf-8") == text
      wait_until(note_matches)

    with launch(binary, replace):
      keys("key", "ctrl+shift+f")
      keys("type", "--delay", "0", "/(item) ([0-9]+)/i")
      keys("key", "Return")
      wait_until(all_open)
      keys("key", "Tab")
      keys("type", "--delay", "0", "$1 #$2")
      keys("key", "Return")
      expect_note(original.replace("Item 12", "Item #12"))
      keys("key", "Escape", "ctrl+z")
      expect_note(original)

      keys("key", "ctrl+shift+r", "sleep", "0.25", "key", "Return", "sleep", "0.10")
      keys("type", "--delay", "0", "$2 $1")
      keys("key", "Return")
      expect_note(original.replace("Item 12", "12 Item").replace("Item 34", "34 Item"))
      keys("key", "Escape", "ctrl+z")
      expect_note(original)

      keys("key", "ctrl+g", "sleep", "0.15")
      keys("type", "--delay", "0", "3:1")
      keys("key", "Return")
      keys("type", "--delay", "0", "jumped ")
      expect_note(original.replace("Item 34", "jumped Item 34"))

    editing = Path(temporary) / "editing"
    editing.mkdir()
    content = editing / "content.txt"
    original = "Top\n\tchild\nlast"
    content.write_text(original, encoding="utf-8")
    (editing / "folds").write_text('{"folds":[[0,3]]}')
    with launch(binary, editing):
      keys("key", "ctrl+a", "ctrl+l")
      expect_note("[ ] Top\n\t[ ] child\n[ ] last")
      keys("key", "ctrl+z")
      expect_note(original)
      keys("key", "ctrl+Home", "ctrl+slash", "ctrl+slash")
      expect_note("[✓] Top\n\tchild\nlast")
      keys("key", "ctrl+Down")
      expect_note("\tchild\n[✓] Top\nlast")
      keys("key", "ctrl+Up")
      expect_note("[✓] Top\n\tchild\nlast")
      keys("key", "ctrl+d")
      expect_note("\tchild\nlast")
      keys("key", "ctrl+Home", "End", "Return")
      keys("type", "--delay", "0", "entered")
      expect_note("\tchild\n\tentered\nlast")
      keys("key", "shift+Tab")
      expect_note("\tchild\nentered\nlast")
      keys("key", "Home", "Tab")
      expect_note("\tchild\n\tentered\nlast")
      keys("key", "ctrl+a", "Tab")
      expect_note("\t\tchild\n\t\tentered\n\tlast")
      keys("key", "ctrl+a", "shift+Tab")
      expect_note("\tchild\n\tentered\nlast")

    settings = Path(temporary) / "settings"
    shutil.copytree(shared / "fixtures" / "data" / "v1.4.3-light", settings)
    saved_note = (settings / "content.txt").read_bytes()

    def setting(name):
      path = settings / name
      return json.loads(path.read_text()) if path.exists() else None

    target = {"x": 100, "y": 90, "width": 640, "height": 480}
    with launch(binary, settings) as window:
      def legacy_window_restored():
        actual = geometry(window)
        return (actual["x"], actual["y"], actual["width"], actual["height"]) == (120, 80, 600, 500)
      wait_until(legacy_window_restored)
      keys("key", "ctrl+equal")
      def larger_font_saved():
        return setting("fontSize") == 1.3
      wait_until(larger_font_saved)

      keys("key", "ctrl+i")
      def dark_theme_saved():
        return setting("theme") == "dark" and setting("lightTheme") is False
      wait_until(dark_theme_saved)
      keys("key", "ctrl+i")
      def system_theme_saved():
        return setting("theme") == "system" and setting("lightTheme") is True
      wait_until(system_theme_saved)

      keys("windowsize", window, "640", "480")
      keys("windowmove", window, "100", "90")
      def new_bounds_saved():
        return setting("windowstate")["bounds"] == target
      wait_until(new_bounds_saved)

    with launch(binary, settings) as window:
      def new_bounds_restored():
        actual = geometry(window)
        return all(actual[key] == value for key, value in target.items())
      wait_until(new_bounds_restored)
      keys("key", "ctrl+0")
      def default_font_saved():
        return setting("fontSize") == 1.0
      wait_until(default_font_saved)
    assert (settings / "content.txt").read_bytes() == saved_note

    blocked_setting = Path(temporary) / "blocked-setting"
    blocked_setting.mkdir()
    (blocked_setting / "fontSize.tmp").mkdir()
    with launch(binary, blocked_setting):
      keys("key", "ctrl+equal")
    assert (blocked_setting / "windowstate").is_file()
    assert not (blocked_setting / "content.txt").exists()

  print("Linux editor smoke test passed.")


if __name__ == "__main__":
  main()
