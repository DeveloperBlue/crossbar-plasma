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
    readonly property int pageGap: 5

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

    // D-Bus values arrive wrapped; Number() and String() unwrap them.
    function numbers(list) {
        var out = [];
        for (var i = 0; list && i < list.length; ++i)
            out.push(Number(list[i]));
        return out;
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
            columnRows = [];
            columnHeights = [];
            columnHomes = [];
            desktopList = [];
            desktopGrid = [];
            return;
        }
        columnRows = numbers(props.columnRows);
        columnHeights = numbers(props.columnHeights);
        columnHomes = numbers(props.columnHomes);
        var desks = [];
        for (var i = 0; props.desktops && i < props.desktops.length; ++i) {
            var d = props.desktops[i];
            desks.push({ position: Number(d[0]), id: String(d[1]), name: String(d[2]) });
        }
        desktopList = desks;
        desktopGrid = buildGrid(desks, Number(props.rows), columnHeights, columnHomes);
        desktopRows = desktopGrid.length;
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

    // Icons for a desk + overflow count when capped by maxIcons
    function iconsInfoForDesk(desk) {
        var empty = { icons: [], overflow: 0 };
        if (!desk || !Plasmoid.configuration.showIcons)
            return empty;
        var all = [];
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
            all.push(allTasks.data(idx, Qt.DecorationRole));
        }
        var max = Math.max(1, Number(Plasmoid.configuration.maxIcons) || 8);
        if (all.length <= max)
            return { icons: all, overflow: 0 };
        // Reserve one slot for the +N badge
        var keep = Math.max(1, max - 1);
        return { icons: all.slice(0, keep), overflow: all.length - keep };
    }

    // Grid for n icon slots in at most maxCols x maxRows, with a hole for the number.
    // The hole grows by a slot where needed to sit exactly in the middle; when that
    // leaves too few slots it stays its size, just off-centre. Then fewest empty slots,
    // then the flattest grid. `order` lists the free slots nearest the number first, so
    // icons surround it evenly.
    function iconGridLayout(n, maxCols, maxRows, blockCols, blockRows) {
        var none = { cols: 0, rows: 0, blockCol: 0, blockRow: 0, blockCols: 0, blockRows: 0, order: [] };
        if (n <= 0)
            return none;
        var best = null;
        if (blockCols <= 0 || blockRows <= 0) {
            var w = Math.min(maxCols, n);
            best = { cols: w, rows: Math.min(maxRows, Math.ceil(n / w)), bc: 0, br: 0 };
        } else {
            for (var r = blockRows; r <= Math.max(blockRows, maxRows); ++r) {
                for (var c = blockCols; c <= Math.max(blockCols, maxCols); ++c) {
                    for (var centred = 0; centred < 2; ++centred) {
                        var bc = blockCols + (centred ? (c - blockCols) % 2 : 0);
                        var br = blockRows + (centred ? (r - blockRows) % 2 : 0);
                        var free = c * r - bc * br;
                        var score = free >= n ? [0, centred ? 0 : 1, free - n, r, c]
                                              : [1, -free, centred ? 0 : 1, r, c];
                        var better = !best;
                        for (var i = 0; !better && i < score.length; ++i) {
                            if (score[i] !== best.score[i]) {
                                better = score[i] < best.score[i];
                                break;
                            }
                        }
                        if (better)
                            best = { cols: c, rows: r, bc: bc, br: br, score: score };
                    }
                }
            }
        }
        var g = { cols: best.cols, rows: best.rows,
                  blockCol: Math.floor((best.cols - best.bc) / 2), blockRow: Math.floor((best.rows - best.br) / 2),
                  blockCols: best.bc, blockRows: best.br, order: [] };
        var cx = (g.cols - 1) / 2, cy = (g.rows - 1) / 2;
        for (var y = 0; y < g.rows; ++y) {
            for (var x = 0; x < g.cols; ++x) {
                if (x >= g.blockCol && x < g.blockCol + g.blockCols
                        && y >= g.blockRow && y < g.blockRow + g.blockRows)
                    continue;
                g.order.push([x, y]);
            }
        }
        if (g.blockCols > 0) {
            // Nearest first; on a tie, right of the number before left, top before bottom
            g.order.sort(function (a, b) {
                var da = Math.abs(a[0] - cx) + Math.abs(a[1] - cy);
                var db = Math.abs(b[0] - cx) + Math.abs(b[1] - cy);
                return da - db || b[0] - a[0] || a[1] - b[1];
            });
        }
        return g;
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
                                property var desk: root.desktopAt(col.colIndex, rowIndex)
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

                                // App icons on a grid of slots. A shown number takes a block of
                                // slots in the middle, so the icons flow around it.
                                Item {
                                    id: iconGrid
                                    anchors.fill: parent
                                    visible: !!page.desk

                                    // Bust cache when the task model mutates
                                    property int iconsRev: 0
                                    property var info: {
                                        iconGrid.iconsRev;
                                        allTasks.count;
                                        root.currentId;
                                        Plasmoid.configuration.showIcons;
                                        Plasmoid.configuration.maxIcons;
                                        return root.iconsInfoForDesk(page.desk);
                                    }
                                    readonly property var icons: info.icons || []
                                    readonly property int overflow: Number(info.overflow) || 0
                                    readonly property int wanted: icons.length + (overflow > 0 ? 1 : 0)

                                    readonly property int pitch: compact.iconSize + 2
                                    readonly property int railW: tickRail.visible
                                        ? tickRail.width + tickRail.anchors.rightMargin : 0
                                    readonly property int maxCols: Math.max(
                                        1, Math.floor((page.width - 6 - railW + 2) / pitch))
                                    readonly property int maxRows: Math.max(
                                        1, Math.floor((page.height - 4 + 2) / pitch))
                                    readonly property bool numberShown: Plasmoid.configuration.showNumbers
                                    readonly property int blockCols: numberShown && wanted > 0
                                        ? Math.min(maxCols, Math.ceil((numberMetrics.tightBoundingRect.width + 4) / pitch))
                                        : 0
                                    readonly property int blockRows: numberShown && wanted > 0
                                        ? Math.min(maxRows, Math.ceil((numberMetrics.tightBoundingRect.height + 2) / pitch))
                                        : 0
                                    readonly property var grid: root.iconGridLayout(
                                        wanted, maxCols, maxRows, blockCols, blockRows)
                                    readonly property real gridX: Math.round(
                                        (page.width - railW - (grid.cols * pitch - 2)) / 2)
                                    readonly property real gridY: Math.round(
                                        (page.height - (grid.rows * pitch - 2)) / 2)

                                    // One entry per filled slot: an icon, or the +N count last
                                    readonly property var slots: {
                                        var out = [];
                                        var order = grid.order;
                                        var shown = icons.length;
                                        var more = overflow;
                                        if (wanted > order.length) {
                                            shown = Math.max(0, order.length - 1);
                                            more = icons.length + overflow - shown;
                                        }
                                        for (var k = 0; k < order.length; ++k) {
                                            var at = { x: order[k][0] * pitch, y: order[k][1] * pitch };
                                            if (k < shown)
                                                out.push({ x: at.x, y: at.y, icon: icons[k], more: 0 });
                                            else if (k === shown && more > 0)
                                                out.push({ x: at.x, y: at.y, icon: "", more: more });
                                        }
                                        return out;
                                    }

                                    Connections {
                                        target: allTasks
                                        function onDataChanged() { iconGrid.iconsRev++; }
                                        function onRowsInserted() { iconGrid.iconsRev++; }
                                        function onRowsRemoved() { iconGrid.iconsRev++; }
                                        function onModelReset() { iconGrid.iconsRev++; }
                                    }

                                    Repeater {
                                        model: Plasmoid.configuration.showIcons ? iconGrid.slots : []
                                        delegate: Item {
                                            required property var modelData
                                            x: iconGrid.gridX + modelData.x
                                            y: iconGrid.gridY + modelData.y
                                            width: compact.iconSize
                                            height: compact.iconSize

                                            Kirigami.Icon {
                                                anchors.fill: parent
                                                visible: !parent.modelData.more
                                                source: parent.modelData.icon
                                            }

                                            Text {
                                                anchors.fill: parent
                                                visible: parent.modelData.more > 0
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: "+" + parent.modelData.more
                                                color: Kirigami.Theme.textColor
                                                font.pixelSize: Math.max(
                                                    7, Math.floor(compact.iconSize * 0.55))
                                                font.bold: true
                                                opacity: 0.85
                                            }
                                        }
                                    }

                                    TextMetrics {
                                        id: numberMetrics
                                        font: numberText.font
                                        text: numberText.text
                                    }

                                    Text {
                                        id: numberText
                                        z: 2
                                        visible: iconGrid.numberShown
                                        // Centred in its block of slots, or in the cell without icons
                                        x: Math.round((iconGrid.grid.blockCols > 0
                                            ? iconGrid.gridX + iconGrid.grid.blockCol * iconGrid.pitch
                                              + (iconGrid.grid.blockCols * iconGrid.pitch - 2) / 2
                                            : page.width / 2) - width / 2)
                                        y: Math.round((iconGrid.grid.blockRows > 0
                                            ? iconGrid.gridY + iconGrid.grid.blockRow * iconGrid.pitch
                                              + (iconGrid.grid.blockRows * iconGrid.pitch - 2) / 2
                                            : page.height / 2) - height / 2)
                                        text: String(root.desktopNumber(page.desk))
                                        color: Kirigami.Theme.textColor
                                        font.bold: page.isCurrent
                                        font.pixelSize: root.numberPixelSize(page.height)
                                        style: Text.Outline
                                        styleColor: Qt.rgba(Kirigami.Theme.backgroundColor.r,
                                                            Kirigami.Theme.backgroundColor.g,
                                                            Kirigami.Theme.backgroundColor.b, 0.85)
                                    }
                                }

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
