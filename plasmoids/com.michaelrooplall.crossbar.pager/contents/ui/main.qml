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
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation
    toolTipMainText: "CrossBar Pager"
    toolTipSubText: notCrossbarSession ? "Not a CrossBar session"
        : (columnCount > 0 ? (columnCount + " columns") : "Waiting for KWin…")

    // Connector name for this panel's screen (e.g. DP-1); set from compactRepresentation
    property string panelScreenName: ""
    property int desktopPulse: 0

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
        function onCurrentDesktopChanged() { root.desktopPulse++; }
        function onCurrentDesktopForScreenChanged(screenName) {
            if (!root.panelScreenName.length || screenName === root.panelScreenName)
                root.desktopPulse++;
        }
    }

    // One shared window model — filter per cell in the delegate
    TaskManager.TasksModel {
        id: allTasks
        groupMode: TaskManager.TasksModel.GroupApplications
        filterHidden: true
        sortMode: TaskManager.TasksModel.SortAlpha
    }

    readonly property string helperPath: {
        var url = Qt.resolvedUrl("../scripts/kwin-desktops.py").toString();
        if (url.indexOf("file://") === 0)
            url = url.substring(7);
        if (url.indexOf("localhost/") === 0)
            url = url.substring(9);
        return url;
    }

    function applyPayload(obj) {
        if (!obj || obj.error)
            return;
        notCrossbarSession = obj.crossbar === false;
        if (notCrossbarSession) {
            columnRows = [];
            columnHeights = [];
            columnHomes = [];
            desktopList = [];
            desktopGrid = [];
            return;
        }
        // current comes from VirtualDesktopInfo (per-screen); helper supplies grid + columnRows
        desktopRows = Number(obj.rows) || 2;
        columnRows = (obj.columnRows || []).map(function (v) { return Number(v); });
        columnHeights = (obj.columnHeights || []).map(function (v) { return Number(v); });
        columnHomes = (obj.columnHomes || []).map(function (v) { return Number(v); });
        desktopList = (obj.desktops || []).map(function (d) {
            return {
                position: Number(d.position),
                id: String(d.id),
                name: String(d.name || "")
            };
        });
        if (obj.grid && obj.grid.length) {
            desktopGrid = obj.grid.map(function (row) {
                return (row || []).map(function (cell) {
                    if (!cell)
                        return null;
                    return {
                        position: Number(cell.position),
                        id: String(cell.id),
                        name: String(cell.name || "")
                    };
                });
            });
        } else {
            desktopGrid = [];
        }
        desktopPulse++;
    }

    function desktopAt(column, row) {
        var cols = columnCount;
        if (cols <= 0 || column < 0 || column >= cols || row < 0 || row >= desktopRows)
            return null;
        if (desktopGrid && desktopGrid.length) {
            var gridRow = desktopGrid[row];
            if (!gridRow || column >= gridRow.length)
                return null;
            return gridRow[column] || null;
        }
        // Legacy rectangular fallback
        var index = row * cols + column;
        return index < desktopList.length ? desktopList[index] : null;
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

    // Tooltip and accessible name: the desktop's name, or "Desktop N" when unnamed
    function desktopLabel(desk) {
        if (!desk)
            return "";
        return desk.name || ("Desktop " + desktopNumber(desk));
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

    Plasma5Support.DataSource {
        id: reader
        engine: "executable"
        onNewData: function (sourceName, data) {
            var out = data["stdout"] ? String(data["stdout"]).trim() : "";
            disconnectSource(sourceName);
            if (!out)
                return;
            try {
                root.applyPayload(JSON.parse(out));
            } catch (e) {
                console.warn("IC pager JSON error", e);
            }
        }
    }

    Plasma5Support.DataSource {
        id: writer
        engine: "executable"
        onNewData: function (sourceName, data) {
            disconnectSource(sourceName);
            Qt.callLater(root.poll);
        }
    }

    function poll() {
        reader.connectSource("/usr/bin/python3 " + helperPath);
    }

    // method: addColumn, addDesktopAbove, addDesktopBelow or removeDesktop
    function editLayout(method, deskId) {
        var cmd = "gdbus call --session -d org.kde.KWin -o /VirtualDesktopManager "
            + "-m org.kde.KWin.VirtualDesktopManager." + method;
        if (deskId)
            cmd += " '" + String(deskId).replace(/'/g, "") + "'";
        writer.connectSource(cmd);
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
            onTriggered: root.editLayout("removeDesktop", root.menuDesk.id)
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
            onClicked: root.editLayout("addColumn", "")
        }
        PlasmaExtras.MenuItem {
            text: "Row Above"
            icon: "go-up"
            enabled: !!root.menuDesk
            onClicked: root.editLayout("addDesktopAbove", root.menuDesk.id)
        }
        PlasmaExtras.MenuItem {
            text: "Row Below"
            icon: "go-down"
            enabled: !!root.menuDesk
            onClicked: root.editLayout("addDesktopBelow", root.menuDesk.id)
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
        var id = String(desktop.id).replace(/'/g, "");
        var screen = String(panelScreenName || "").replace(/'/g, "");
        if (screen.length) {
            // Per-output: switch only this panel's screen
            writer.connectSource(
                "gdbus call --session -d org.kde.KWin -o /VirtualDesktopManager "
                + "-m org.kde.KWin.VirtualDesktopManager.setCurrentOnOutput "
                + "'" + id + "' '" + screen + "'"
            );
            return;
        }
        // Fallback: global/active-output current
        writer.connectSource(
            "gdbus call --session -d org.kde.KWin -o /VirtualDesktopManager "
            + "-m org.freedesktop.DBus.Properties.Set "
            + "org.kde.KWin.VirtualDesktopManager current \"<'" + id + "'>\""
        );
    }

    // Remember a row for a column without switching focus
    function setColumnRow(column, row) {
        writer.connectSource(
            "gdbus call --session -d org.kde.KWin -o /VirtualDesktopManager "
            + "-m org.kde.KWin.VirtualDesktopManager.setColumnRow "
            + Number(column) + " " + Number(row)
        );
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

                delegate: Item {
                    id: col
                    property int colIndex: index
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

                    Column {
                        width: parent.width
                        y: -col.rowShown * col.height
                        Behavior on y {
                            NumberAnimation {
                                duration: 220
                                easing.type: Easing.OutCubic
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

                                Column {
                                    id: iconRows
                                    anchors.centerIn: parent
                                    spacing: 2
                                    visible: !!page.desk && Plasmoid.configuration.showIcons

                                    // Bust cache when the task model mutates
                                    property int iconsRev: 0
                                    property var info: {
                                        iconRows.iconsRev;
                                        allTasks.count;
                                        root.currentId;
                                        Plasmoid.configuration.showIcons;
                                        Plasmoid.configuration.maxIcons;
                                        return root.iconsInfoForDesk(page.desk);
                                    }
                                    readonly property var icons: info.icons || []
                                    readonly property int overflow: Number(info.overflow) || 0
                                    // +N shares the icon grid (last slot) — no extra row
                                    readonly property int totalSlots: icons.length
                                        + (overflow > 0 ? 1 : 0)
                                    readonly property int cols: Math.max(
                                        1, Math.floor((page.width - 6) / (compact.iconSize + 2)))
                                    readonly property int rowCount: Math.max(
                                        0, Math.ceil(totalSlots / cols))

                                    Connections {
                                        target: allTasks
                                        function onDataChanged() { iconRows.iconsRev++; }
                                        function onRowsInserted() { iconRows.iconsRev++; }
                                        function onRowsRemoved() { iconRows.iconsRev++; }
                                        function onModelReset() { iconRows.iconsRev++; }
                                    }

                                    Repeater {
                                        model: iconRows.rowCount
                                        delegate: Row {
                                            required property int index
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            spacing: 2

                                            readonly property int rowStart: index * iconRows.cols

                                            Repeater {
                                                model: iconRows.cols
                                                delegate: Item {
                                                    id: slotCell
                                                    required property int index
                                                    readonly property int slotIndex: parent.rowStart + index
                                                    readonly property bool isOverflow: iconRows.overflow > 0
                                                        && slotIndex === iconRows.icons.length
                                                    readonly property bool isIcon: slotIndex < iconRows.icons.length
                                                    width: compact.iconSize
                                                    height: compact.iconSize
                                                    visible: slotIndex < iconRows.totalSlots

                                                    Kirigami.Icon {
                                                        anchors.fill: parent
                                                        visible: slotCell.isIcon
                                                        source: slotCell.isIcon
                                                            ? iconRows.icons[slotCell.slotIndex]
                                                            : ""
                                                    }

                                                    Text {
                                                        anchors.fill: parent
                                                        visible: slotCell.isOverflow
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: "+" + iconRows.overflow
                                                        color: Kirigami.Theme.textColor
                                                        font.pixelSize: Math.max(
                                                            7, Math.floor(compact.iconSize * 0.55))
                                                        font.bold: true
                                                        opacity: 0.85
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    z: 2
                                    visible: !!page.desk && Plasmoid.configuration.showNumbers
                                    text: String(root.desktopNumber(page.desk))
                                    color: Kirigami.Theme.textColor
                                    font.bold: page.isCurrent
                                    font.pixelSize: root.numberPixelSize(page.height)
                                    style: Text.Outline
                                    styleColor: Qt.rgba(Kirigami.Theme.backgroundColor.r,
                                                        Kirigami.Theme.backgroundColor.g,
                                                        Kirigami.Theme.backgroundColor.b, 0.85)
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    z: 10
                                    enabled: !!page.desk
                                    hoverEnabled: Plasmoid.configuration.showDesktopTooltips
                                    cursorShape: page.desk ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.activateDesktop(page.desk)

                                    // Empty grid slots are not desktops; keep them out of the tree
                                    Accessible.ignored: !page.desk
                                    Accessible.role: Accessible.Button
                                    Accessible.name: root.desktopLabel(page.desk)
                                    Accessible.checkable: true
                                    Accessible.checked: page.isCurrent
                                    Accessible.onPressAction: root.activateDesktop(page.desk)

                                    QQC2.ToolTip.visible: containsMouse
                                                          && Plasmoid.configuration.showDesktopTooltips
                                                          && !!page.desk
                                    QQC2.ToolTip.text: root.desktopLabel(page.desk)
                                    QQC2.ToolTip.delay: 400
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
            text: "IC…"
            color: Kirigami.Theme.textColor
        }
    }

    fullRepresentation: compactRepresentation
}
