/*
    SPDX-FileCopyrightText: 2018 Eike Hein <hein@kde.org>

    SPDX-License-Identifier: LGPL-2.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.AbstractKCM {
    id: root

    implicitWidth: Kirigami.Units.gridUnit * 35
    implicitHeight: Kirigami.Units.gridUnit * 30
    framedView: false
    extraFooterTopPadding: true

    actions:  [
        Kirigami.Action {
            // Classic rows control — hidden for custom column-layout KWin
            visible: !kcm.desktopsModel.supportsColumnLayout
            enabled: !kcm.desktopsModel.supportsColumnLayout
            displayComponent: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                QQC2.Label {
                    text: i18nc("@text:label Number of rows, label associated to a number input field", "Rows:")
                }
                QQC2.SpinBox {
                    id: rowsSpinBox

                    from: 1
                    to: 20
                    editable: true
                    value: kcm.desktopsModel.rows
                    onValueModified: kcm.desktopsModel.rows = value

                    KCM.SettingHighlighter {
                        highlight: kcm.desktopsModel.rows !== 2
                    }
                    Connections {
                        target: kcm.desktopsModel

                        function onReadyChanged() {
                            rowsSpinBox.value = kcm.desktopsModel.rows;
                        }
                        function onRowsChanged() {
                            rowsSpinBox.value = kcm.desktopsModel.rows;
                        }
                    }
                }
            }
        },
        Kirigami.Action {
            text: i18nc("@action:button", "Add Desktop")
            icon.name: "list-add"
            displayHint: Kirigami.DisplayHint.KeepVisible
            visible: !kcm.desktopsModel.supportsColumnLayout
            enabled: !kcm.desktopsModel.supportsColumnLayout
            onTriggered: kcm.desktopsModel.createDesktop()
        }
    ]

    Component {
        id: desktopsListItemComponent

        QQC2.ItemDelegate {
            width: ListView.view.width
            down: false  // Disable press effect
            hoverEnabled: false

            // use alternating background colors to visually connect list items'
            // left and right side content elements
            Kirigami.Theme.useAlternateBackgroundColor: true

            Keys.onPressed: (event) => {
                if (event.key == Qt.Key_F2) {
                    renameAction.triggered()
                    event.accepted = true
                }
            }

            contentItem: StackLayout {
                Kirigami.TitleSubtitleWithActions {
                    title: renameLayout.visible ? "" : model ? model.display : ""
                    elide: Text.ElideRight
                    displayHint: QQC2.Button.IconOnly
                    actions: [
                        Kirigami.Action {
                            id: renameAction
                            icon.name: "edit-entry-symbolic"
                            enabled: !renameLayout.visible
                            text: i18nc("@action:button", "Rename")
                            onTriggered: {
                                renameLayout.visible = true;
                                renameField.forceActiveFocus();
                            }
                            tooltip: text
                        },
                        Kirigami.Action {
                            enabled: model && !model.IsMissing && desktopsList.count !== 1 && !renameLayout.visible
                            icon.name: "edit-delete-remove-symbolic"
                            text: i18nc("@info:tooltip", "Remove")
                            onTriggered: {
                                kcm.desktopsModel.removeDesktop(model.Id);
                            }
                        }
                    ]
                }
                RowLayout {
                    id: renameLayout
                    QQC2.TextField {
                        id: renameField
                        onEditingFinished: acceptEditButton.clicked()
                        Keys.onEscapePressed: discardEditButton.clicked()
                        Keys.onUpPressed: () => { /* don't move to previous delegate */ }
                        Keys.onDownPressed: () => { /* don't move to next delegate */ }
                    }
                    QQC2.Button {
                        id: acceptEditButton
                        icon.name: "dialog-ok-apply"
                        text: i18nc("@info:tooltip", "Apply new name")
                        onClicked: {
                            Qt.callLater(kcm.desktopsModel.setDesktopName, model.Id, renameField.text);
                            renameLayout.visible = false;
                        }
                        QQC2.ToolTip.text: text
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        display: QQC2.Button.IconOnly
                    }
                    QQC2.Button {
                        id: discardEditButton
                        icon.name: "dialog-cancel-symbolic"
                        text: i18nc("@info:tooltip", "Cancel rename")
                        onClicked: {
                            renameLayout.visible = false;
                        }
                        QQC2.ToolTip.text: text
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        display: QQC2.Button.IconOnly
                    }

                    onVisibleChanged: {
                        if (visible) {
                            renameField.text = model ? model.display : "";
                            renameField.selectAll();
                        }
                    }
                }
            }
        }
    }

    component DelegateButton: QQC2.ToolButton {
        display: QQC2.AbstractButton.IconOnly
        QQC2.ToolTip.text: text
        QQC2.ToolTip.visible: hovered
    }

    // Quiet flat + control — icon only, no chrome
    component QuietPlusButton: QQC2.ToolButton {
        id: plusBtn
        property real hit: 28
        property real iconSize: 16

        flat: true
        display: QQC2.AbstractButton.IconOnly
        width: hit
        height: hit
        padding: 0
        icon.name: "list-add"
        icon.width: iconSize
        icon.height: iconSize
        opacity: hovered || down ? 1.0 : 0.55
        QQC2.ToolTip.text: text
        QQC2.ToolTip.visible: hovered
        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
    }

    header: ColumnLayout {
        id: messagesLayout

        spacing: Kirigami.Units.largeSpacing

        Kirigami.InlineMessage {
            Layout.fillWidth: true

            type: Kirigami.MessageType.Error

            text: kcm.desktopsModel.error

            visible: kcm.desktopsModel.error !== ""
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true

            type: Kirigami.MessageType.Information

            text: i18n("Virtual desktops have been changed outside this settings application. Saving now will overwrite the changes.")

            visible: kcm.desktopsModel.serverModified
        }
    }

    // Main content fills the page between header and footer
    Item {
        anchors.fill: parent

        // Column layout builder — full-page editor for custom KWin
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.margins
            spacing: Kirigami.Units.smallSpacing
            visible: kcm.desktopsModel.supportsColumnLayout

            QQC2.ScrollView {
                id: layoutScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                // Width follows content so many columns can scroll horizontally
                contentWidth: Math.max(availableWidth, scrollContent.width)
                contentHeight: Math.max(availableHeight, scrollContent.height)
                QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AsNeeded

                readonly property real panelW: Kirigami.Units.gridUnit * 5
                readonly property real panelH: Kirigami.Units.gridUnit * 2.75
                readonly property real panelGap: 4
                // Same gap: header↔plus (when adjacent) and plus↔panels
                readonly property real plusGap: 12
                readonly property real addBtnHit: 28
                readonly property real addBtnIcon: 14
                readonly property real headerH: 28
                readonly property real rowPitch: panelH + panelGap

                // XMB-style: spine capacity follows max home (grow and shrink).
                // After first layout, contentY is compensated so other columns
                // stay visually put — never on the initial open (that hid the header).
                property int spineRows: 0
                property bool spineCapacityChanging: false
                property bool spineLayoutReady: false
                // Only animate column y for Shift up/down — not add/remove above
                property bool pendingHomeShiftAnimation: false
                // deskId → true for panels that should play an appear animation
                property var justAddedPanelIds: ({})

                function beginHomeShiftAnimation() {
                    pendingHomeShiftAnimation = true;
                    // Fallback if Behavior does not run (y unchanged)
                    homeShiftAnimClear.restart();
                }

                function markPanelAdded(deskId) {
                    if (!deskId)
                        return;
                    const next = Object.assign({}, justAddedPanelIds);
                    next[deskId] = true;
                    justAddedPanelIds = next;
                    justAddedClear.restart();
                }

                function consumePanelAdded(deskId) {
                    if (!deskId || !justAddedPanelIds[deskId])
                        return false;
                    const next = Object.assign({}, justAddedPanelIds);
                    delete next[deskId];
                    justAddedPanelIds = next;
                    return true;
                }

                Timer {
                    id: homeShiftAnimClear
                    interval: 220
                    onTriggered: layoutScroll.pendingHomeShiftAnimation = false
                }

                Timer {
                    id: justAddedClear
                    interval: 500
                    onTriggered: layoutScroll.justAddedPanelIds = ({})
                }
                readonly property int maxHome: {
                    const homes = kcm.desktopsModel.columnHomes;
                    let m = 0;
                    for (let i = 0; i < homes.length; ++i)
                        m = Math.max(m, Number(homes[i]) || 0);
                    return m;
                }
                readonly property int maxBelow: {
                    const heights = kcm.desktopsModel.columnHeights;
                    const homes = kcm.desktopsModel.columnHomes;
                    let m = 0;
                    for (let i = 0; i < heights.length; ++i) {
                        const h = Number(heights[i]) || 1;
                        const home = Number(homes[i]) || 0;
                        m = Math.max(m, h - 1 - home);
                    }
                    return m;
                }
                // Top of home panels along the shared spine
                readonly property real spineOffset: spineRows * rowPitch
                    + addBtnHit + plusGap
                readonly property real columnsAreaHeight: spineOffset
                    + maxBelow * rowPitch + panelH + plusGap + addBtnHit

                function scrollFlickable() {
                    // QQC2.ScrollView: contentItem is the internal Flickable
                    const flick = layoutScroll.contentItem;
                    if (flick && typeof flick.contentY === "number")
                        return flick;
                    if (flick && flick.parent && typeof flick.parent.contentY === "number")
                        return flick.parent;
                    return null;
                }

                function syncSpineCapacity() {
                    if (maxHome === spineRows) {
                        if (!spineLayoutReady) {
                            Qt.callLater(function () {
                                const flick = layoutScroll.scrollFlickable();
                                if (flick)
                                    flick.contentY = 0;
                                layoutScroll.spineLayoutReady = true;
                            });
                        }
                        return;
                    }
                    const deltaPx = (maxHome - spineRows) * rowPitch;
                    spineCapacityChanging = true;
                    spineRows = maxHome;
                    if (spineLayoutReady) {
                        const flick = scrollFlickable();
                        if (flick)
                            flick.contentY = Math.max(0, flick.contentY + deltaPx);
                    }
                    Qt.callLater(function () {
                        if (!layoutScroll.spineLayoutReady) {
                            const flick = layoutScroll.scrollFlickable();
                            if (flick)
                                flick.contentY = 0;
                            layoutScroll.spineLayoutReady = true;
                        }
                        layoutScroll.spineCapacityChanging = false;
                    });
                }
                onMaxHomeChanged: syncSpineCapacity()
                Component.onCompleted: syncSpineCapacity()
                Connections {
                    target: kcm.desktopsModel
                    function onColumnLayoutChanged() {
                        layoutScroll.syncSpineCapacity();
                    }
                    function onReadyChanged() {
                        if (!kcm.desktopsModel.ready)
                            return;
                        // Fresh open: show the shift header at the top
                        layoutScroll.spineLayoutReady = false;
                        layoutScroll.syncSpineCapacity();
                    }
                }

                Item {
                    id: scrollContent
                    // Grow with the column strip so horizontal scrolling works
                    readonly property real neededWidth: layoutBuilderRow.width
                        + layoutBuilderColumn.leftPadding
                        + layoutBuilderColumn.rightPadding
                    width: Math.max(layoutScroll.availableWidth, neededWidth)
                    implicitHeight: layoutBuilderColumn.implicitHeight
                    height: implicitHeight

                    Column {
                        id: layoutBuilderColumn
                        width: parent.width
                        spacing: layoutScroll.plusGap
                        leftPadding: Kirigami.Units.smallSpacing
                        rightPadding: Kirigami.Units.smallSpacing
                        topPadding: Kirigami.Units.smallSpacing
                        bottomPadding: Kirigami.Units.smallSpacing

                    // Row header: full-width bar; shift controls stay over their columns
                    Rectangle {
                        id: layoutHeaderBar
                        width: layoutBuilderColumn.width
                            - layoutBuilderColumn.leftPadding
                            - layoutBuilderColumn.rightPadding
                        height: layoutScroll.headerH + Kirigami.Units.smallSpacing
                        radius: 3
                        color: Kirigami.Theme.alternateBackgroundColor

                        Row {
                            id: layoutHeaderRow
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Kirigami.Units.smallSpacing

                            Repeater {
                                model: kcm.desktopsModel.columnHeights.length

                                delegate: Item {
                                    id: colHeader
                                    required property int index
                                    readonly property int colIndex: index
                                    readonly property int colHeight: {
                                        kcm.desktopsModel.columnHeights;
                                        return Number(kcm.desktopsModel.columnHeights[colIndex]) || 1;
                                    }
                                    readonly property int colHome: {
                                        kcm.desktopsModel.columnHomes;
                                        return Number(kcm.desktopsModel.columnHomes[colIndex]) || 0;
                                    }

                                    width: layoutScroll.panelW
                                    height: layoutScroll.headerH

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 2

                                        QQC2.ToolButton {
                                            width: layoutScroll.headerH
                                            height: layoutScroll.headerH
                                            padding: 0
                                            icon.name: "go-up"
                                            icon.width: 14
                                            icon.height: 14
                                            text: i18nc("@action:button", "Shift up")
                                            display: QQC2.AbstractButton.IconOnly
                                            enabled: colHeader.colHome > 0
                                            QQC2.ToolTip.text: text
                                            QQC2.ToolTip.visible: hovered
                                            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                            onClicked: {
                                                layoutScroll.beginHomeShiftAnimation();
                                                kcm.desktopsModel.setHome(
                                                    colHeader.colIndex, colHeader.colHome - 1);
                                            }
                                        }

                                        QQC2.ToolButton {
                                            width: layoutScroll.headerH
                                            height: layoutScroll.headerH
                                            padding: 0
                                            icon.name: "go-down"
                                            icon.width: 14
                                            icon.height: 14
                                            text: i18nc("@action:button", "Shift down")
                                            display: QQC2.AbstractButton.IconOnly
                                            enabled: colHeader.colHome < colHeader.colHeight - 1
                                            QQC2.ToolTip.text: text
                                            QQC2.ToolTip.visible: hovered
                                            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                            onClicked: {
                                                layoutScroll.beginHomeShiftAnimation();
                                                kcm.desktopsModel.setHome(
                                                    colHeader.colIndex, colHeader.colHome + 1);
                                            }
                                        }
                                    }
                                }
                            }

                            // Match Add column control width in the grid row
                            Item {
                                width: layoutScroll.addBtnHit
                                height: layoutScroll.headerH
                            }
                        }
                    }

                    Item {
                        width: layoutBuilderColumn.width
                            - layoutBuilderColumn.leftPadding
                            - layoutBuilderColumn.rightPadding
                        height: layoutScroll.columnsAreaHeight

                        Row {
                            id: layoutBuilderRow
                            anchors.horizontalCenter: parent.horizontalCenter
                            height: parent.height
                            spacing: Kirigami.Units.smallSpacing

                            Repeater {
                                model: kcm.desktopsModel.columnHeights.length

                                delegate: Column {
                                    id: colBuilder
                                    required property int index
                                    readonly property int colIndex: index
                                    readonly property int colHeight: {
                                        kcm.desktopsModel.columnHeights;
                                        return Number(kcm.desktopsModel.columnHeights[colIndex]) || 1;
                                    }
                                    readonly property int colHome: {
                                        kcm.desktopsModel.columnHomes;
                                        return Number(kcm.desktopsModel.columnHomes[colIndex]) || 0;
                                    }
                                    // Home cell sits on the fixed spine; only this column moves on shift
                                    y: (layoutScroll.spineRows - colHome) * layoutScroll.rowPitch
                                    spacing: 0

                                    Behavior on y {
                                        enabled: layoutScroll.pendingHomeShiftAnimation
                                            && !layoutScroll.spineCapacityChanging
                                        NumberAnimation {
                                            duration: 180
                                            easing.type: Easing.OutCubic
                                            onRunningChanged: {
                                                if (!running)
                                                    layoutScroll.pendingHomeShiftAnimation = false;
                                            }
                                        }
                                    }

                                    QuietPlusButton {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        hit: layoutScroll.addBtnHit
                                        iconSize: layoutScroll.addBtnIcon
                                        text: i18nc("@action:button", "Add above")
                                        onClicked: {
                                            kcm.desktopsModel.addAbove(colBuilder.colIndex);
                                            layoutScroll.markPanelAdded(
                                                kcm.desktopsModel.desktopIdAt(colBuilder.colIndex, 0));
                                        }
                                    }

                                    Item {
                                        width: 1
                                        height: layoutScroll.plusGap
                                    }

                                    Column {
                                        spacing: layoutScroll.panelGap

                                        Repeater {
                                            model: kcm.desktopsModel.columnDesktopIds[colBuilder.colIndex] || []

                                            delegate: Rectangle {
                                                id: deskPanel
                                                required property int index
                                                required property string modelData
                                                readonly property int localIndex: index
                                                readonly property bool isHome: localIndex === colBuilder.colHome
                                                property bool renaming: false
                                                property bool appearStarted: false
                                                readonly property string deskId: modelData
                                                readonly property string deskName:
                                                    kcm.desktopsModel.desktopNames[deskId] || ""
                                                // The number the CrossBar Pager shows and "Window to Desktop N"
                                                // uses: the desktop's place in KWin's list (columns left to
                                                // right, top to bottom), counting from 1.
                                                readonly property int pagerNumber: {
                                                    const heights = kcm.desktopsModel.columnHeights;
                                                    let n = localIndex + 1;
                                                    for (let c = 0; c < colBuilder.colIndex; ++c)
                                                        n += Number(heights[c]) || 0;
                                                    return n;
                                                }

                                                width: layoutScroll.panelW
                                                height: layoutScroll.panelH
                                                radius: 3
                                                clip: true
                                                color: isHome
                                                    ? Qt.rgba(Kirigami.Theme.highlightColor.r,
                                                              Kirigami.Theme.highlightColor.g,
                                                              Kirigami.Theme.highlightColor.b, 0.35)
                                                    : Kirigami.Theme.backgroundColor
                                                border.width: isHome ? 2 : 1
                                                border.color: isHome
                                                    ? Kirigami.Theme.highlightColor
                                                    : Kirigami.Theme.disabledTextColor

                                                function maybeAppear() {
                                                    // Qt.callLater can fire after a layout change destroyed this
                                                    // delegate, when ids no longer resolve.
                                                    if (appearStarted || !deskId || !layoutScroll)
                                                        return;
                                                    if (!layoutScroll.consumePanelAdded(deskId))
                                                        return;
                                                    appearStarted = true;
                                                    opacity = 0;
                                                    scale = 0.92;
                                                    panelAppear.start();
                                                }

                                                onDeskIdChanged: maybeAppear()
                                                Component.onCompleted: Qt.callLater(maybeAppear)

                                                ParallelAnimation {
                                                    id: panelAppear
                                                    NumberAnimation {
                                                        target: deskPanel
                                                        property: "opacity"
                                                        to: 1
                                                        duration: 160
                                                    }
                                                    NumberAnimation {
                                                        target: deskPanel
                                                        property: "scale"
                                                        to: 1
                                                        duration: 180
                                                        easing.type: Easing.OutCubic
                                                    }
                                                }

                                                HoverHandler {
                                                    id: panelHover
                                                }

                                                QQC2.ToolTip {
                                                    text: deskPanel.deskName
                                                    delay: Kirigami.Units.toolTipDelay
                                                    // Avoid fighting hover-reveal action buttons
                                                    visible: panelHover.hovered
                                                        && !actionsHover.hovered
                                                        && !deskPanel.renaming
                                                }

                                                QQC2.Label {
                                                    anchors.fill: parent
                                                    anchors.margins: 6
                                                    visible: !deskPanel.renaming
                                                    text: deskPanel.deskName
                                                    wrapMode: Text.WordWrap
                                                    maximumLineCount: 3
                                                    elide: Text.ElideRight
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                    font.bold: deskPanel.isHome
                                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                                    clip: true
                                                }

                                                // Pager number badge, top left
                                                Rectangle {
                                                    id: numberBadge
                                                    objectName: "pagerNumberBadge"
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.margins: 2
                                                    z: 2
                                                    width: Math.max(height, badgeText.implicitWidth + 6)
                                                    height: badgeText.implicitHeight + 2
                                                    radius: height / 2
                                                    color: Kirigami.Theme.backgroundColor
                                                    border.width: 1
                                                    border.color: deskPanel.isHome
                                                        ? Kirigami.Theme.highlightColor
                                                        : Kirigami.Theme.disabledTextColor

                                                    Text {
                                                        id: badgeText
                                                        anchors.centerIn: parent
                                                        text: String(deskPanel.pagerNumber)
                                                        color: Kirigami.Theme.textColor
                                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                                        font.bold: true
                                                    }
                                                }

                                                QQC2.TextField {
                                                    id: renameField
                                                    anchors.fill: parent
                                                    anchors.margins: 4
                                                    visible: deskPanel.renaming
                                                    z: 3
                                                    text: deskPanel.deskName
                                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                                    onVisibleChanged: {
                                                        if (visible) {
                                                            text = deskPanel.deskName;
                                                            selectAll();
                                                            forceActiveFocus();
                                                        }
                                                    }
                                                    function commit() {
                                                        if (!deskPanel.renaming)
                                                            return;
                                                        deskPanel.renaming = false;
                                                        if (text !== deskPanel.deskName)
                                                            kcm.desktopsModel.setDesktopName(
                                                                deskPanel.deskId, text);
                                                    }
                                                    // Same as the list rename above: Enter or focus loss.
                                                    onEditingFinished: commit()
                                                    Keys.onEscapePressed: deskPanel.renaming = false
                                                }

                                                Row {
                                                    id: panelActions
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: 1
                                                    z: 2
                                                    spacing: 0
                                                    visible: !deskPanel.renaming && panelHover.hovered

                                                    HoverHandler {
                                                        id: actionsHover
                                                    }

                                                    QQC2.ToolButton {
                                                        width: 15
                                                        height: 15
                                                        padding: 0
                                                        flat: true
                                                        icon.name: "edit-entry-symbolic"
                                                        icon.width: 11
                                                        icon.height: 11
                                                        text: i18nc("@action:button", "Rename")
                                                        display: QQC2.AbstractButton.IconOnly
                                                        QQC2.ToolTip.text: text
                                                        QQC2.ToolTip.visible: hovered
                                                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                                        onClicked: deskPanel.renaming = true
                                                    }

                                                    QQC2.ToolButton {
                                                        width: 15
                                                        height: 15
                                                        padding: 0
                                                        flat: true
                                                        icon.name: "edit-delete-remove-symbolic"
                                                        icon.width: 11
                                                        icon.height: 11
                                                        text: i18nc("@action:button", "Remove desktop")
                                                        display: QQC2.AbstractButton.IconOnly
                                                        enabled: kcm.desktopsModel.desktopCount > 1
                                                        QQC2.ToolTip.text: text
                                                        QQC2.ToolTip.visible: hovered
                                                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                                                        onClicked: kcm.desktopsModel.removeCell(
                                                            colBuilder.colIndex, deskPanel.localIndex)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        width: 1
                                        height: layoutScroll.plusGap
                                    }

                                    QuietPlusButton {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        hit: layoutScroll.addBtnHit
                                        iconSize: layoutScroll.addBtnIcon
                                        text: i18nc("@action:button", "Add below")
                                        onClicked: {
                                            kcm.desktopsModel.addBelow(colBuilder.colIndex);
                                            const height = Number(
                                                kcm.desktopsModel.columnHeights[colBuilder.colIndex]) || 1;
                                            layoutScroll.markPanelAdded(
                                                kcm.desktopsModel.desktopIdAt(
                                                    colBuilder.colIndex, height - 1));
                                        }
                                    }
                                }
                            }

                            // Add column — parked on the fixed spine
                            Item {
                                width: layoutScroll.addBtnHit
                                height: parent.height

                                QuietPlusButton {
                                    id: addColumnBtn
                                    y: layoutScroll.spineOffset
                                        + (layoutScroll.panelH - height) / 2
                                    hit: layoutScroll.addBtnHit
                                    iconSize: layoutScroll.addBtnIcon
                                    text: i18nc("@action:button", "Add column")
                                    onClicked: {
                                        kcm.desktopsModel.addColumn();
                                        const col = kcm.desktopsModel.columnHeights.length - 1;
                                        layoutScroll.markPanelAdded(
                                            kcm.desktopsModel.desktopIdAt(col, 0));
                                    }
                                }
                            }
                        }
                    }
                    }
                }
            }
        }

        // Stock KWin: classic row-sectioned list
        QQC2.ScrollView {
            anchors.fill: parent
            visible: !kcm.desktopsModel.supportsColumnLayout
            clip: true

            ListView {
                id: desktopsList

                clip: true
                model: (!kcm.desktopsModel.supportsColumnLayout && kcm.desktopsModel.ready)
                    ? kcm.desktopsModel : null

                section.property: "DesktopRow"
                section.delegate: sectionHeaderComponent

                delegate: desktopsListItemComponent
                reuseItems: true
            }
        }
    }

    Component {
        id: sectionHeaderComponent
        Kirigami.ListSectionHeader {
            width: desktopsList.width
            label: i18n("Row %1", section)
        }
    }

    footer: ColumnLayout {
        Kirigami.FormLayout {

            QQC2.CheckBox {
                id: navWraps

                Kirigami.FormData.label: i18n("Options:")

                text: i18n("Navigation wraps around")
                enabled: !kcm.virtualDesktopsSettings.isImmutable("rollOverDesktops")
                checked: kcm.virtualDesktopsSettings.rollOverDesktops
                onToggled: kcm.virtualDesktopsSettings.rollOverDesktops = checked

                KCM.SettingStateBinding {
                    configObject: kcm.virtualDesktopsSettings
                    settingName: "rollOverDesktops"
                }
            }

            QQC2.CheckBox {
                id: perOutputVirtualDesktops

                text: i18n("Switch desktops independently for each screen")
                enabled: !kcm.virtualDesktopsSettings.isImmutable("perOutputVirtualDesktops")
                checked: kcm.virtualDesktopsSettings.perOutputVirtualDesktops
                onToggled: kcm.virtualDesktopsSettings.perOutputVirtualDesktops = checked

                KCM.SettingStateBinding {
                    configObject: kcm.virtualDesktopsSettings
                    settingName: "perOutputVirtualDesktops"
                }
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.CheckBox {
                    id: animationEnabled
                    Layout.fillWidth: true

                    text: i18n("Show animation when switching:")

                    checked: kcm.animationsModel.animationEnabled

                    onToggled: kcm.animationsModel.animationEnabled = checked

                    KCM.SettingHighlighter {
                        highlight: kcm.animationsModel.animationEnabled !== kcm.animationsModel.defaultAnimationEnabled
                    }
                }

                QQC2.ComboBox {
                    enabled: animationEnabled.checked

                    model: kcm.animationsModel
                    textRole: "NameRole"
                    currentIndex: kcm.animationsModel.animationIndex
                    onActivated: kcm.animationsModel.animationIndex = currentIndex

                    KCM.SettingHighlighter {
                        highlight: kcm.animationsModel.animationIndex !== kcm.animationsModel.defaultAnimationIndex
                    }
                }

                QQC2.Button {
                    enabled: animationEnabled.checked && kcm.animationsModel.currentConfigurable

                    icon.name: "configure"

                    onClicked: kcm.configureAnimation(this)
                }

                QQC2.Button {
                    enabled: animationEnabled.checked

                    icon.name: "dialog-information"

                    onClicked: kcm.showAboutAnimation(this)
                }

                Item {
                    Layout.fillWidth: true
                }
            }

            RowLayout {
                Layout.fillWidth: true

                QQC2.CheckBox {
                    id: osdEnabled

                    text: i18n("Show on-screen display when switching:")

                    checked: kcm.virtualDesktopsSettings.desktopChangeOsdEnabled

                    onToggled: kcm.virtualDesktopsSettings.desktopChangeOsdEnabled = checked

                    KCM.SettingStateBinding {
                        configObject: kcm.virtualDesktopsSettings
                        settingName: "desktopChangeOsdEnabled"
                    }
                }

                QQC2.SpinBox {
                    id: osdDuration

                    from: 0
                    to: 10000
                    stepSize: 100

                    textFromValue: (value, locale) => i18n("%1 ms", value)
                    valueFromText: (text, locale) => Number.fromLocaleString(locale, text.split(" ")[0])

                    value: kcm.virtualDesktopsSettings.popupHideDelay

                    onValueModified: kcm.virtualDesktopsSettings.popupHideDelay = value

                    KCM.SettingStateBinding {
                        configObject: kcm.virtualDesktopsSettings
                        settingName: "popupHideDelay"
                        extraEnabledConditions: osdEnabled.checked
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Item {
                    Layout.preferredWidth: Kirigami.Units.gridUnit
                }

                QQC2.CheckBox {
                    id: osdTextOnly
                    text: i18n("Show desktop layout indicators")
                    checked: !kcm.virtualDesktopsSettings.textOnly
                    onToggled: kcm.virtualDesktopsSettings.textOnly = !checked

                    KCM.SettingStateBinding {
                        configObject: kcm.virtualDesktopsSettings
                        settingName: "textOnly"
                        extraEnabledConditions: osdEnabled.checked
                    }
                }
            }
        }
    }
}

