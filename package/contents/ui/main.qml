/*
 * Maprisma Icons: the Maprisma apps' tray icons (StatusNotifierItems whose
 * title starts with "Maprisma"), Maprisma Launcher and the clock, across the
 * whole panel between the desktop pager and the system tray, in three zones:
 * left, centre (centred on the screen) and right. Plasma's system tray sorts
 * its icons itself; here the user decides: click and hold an icon (or the
 * clock), drag it to another place in any zone, let go.
 *
 * Clicks do what the tray icon does: left = Activate, middle =
 * SecondaryActivate, right = the app's own menu (com.canonical.dbusmenu).
 * The clock opens a month calendar. A left double-click on the empty panel
 * switches its background between solid (a colour from the wallpaper) and
 * transparent (maprisma-panel-color).
 */
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import org.kde.plasma.workspace.dbus as DBus
import org.kde.plasma.workspace.calendar as PlasmaCalendar
import org.kde.plasma.plasma5support as P5Support
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    readonly property var zoneNames: ["left", "center", "right"]

    // The Maprisma bar-icon colours (as Maprisma Shell and COSMIC): every icon in the
    // panel's text colour, an app that is "on" (its tray icon is "<id>-active-symbolic")
    // in the scheme's accent. Maprisma Launcher is on while its window is open.
    // focusColor maps to DecorationFocus (100% accent in Maprisma and Breeze schemes),
    // unlike highlightColor (Selection BackgroundNormal, a muted dark mix).
    readonly property color accentColor: Kirigami.Theme.focusColor
    function isSymbolicIcon(name) { return /-symbolic$/.test(String(name)); }
    function isActiveIcon(name) { return /-active-symbolic$/.test(String(name)); }
    function resolveIcon(key, iconName, attention) {
        if (iconName) return iconName;
        if (key === "maprisma-control") {
            return (root.maprismaOpen || attention)
                ? "io.github.ubruckhaus.CosmicMaprisma-active-symbolic"
                : "io.github.ubruckhaus.CosmicMaprisma-off-symbolic";
        }
        return "application-x-executable";
    }
    TaskManager.TasksModel {
        id: tasks
        filterByVirtualDesktop: false
        filterByScreen: false
        filterByActivity: false
        filterMinimized: false
        onCountChanged: root.scanApps()
        onDataChanged: root.scanApps()
    }
    property bool launcherOpen: false
    property bool maprismaOpen: false
    onMaprismaOpenChanged: root.refresh()
    function scanApps() {
        let launcher = false;
        let maprisma = false;
        for (let i = 0; i < tasks.count && (!launcher || !maprisma); i++) {
            const appId = String(tasks.data(tasks.index(i, 0), TaskManager.AbstractTasksModel.AppId));
            if (appId.startsWith("com.maprisma.Launcher")) launcher = true;
            if (appId.startsWith("com.maprisma.Maprisma") || appId === "maprisma") maprisma = true;
        }
        launcherOpen = launcher;
        maprismaOpen = maprisma;
    }

    // Entries that are not tray icons: Maprisma Launcher (shown/hidden by its
    // command) and the clock.
    readonly property var fixedEntries: [{
        key: "maprisma-launcher", title: "Maprisma Launcher", icon: "com.maprisma.Launcher",
        tooltip: "Show or hide Maprisma Launcher", kind: "cmd",
        command: "\"$HOME/.local/bin/maprisma-launcher\" --toggle", service: "", path: "", attention: false
    }, {
        key: "clock", title: "Clock", icon: "", tooltip: "", kind: "clock",
        command: "", service: "", path: "", attention: false
    }]

    // Settings › iconsShown off: only the empty area (its double-click still toggles the
    // panel background), no icons and no clock.
    readonly property bool iconsShown: Plasmoid.configuration.iconsShown !== false

    // The drag: the entry's key, and where it would land.
    property bool dragging: false
    property string dragKey: ""
    property string targetZone: ""
    property int targetIndex: -1
    // The saved zones and hidden list when the drag began: changed meanwhile (by Maprisma
    // Manager), the drop is dropped instead of saving the stale rows over them.
    property string dragConfig: ""
    function configNow() {
        return JSON.stringify([zones(), Array.from(Plasmoid.configuration.hidden || [])]);
    }

    ListModel { id: leftModel }
    ListModel { id: centerModel }
    ListModel { id: rightModel }
    function model(zone) { return zone === "left" ? leftModel : zone === "center" ? centerModel : rightModel; }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source) => disconnectSource(source)
        function run(command) { connectSource(command) }
    }

    // --- D-Bus -----------------------------------------------------------------------

    // done(values) on success; failed() when the call errs or cannot be made (a tray item
    // that went away meanwhile), so a caller counting replies still finishes.
    function call(service, path, iface, member, args, signature, done, failed) {
        const message = { service: service, path: path, iface: iface, member: member, arguments: args };
        if (signature) message.signature = signature;
        let settled = false;  // one answer per call, whichever callback brings it
        DBus.SessionBus.asyncCall(message, reply => {
            if (settled) return;
            settled = true;
            if (!reply.isError) { if (done) done(reply.values); }
            else if (failed) failed();
        }, () => {
            if (settled) return;
            settled = true;
            if (failed) failed();
        });
    }

    // Values come as {value: …} or plain.
    function plain(v) { return v !== null && typeof v === "object" && "value" in v ? v.value : v; }

    // --- discovering the Maprisma tray items --------------------------------------------

    function refresh() {
        call("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties", "Get",
             [new DBus.string("org.kde.StatusNotifierWatcher"), new DBus.string("RegisteredStatusNotifierItems")], "(ss)",
             values => {
                 const registered = plain(values[0]) || [];
                 const found = [];
                 let pending = registered.length;
                 const finish = () => { if (--pending <= 0) update(found); };
                 if (pending === 0) { update(found); return; }
                 for (const entry of registered) {
                     const slash = entry.indexOf("/");
                     const service = slash < 0 ? entry : entry.slice(0, slash);
                     const path = slash < 0 ? "/StatusNotifierItem" : entry.slice(slash);
                     call(service, path, "org.freedesktop.DBus.Properties", "GetAll",
                          [new DBus.string("org.kde.StatusNotifierItem")], "(s)", props => {
                              const p = plain(props[0]) || {};
                              const title = String(plain(p.Title) || "");
                              if (title.startsWith("Maprisma")) {
                                  const tip = plain(p.ToolTip);
                                  const text = tip && typeof tip === "object" && tip.length >= 4  // a Qt list, no JS array
                                      ? [plain(tip[2]), plain(tip[3])].filter(t => t).join(" · ") : "";
                                  const key = String(plain(p.Id) || title);
                                  const attention = plain(p.Status) === "NeedsAttention";
                                  found.push({
                                      key: key, title: title,
                                      icon: root.resolveIcon(key, String(plain(p.IconName) || ""), attention),
                                      tooltip: text, kind: "sni", command: "", service: service, path: path,
                                      attention: attention
                                  });
                              }
                              finish();
                          }, finish);
                 }
             });
    }

    // The zones as saved; the first time, the earlier single order is the left zone.
    function zones() {
        const c = Plasmoid.configuration;
        const left = Array.from(c.zoneLeft || []), center = Array.from(c.zoneCenter || []), right = Array.from(c.zoneRight || []);
        if (left.length === 0 && right.length === 0 && (c.order || []).length > 0 && center.length <= 1)
            return { left: Array.from(c.order), center: center.length ? center : ["clock"], right: [] };
        return { left: left, center: center, right: right };
    }

    // Keep every Maprisma tray item hidden in Plasma's System Tray so newly
    // installed apps do not appear twice. Runs once per newly discovered key
    // (no-op in steady state) and respects explicit shownItems.
    property var trayHiddenSynced: ({})
    property bool traySyncBusy: false

    function hideInSystemTray(found) {
        if (!root.iconsShown || traySyncBusy) return;
        const fresh = [];
        for (const e of found) {
            const k = String(e.key || "");
            if (k && !trayHiddenSynced[k] && fresh.indexOf(k) < 0) fresh.push(k);
        }
        if (fresh.length === 0) return;
        traySyncBusy = true;
        const script =
            "var want = " + JSON.stringify(fresh) + ";\n" +
            "var ps = panels();\n" +
            "for (var i = 0; i < ps.length; i++) {\n" +
            "  var ws = ps[i].widgets('org.kde.plasma.systemtray');\n" +
            "  for (var j = 0; j < ws.length; j++) {\n" +
            "    ws[j].currentConfigGroup = ['General'];\n" +
            "    var raw = ws[j].readConfig('hiddenItems', []);\n" +
            "    var items = [];\n" +
            "    if (typeof raw === 'string') items = raw === '' ? [] : raw.split(',');\n" +
            "    else for (var k = 0; k < raw.length; k++) items.push(String(raw[k]));\n" +
            "    var rawShown = ws[j].readConfig('shownItems', []);\n" +
            "    var shown = [];\n" +
            "    if (typeof rawShown === 'string') shown = rawShown === '' ? [] : rawShown.split(',');\n" +
            "    else for (var k = 0; k < rawShown.length; k++) shown.push(String(rawShown[k]));\n" +
            "    var changed = false;\n" +
            "    for (var m = 0; m < want.length; m++) {\n" +
            "      var id = want[m];\n" +
            "      if (items.indexOf(id) < 0 && shown.indexOf(id) < 0) { items.push(id); changed = true; }\n" +
            "    }\n" +
            "    if (changed) ws[j].writeConfig('hiddenItems', items);\n" +
            "  }\n" +
            "}\n";
        call("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript",
             [new DBus.string(script)], "(s)",
             () => {
                 for (const k of fresh) trayHiddenSynced[k] = true;
                 traySyncBusy = false;
             },
             () => {
                 traySyncBusy = false;
             });
    }

    // Each entry into its zone and place (new ones at the end of the left zone,
    // the clock in the centre), changing the models only where they differ.
    // Hidden ids (the "hidden" list) are left out everywhere, fixed entries too.
    function update(found) {
        hideInSystemTray(found);
        if (dragging) return;
        const hidden = Array.from(Plasmoid.configuration.hidden || []);
        const all = fixedEntries.concat(found).filter(e => hidden.indexOf(e.key) < 0);
        const z = zones();
        const placed = { left: [], center: [], right: [] };
        for (const e of all) {
            let zone = zoneNames.find(n => z[n].indexOf(e.key) >= 0);
            if (!zone) zone = e.key === "clock" ? "center" : "left";
            placed[zone].push(e);
        }
        for (const zone of zoneNames) {
            const order = z[zone];
            placed[zone].sort((a, b) => {
                const ia = order.indexOf(a.key), ib = order.indexOf(b.key);
                if (ia >= 0 && ib >= 0) return ia - ib;
                if (ia >= 0) return -1;
                if (ib >= 0) return 1;
                return a.title.localeCompare(b.title);
            });
            sync(model(zone), placed[zone]);
        }
    }

    function sync(m, list) {
        for (let i = 0; i < list.length; i++) {
            let at = -1;
            for (let k = 0; k < m.count; k++) if (m.get(k).key === list[i].key) { at = k; break; }
            if (at < 0) m.insert(i, list[i]);
            else {
                if (at !== i) m.move(at, i, 1);
                m.set(i, list[i]);
            }
        }
        while (m.count > list.length) m.remove(m.count - 1);
    }

    function saveZones() {
        const keys = m => { const out = []; for (let i = 0; i < m.count; i++) out.push(m.get(i).key); return out; };
        Plasmoid.configuration.zoneLeft = keys(leftModel);
        Plasmoid.configuration.zoneCenter = keys(centerModel);
        Plasmoid.configuration.zoneRight = keys(rightModel);
    }

    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    // The solid background follows the wallpaper and colour scheme (a no-op
    // while nothing changed).
    readonly property string colorTool: "\"$HOME/.local/bin/maprisma-panel-color\""
    Timer { interval: 10000; running: true; repeat: true; triggeredOnStart: true; onTriggered: shell.run(root.colorTool) }
    function toggleBackground() { shell.run(root.colorTool + " --toggle") }

    // --- clicks ----------------------------------------------------------------------

    function activate(entry, secondary) {
        if (entry.kind === "cmd") { shell.run(entry.command); return; }
        if (entry.kind === "clock") { calendar.visible = !calendar.visible; return; }
        call(entry.service, entry.path, "org.kde.StatusNotifierItem", secondary ? "SecondaryActivate" : "Activate",
             [new DBus.int32(0), new DBus.int32(0)], "(ii)");
    }

    // The app's own menu (com.canonical.dbusmenu) in a popup like the
    // calendar's: entries, a submenu shown as a titled section, separators.
    // (PlasmaExtras.Menu does not open from this panel.)
    ListModel { id: menuModel }
    property string menuService: ""
    property string menuPath: ""

    PlasmaCore.Dialog {
        id: menuPopup
        visible: false
        location: PlasmaCore.Types.TopEdge
        type: PlasmaCore.Dialog.PopupMenu
        hideOnWindowDeactivate: true
        mainItem: ColumnLayout {
            spacing: 0
            width: Math.max(Kirigami.Units.gridUnit * 14, implicitWidth)
            height: implicitHeight
            Repeater {
                model: menuModel
                delegate: Loader {
                    required property var model
                    Layout.fillWidth: true
                    sourceComponent: model.kind === "separator" ? separatorRow : model.kind === "section" ? sectionRow : itemRow
                    Component {
                        id: separatorRow
                        Kirigami.Separator { implicitHeight: Kirigami.Units.smallSpacing * 2 }
                    }
                    Component {
                        id: sectionRow
                        PlasmaExtras.Heading {
                            level: 5
                            text: model.label
                            leftPadding: Kirigami.Units.smallSpacing * 2
                            topPadding: Kirigami.Units.smallSpacing
                            opacity: 0.7
                        }
                    }
                    Component {
                        id: itemRow
                        PlasmaComponents.ItemDelegate {
                            text: model.label + (model.checked ? "  ✓" : "")
                            enabled: model.enabled
                            onClicked: {
                                menuPopup.visible = false;
                                root.call(root.menuService, root.menuPath, "com.canonical.dbusmenu", "Event",
                                          [new DBus.int32(model.itemId), new DBus.string("clicked"),
                                           new DBus.variant(0), new DBus.uint32(0)], "(isvu)");
                            }
                        }
                    }
                }
            }
        }
    }

    // Opens the popup once its new entries have a size (the layout measures
    // them a frame later; an empty popup is not shown at all).
    Timer {
        id: openMenu
        property int tries: 0
        interval: 16
        onTriggered: {
            if (menuPopup.mainItem.implicitHeight > 0 || ++tries > 20) menuPopup.visible = true;
            else start();
        }
    }

    function showMenu(entry, visualParent) {
        if (entry.kind !== "sni") return;
        if (menuPopup.visible && menuService === entry.service) { menuPopup.visible = false; return; }
        const service = entry.service;
        call(service, entry.path, "org.freedesktop.DBus.Properties", "Get",
             [new DBus.string("org.kde.StatusNotifierItem"), new DBus.string("Menu")], "(ss)", v => {
                 const path = String(plain(v[0]) || "/MenuBar");
                 call(service, path, "com.canonical.dbusmenu", "AboutToShow", [new DBus.int32(0)], "(i)", () => {});
                 call(service, path, "com.canonical.dbusmenu", "GetLayout",
                      [new DBus.int32(0), new DBus.int32(-1), []], "(iias)", values => {
                          menuModel.clear();
                          const layout = values[1];
                          addItems(layout && layout[2] ? layout[2] : []);
                          if (menuModel.count === 0) return;
                          root.menuService = service;
                          root.menuPath = path;
                          menuPopup.visualParent = visualParent;
                          openMenu.tries = 0;
                          openMenu.start();
                      });
             });
    }

    function addItems(children) {
        for (const child of children) {
            const node = plain(child);
            if (!node || typeof node !== "object" || node.length === undefined) continue;  // Qt lists are no JS arrays
            const id = plain(node[0]);
            const props = node[1] || {};
            const kids = node[2] || [];
            if (plain(props.visible) === false) continue;
            const type = plain(props.type);
            const label = String(plain(props.label) || "").replace(/_(?!_)/g, "").replace(/__/g, "_");
            if (type === "separator") { menuModel.append({ kind: "separator", label: "", itemId: id, enabled: false, checked: false }); continue; }
            if (kids.length > 0) {
                menuModel.append({ kind: "section", label: label, itemId: id, enabled: false, checked: false });
                addItems(kids);
                continue;
            }
            menuModel.append({ kind: "item", label: label, itemId: Number(id), enabled: plain(props.enabled) !== false,
                               checked: plain(props["toggle-state"]) === 1 });
        }
    }

    // --- the clock and its calendar ---------------------------------------------------------

    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }

    PlasmaCore.Dialog {
        id: calendar
        visible: false
        location: PlasmaCore.Types.TopEdge
        type: PlasmaCore.Dialog.PopupMenu
        hideOnWindowDeactivate: true
        mainItem: PlasmaCalendar.MonthView {
            width: Kirigami.Units.gridUnit * 22
            height: Kirigami.Units.gridUnit * 20
            today: root.now
            showWeekNumbers: true
        }
    }

    // --- dragging --------------------------------------------------------------------------

    // Where a drop at x (in the area) would land: the zone whose part of the
    // panel x is in (the borders halfway between the zones), and the place
    // among that zone's entries.
    function targetAt(x, area) {
        const rows = { left: area.leftRow, center: area.centerRow, right: area.rightRow };
        const end = r => r.x + Math.max(r.width, 1);
        const b1 = (end(rows.left) + rows.center.x) / 2;
        const b2 = (end(rows.center) + rows.right.x) / 2;
        const zone = x < b1 ? "left" : x < b2 ? "center" : "right";
        const row = rows[zone];
        let index = 0;
        for (let i = 0; i < row.children.length; i++) {
            const c = row.children[i];
            if (!c.isEntry) continue;
            if (row.x + c.x + c.width / 2 < x) index++;
        }
        return [zone, index];
    }

    function drop() {
        if (configNow() !== dragConfig) {
            dragging = false; dragKey = ""; targetZone = ""; targetIndex = -1;
            refresh();
            return;
        }
        let fromZone = "", fromIndex = -1;
        for (const zone of zoneNames) {
            const m = model(zone);
            for (let i = 0; i < m.count; i++) if (m.get(i).key === dragKey) { fromZone = zone; fromIndex = i; }
        }
        if (fromZone && targetZone) {
            let to = targetIndex;
            if (fromZone === targetZone) {
                if (to > fromIndex) to--;
                if (to !== fromIndex) model(fromZone).move(fromIndex, to, 1);
            } else {
                const entry = Object.assign({}, model(fromZone).get(fromIndex));
                model(fromZone).remove(fromIndex);
                model(targetZone).insert(Math.min(to, model(targetZone).count), entry);
            }
            saveZones();
        }
        dragging = false; dragKey = ""; targetZone = ""; targetIndex = -1;
    }

    // --- the panel -----------------------------------------------------------------------

    fullRepresentation: Item {
        id: area
        Layout.fillWidth: true
        Layout.minimumWidth: (root.iconsShown ? leftRow.width + centerRow.width + rightRow.width : 0)
                             + Kirigami.Units.gridUnit * 2
        Layout.preferredWidth: 100000

        property alias leftRow: leftRow
        property alias centerRow: centerRow
        property alias rightRow: rightRow

        // The empty panel: a left double-click toggles its background.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onDoubleClicked: root.toggleBackground()
        }

        // The centre zone is centred on the screen, not on this widget.
        property real screenCentre: width / 2
        function recentre() {
            if (!area.Window.window) return;
            const left = area.mapToGlobal(0, 0).x - area.Screen.virtualX;
            screenCentre = area.Screen.width / 2 - left;
        }
        Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: area.recentre() }
        onWidthChanged: recentre()

        Component {
            id: entryDelegate
            Item {
                id: cell
                required property int index
                required property var model
                property string zone: ""
                readonly property bool isEntry: true
                readonly property bool isClock: cell.model.kind === "clock"
                readonly property bool isLauncher: cell.model.key === "maprisma-launcher"
                width: isClock ? clockText.implicitWidth + Kirigami.Units.largeSpacing * 2 : area.height
                height: area.height
                opacity: root.dragging && root.dragKey === cell.model.key ? 0.45 : 1

                // While dragging: a separator before every entry, and the place
                // a drop lands as an accent line.
                Rectangle {
                    visible: root.dragging
                    width: 1; height: Math.round(parent.height * 0.6)
                    anchors.verticalCenter: parent.verticalCenter
                    x: -Math.round(Kirigami.Units.smallSpacing / 2) - 1
                    color: Kirigami.Theme.textColor; opacity: 0.3
                }
                Rectangle {
                    visible: root.dragging && root.targetZone === cell.zone && root.targetIndex === cell.index
                    width: 3; radius: 1; height: Math.round(parent.height * 0.85)
                    anchors.verticalCenter: parent.verticalCenter
                    x: -Math.round(Kirigami.Units.smallSpacing / 2) - 2
                    color: root.accentColor
                }

                Kirigami.Icon {
                    visible: !cell.isClock && !cell.isLauncher
                    anchors.fill: parent
                    anchors.margins: Math.round(parent.height * 0.12)
                    source: cell.isClock || cell.isLauncher ? "" : cell.model.icon
                    active: mouse.containsMouse && !root.dragging
                    // Every symbolic icon in the panel's text colour; an "on" icon
                    // (<id>-active-symbolic) in the scheme's accent, as Maprisma Shell draws it.
                    isMask: root.isSymbolicIcon(cell.model.icon)
                    color: root.isActiveIcon(cell.model.icon) ? root.accentColor
                         : root.isSymbolicIcon(cell.model.icon) ? Kirigami.Theme.textColor
                         : "transparent"
                }
                // Maprisma Launcher: the glyph Maprisma Shell shows, white, the accent while open.
                PlasmaComponents.Label {
                    visible: cell.isLauncher
                    anchors.centerIn: parent
                    text: "\u{f08c7}"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: Math.round(cell.height * 0.6)
                    color: root.launcherOpen ? root.accentColor : Kirigami.Theme.textColor
                }
                // One line as COSMIC's panel clock: weekday, day and month in the locale's words,
                // then the time (24 h), in the panel's text at nearly half its height.
                PlasmaComponents.Label {
                    id: clockText
                    visible: cell.isClock
                    anchors.centerIn: parent
                    font.pixelSize: Math.round(cell.height * 0.47)
                    font.weight: Font.DemiBold
                    text: Qt.locale().toString(root.now, "ddd d. MMM") + "   " + Qt.formatTime(root.now, "HH:mm")
                }
                Rectangle {
                    visible: cell.model.attention
                    width: Math.round(parent.height * 0.22); height: width; radius: width / 2
                    color: Kirigami.Theme.positiveTextColor
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                }

                PlasmaCore.ToolTipArea {
                    anchors.fill: parent
                    mainText: cell.isClock ? Qt.formatDate(root.now, Qt.locale().dateFormat(Locale.LongFormat)) : cell.model.title
                    subText: cell.model.tooltip
                    active: !root.dragging
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    pressAndHoldInterval: 400

                    onPressAndHold: (event) => {
                        if (event.button !== Qt.LeftButton) return;
                        root.dragKey = cell.model.key;
                        root.dragConfig = root.configNow();
                        root.dragging = true;
                        const p = mapToItem(area, event.x, event.y);
                        [root.targetZone, root.targetIndex] = root.targetAt(p.x, area);
                    }
                    onPositionChanged: (event) => {
                        if (!root.dragging) return;
                        const p = mapToItem(area, event.x, event.y);
                        [root.targetZone, root.targetIndex] = root.targetAt(p.x, area);
                    }
                    onReleased: if (root.dragging) root.drop()
                    onCanceled: { root.dragging = false; root.dragKey = ""; }
                    onClicked: (event) => {
                        if (event.button === Qt.RightButton) root.showMenu(cell.model, cell);
                        else root.activate(cell.model, event.button === Qt.MiddleButton);
                    }
                }
            }
        }

        // An empty zone while dragging: a slot to drop into; at the end of a
        // zone: the accent line when a drop lands after the last entry.
        component ZoneEnd: Item {
            property string zone
            property int count
            width: count === 0 ? (root.dragging ? area.height : 0) : 4
            height: area.height
            Rectangle {
                visible: root.dragging && parent.count === 0
                anchors.fill: parent; anchors.margins: Math.round(parent.height * 0.15)
                radius: Kirigami.Units.smallSpacing
                color: "transparent"
                border.width: 1
                border.color: root.targetZone === parent.zone ? root.accentColor : Kirigami.Theme.textColor
                opacity: root.targetZone === parent.zone ? 1 : 0.35
            }
            Rectangle {
                visible: root.dragging && parent.count > 0 && root.targetZone === parent.zone && root.targetIndex >= parent.count
                width: 3; radius: 1; height: Math.round(parent.height * 0.85)
                anchors.verticalCenter: parent.verticalCenter
                color: root.accentColor
            }
        }

        Row {
            id: leftRow
            visible: root.iconsShown
            anchors.left: parent.left
            height: parent.height
            spacing: Kirigami.Units.smallSpacing
            Repeater { model: leftModel; delegate: entryDelegate; onItemAdded: (i, item) => item.zone = "left" }
            ZoneEnd { zone: "left"; count: leftModel.count }
        }
        Row {
            id: centerRow
            visible: root.iconsShown
            x: Math.round(Math.max(leftRow.width + Kirigami.Units.gridUnit,
                                   Math.min(area.screenCentre - width / 2, rightRow.x - width - Kirigami.Units.gridUnit)))
            height: parent.height
            spacing: Kirigami.Units.smallSpacing
            Repeater { model: centerModel; delegate: entryDelegate; onItemAdded: (i, item) => item.zone = "center" }
            ZoneEnd { zone: "center"; count: centerModel.count }
        }
        Row {
            id: rightRow
            visible: root.iconsShown
            anchors.right: parent.right
            height: parent.height
            spacing: Kirigami.Units.smallSpacing
            Repeater { model: rightModel; delegate: entryDelegate; onItemAdded: (i, item) => item.zone = "right" }
            ZoneEnd { zone: "right"; count: rightModel.count }
        }
    }
}
