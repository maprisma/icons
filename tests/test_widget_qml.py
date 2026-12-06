"""Regression checks for the Maprisma Icons Plasma widget (main.qml).

  python3 -I -B -m unittest discover -s tests
"""
import re
import unittest
from pathlib import Path

QML = Path(__file__).resolve().parent.parent / 'package' / 'contents' / 'ui' / 'main.qml'


class WidgetQml(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = QML.read_text(encoding='utf-8')
        # Strip line comments for code-only assertions.
        cls.code = re.sub(r'//.*', '', cls.source)

    def test_never_uses_selection_highlight_color(self):
        # Kirigami.Theme.highlightColor maps to [Colors:Selection] BackgroundNormal,
        # which is a dark muted mix in Maprisma themes and makes bar icons unreadable.
        self.assertNotIn('Kirigami.Theme.highlightColor', self.code)
        self.assertIn('accentColor: Kirigami.Theme.focusColor', self.code)

    def test_symbolic_icons_use_text_and_accent_colors(self):
        self.assertIn('isMask: root.isSymbolicIcon(cell.model.icon)', self.code)
        self.assertRegex(
            self.code,
            r'color:\s*root\.isActiveIcon\(cell\.model\.icon\)\s*\?\s*root\.accentColor\s*'
            r':\s*root\.isSymbolicIcon\(cell\.model\.icon\)\s*\?\s*Kirigami\.Theme\.textColor\s*'
            r':\s*"transparent"',
        )

    def test_maprisma_control_empty_icon_name_falls_back_to_robot(self):
        self.assertIn('key === "maprisma-control"', self.code)
        self.assertIn('io.github.ubruckhaus.CosmicMaprisma-active-symbolic', self.code)
        self.assertIn('io.github.ubruckhaus.CosmicMaprisma-off-symbolic', self.code)

    def test_auto_hides_adopted_icons_in_system_tray(self):
        self.assertIn('function hideInSystemTray(found)', self.code)
        self.assertIn('hideInSystemTray(found);', self.code)
        self.assertIn("widgets('org.kde.plasma.systemtray')", self.code)
        self.assertIn("readConfig('hiddenItems'", self.code)
        self.assertIn("readConfig('shownItems'", self.code)
        self.assertIn("writeConfig('hiddenItems'", self.code)
        # Respects iconsShown=false so disabling the widget does not keep hiding tray items.
        self.assertIn('if (!root.iconsShown || traySyncBusy) return;', self.code)


if __name__ == '__main__':
    unittest.main()
