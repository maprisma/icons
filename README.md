# Maprisma Icons

A KDE Plasma 6 panel widget: the Maprisma apps' icons in one row, in the order you choose.
Plasma's system tray sorts its icons itself; here you **click and hold an icon, then drag it**
to another place. The order is kept.

- Shows every tray icon whose title starts with "Maprisma" (Theme, Narrator, Video Translator,
  Control, LLM Monitor, Hue Lights, WLAN Monitor, Bluetooth Monitor, Home) plus Maprisma Launcher.
- Left click, middle click and right click do what the tray icon does (right click: the app's
  own menu). A dot shows an app that asks for attention.
- Hide the same icons in the system tray (System Tray settings → Entries → Always hidden), so
  they are not shown twice.

- The `hidden` list in the widget's config (`[General] hidden`, written by Maprisma Settings through
  plasmashell's scripting API) takes ids out of the panel: tray ids and the fixed entries
  `maprisma-launcher` and `clock`. Hidden ids are never put back into a zone. Not installed yet: it
  comes with the next `./install.sh` in a KDE session.

Install: `./install.sh`, then right-click the panel → Add Widgets… → "Maprisma Icons".
