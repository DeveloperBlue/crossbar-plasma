/*
 * CrossBar Pager — column strip + app icon rows
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kcmutils as KCMUtils
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasmoid
import org.kde.plasma.workspace.dbus as DBus
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation
    // Desktop under the pointer, for the cell tooltip
    property string tipDeskId: ""
    toolTipMainText: tipDeskId ? desktopTooltip(deskById(tipDeskId)) || "CrossBar Pager" : "CrossBar Pager"
    toolTipSubText: notCrossbarSession ? "Not a CrossBar session"
        : (columnCount > 0 ? (columnCount + " columns") : "Waiting for KWin…")

    // Connector name for this panel's screen (e.g. DP-1); set from compactRepresentation
    property string panelScreenName: ""
    property int desktopPulse: 0
    property int tasksRev: 0
    property string lastStateKey: ""
    readonly property int pageGap: 5
    // Fixed edge icon size, independent of the main "Icon size" setting
    readonly property int edgeIconSize: 8

    // True when the running compositor is stock KWin (no CrossBar D-Bus API).
    property bool notCrossbarSession: false
    property int desktopRows: 2
    property var columnRows: []
    property var columnHeights: []
    property var columnHomes: []
    property var desktopList: []
    // Row-major grid matching KWin: grid[row][column] -> desk or null
    property var desktopGrid: []

    // Column under the pointer, and the desktop it showed when the context menu opened
    property int hoveredColumn: -1
    property var menuDesk: null

    readonly property int columnCount: {
        if (columnHeights && columnHeights.length)
            return columnHeights.length;
        return columnRows.length;
    }

    // Per-screen current when per-output VDs are on; else same as global current
    readonly property string currentId: {
        desktopPulse;
        vdInfo.currentDesktop;
        panelScreenName;
        var id;
        // The per-screen lookups only exist on Plasma 6.7 and later; before that
        // there is one current desktop for every screen.
        if (panelScreenName.length && typeof vdInfo.currentDesktopByScreenName === "function")
            id = vdInfo.currentDesktopByScreenName(panelScreenName);
        else if (Plasmoid.containment && Plasmoid.containment.screenGeometry
                 && typeof vdInfo.currentDesktopByScreenGeometry === "function")
            id = vdInfo.currentDesktopByScreenGeometry(Plasmoid.containment.screenGeometry);
        else
            id = vdInfo.currentDesktop;
        return id !== undefined && id !== null ? String(id) : "";
    }

    TaskManager.VirtualDesktopInfo {
        id: vdInfo
    }

    Connections {
        target: vdInfo
        // Poll too, so the column slides with the highlight instead of on the next tick
        function onCurrentDesktopChanged() {
            root.desktopPulse++;
            root.poll();
        }
        function onCurrentDesktopForScreenChanged(screenName) {
            if (!root.panelScreenName.length || screenName === root.panelScreenName) {
                root.desktopPulse++;
                root.poll();
            }
        }
    }

    // One shared window model — filter per cell in the delegate
    TaskManager.TasksModel {
        id: allTasks
        groupMode: TaskManager.TasksModel.GroupApplications
        filterHidden: true
        sortMode: TaskManager.TasksModel.SortAlpha
    }

    Connections {
        target: allTasks
        function onDataChanged(topLeft, bottomRight, roles) {
            // Ignore transient state roles (active/minimized/...) so icon
            // transition animations are not rebuilt mid-flight.
            if (!roles || roles.length === 0) {
                root.tasksRev++;
                return;
            }
            var R = TaskManager.AbstractTasksModel;
            for (var i = 0; i < roles.length; ++i) {
                var role = roles[i];
                if (role === Qt.DecorationRole
                        || role === R.VirtualDesktops
                        || role === R.IsOnAllVirtualDesktops
                        || role === R.IsLauncher
                        || role === R.IsStartup) {
                    root.tasksRev++;
                    return;
                }
            }
        }
        function onRowsInserted() { root.tasksRev++; }
        function onRowsRemoved() { root.tasksRev++; }
        function onModelReset() { root.tasksRev++; }
    }

    // D-Bus values arrive wrapped; Number() and String() unwrap them.
    function numbers(list) {
        var out = [];
        for (var i = 0; list && i < list.length; ++i)
            out.push(Number(list[i]));
        return out;
    }

    function sameNumbers(a, b) {
        if (a.length !== b.length)
            return false;
        for (var i = 0; i < a.length; ++i) {
            if (Number(a[i]) !== Number(b[i]))
                return false;
        }
        return true;
    }

    // Row-major grid of desktops, null for holes, laid out the way KWin does.
    function buildGrid(desks, rows, heights, homes) {
        var grid = [];
        var next = 0;
        if (heights.length && heights.length === homes.length) {
            var maxHome = Math.max.apply(null, homes);
            var maxBelow = 0;
            for (var c = 0; c < heights.length; ++c)
                maxBelow = Math.max(maxBelow, heights[c] - 1 - homes[c]);
            for (var y = 0; y < 1 + maxHome + maxBelow; ++y)
                grid.push(new Array(heights.length).fill(null));
            for (var x = 0; x < heights.length; ++x) {
                var top = maxHome - homes[x];
                for (var local = 0; local < heights[x] && next < desks.length; ++local)
                    grid[top + local][x] = desks[next++];
            }
            return grid;
        }
        // No column layout: KWin's plain grid, filled row by row
        rows = Math.max(1, rows);
        var columns = Math.max(1, Math.ceil(desks.length / rows));
        for (var r = 0; r < rows; ++r) {
            var row = [];
            for (var col = 0; col < columns; ++col)
                row.push(next < desks.length ? desks[next++] : null);
            grid.push(row);
        }
        return grid;
    }

    // props: KWin's VirtualDesktopManager properties. The current desktop comes
    // from VirtualDesktopInfo instead, which knows the panel's screen.
    function applyState(props) {
        if (!props)
            return;
        // Stock KWin has no columnRows: not a CrossBar compositor.
        notCrossbarSession = props.columnRows === undefined;
        if (notCrossbarSession) {
            lastStateKey = "";
            if (columnRows.length || columnHeights.length || columnHomes.length
                    || desktopList.length || desktopGrid.length) {
                columnRows = [];
                columnHeights = [];
                columnHomes = [];
                desktopList = [];
                desktopGrid = [];
            }
            return;
        }
        var newColumnRows = numbers(props.columnRows);
        var newColumnHeights = numbers(props.columnHeights);
        var newColumnHomes = numbers(props.columnHomes);
        var desks = [];
        for (var i = 0; props.desktops && i < props.desktops.length; ++i) {
            var d = props.desktops[i];
            desks.push({ position: Number(d[0]), id: String(d[1]), name: String(d[2]) });
        }
        var grid = buildGrid(desks, Number(props.rows), newColumnHeights, newColumnHomes);
        // Keep desktopGrid stable across ordinary row switches so icon models
        // are not rebuilt (which would cut short their transition animations).
        var gridKey = JSON.stringify([newColumnHeights, newColumnHomes, desks, grid]);
        if (gridKey !== lastStateKey) {
            lastStateKey = gridKey;
            columnHeights = newColumnHeights;
            columnHomes = newColumnHomes;
            desktopList = desks;
            desktopGrid = grid;
            desktopRows = grid.length;
        }
        if (!sameNumbers(columnRows, newColumnRows))
            columnRows = newColumnRows;
        desktopPulse++;
    }

    function desktopAt(column, row) {
        if (column < 0 || column >= columnCount || row < 0 || row >= desktopGrid.length)
            return null;
        return desktopGrid[row][column] || null;
    }

    function rememberedRow(column) {
        if (column >= 0 && column < columnRows.length)
            return Number(columnRows[column]) || 0;
        return 0;
    }

    // KWin desktop number (1-based). Matches shortcuts / internal id order.
    function desktopNumber(desk) {
        if (!desk)
            return 0;
        return Number(desk.position) + 1;
    }

    // Accessible name: the desktop's name, or "Desktop N" when unnamed
    function desktopLabel(desk) {
        if (!desk)
            return "";
        return desk.name || ("Desktop " + desktopNumber(desk));
    }

    function deskById(id) {
        for (var i = 0; i < desktopList.length; ++i) {
            if (String(desktopList[i].id) === id)
                return desktopList[i];
        }
        return null;
    }

    // Hover tooltip, per the "Tooltip shows" setting: the pager number (what
    // "Window to Desktop N" and the tile show) and/or the name, e.g. "4 · Desktop 7"
    function desktopTooltip(desk) {
        if (!desk)
            return "";
        var mode = Number(Plasmoid.configuration.tooltipContent);
        if (mode === 1)
            return desktopLabel(desk);
        if (mode === 2)
            return String(desktopNumber(desk));
        return desktopNumber(desk) + " · " + desktopLabel(desk);
    }

    // Grid rows that actually have a desktop in this column (top → bottom).
    function validRowsForColumn(column) {
        var out = [];
        for (var r = 0; r < desktopRows; ++r) {
            if (desktopAt(column, r))
                out.push(r);
        }
        return out;
    }

    function taskOnDesktop(virtualDesktops, onAll, desk) {
        if (!desk)
            return false;
        if (onAll)
            return true;
        if (!virtualDesktops)
            return false;
        // Wayland: list of desktop id strings. X11: uint desktop numbers.
        var id = String(desk.id);
        var x11 = Number(desk.position) + 1; // KWin X11 numbers are 1-based
        for (var i = 0; i < virtualDesktops.length; ++i) {
            var v = virtualDesktops[i];
            if (String(v) === id)
                return true;
            if (Number(v) === x11 || Number(v) === Number(desk.position))
                return true;
        }
        return false;
    }

    // App task entries on a desk, in task-model order. The key identifies the
    // same app on the same desk across role changes (main <-> edge).
    function taskEntriesForDesk(desk) {
        var out = [];
        if (!desk)
            return out;
        var n = allTasks.count;
        var R = TaskManager.AbstractTasksModel;
        for (var i = 0; i < n; ++i) {
            var idx = allTasks.index(i, 0);
            if (allTasks.data(idx, R.IsLauncher) === true)
                continue;
            if (allTasks.data(idx, R.IsStartup) === true)
                continue;
            if (!taskOnDesktop(allTasks.data(idx, R.VirtualDesktops),
                               allTasks.data(idx, R.IsOnAllVirtualDesktops) === true,
                               desk))
                continue;
            out.push({
                key: String(desk.id) + "|" + i,
                icon: allTasks.data(idx, Qt.DecorationRole)
            });
        }
        return out;
    }

    // Edge app entries from the nearest desk outward, above (above=true) or
    // below this desk in its column, up to the configured cap. Immediate mode
    // uses only the adjacent desk; cumulative mode keeps walking outward.
    function edgeEntriesFor(column, row, above) {
        var out = [];
        if (!Plasmoid.configuration.showEdgeIcons
                || column < 0 || column >= columnCount)
            return out;
        var limit = Math.floor(Number(Plasmoid.configuration.edgeIconLimit));
        if (!isFinite(limit) || limit < 1)
            limit = 6;
        var immediateOnly = Number(Plasmoid.configuration.edgeIconMode) === 1;
        var step = above ? -1 : 1;
        for (var r = row + step; r >= 0 && r < desktopRows; r += step) {
            var desk = desktopAt(column, r);
            if (!desk)
                continue;
            var entries = taskEntriesForDesk(desk);
            for (var i = 0; i < entries.length && out.length < limit; ++i)
                out.push(entries[i]);
            if (immediateOnly || out.length >= limit)
                break;
        }
        return out;
    }

    // Layout of all icons in one column for the currently visible desk row:
    // main icons in the centre and partially hidden icons on the top/bottom edges.
    // Returns { slots: { key: { x, y, size, opacity } }, more: ... | null }.
    function visibleIconLayout(column, row, width, height, iconSize) {
        var slots = {};
        var more = null;
        if (column < 0 || column >= columnCount)
            return { slots: slots, more: more };

        var iconGap = 2;
        var pitch = iconSize + iconGap;
        var perCol = Math.min(2, Math.max(1, Math.floor((height - 2 + iconGap) / pitch)));
        var maxCols = Math.max(1, Math.floor((width - 4 + iconGap) / pitch));
        var capacity = perCol * maxCols;
        var mainDesk = desktopAt(column, row);
        if (mainDesk) {
            var mainEntries = taskEntriesForDesk(mainDesk);
            var wanted = mainEntries.length;
            var shown = wanted;
            var moreCount = 0;
            var total = wanted;
            if (wanted > capacity) {
                total = capacity;
                shown = Math.max(0, capacity - 1);
                moreCount = wanted - shown;
            }
            var pos = iconSlotPositions(
                total, width, height, iconSize, iconGap,
                Plasmoid.configuration.showNumbers);
            for (var k = 0; k < shown && k < pos.length; ++k) {
                slots[mainEntries[k].key] = {
                    x: pos[k].x,
                    y: pos[k].y,
                    size: iconSize,
                    opacity: Plasmoid.configuration.showIcons ? 1 : 0
                };
            }
            if (moreCount > 0 && shown < pos.length) {
                more = {
                    x: pos[shown].x,
                    y: pos[shown].y,
                    size: iconSize,
                    text: "+" + moreCount
                };
            }
        }

        var edgeGap = 2;
        var edgeBase = root.edgeIconSize;
        function addEdge(entries, above) {
            var count = entries.length;
            if (count <= 0 || !Plasmoid.configuration.showEdgeIcons)
                return;
            var fit = Math.floor(
                (width - 4 - (count - 1) * edgeGap) / count);
            var size = Math.max(4, Math.min(edgeBase, fit));
            var totalW = count * size + (count - 1) * edgeGap;
            var startX = width / 2 - totalW / 2;
            // Only 1/3 of an edge icon hangs off the panel (2/3 stays visible).
            var y = above ? -size / 3 : height - size * 2 / 3;
            for (var i = 0; i < count; ++i) {
                slots[entries[i].key] = {
                    x: Math.round(startX + i * (size + edgeGap)),
                    y: y,
                    size: size,
                    opacity: 1
                };
            }
        }
        addEdge(edgeEntriesFor(column, row, true), true);
        addEdge(edgeEntriesFor(column, row, false), false);
        return { slots: slots, more: more };
    }

    // Symmetric 2-row icon layout around the cell's vertical axis:
    // - 1 icon drops to the bottom row when numbers are shown (1 on the centre row
    //   would sit right under the number), or sits dead-centre when numbers are off.
    // - 2 icons sit on the centre row, straddling the number on the gap between them.
    // - Even 4k+2 >= 6 (when width allows) puts half-row tips on BOTH ends around an
    //   even 2-row core, so the vertical axis stays on a gap.
    // - All other counts use 2 centred rows with any odd extra icon on the bottom row.
    function iconSlotPositions(total, W, H, s, g, showNumbers) {
        if (total <= 0)
            return [];
        var p = s + g;
        var perCol = Math.min(2, Math.max(1, Math.floor((H - 2 + g) / p)));
        var maxCols = Math.max(1, Math.floor((W - 4 + g) / p));
        var cy = H / 2;
        var yTop = cy - g / 2 - s;
        var yBot = cy + g / 2;
        var yMid = cy - s / 2;
        var slots = [];

        if (perCol === 1) {
            var x1 = W / 2 - (total * p - g) / 2;
            for (var i = 0; i < total; ++i)
                slots.push({ x: Math.round(x1 + i * p), y: Math.round(yMid) });
        } else if (total === 1) {
            slots.push({ x: Math.round(W / 2 - s / 2), y: Math.round(showNumbers ? yBot : yMid) });
        } else if (total === 2) {
            var x2 = W / 2 - (2 * p - g) / 2;
            slots.push({ x: Math.round(x2), y: Math.round(yMid) });
            slots.push({ x: Math.round(x2 + p), y: Math.round(yMid) });
        } else if (total >= 6 && total % 4 === 2 && (total / 2 + 1) <= maxCols) {
            var cols = total / 2 + 1;
            var gx = W / 2 - (cols * p - g) / 2;
            slots.push({ x: Math.round(gx), y: Math.round(yMid) });
            for (var c = 1; c < cols - 1; ++c) {
                slots.push({ x: Math.round(gx + c * p), y: Math.round(yTop) });
                slots.push({ x: Math.round(gx + c * p), y: Math.round(yBot) });
            }
            slots.push({ x: Math.round(gx + (cols - 1) * p), y: Math.round(yMid) });
        } else {
            var topCnt = Math.floor(total / 2);
            var botCnt = total - topCnt;
            var xt = W / 2 - (topCnt * p - g) / 2;
            var xb = W / 2 - (botCnt * p - g) / 2;
            for (var t = 0; t < topCnt; ++t)
                slots.push({ x: Math.round(xt + t * p), y: Math.round(yTop) });
            for (var b = 0; b < botCnt; ++b)
                slots.push({ x: Math.round(xb + b * p), y: Math.round(yBot) });
        }
        return slots;
    }

    function numberPixelSize(pageHeight) {
        var mode = Number(Plasmoid.configuration.numberSize);
        if (mode === 0)
            return Math.max(8, Math.floor(pageHeight * 0.28));
        if (mode === 2)
            return Math.max(12, Math.floor(pageHeight * 0.55));
        return Math.max(9, Math.floor(pageHeight * 0.38));
    }

    function highlightFillOpacity() {
        var mode = Number(Plasmoid.configuration.highlightStyle);
        if (mode === 0)
            return 0.22;
        if (mode === 2)
            return 0.65;
        return 0.45;
    }

    function highlightBorderWidth(isCurrent) {
        if (!isCurrent)
            return 1;
        var mode = Number(Plasmoid.configuration.highlightStyle);
        if (mode === 0)
            return 1;
        if (mode === 2)
            return 3;
        return 2;
    }

    // Errors (KWin not up yet) are ignored; the next poll tries again.
    function poll() {
        DBus.SessionBus.asyncCall({
            service: "org.kde.KWin",
            path: "/VirtualDesktopManager",
            iface: "org.freedesktop.DBus.Properties",
            member: "GetAll",
            arguments: ["org.kde.KWin.VirtualDesktopManager"],
            signature: "(s)"
        }, function (reply) { root.applyState(reply.value); }, function () {});
    }

    // Calls a KWin VirtualDesktopManager method, then polls. signature is the
    // D-Bus type of args, e.g. "(uu)", or "" for none.
    function callKWin(method, args, signature) {
        DBus.SessionBus.asyncCall({
            service: "org.kde.KWin",
            path: "/VirtualDesktopManager",
            iface: "org.kde.KWin.VirtualDesktopManager",
            member: method,
            arguments: args,
            signature: signature
        }, function () { Qt.callLater(root.poll); }, function () { Qt.callLater(root.poll); });
    }

    Connections {
        target: Plasmoid
        function onContextualActionsAboutToShow() {
            var column = root.hoveredColumn;
            root.menuDesk = column >= 0 ? root.desktopAt(column, root.rememberedRow(column)) : null;
        }
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            id: addDesktopAction
            text: "Add Virtual Desktop"
            icon.name: "list-add"
            enabled: !root.notCrossbarSession && root.columnCount > 0
        },
        PlasmaCore.Action {
            text: "Remove Virtual Desktop"
            icon.name: "list-remove"
            enabled: !root.notCrossbarSession && !!root.menuDesk && root.desktopList.length > 1
            onTriggered: root.callKWin("removeDesktop", [root.menuDesk.id], "(s)")
        },
        PlasmaCore.Action {
            text: "Configure Virtual Desktops"
            icon.name: "configure"
            onTriggered: KCMUtils.KCMLauncher.openSystemSettings("kcm_kwin_virtualdesktops")
        }
    ]

    // Submenu of "Add Virtual Desktop". Nothing is inserted between desktops:
    // a new column goes to the right end, rows to the top or bottom of the column.
    PlasmaExtras.Menu {
        visualParent: addDesktopAction

        PlasmaExtras.MenuItem {
            text: "New Column"
            icon: "go-next"
            onClicked: root.callKWin("addColumn", [], "")
        }
        PlasmaExtras.MenuItem {
            text: "Row Above"
            icon: "go-up"
            enabled: !!root.menuDesk
            onClicked: root.callKWin("addDesktopAbove", [root.menuDesk.id], "(s)")
        }
        PlasmaExtras.MenuItem {
            text: "Row Below"
            icon: "go-down"
            enabled: !!root.menuDesk
            onClicked: root.callKWin("addDesktopBelow", [root.menuDesk.id], "(s)")
        }
    }

    function currentColumn() {
        var cols = columnCount;
        if (cols <= 0)
            return -1;
        for (var c = 0; c < cols; ++c) {
            for (var r = 0; r < desktopRows; ++r) {
                var desk = desktopAt(c, r);
                if (desk && desk.id === currentId)
                    return c;
            }
        }
        return -1;
    }

    function activateDesktop(desktop) {
        if (!desktop || !desktop.id)
            return;
        if (panelScreenName.length) {
            // Per-output: switch only this panel's screen
            callKWin("setCurrentOnOutput", [String(desktop.id), panelScreenName], "(ss)");
            return;
        }
        // Fallback: global/active-output current
        DBus.SessionBus.asyncCall({
            service: "org.kde.KWin",
            path: "/VirtualDesktopManager",
            iface: "org.freedesktop.DBus.Properties",
            member: "Set",
            arguments: ["org.kde.KWin.VirtualDesktopManager", "current", new DBus.variant(String(desktop.id))],
            signature: "(ssv)"
        }, function () { Qt.callLater(root.poll); }, function () { Qt.callLater(root.poll); });
    }

    // Remember a row for a column without switching focus
    function setColumnRow(column, row) {
        callKWin("setColumnRow", [Number(column), Number(row)], "(uu)");
    }

    function scrollColumn(column, deltaY) {
        if (!Plasmoid.configuration.scrollEnabled || !deltaY)
            return;
        var dir = deltaY > 0 ? -1 : 1;
        var nextRow = rememberedRow(column) + dir;
        while (nextRow >= 0 && nextRow < desktopRows) {
            var next = desktopAt(column, nextRow);
            if (next) {
                // Active column: switch there. Other columns: only update memory.
                if (column === currentColumn())
                    activateDesktop(next);
                else
                    setColumnRow(column, nextRow);
                return;
            }
            nextRow += dir;
        }
    }

    Component.onCompleted: poll()

    Timer {
        interval: Math.max(200, Number(Plasmoid.configuration.pollInterval) || 700)
        running: true
        repeat: true
        onTriggered: root.poll()
    }

    compactRepresentation: Item {
        id: compact

        Accessible.role: Accessible.Grouping
        Accessible.name: "CrossBar Pager"

        // Track which output this panel sits on (matches KWin LogicalOutput::name)
        Binding {
            target: root
            property: "panelScreenName"
            value: Screen.name || ""
        }

        // The tooltip's contents: Plasma's default layout is a large heading with wide
        // padding, so the tooltip shows this plain label at normal size instead.
        Item {
            id: tipContent
            visible: false  // the tooltip shows it; until then it must not draw in the panel
            implicitWidth: tipLabel.implicitWidth + Kirigami.Units.smallSpacing * 4
            implicitHeight: tipLabel.implicitHeight + Kirigami.Units.smallSpacing * 2

            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false

            QQC2.Label {
                id: tipLabel
                anchors.centerIn: parent
                text: root.toolTipMainText
                textFormat: Text.PlainText
            }
        }

        readonly property int gap: 3
        readonly property int iconSize: {
            var mode = Number(Plasmoid.configuration.iconSizeMode);
            var h = height;
            if (mode === 0)
                return Math.max(8, Math.min(10, Math.floor(h * 0.26)));
            if (mode === 2)
                return Math.max(11, Math.min(16, Math.floor(h * 0.42)));
            return Math.max(9, Math.min(12, Math.floor(h * 0.32)));
        }
        readonly property int colW: {
            var mode = Number(Plasmoid.configuration.columnWidthMode);
            var mult = mode === 0 ? 1.35 : (mode === 2 ? 2.1 : 1.7);
            var minW = mode === 0 ? 48 : (mode === 2 ? 72 : 56);
            return Math.max(minW, Math.floor(height * mult));
        }

        Layout.minimumWidth: Math.max(160, root.columnCount * (colW + gap) + gap)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: 28
        Layout.fillHeight: true

        QQC2.Label {
            anchors.centerIn: parent
            visible: root.notCrossbarSession
            text: "Not a CrossBar session"
            opacity: 0.7
        }

        Row {
            anchors.centerIn: parent
            visible: !root.notCrossbarSession
            height: Math.max(compact.iconSize * 2 + 8, parent.height - 4)
            spacing: compact.gap

            Repeater {
                model: Math.max(root.columnCount, 0)

                // Each column is Plasma's tooltip area, so the tooltip opens beside the
                // panel right at that column, never over a cell. The cells' handlers only
                // watch the pointer, so this still sees it.
                delegate: PlasmaCore.ToolTipArea {
                    id: col
                    property int colIndex: index
                    active: Plasmoid.configuration.showDesktopTooltips && root.tipDeskId !== ""
                    location: Plasmoid.location
                    mainText: root.toolTipMainText
                    mainItem: tipContent
                    property int rowShown: root.rememberedRow(colIndex)
                    property var shownDesk: root.desktopAt(colIndex, rowShown)
                    // Floors in this column only (holes omitted); XMB ticks use local index
                    property var floorRows: root.validRowsForColumn(colIndex)
                    property int floorIndex: {
                        var rows = floorRows;
                        for (var i = 0; i < rows.length; ++i) {
                            if (Number(rows[i]) === rowShown)
                                return i;
                        }
                        return 0;
                    }

                    // Every app on every desk in this column gets one stable item.
                    // When rowShown changes its slot moves between main and edge,
                    // so the same icon can animate across the role change.
                    readonly property var iconEntries: {
                        root.tasksRev;
                        allTasks.count;
                        root.desktopGrid;
                        var out = [];
                        for (var r = 0; r < root.desktopRows; ++r) {
                            var desk = root.desktopAt(colIndex, r);
                            if (!desk)
                                continue;
                            var entries = root.taskEntriesForDesk(desk);
                            for (var j = 0; j < entries.length; ++j) {
                                out.push({
                                    key: entries[j].key,
                                    icon: entries[j].icon,
                                    row: r
                                });
                            }
                        }
                        return out;
                    }

                    readonly property var visibleLayout: {
                        root.tasksRev;
                        allTasks.count;
                        root.desktopGrid;
                        Plasmoid.configuration.showIcons;
                        Plasmoid.configuration.showEdgeIcons;
                        Plasmoid.configuration.edgeIconLimit;
                        Plasmoid.configuration.edgeIconMode;
                        Plasmoid.configuration.showNumbers;
                        compact.iconSize;
                        col.width;
                        col.height;
                        return root.visibleIconLayout(
                            colIndex, rowShown, col.width, col.height, compact.iconSize);
                    }

                    width: compact.colW
                    height: parent.height
                    clip: true

                    HoverHandler {
                        onHoveredChanged: {
                            if (hovered)
                                root.hoveredColumn = col.colIndex;
                            else if (root.hoveredColumn === col.colIndex)
                                root.hoveredColumn = -1;
                        }
                    }

                    // Scroll: preview other row, or switch if this is the active column
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function (event) {
                            var dy = event.angleDelta.y;
                            if (dy === 0)
                                dy = event.pixelDelta.y;
                            root.scrollColumn(col.colIndex, dy);
                            event.accepted = true;
                        }
                    }

                    // Floor marks: fixed vertical list; active index by opacity only.
                    Item {
                        id: tickRail
                        visible: Plasmoid.configuration.showFloorMarks
                                 && col.floorRows.length > 1
                        z: 30
                        anchors.right: parent.right
                        anchors.rightMargin: 3
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 8

                        // 0 = bars, 1 = dots
                        readonly property bool useDots: Number(Plasmoid.configuration.floorMarkStyle) === 1
                        readonly property int markGap: useDots ? 4 : 3
                        readonly property real markW: useDots ? 5 : 6
                        readonly property real markH: useDots ? 5 : 3
                        readonly property real markRadius: useDots ? 2.5 : 1

                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: tickRail.markGap

                            Repeater {
                                model: col.floorRows.length
                                delegate: Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: tickRail.markW
                                    height: tickRail.markH
                                    radius: tickRail.markRadius
                                    color: Kirigami.Theme.textColor
                                    opacity: index === col.floorIndex ? 0.95 : 0.35
                                }
                            }
                        }
                    }

                    // Desktops stacked with a gap, so their edges visibly travel on a slide
                    Column {
                        width: parent.width
                        spacing: root.pageGap
                        y: -col.rowShown * (col.height + root.pageGap)
                        Behavior on y {
                            NumberAnimation {
                                duration: 280
                                easing.type: Easing.InOutCubic
                            }
                        }

                        Repeater {
                            model: Math.max(root.desktopRows, 1)

                            delegate: Rectangle {
                                id: page
                                property int rowIndex: index
                                property int columnIndex: col.colIndex
                                property var desk: root.desktopAt(columnIndex, rowIndex)
                                property bool isHole: !desk
                                property bool isCurrent: desk && desk.id === root.currentId

                                width: col.width
                                height: col.height
                                radius: 3
                                opacity: isHole ? 0.25 : 1
                                color: isHole
                                    ? "transparent"
                                    : (isCurrent
                                        ? Qt.rgba(Kirigami.Theme.highlightColor.r,
                                                  Kirigami.Theme.highlightColor.g,
                                                  Kirigami.Theme.highlightColor.b,
                                                  root.highlightFillOpacity())
                                        : Qt.rgba(Kirigami.Theme.backgroundColor.r,
                                                  Kirigami.Theme.backgroundColor.g,
                                                  Kirigami.Theme.backgroundColor.b, 0.9))
                                border.width: isHole ? 0 : root.highlightBorderWidth(isCurrent)
                                border.color: isCurrent
                                    ? Kirigami.Theme.highlightColor
                                    : Qt.rgba(Kirigami.Theme.textColor.r,
                                              Kirigami.Theme.textColor.g,
                                              Kirigami.Theme.textColor.b, 0.35)

                                Component.onDestruction: {
                                    // A layout change can rebuild the cell under a resting pointer
                                    if (page.desk && root.tipDeskId === String(page.desk.id)) {
                                        root.tipDeskId = "";
                                    }
                                }

                                HoverHandler {
                                    enabled: !!page.desk && Plasmoid.configuration.showDesktopTooltips
                                    onHoveredChanged: {
                                        if (hovered) {
                                            root.tipDeskId = String(page.desk.id);
                                        } else if (root.tipDeskId === String(page.desk ? page.desk.id : "")) {
                                            root.tipDeskId = "";
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    z: 10
                                    enabled: !!page.desk
                                    cursorShape: page.desk ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.activateDesktop(page.desk)

                                    // Empty grid slots are not desktops; keep them out of the tree
                                    Accessible.ignored: !page.desk
                                    Accessible.role: Accessible.Button
                                    Accessible.name: root.desktopLabel(page.desk)
                                    Accessible.checkable: true
                                    Accessible.checked: page.isCurrent
                                    Accessible.onPressAction: root.activateDesktop(page.desk)
                                }
                            }
                        }
                    }

                    // Animated icon layer. Main icons sit in the centre while
                    // edge icons are clipped by the panel bounds; switching
                    // desks moves the same app item between the two roles.
                    Item {
                        id: iconOverlay
                        anchors.fill: parent
                        z: 5
                        clip: true

                        Repeater {
                            model: col.iconEntries
                            delegate: Item {
                                id: iconItem
                                required property var modelData
                                readonly property var slot:
                                    (col.visibleLayout && col.visibleLayout.slots
                                        && col.visibleLayout.slots[modelData.key]) || null
                                readonly property int fallbackSize: root.edgeIconSize
                                readonly property bool hiddenAbove:
                                    modelData.row < col.rowShown

                                x: slot ? slot.x
                                    : Math.round(col.width / 2 - fallbackSize / 2)
                                y: slot ? slot.y
                                    : (hiddenAbove ? -fallbackSize / 3
                                                   : col.height - fallbackSize * 2 / 3)
                                width: slot ? slot.size : fallbackSize
                                height: width
                                opacity: slot ? slot.opacity : 0
                                z: slot ? 1 : 0

                                Behavior on x {
                                    NumberAnimation {
                                        duration: 280
                                        easing.type: Easing.InOutCubic
                                    }
                                }
                                Behavior on y {
                                    NumberAnimation {
                                        duration: 280
                                        easing.type: Easing.InOutCubic
                                    }
                                }
                                Behavior on width {
                                    NumberAnimation {
                                        duration: 280
                                        easing.type: Easing.InOutCubic
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: 200
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                Kirigami.Icon {
                                    anchors.fill: parent
                                    source: iconItem.modelData.icon
                                }
                            }
                        }

                        // Overflow count for the visible desk's main icons
                        Text {
                            readonly property var more:
                                col.visibleLayout ? col.visibleLayout.more : null
                            visible: !!more
                            x: more ? more.x : 0
                            y: more ? more.y : 0
                            width: more ? more.size : 0
                            height: width
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: more ? more.text : ""
                            color: Kirigami.Theme.textColor
                            font.pixelSize: Math.max(
                                7, Math.floor(compact.iconSize * 0.55))
                            font.bold: true
                            opacity: 0.85

                            Behavior on x {
                                NumberAnimation {
                                    duration: 280
                                    easing.type: Easing.InOutCubic
                                }
                            }
                            Behavior on y {
                                NumberAnimation {
                                    duration: 280
                                    easing.type: Easing.InOutCubic
                                }
                            }
                        }

                        Text {
                            id: numberText
                            anchors.centerIn: parent
                            z: 2
                            visible: !!col.shownDesk && Plasmoid.configuration.showNumbers
                            text: String(root.desktopNumber(col.shownDesk))
                            color: Kirigami.Theme.textColor
                            font.bold: !!col.shownDesk && col.shownDesk.id === root.currentId
                            font.pixelSize: root.numberPixelSize(col.height)
                            style: Text.Outline
                            styleColor: Qt.rgba(Kirigami.Theme.backgroundColor.r,
                                                Kirigami.Theme.backgroundColor.g,
                                                Kirigami.Theme.backgroundColor.b, 0.85)
                        }
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: root.columnCount === 0
            text: "CrossBar…"
            color: Kirigami.Theme.textColor
        }
    }

    fullRepresentation: compactRepresentation
}
