# Maprisma Icons

A KDE Plasma 6 panel widget: the Maprisma apps' icons in one row, in the order you choose.
Plasma's system tray sorts its icons itself; here you **click and hold an icon, then drag it**
to another place. The order is kept.

- Shows every tray icon whose title starts with "Maprisma" (Theme, Narrator, Video Translator,
  Control, LLM Monitor, Hue Lights, WLAN Monitor, Bluetooth Monitor, Home) plus Maprisma Launcher.
- Left click, middle click and right click do what the tray icon does (right click: the app's
  own menu). A dot shows an app that asks for attention.
- Automatically hides adopted Maprisma tray icons in Plasma's System Tray (`hiddenItems`), so
  newly installed apps are not shown twice (items explicitly set to "Always shown" are left alone).

- The `hidden` list in the widget's config (`[General] hidden`, written by Maprisma Settings through
  plasmashell's scripting API) takes ids out of the panel: tray ids and the fixed entries
  `maprisma-launcher` and `clock`. Hidden ids are never put back into a zone. Not installed yet: it
  comes with the next `./install.sh` in a KDE session.

Install: `./install.sh`, then right-click the panel → Add Widgets… → "Maprisma Icons".

## Colours

As in Maprisma Shell and on COSMIC, every icon is drawn in the panel's text colour, and an
app that is on (its tray icon is `<id>-active-symbolic`: lights lit, device connected,
model loaded …) in the colour scheme's accent. Maprisma Launcher shows the same glyph as
Maprisma Shell, in the accent while its window is open. Hovering an icon shows its name.
