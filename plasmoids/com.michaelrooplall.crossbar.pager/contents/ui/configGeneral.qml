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
    property alias cfg_showEdgeIcons: showEdgeIcons.checked
    property alias cfg_edgeIconLimit: edgeIconLimit.value
    property alias cfg_edgeIconMode: edgeIconMode.currentIndex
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

        Item {
            Kirigami.FormData.isSection: true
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

        QQC2.CheckBox {
            id: showEdgeIcons
            Kirigami.FormData.label: i18n("Edge icons:")
            text: i18n("Show apps from panels above and below")
        }

        QQC2.SpinBox {
            id: edgeIconLimit
            Kirigami.FormData.label: i18n("Maximum per edge:")
            enabled: showEdgeIcons.checked
            from: 1
            to: 20
            editable: true
        }

        QQC2.ComboBox {
            id: edgeIconMode
            Kirigami.FormData.label: i18n("Edge icon scope:")
            enabled: showEdgeIcons.checked
            model: [i18n("All panels (cumulative)"), i18n("Immediate next panel only")]
        }

        Item {
            Kirigami.FormData.isSection: true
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

        Item {
            Kirigami.FormData.isSection: true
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

        Item {
            Kirigami.FormData.isSection: true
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
            id: scrollEnabled
            Kirigami.FormData.label: i18n("Scrolling:")
            text: i18n("Scroll a column to move through its desktops")
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Refresh interval:")
            spacing: Kirigami.Units.smallSpacing

            QQC2.SpinBox {
                id: pollInterval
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

            Kirigami.ContextualHelpButton {
                toolTipText: i18n("How often the pager re-reads the column layout. Switching desktops and app icons update right away.")
            }
        }
    }
}
