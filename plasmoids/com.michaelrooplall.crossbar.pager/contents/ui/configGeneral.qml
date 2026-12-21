/*
 * CrossBar Pager — settings
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_showNumbers: showNumbers.checked
    property alias cfg_numberSize: numberSize.currentIndex
    property alias cfg_showIcons: showIcons.checked
    property alias cfg_iconSizeMode: iconSizeMode.currentIndex
    property alias cfg_maxIcons: maxIcons.value
    property alias cfg_columnWidthMode: columnWidthMode.currentIndex
    property alias cfg_highlightStyle: highlightStyle.currentIndex
    property alias cfg_showDesktopTooltips: showDesktopTooltips.checked
    property alias cfg_tooltipContent: tooltipContent.currentIndex
    property alias cfg_scrollEnabled: scrollEnabled.checked
    property alias cfg_showFloorMarks: showFloorMarks.checked
    property alias cfg_floorMarkStyle: floorMarkStyle.currentIndex
    property alias cfg_pollInterval: pollInterval.value

    Kirigami.FormLayout {
        anchors.fill: parent

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Appearance")
        }

        QQC2.ComboBox {
            id: columnWidthMode
            Kirigami.FormData.label: i18n("Column width:")
            model: [i18n("Narrow"), i18n("Normal"), i18n("Wide")]
        }

        QQC2.ComboBox {
            id: highlightStyle
            Kirigami.FormData.label: i18n("Current desktop highlight:")
            model: [i18n("Subtle"), i18n("Normal"), i18n("Strong")]
        }

        QQC2.CheckBox {
            id: showFloorMarks
            Kirigami.FormData.label: i18n("Row markers:")
            text: i18n("Show which row each column is on")
        }

        QQC2.ComboBox {
            id: floorMarkStyle
            Kirigami.FormData.label: i18n("Marker style:")
            enabled: showFloorMarks.checked
            model: [i18n("Bars"), i18n("Dots")]
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Desktop contents")
        }

        QQC2.CheckBox {
            id: showNumbers
            Kirigami.FormData.label: i18n("Numbers:")
            text: i18n("Show desktop numbers")
        }

        QQC2.ComboBox {
            id: numberSize
            Kirigami.FormData.label: i18n("Number size:")
            enabled: showNumbers.checked
            model: [i18n("Small"), i18n("Regular"), i18n("Large")]
        }

        QQC2.CheckBox {
            id: showIcons
            Kirigami.FormData.label: i18n("App icons:")
            text: i18n("Show app icons")
        }

        QQC2.ComboBox {
            id: iconSizeMode
            Kirigami.FormData.label: i18n("Icon size:")
            enabled: showIcons.checked
            model: [i18n("Small"), i18n("Regular"), i18n("Large")]
        }

        QQC2.SpinBox {
            id: maxIcons
            Kirigami.FormData.label: i18n("Icons per desktop, at most:")
            enabled: showIcons.checked
            from: 1
            to: 24
            stepSize: 1
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Tooltip")
        }

        QQC2.CheckBox {
            id: showDesktopTooltips
            Kirigami.FormData.label: i18n("Tooltip:")
            text: i18n("Show a tooltip on hover")
        }

        QQC2.ComboBox {
            id: tooltipContent
            Kirigami.FormData.label: i18n("Tooltip shows:")
            enabled: showDesktopTooltips.checked
            model: [i18n("Number and name"), i18n("Name only"), i18n("Number only")]
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Behavior")
        }

        QQC2.CheckBox {
            id: scrollEnabled
            Kirigami.FormData.label: i18n("Scrolling:")
            text: i18n("Scroll a column to move through its desktops")
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Advanced")
        }

        QQC2.SpinBox {
            id: pollInterval
            Kirigami.FormData.label: i18n("Refresh interval:")
            from: 200
            to: 5000
            stepSize: 100
            textFromValue: function (value) {
                return value + " ms";
            }
            valueFromText: function (text) {
                return parseInt(text, 10);
            }
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("How often the pager re-reads the column layout. Switching desktops and app icons update right away.")
        }
    }
}
