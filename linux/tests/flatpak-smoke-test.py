"""Start the installed Flatpak and edit a legacy note in an isolated X11 session."""

from pathlib import Path
import shutil
import subprocess
import tempfile


APP_ID = "eco.schmidt.FromScratch"


def main():
  fixture = Path(__file__).resolve().parents[2] / "shared/fixtures/data/v1.6.0-dark"
  data_home = Path.home() / ".var" / "app" / APP_ID / "data"
  data_home.mkdir(parents=True, exist_ok=True)
  with tempfile.TemporaryDirectory(prefix="fromscratch-test-", dir=data_home) as temporary:
    profile = Path(temporary) / "profile"
    shutil.copytree(fixture, profile)
    note = profile / "content.txt"
    original = note.read_bytes()
    app = subprocess.Popen([
      "flatpak", "run", "--user", "--env=GDK_BACKEND=x11", "--env=GSK_RENDERER=cairo",
      "--env=GTK_A11Y=none", APP_ID, "--portable", profile,
    ])
    try:
      # Flatpak starts the app with a different PID from the launcher. Xvfb isolates the search.
      window = subprocess.check_output(
        ["xdotool", "search", "--sync", "--onlyvisible", "--name", "^FromScratch$"],
        text=True, timeout=20,
      ).splitlines()[0]
      subprocess.run(["xdotool", "windowfocus", "--sync", window], check=True, timeout=5)
      subprocess.run(["xdotool", "key", "ctrl+End", "type", " saved"], check=True, timeout=5)
      subprocess.run(["xdotool", "key", "ctrl+w"], check=True, timeout=5)
      assert app.wait(timeout=10) == 0
      assert note.read_bytes() == original + b" saved"
    finally:
      if app.poll() is None:
        app.terminate()
        app.wait(timeout=5)

  print("Installed Flatpak loaded and saved the legacy note.")


if __name__ == "__main__":
  main()
