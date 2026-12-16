#!/usr/bin/env python3
from contextlib import contextmanager
from pathlib import Path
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
    yield
    keys("key", "ctrl+w")
    assert app.wait(timeout=10) == 0
  finally:
    if app.poll() is None:
      app.terminate()
      app.wait(timeout=10)


def append(text):
  keys("key", "ctrl+End")
  keys("type", "--delay", "0", text)


def main():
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
    assert (fresh / "content.txt").read_bytes() == (shared / "welcome.txt").read_bytes() + b" edited"

  print("Linux editor smoke test passed.")


if __name__ == "__main__":
  main()
