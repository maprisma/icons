"""maprisma-panel-color against fake plasma-apply-desktoptheme/magick in a temporary HOME.

  python3 -I -B -m unittest discover -s tests
"""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / 'tools' / 'maprisma-panel-color'
SLIDESHOW = ('[Containments][1][Wallpaper][org.kde.slideshow][General]\n'
             'SlidePaths=/usr/share/wallpapers\n')


class PanelColor(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.config, self.data, self.cache, self.bin = (root / n for n in ('config', 'data', 'cache', 'bin'))
        for d in (self.config, self.data, self.cache, self.bin):
            d.mkdir()
        self.log = root / 'applied.log'
        (self.bin / 'plasma-apply-desktoptheme').write_text(
            '#!/bin/sh\necho "$1" >> "$FAKE_LOG"\nexit "${FAKE_APPLY_EXIT:-0}"\n')
        (self.bin / 'magick').write_text('#!/bin/sh\necho "0,0: (51,102,153)  #336699  srgb(51,102,153)"\n')
        for f in self.bin.iterdir():
            f.chmod(0o755)
        (self.config / 'kdeglobals').write_text('[Colors:Window]\nBackgroundNormal=40,30,24\n')

    def tearDown(self):
        self.tmp.cleanup()

    def run_tool(self, *args, fail=False):
        env = {
            'HOME': self.tmp.name, 'XDG_CONFIG_HOME': str(self.config), 'XDG_DATA_HOME': str(self.data),
            'XDG_CACHE_HOME': str(self.cache), 'PATH': f'{self.bin}:/usr/bin:/bin', 'FAKE_LOG': str(self.log),
            'FAKE_APPLY_EXIT': '3' if fail else '0',
        }
        return subprocess.run(['python3', '-I', '-B', str(TOOL), *args], env=env, capture_output=True, text=True,
                              timeout=30)

    def state(self):
        path = self.cache / 'maprisma-panel' / 'state.json'
        return json.loads(path.read_text()) if path.exists() else None

    def applied(self):
        return self.log.read_text().split() if self.log.exists() else []

    def test_toggle_works_without_a_wallpaper_image(self):
        (self.config / 'plasma-org.kde.plasma.desktop-appletsrc').write_text(SLIDESHOW)
        done = self.run_tool('--toggle')
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.state()['mode'], 'transparent')
        self.assertEqual(self.applied(), ['maprisma-panel-a'])
        # back to solid: the scheme's window colour stands in for the wallpaper's
        done = self.run_tool('--toggle')
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.state()['mode'], 'solid')
        self.assertEqual(self.state()['colour'], '#281e18')

    def test_no_plasma_config_at_all(self):
        done = self.run_tool()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.state()['mode'], 'solid')

    def test_a_failed_apply_is_not_remembered(self):
        image = Path(self.tmp.name) / 'wall.png'
        image.write_bytes(b'png')
        (self.config / 'plasma-org.kde.plasma.desktop-appletsrc').write_text(
            f'[Containments][1][Wallpaper][org.kde.image][General]\nImage=file://{image}\n')
        done = self.run_tool('--toggle', fail=True)
        self.assertEqual(done.returncode, 1)
        self.assertIn('failed', done.stderr)
        self.assertIsNone(self.state())
        # the next periodic run tries again and then remembers it
        done = self.run_tool()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.state()['mode'], 'solid')
        self.assertEqual(len(self.applied()), 2)

    def test_off_reports_failure(self):
        self.assertEqual(self.run_tool('--off', fail=True).returncode, 1)
        self.assertEqual(self.run_tool('--off').returncode, 0)


if __name__ == '__main__':
    unittest.main()
