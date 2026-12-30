# Tests

The suite runs CC:Tweaked's real BIOS, shell and APIs in a simulator, with a simple physics model of the tank.

1. `pip install lupa` (Python 3.10 or newer).
2. Unpack `data/computercraft/lua` from the CC:Tweaked JAR into a folder.
3. Set `CC_ROM` to that folder and run `python tests/test_all.py`. Add part of a test name to run only that test.

Set `SHOTS` to a folder to save screenshots, and `CC_FONT` to `term_font.png` from the same JAR for readable text.

After editing any program, run `python tools/build.py` to refresh the installers.
