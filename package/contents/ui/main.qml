/*
 * Maprisma Icons: the Maprisma apps' tray icons (StatusNotifierItems whose
 * title starts with "Maprisma") plus Maprisma Launcher, in one row on the
 * panel. Plasma's system tray sorts its icons itself; here the user decides:
 * click and hold an icon, then drag it to another place (saved).
 *
 * Clicks do what the tray icon does: left = Activate, middle =
 * SecondaryActivate, right = the app's own menu (com.canonical.dbusmenu).
 */
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.plasma.workspace.dbus as DBus
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    // Maprisma Launcher has no tray icon of its own: shown/hidden by its command.
    readonly property var fixedEntries: [{
        key: "maprisma-launcher",
        title: "Maprisma Launcher",
        icon: "com.maprisma.Launcher",
        tooltip: "Show or hide Maprisma Launcher",
        kind: "cmd",
        command: "\"$HOME/.local/bin/maprisma-launcher\" --toggle",
        service: "",
        path: "",
        attention: false
    }]

    property bool dragging: false
    property int dragIndex: -1

    ListModel { id: icons }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source) => disconnectSource(source)
        function run(command) { connectSource(command) }
    }

    // --- D-Bus -----------------------------------------------------------------------

    function call(service, path, iface, member, args, signature, done) {
        const message = { service: service, path: path, iface: iface, member: member, arguments: args };
        if (signature) message.signature = signature;
        DBus.SessionBus.asyncCall(message, reply => {
            if (!reply.isError && done) done(reply.values);
        }, () => {});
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
                                  const text = Array.isArray(tip) && tip.length >= 4
                                      ? [plain(tip[2]), plain(tip[3])].filter(t => t).join(" · ") : "";
                                  found.push({
                                      key: String(plain(p.Id) || title),
                                      title: title,
                                      icon: String(plain(p.IconName) || "application-x-executable"),
                                      tooltip: text,
                                      kind: "sni",
                                      command: "",
                                      service: service,
                                      path: path,
                                      attention: plain(p.Status) === "NeedsAttention"
                                  });
                              }
                              finish();
                          });
                 }
             });
    }

    // Puts the entries in the user's order (new ones at the end, by name) and
    // changes the model only where it differs, so a drag is not disturbed.
    function update(found) {
        if (dragging) return;
        const all = fixedEntries.concat(found);
        const order = Plasmoid.configuration.order || [];
        all.sort((a, b) => {
            const ia = order.indexOf(a.key), ib = order.indexOf(b.key);
            if (ia >= 0 && ib >= 0) return ia - ib;
            if (ia >= 0) return -1;
            if (ib >= 0) return 1;
            return a.title.localeCompare(b.title);
        });
        for (let i = 0; i < all.length; i++) {
            const at = indexOfKey(all[i].key);
            if (at < 0) icons.insert(i, all[i]);
            else {
                if (at !== i) icons.move(at, i, 1);
                icons.set(i, all[i]);
            }
        }
        while (icons.count > all.length) icons.remove(icons.count - 1);
    }

    function indexOfKey(key) {
        for (let i = 0; i < icons.count; i++) if (icons.get(i).key === key) return i;
        return -1;
    }

    function saveOrder() {
        const keys = [];
        for (let i = 0; i < icons.count; i++) keys.push(icons.get(i).key);
        Plasmoid.configuration.order = keys;
    }

    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    // --- clicks ----------------------------------------------------------------------

    function activate(entry, secondary) {
        if (entry.kind === "cmd") { shell.run(entry.command); return; }
        call(entry.service, entry.path, "org.kde.StatusNotifierItem", secondary ? "SecondaryActivate" : "Activate",
             [new DBus.int32(0), new DBus.int32(0)], "(ii)");
    }

    PlasmaExtras.Menu {
        id: menu
        property string service: ""
        property string path: ""
    }

    Component {
        id: menuItemComponent
        PlasmaExtras.MenuItem {
            property int itemId: -1
            onClicked: root.call(menu.service, menu.path, "com.canonical.dbusmenu", "Event",
                                 [new DBus.int32(itemId), new DBus.string("clicked"),
                                  new DBus.variant(0), new DBus.uint32(0)], "(isvu)")
        }
    }

    // The app's own menu: its items, a submenu shown as a titled section.
    function showMenu(entry, visualParent) {
        if (entry.kind === "cmd") return;
        menu.service = entry.service;
        menu.path = "/MenuBar";
        call(entry.service, entry.path, "org.freedesktop.DBus.Properties", "Get",
             [new DBus.string("org.kde.StatusNotifierItem"), new DBus.string("Menu")], "(ss)", v => {
                 const menuPath = String(plain(v[0]) || "/MenuBar");
                 menu.path = menuPath;
                 call(entry.service, menuPath, "com.canonical.dbusmenu", "AboutToShow", [new DBus.int32(0)], "(i)", () => {});
                 call(entry.service, menuPath, "com.canonical.dbusmenu", "GetLayout",
                      [new DBus.int32(0), new DBus.int32(-1), []], "(iias)", values => {
                          menu.clearMenuItems();
                          const layout = values[1];
                          addItems(layout && layout[2] ? layout[2] : []);
                          menu.visualParent = visualParent;
                          menu.openRelative();
                      });
             });
    }

    function addItems(children) {
        for (const child of children) {
            const node = plain(child);
            if (!Array.isArray(node)) continue;
            const id = plain(node[0]);
            const props = node[1] || {};
            const kids = node[2] || [];
            if (props.visible === false || plain(props.visible) === false) continue;
            const type = plain(props.type);
            const label = String(plain(props.label) || "").replace(/_(?!_)/g, "").replace(/__/g, "_");
            if (type === "separator") { menu.addMenuItem(menuItemComponent.createObject(menu, { separator: true })); continue; }
            if (kids.length > 0 || plain(props["children-display"]) === "submenu" && kids.length > 0) {
                menu.addSection(label);
                addItems(kids);
                continue;
            }
            const toggle = plain(props["toggle-type"]);
            const item = menuItemComponent.createObject(menu, {
                itemId: id,
                text: label,
                enabled: plain(props.enabled) !== false,
                checkable: toggle === "radio" || toggle === "checkmark",
                checked: plain(props["toggle-state"]) === 1
            });
            menu.addMenuItem(item);
        }
    }

    // --- the row -----------------------------------------------------------------------

    fullRepresentation: RowLayout {
        id: row
        spacing: Kirigami.Units.smallSpacing
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth

        Repeater {
            id: repeater
            model: icons
            delegate: Item {
                id: cell
                required property int index
                required property var model
                Layout.preferredWidth: Math.round(row.height)
                Layout.preferredHeight: Math.round(row.height)
                Layout.fillHeight: true
                opacity: root.dragging && root.dragIndex === index ? 0.55 : 1
                scale: root.dragging && root.dragIndex === index ? 1.15 : 1
                Behavior on scale { NumberAnimation { duration: Kirigami.Units.shortDuration } }

                Kirigami.Icon {
                    anchors.fill: parent
                    anchors.margins: Math.round(parent.height * 0.12)
                    source: cell.model.icon
                    active: mouse.containsMouse && !root.dragging
                }
                // An app that asks for attention (a recorded test, a running session…).
                Rectangle {
                    visible: cell.model.attention
                    width: Math.round(parent.height * 0.22); height: width; radius: width / 2
                    color: Kirigami.Theme.positiveTextColor
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                }

                PlasmaCore.ToolTipArea {
                    anchors.fill: parent
                    mainText: cell.model.title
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
                        root.dragging = true;
                        root.dragIndex = cell.index;
                    }
                    onPositionChanged: (event) => {
                        if (!root.dragging) return;
                        const p = mapToItem(row, event.x, event.y);
                        const step = cell.width + row.spacing;
                        const target = Math.max(0, Math.min(icons.count - 1, Math.floor(p.x / step)));
                        if (target !== root.dragIndex) {
                            icons.move(root.dragIndex, target, 1);
                            root.dragIndex = target;
                        }
                    }
                    onReleased: {
                        if (!root.dragging) return;
                        root.dragging = false;
                        root.dragIndex = -1;
                        root.saveOrder();
                    }
                    onCanceled: { root.dragging = false; root.dragIndex = -1; }
                    onClicked: (event) => {
                        const entry = icons.get(cell.index);
                        if (event.button === Qt.RightButton) root.showMenu(entry, cell);
                        else root.activate(entry, event.button === Qt.MiddleButton);
                    }
                }
            }
        }
    }
}
