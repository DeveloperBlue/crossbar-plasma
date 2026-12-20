/*
    KWin - the KDE window manager
    This file is part of the KDE project.

    SPDX-FileCopyrightText: 2009 Lucas Murray <lmurray@undefinedfire.com>
    SPDX-FileCopyrightText: 2012 Martin Gräßlin <mgraesslin@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "virtualdesktops.h"
#if KWIN_BUILD_ACTIVITIES
#include "activities.h"
#endif
#include "core/output.h"
#include "input.h"
#include "wayland/plasmavirtualdesktop.h"
#include "workspace.h"
// KDE
#include <KConfigGroup>
#include <KGlobalAccel>
#include <KLocalizedString>
#if KWIN_BUILD_X11
#include "netinfo.h"
#include <NETWM>
#endif

// Qt
#include <QAction>
#include <QDebug>
#include <QUuid>

#include <algorithm>

namespace KWin
{

static bool s_loadingDesktopSettings = false;
static const double GESTURE_SWITCH_THRESHOLD = .25;

static QString generateDesktopId()
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

VirtualDesktop::VirtualDesktop(QObject *parent)
    : QObject(parent)
{
}

VirtualDesktop::~VirtualDesktop()
{
    Q_EMIT aboutToBeDestroyed();
}

void VirtualDesktopManager::setVirtualDesktopManagement(PlasmaVirtualDesktopManagementInterface *management)
{
    Q_ASSERT(!m_virtualDesktopManagement);
    m_virtualDesktopManagement = management;

    auto createPlasmaVirtualDesktop = [this](VirtualDesktop *desktop) {
        PlasmaVirtualDesktopInterface *pvd = m_virtualDesktopManagement->createDesktop(desktop->id(), desktop->x11DesktopNumber() - 1);
        pvd->setName(desktop->name());
        pvd->setPosition(desktop->x11DesktopNumber() - 1);
        pvd->sendDone();
        m_virtualDesktopManagement->scheduleDone();

        connect(desktop, &VirtualDesktop::nameChanged, pvd, [this, desktop, pvd]() {
            pvd->setName(desktop->name());
            pvd->sendDone();
            m_virtualDesktopManagement->scheduleDone();
        });
        connect(desktop, &VirtualDesktop::x11DesktopNumberChanged, pvd, [this, desktop, pvd]() {
            pvd->setPosition(desktop->x11DesktopNumber() - 1);
            pvd->sendDone();
            m_virtualDesktopManagement->scheduleDone();
        });
        connect(pvd, &PlasmaVirtualDesktopInterface::activateRequested, this, [this, desktop]() {
            setCurrent(desktop);
        });
        connect(pvd, &PlasmaVirtualDesktopInterface::enterOutputRequested, this, [this, desktop](const QString &outputName) {
            if (LogicalOutput *output = workspace()->findOutput(outputName)) {
                setCurrent(desktop, output);
            }
        });
    };

    connect(this, &VirtualDesktopManager::desktopAdded, m_virtualDesktopManagement, createPlasmaVirtualDesktop);

    connect(this, &VirtualDesktopManager::rowsChanged, m_virtualDesktopManagement, [this](uint rows) {
        m_virtualDesktopManagement->setRows(rows);
        m_virtualDesktopManagement->scheduleDone();
    });

    // handle removed: from VirtualDesktopManager to the wayland interface
    connect(this, &VirtualDesktopManager::desktopRemoved, m_virtualDesktopManagement, [this](VirtualDesktop *desktop) {
        m_virtualDesktopManagement->removeDesktop(desktop->id());
        m_virtualDesktopManagement->scheduleDone();
    });

    // create a new desktop when the client asks to
    connect(m_virtualDesktopManagement, &PlasmaVirtualDesktopManagementInterface::desktopCreateRequested, this, [this](const QString &name, quint32 position) {
        createVirtualDesktop(position, name);
    });

    // remove when the client asks to
    connect(m_virtualDesktopManagement, &PlasmaVirtualDesktopManagementInterface::desktopRemoveRequested, this, [this](const QString &id) {
        // here there can be some nice kauthorized check?
        // remove only from VirtualDesktopManager, the other connections will remove it from m_virtualDesktopManagement as well
        removeVirtualDesktop(id);
    });

    connect(this, &VirtualDesktopManager::currentChanged, m_virtualDesktopManagement, [this](VirtualDesktop *oldDesktop, VirtualDesktop *newDesktop, LogicalOutput *output) {
        m_virtualDesktopManagement->setActiveDesktopForOutput(oldDesktop->id(), newDesktop->id(), output->name());

        if (output == workspace()->activeOutput()) {
            updateLegacyPlasmaVirtualDesktops(newDesktop);
        }

        m_virtualDesktopManagement->scheduleDone();
    });
    connect(workspace(), &Workspace::activeOutputChanged, this, [this](LogicalOutput *output) {
        updateLegacyPlasmaVirtualDesktops(currentDesktop(output));
        m_virtualDesktopManagement->scheduleDone();
    });

    auto initNewOutput = [this](LogicalOutput *output) {
        VirtualDesktop *desktop = initCurrentDesktopForOutput(output);
        PlasmaVirtualDesktopInterface *pvd = m_virtualDesktopManagement->desktop(desktop->id());
        pvd->enterOutput(output->name());
        m_virtualDesktopManagement->scheduleDone();
    };

    connect(workspace(), &Workspace::outputAdded, this, initNewOutput);
    connect(workspace(), &Workspace::outputRemoved, this, [this](LogicalOutput *output) {
        VirtualDesktop *desktop = currentDesktop(output);
        PlasmaVirtualDesktopInterface *pvd = m_virtualDesktopManagement->desktop(desktop->id());
        pvd->leaveOutput(output->name());
        m_currentDesktops.remove(output);
    });

    std::for_each(m_desktops.constBegin(), m_desktops.constEnd(), createPlasmaVirtualDesktop);
    std::ranges::for_each(workspace()->outputs(), initNewOutput);

    m_virtualDesktopManagement->setRows(rows());
    m_virtualDesktopManagement->scheduleDone();
}

void VirtualDesktop::setId(const QString &id)
{
    Q_ASSERT(m_id.isEmpty());
    m_id = id;
}

void VirtualDesktop::setX11DesktopNumber(uint number)
{
    // x11DesktopNumber can be changed now
    if (static_cast<uint>(m_x11DesktopNumber) == number) {
        return;
    }

    m_x11DesktopNumber = number;

    if (m_x11DesktopNumber != 0) {
        Q_EMIT x11DesktopNumberChanged();
    }
}

void VirtualDesktop::setName(const QString &name)
{
    if (m_name == name) {
        return;
    }
    m_name = name;
    Q_EMIT nameChanged();
}

VirtualDesktopGrid::VirtualDesktopGrid()
    : m_size(1, 2) // Default to tow rows
    , m_grid(QList<QList<VirtualDesktop *>>{QList<VirtualDesktop *>{}, QList<VirtualDesktop *>{}})
{
}

VirtualDesktopGrid::~VirtualDesktopGrid() = default;

void VirtualDesktopGrid::update(const QSize &size, const QList<VirtualDesktop *> &desktops)
{
    // Set private variables
    m_size = size;
    const uint width = size.width();
    const uint height = size.height();

    m_grid.clear();
    auto it = desktops.begin();
    auto end = desktops.end();
    for (uint y = 0; y < height; ++y) {
        QList<VirtualDesktop *> row;
        for (uint x = 0; x < width && it != end; ++x) {
            row << *it;
            it++;
        }
        m_grid << row;
    }
}

void VirtualDesktopGrid::update(const QList<QList<VirtualDesktop *>> &rows)
{
    m_grid = rows;
    int width = 0;
    for (QList<VirtualDesktop *> &row : m_grid) {
        width = std::max(width, int(row.size()));
    }
    for (QList<VirtualDesktop *> &row : m_grid) {
        while (row.size() < width) {
            row.append(nullptr);
        }
    }
    m_size = QSize(width, m_grid.size());
}

QPoint VirtualDesktopGrid::gridCoords(uint id) const
{
    return gridCoords(VirtualDesktopManager::self()->desktopForX11Id(id));
}

QPoint VirtualDesktopGrid::gridCoords(VirtualDesktop *vd) const
{
    for (int y = 0; y < m_grid.count(); ++y) {
        const auto &row = m_grid.at(y);
        for (int x = 0; x < row.count(); ++x) {
            if (row.at(x) == vd) {
                return QPoint(x, y);
            }
        }
    }
    return QPoint(-1, -1);
}

VirtualDesktop *VirtualDesktopGrid::at(const QPoint &coords) const
{
    if (coords.y() < 0 || coords.x() < 0 || coords.y() >= m_grid.count()) {
        return nullptr;
    }
    const auto &row = m_grid.at(coords.y());
    if (coords.x() >= row.count()) {
        return nullptr;
    }
    return row.at(coords.x());
}

KWIN_SINGLETON_FACTORY_VARIABLE(VirtualDesktopManager, s_manager)

VirtualDesktopManager::VirtualDesktopManager(QObject *parent)
    : QObject(parent)
    , m_navigationWrapsAround(false)
#if KWIN_BUILD_X11
    , m_rootInfo(nullptr)
#endif
    , m_swipeGestureReleasedY(new QAction(this))
    , m_swipeGestureReleasedX(new QAction(this))
{
}

VirtualDesktopManager::~VirtualDesktopManager()
{
    s_manager = nullptr;
}

void VirtualDesktopManager::setRootInfo(NETRootInfo *info)
{
#if KWIN_BUILD_X11
    m_rootInfo = info;

    // Nothing will be connected to rootInfo
    if (m_rootInfo) {
        m_rootInfo->setNumberOfDesktops(1);
        m_rootInfo->setDesktopViewport(1, NETPoint{});
        m_rootInfo->setDesktopLayout(NET::OrientationHorizontal, 1, 1, NET::DesktopLayoutCornerTopLeft);
        m_rootInfo->setCurrentDesktop(1);
        m_rootInfo->setDesktopName(1, "Desktop 1");
    }
#endif
}

VirtualDesktop *VirtualDesktopManager::inDirection(VirtualDesktop *desktop, Direction direction, bool wrap)
{
    switch (direction) {
    case Direction::Up:
        return above(desktop, wrap);
    case Direction::Down:
        return below(desktop, wrap);
    case Direction::Right:
        return toRight(desktop, wrap);
    case Direction::Left:
        return toLeft(desktop, wrap);
    case Direction::Next:
        return next(desktop, wrap);
    case Direction::Previous:
        return previous(desktop, wrap);
    }
    Q_UNREACHABLE();
}

uint VirtualDesktopManager::inDirection(uint desktop, Direction direction, bool wrap)
{
    return inDirection(desktopForX11Id(desktop), direction, wrap)->x11DesktopNumber();
}

void VirtualDesktopManager::moveTo(Direction direction, bool wrap)
{
    setCurrent(inDirection(nullptr, direction, wrap));
}

VirtualDesktop *VirtualDesktopManager::above(VirtualDesktop *desktop, bool wrap) const
{
    if (!desktop) {
        desktop = currentDesktop();
    }
    QPoint coords = m_grid.gridCoords(desktop);
    Q_ASSERT(coords.x() >= 0);
    while (true) {
        coords.ry()--;
        if (coords.y() < 0) {
            if (wrap) {
                coords.setY(m_grid.height() - 1);
            } else {
                return desktop; // Already at the top-most desktop
            }
        }
        if (VirtualDesktop *vd = m_grid.at(coords)) {
            return vd;
        }
    }
    return nullptr;
}

VirtualDesktop *VirtualDesktopManager::toRight(VirtualDesktop *desktop, bool wrap) const
{
    if (!desktop) {
        desktop = currentDesktop();
    }
    QPoint coords = m_grid.gridCoords(desktop);
    Q_ASSERT(coords.x() >= 0);
    const int startCol = coords.x();
    int col = startCol;
    while (true) {
        col++;
        if (col >= m_grid.width()) {
            if (wrap) {
                col = 0;
            } else {
                return desktop; // Already at the right-most desktop
            }
        }
        if (col == startCol) {
            return desktop;
        }
        const int preferredRow = (col >= 0 && col < m_columnRows.size()) ? int(m_columnRows.at(col)) : 0;
        if (VirtualDesktop *vd = desktopInColumn(col, preferredRow)) {
            return vd;
        }
    }
    return nullptr;
}

VirtualDesktop *VirtualDesktopManager::below(VirtualDesktop *desktop, bool wrap) const
{
    if (!desktop) {
        desktop = currentDesktop();
    }
    QPoint coords = m_grid.gridCoords(desktop);
    Q_ASSERT(coords.x() >= 0);
    while (true) {
        coords.ry()++;
        if (coords.y() >= m_grid.height()) {
            if (wrap) {
                coords.setY(0);
            } else {
                // Already at the bottom-most desktop
                return desktop;
            }
        }
        if (VirtualDesktop *vd = m_grid.at(coords)) {
            return vd;
        }
    }
    return nullptr;
}

VirtualDesktop *VirtualDesktopManager::toLeft(VirtualDesktop *desktop, bool wrap) const
{
    if (!desktop) {
        desktop = currentDesktop();
    }
    QPoint coords = m_grid.gridCoords(desktop);
    Q_ASSERT(coords.x() >= 0);
    const int startCol = coords.x();
    int col = startCol;
    while (true) {
        col--;
        if (col < 0) {
            if (wrap) {
                col = m_grid.width() - 1;
            } else {
                return desktop; // Already at the left-most desktop
            }
        }
        if (col == startCol) {
            return desktop;
        }
        const int preferredRow = (col >= 0 && col < m_columnRows.size()) ? int(m_columnRows.at(col)) : 0;
        if (VirtualDesktop *vd = desktopInColumn(col, preferredRow)) {
            return vd;
        }
    }
    return nullptr;
}

VirtualDesktop *VirtualDesktopManager::next(VirtualDesktop *desktop, bool wrap) const
{
    if (!desktop) {
        desktop = currentDesktop();
    }
    auto it = std::find(m_desktops.begin(), m_desktops.end(), desktop);
    Q_ASSERT(it != m_desktops.end());
    it++;
    if (it == m_desktops.end()) {
        if (wrap) {
            return m_desktops.first();
        } else {
            return desktop;
        }
    }
    return *it;
}

VirtualDesktop *VirtualDesktopManager::previous(VirtualDesktop *desktop, bool wrap) const
{
    if (!desktop) {
        desktop = currentDesktop();
    }
    auto it = std::find(m_desktops.begin(), m_desktops.end(), desktop);
    Q_ASSERT(it != m_desktops.end());
    if (it == m_desktops.begin()) {
        if (wrap) {
            return m_desktops.last();
        } else {
            return desktop;
        }
    }
    it--;
    return *it;
}

VirtualDesktop *VirtualDesktopManager::desktopForX11Id(uint id) const
{
    if (id == 0 || id > count()) {
        return nullptr;
    }
    return m_desktops.at(id - 1);
}

VirtualDesktop *VirtualDesktopManager::desktopForId(const QString &id) const
{
    auto desk = std::find_if(m_desktops.constBegin(), m_desktops.constEnd(), [id](const VirtualDesktop *desk) {
        return desk->id() == id;
    });

    if (desk != m_desktops.constEnd()) {
        return *desk;
    }

    return nullptr;
}

VirtualDesktop *VirtualDesktopManager::createVirtualDesktop(uint position, const QString &name)
{
    // too many, can't insert new ones
    if ((uint)m_desktops.count() == VirtualDesktopManager::maximum()) {
        return nullptr;
    }

    position = std::clamp(position, 0u, static_cast<uint>(m_desktops.count()));

    QString desktopName = name;
    if (desktopName.isEmpty()) {
        desktopName = defaultName(position + 1);
    }

    auto *vd = new VirtualDesktop(this);
    vd->setX11DesktopNumber(position + 1);
    vd->setId(generateDesktopId());
    vd->setName(desktopName);

    connect(vd, &VirtualDesktop::nameChanged, this, &VirtualDesktopManager::save);

    // Keep a column layout: the new desktop goes above the one now at position, in
    // that desktop's column, or into a new column when appended. addToColumn()
    // adjusts the layout before calling this, so the layout is not valid here then.
    const bool columnLayout = isColumnLayoutValid();
    QList<VirtualDesktop *> remembered;
    if (columnLayout) {
        remembered = rememberedDesktops();
        const int column = columnOfIndex(position);
        if (column < 0) {
            m_columnHeights.append(1);
            m_columnHomes.append(0);
        } else {
            m_columnHeights[column] += 1;
            if (position - uint(columnStart(column)) <= m_columnHomes.at(column)) {
                m_columnHomes[column] += 1;
            }
        }
    }

    m_desktops.insert(position, vd);

    // update the id of displaced desktops
    for (uint i = position + 1; i < (uint)m_desktops.count(); ++i) {
        m_desktops[i]->setX11DesktopNumber(i + 1);
    }

    save();

    updateLayout();
    if (columnLayout) {
        restoreRememberedDesktops(remembered);
        Q_EMIT columnLayoutChanged();
        save();
    }
    Q_EMIT desktopAdded(vd);
    Q_EMIT countChanged(m_desktops.count() - 1, m_desktops.count());
    return vd;
}

void VirtualDesktopManager::removeVirtualDesktop(const QString &id)
{
    auto desktop = desktopForId(id);
    if (desktop) {
        removeVirtualDesktop(desktop);
    }
}

void VirtualDesktopManager::removeVirtualDesktop(VirtualDesktop *desktop)
{
    // don't end up without any desktop
    if (m_desktops.count() == 1) {
        return;
    }

    const int i = m_desktops.indexOf(desktop);

    const bool columnLayout = isColumnLayoutValid();
    QList<VirtualDesktop *> remembered;
    VirtualDesktop *newDesktop = nullptr;
    if (columnLayout) {
        remembered = rememberedDesktops();
        const int column = columnOfIndex(i);
        const uint local = uint(i - columnStart(column));
        const uint height = m_columnHeights.at(column);
        if (height == 1) {
            m_columnHeights.remove(column);
            m_columnHomes.remove(column);
        } else {
            newDesktop = m_desktops.at(local + 1 < height ? i + 1 : i - 1);
            m_columnHeights[column] = height - 1;
            if (local < m_columnHomes.at(column)) {
                m_columnHomes[column] -= 1;
            }
            m_columnHomes[column] = std::min(m_columnHomes.at(column), height - 2);
        }
    }

    m_desktops.remove(i);

    for (int j = i; j < m_desktops.count(); ++j) {
        m_desktops[j]->setX11DesktopNumber(j + 1);
    }

    if (!newDesktop) {
        newDesktop = (i < m_desktops.count()) ? m_desktops.at(i) : m_desktops.constLast();
    }

    for (const auto &[output, currentDesktop] : m_currentDesktops.asKeyValueRange()) {
        if (currentDesktop != desktop) {
            continue;
        }
        currentDesktop = newDesktop;
        Q_EMIT currentChanged(desktop, newDesktop, output);
    }

    updateLayout();
    if (columnLayout) {
        restoreRememberedDesktops(remembered);
        Q_EMIT columnLayoutChanged();
    }
    save();

    m_replacementForRemovedDesktop = newDesktop;
    Q_EMIT desktopRemoved(desktop);
    m_replacementForRemovedDesktop = nullptr;
    Q_EMIT countChanged(m_desktops.count() + 1, m_desktops.count());

    desktop->deleteLater();
}

VirtualDesktop *VirtualDesktopManager::replacementForRemovedDesktop() const
{
    return m_replacementForRemovedDesktop;
}

void VirtualDesktopManager::moveVirtualDesktop(VirtualDesktop *desktop, int position)
{
    const int sourcePosition = m_desktops.indexOf(desktop);
    if (sourcePosition == -1) {
        return;
    }

    if (position < 0 || position >= m_desktops.size()) {
        return;
    }

    if (sourcePosition == position) {
        return;
    }

    m_desktops.move(sourcePosition, position);

    for (int i = 0; i < m_desktops.size(); ++i) {
        m_desktops[i]->setX11DesktopNumber(i + 1);
    }

    updateLayout();

    save();
    Q_EMIT desktopMoved(desktop, position);
}

uint VirtualDesktopManager::current(LogicalOutput *output) const
{
    VirtualDesktop *d = currentDesktop(output);
    return d ? d->x11DesktopNumber() : 0;
}

VirtualDesktop *VirtualDesktopManager::currentDesktop(LogicalOutput *output) const
{
    if (!output) {
        output = workspace()->activeOutput();
    }
    // Fallback is necessary because currentDesktop may be called before initialDesktopForNewOutput.
    return m_currentDesktops.value(output, initialDesktopForNewOutput(output));
}

bool VirtualDesktopManager::setCurrent(uint newDesktop, LogicalOutput *output)
{
    if (newDesktop < 1 || newDesktop > count()) {
        return false;
    }
    VirtualDesktop *d = desktopForX11Id(newDesktop);
    Q_ASSERT(d);
    return setCurrent(d, output);
}

bool VirtualDesktopManager::setCurrent(VirtualDesktop *newDesktop, LogicalOutput *output)
{
    Q_ASSERT(newDesktop);
    if (!output) {
        output = workspace()->activeOutput();
    }
    VirtualDesktop *oldDesktop = m_currentDesktops[output];
    if (oldDesktop == newDesktop) {
        return false;
    }
    if (m_perOutputVirtualDesktops) {
        m_currentDesktops[output] = newDesktop;
        syncColumnRowFromDesktop(newDesktop);
        Q_EMIT currentChanged(oldDesktop, newDesktop, output);
        return true;
    }
    for (const auto &[otherOutput, otherDesktop] : m_currentDesktops.asKeyValueRange()) {
        if (otherDesktop == newDesktop) {
            continue;
        }
        auto oldDesktop = otherDesktop;
        otherDesktop = newDesktop;
        Q_EMIT currentChanged(oldDesktop, newDesktop, otherOutput);
    }
    syncColumnRowFromDesktop(newDesktop);
    return true;
}

void VirtualDesktopManager::setCount(uint count)
{
    count = std::clamp<uint>(count, 1, VirtualDesktopManager::maximum());
    if (count == uint(m_desktops.count())) {
        // nothing to change
        return;
    }
    QList<VirtualDesktop *> newDesktops;
    const uint oldCount = m_desktops.count();

    // Keep a column layout: desktops are added and removed at the end of the list, so
    // new ones get a column each and removed ones come off the last columns.
    const bool columnLayout = !s_loadingDesktopSettings && isColumnLayoutValid();
    QList<VirtualDesktop *> remembered;
    if (columnLayout) {
        remembered = rememberedDesktops();
        for (uint total = oldCount; total < count; ++total) {
            m_columnHeights.append(1);
            m_columnHomes.append(0);
        }
        for (uint total = oldCount; total > count;) {
            const uint drop = std::min(m_columnHeights.constLast(), total - count);
            total -= drop;
            m_columnHeights.last() -= drop;
            if (m_columnHeights.constLast() == 0) {
                m_columnHeights.removeLast();
                m_columnHomes.removeLast();
            } else {
                m_columnHomes.last() = std::min(m_columnHomes.constLast(), m_columnHeights.constLast() - 1);
            }
        }
    }

    // this explicit check makes it more readable
    if ((uint)m_desktops.count() > count) {
        const auto desktopsToRemove = m_desktops.mid(count);
        m_desktops.resize(count);
        for (const auto &[output, currentDesktop] : m_currentDesktops.asKeyValueRange()) {
            if (!desktopsToRemove.contains(currentDesktop)) {
                continue;
            }
            VirtualDesktop *oldDesktop = currentDesktop;
            currentDesktop = m_desktops.last();
            Q_EMIT currentChanged(oldDesktop, currentDesktop, output);
        }
        for (auto desktop : desktopsToRemove) {
            Q_EMIT desktopRemoved(desktop);
            desktop->deleteLater();
        }
    } else {
        while (uint(m_desktops.count()) < count) {
            auto vd = new VirtualDesktop(this);
            const int x11Number = m_desktops.count() + 1;
            vd->setX11DesktopNumber(x11Number);
            vd->setName(defaultName(x11Number));
            if (!s_loadingDesktopSettings) {
                vd->setId(generateDesktopId());
            }
            m_desktops << vd;
            newDesktops << vd;
            connect(vd, &VirtualDesktop::nameChanged, this, &VirtualDesktopManager::save);
        }
    }

    updateLayout();
    if (columnLayout) {
        restoreRememberedDesktops(remembered);
        Q_EMIT columnLayoutChanged();
    }

    if (!s_loadingDesktopSettings) {
        save();
    }
    for (auto vd : std::as_const(newDesktops)) {
        Q_EMIT desktopAdded(vd);
    }
    Q_EMIT countChanged(oldCount, m_desktops.count());
}

uint VirtualDesktopManager::rows() const
{
    return isColumnLayoutValid() ? uint(m_grid.height()) : m_rows;
}

void VirtualDesktopManager::setRows(uint rows)
{
    if (rows == 0 || rows > count()) {
        return;
    }
    const bool clearingLayout = !m_columnHeights.isEmpty();
    if (!clearingLayout && rows == m_rows) {
        return;
    }

    clearColumnLayout();
    m_rows = rows;

    updateLayout();
}

bool VirtualDesktopManager::isColumnLayoutValid() const
{
    if (m_columnHeights.isEmpty() || m_columnHeights.size() != m_columnHomes.size()) {
        return false;
    }
    uint sum = 0;
    for (int i = 0; i < m_columnHeights.size(); ++i) {
        const uint height = m_columnHeights.at(i);
        const uint home = m_columnHomes.at(i);
        if (height == 0 || home >= height) {
            return false;
        }
        sum += height;
        if (sum > maximum()) {
            return false;
        }
    }
    return sum == count();
}

uint VirtualDesktopManager::columnHomeGridRow(int column) const
{
    if (!isColumnLayoutValid() || column < 0 || column >= m_columnHomes.size()) {
        return 0;
    }
    uint maxHome = 0;
    for (uint home : m_columnHomes) {
        maxHome = std::max(maxHome, home);
    }
    return maxHome; // all homes share the spine
}

void VirtualDesktopManager::clearColumnLayout()
{
    if (m_columnHeights.isEmpty() && m_columnHomes.isEmpty()) {
        return;
    }
    m_columnHeights.clear();
    m_columnHomes.clear();
    Q_EMIT columnLayoutChanged();
}

QList<uint> VirtualDesktopManager::columnHeights() const
{
    return m_columnHeights;
}

QList<uint> VirtualDesktopManager::columnHomes() const
{
    return m_columnHomes;
}

void VirtualDesktopManager::setColumnLayout(const QList<uint> &heights, const QList<uint> &homes)
{
    if (heights.isEmpty() && homes.isEmpty()) {
        if (m_columnHeights.isEmpty()) {
            return;
        }
        clearColumnLayout();
        updateLayout();
        if (!s_loadingDesktopSettings) {
            save();
        }
        return;
    }

    if (heights.size() != homes.size() || heights.isEmpty()) {
        return;
    }

    uint sum = 0;
    for (int i = 0; i < heights.size(); ++i) {
        if (heights.at(i) == 0 || homes.at(i) >= heights.at(i)) {
            return;
        }
        sum += heights.at(i);
        if (sum > maximum()) {
            return;
        }
    }

    m_columnHeights = heights;
    m_columnHomes = homes;
    Q_EMIT columnLayoutChanged();

    if (sum != count()) {
        setCount(sum);
    } else {
        updateLayout();
    }

    // New layout: land every column on its home spine cell, except the current desktop's
    ensureColumnRowsSize();
    restoreRememberedDesktops({});

    if (!s_loadingDesktopSettings) {
        save();
    }
}

// Packs the desktops in order into columns of m_rows, home on top, as the settings page does.
void VirtualDesktopManager::packColumnLayout()
{
    const uint rows = std::max(m_rows, 1u);
    m_columnHeights.clear();
    m_columnHomes.clear();
    for (uint remaining = count(); remaining > 0;) {
        const uint height = std::min(rows, remaining);
        m_columnHeights.append(height);
        m_columnHomes.append(0);
        remaining -= height;
    }
}

int VirtualDesktopManager::columnOfIndex(int index) const
{
    int end = 0;
    for (int column = 0; column < m_columnHeights.size(); ++column) {
        end += int(m_columnHeights.at(column));
        if (index < end) {
            return column;
        }
    }
    return -1;
}

int VirtualDesktopManager::columnStart(int column) const
{
    int start = 0;
    for (int x = 0; x < column; ++x) {
        start += int(m_columnHeights.at(x));
    }
    return start;
}

VirtualDesktop *VirtualDesktopManager::addColumn()
{
    return addToColumn(nullptr, false);
}

VirtualDesktop *VirtualDesktopManager::addDesktopAbove(VirtualDesktop *desktop)
{
    return desktop ? addToColumn(desktop, true) : nullptr;
}

VirtualDesktop *VirtualDesktopManager::addDesktopBelow(VirtualDesktop *desktop)
{
    return desktop ? addToColumn(desktop, false) : nullptr;
}

// Adds a desktop to the end of @p neighbour's column, or as a new column when @p neighbour is null.
VirtualDesktop *VirtualDesktopManager::addToColumn(VirtualDesktop *neighbour, bool atTop)
{
    if (count() >= maximum()) {
        return nullptr;
    }
    if (neighbour && !m_desktops.contains(neighbour)) {
        return nullptr;
    }

    if (!isColumnLayoutValid()) {
        m_columnRows.clear();
        packColumnLayout();
        updateLayout();
    }
    const QList<VirtualDesktop *> remembered = rememberedDesktops();

    uint position = count();
    if (neighbour) {
        const int column = columnOfIndex(m_desktops.indexOf(neighbour));
        position = columnStart(column) + (atTop ? 0 : m_columnHeights.at(column));
        m_columnHeights[column] += 1;
        if (atTop) {
            m_columnHomes[column] += 1;
        }
    } else {
        m_columnHeights.append(1);
        m_columnHomes.append(0);
    }

    VirtualDesktop *desktop = createVirtualDesktop(position);
    restoreRememberedDesktops(remembered);
    Q_EMIT columnLayoutChanged();
    save();
    return desktop;
}

QList<VirtualDesktop *> VirtualDesktopManager::rememberedDesktops() const
{
    QList<VirtualDesktop *> desktops;
    for (int column = 0; column < m_columnRows.size(); ++column) {
        if (VirtualDesktop *vd = m_grid.at(QPoint(column, int(m_columnRows.at(column))))) {
            desktops.append(vd);
        }
    }
    return desktops;
}

// Points each column at the desktop it remembered, wherever that desktop's row is now.
// Columns whose desktop is gone go back to their home row.
void VirtualDesktopManager::restoreRememberedDesktops(const QList<VirtualDesktop *> &desktops)
{
    QList<uint> rows;
    for (int column = 0; column < m_grid.width(); ++column) {
        rows.append(columnHomeGridRow(column));
    }
    QList<VirtualDesktop *> keep = desktops;
    if (!m_currentDesktops.empty()) {
        keep.append(currentDesktop());
    }
    for (VirtualDesktop *desktop : std::as_const(keep)) {
        const QPoint coords = m_grid.gridCoords(desktop);
        if (coords.x() >= 0 && coords.x() < rows.size()) {
            rows[coords.x()] = uint(coords.y());
        }
    }
    if (rows != m_columnRows) {
        m_columnRows = rows;
        Q_EMIT columnRowsChanged();
    }
}

void VirtualDesktopManager::updateLayout()
{
    if (!m_columnHeights.isEmpty() && !isColumnLayoutValid()) {
        clearColumnLayout();
    }

    int columns = 0;

    if (isColumnLayoutValid()) {
        uint maxHome = 0;
        uint maxBelow = 0;
        for (int i = 0; i < m_columnHeights.size(); ++i) {
            maxHome = std::max(maxHome, m_columnHomes.at(i));
            maxBelow = std::max(maxBelow, m_columnHeights.at(i) - 1 - m_columnHomes.at(i));
        }
        columns = m_columnHeights.size();
        const int gridRows = int(1 + maxHome + maxBelow);
        const int spineY = int(maxHome);

        QList<QList<VirtualDesktop *>> cells;
        cells.reserve(gridRows);
        for (int y = 0; y < gridRows; ++y) {
            cells.append(QList<VirtualDesktop *>(columns, nullptr));
        }

        int deskIndex = 0;
        for (int x = 0; x < columns; ++x) {
            const int top = spineY - int(m_columnHomes.at(x));
            for (uint local = 0; local < m_columnHeights.at(x); ++local) {
                cells[top + int(local)][x] = m_desktops.at(deskIndex++);
            }
        }
        m_grid.update(cells);
    } else {
        m_rows = std::min(m_rows, count());

        columns = count() / m_rows;
        if (count() % m_rows > 0) {
            columns++;
        }

        m_grid.update(QSize(columns, m_rows), m_desktops);
    }

    ensureColumnRowsSize();
    if (!m_currentDesktops.empty()) {
        syncColumnRowFromDesktop(currentDesktop());
    }

    Q_EMIT layoutChanged(columns, rows());
    Q_EMIT rowsChanged(rows());
}

QList<uint> VirtualDesktopManager::columnRows() const
{
    return m_columnRows;
}

void VirtualDesktopManager::setColumnRow(uint column, uint row)
{
    ensureColumnRowsSize();
    if (int(column) < 0 || int(column) >= m_columnRows.size()) {
        return;
    }
    if (!m_grid.at(QPoint(int(column), int(row)))) {
        return;
    }
    if (m_columnRows.at(int(column)) == row) {
        return;
    }
    m_columnRows[int(column)] = row;
    Q_EMIT columnRowsChanged();
    if (!s_loadingDesktopSettings) {
        save();
    }
}

void VirtualDesktopManager::ensureColumnRowsSize()
{
    const QList<uint> previous = m_columnRows;
    const int width = m_grid.width();
    if (m_columnRows.size() > width) {
        m_columnRows.resize(width);
    }
    while (m_columnRows.size() < width) {
        const int column = m_columnRows.size();
        m_columnRows.append(columnHomeGridRow(column));
    }
    for (int column = 0; column < m_columnRows.size(); ++column) {
        const int row = int(m_columnRows.at(column));
        if (m_grid.at(QPoint(column, row))) {
            continue;
        }
        m_columnRows[column] = columnHomeGridRow(column);
        if (!m_grid.at(QPoint(column, int(m_columnRows.at(column))))) {
            // Fall back to any desktop in the column
            if (VirtualDesktop *vd = desktopInColumn(column, int(m_columnRows.at(column)))) {
                const QPoint coords = m_grid.gridCoords(vd);
                if (coords.x() == column) {
                    m_columnRows[column] = uint(std::max(0, coords.y()));
                }
            }
        }
    }
    if (previous != m_columnRows) {
        Q_EMIT columnRowsChanged();
    }
}

void VirtualDesktopManager::syncColumnRowFromDesktop(VirtualDesktop *desktop)
{
    if (!desktop) {
        return;
    }
    const QPoint coords = m_grid.gridCoords(desktop);
    if (coords.x() < 0) {
        return;
    }
    ensureColumnRowsSize();
    if (coords.x() >= m_columnRows.size()) {
        return;
    }
    const uint row = uint(std::max(0, coords.y()));
    if (m_columnRows.at(coords.x()) == row) {
        return;
    }
    m_columnRows[coords.x()] = row;
    Q_EMIT columnRowsChanged();
    if (!s_loadingDesktopSettings) {
        save();
    }
}

VirtualDesktop *VirtualDesktopManager::desktopInColumn(int column, int preferredRow) const
{
    if (VirtualDesktop *vd = m_grid.at(QPoint(column, preferredRow))) {
        return vd;
    }
    for (int row = preferredRow - 1; row >= 0; --row) {
        if (VirtualDesktop *vd = m_grid.at(QPoint(column, row))) {
            return vd;
        }
    }
    for (int row = preferredRow + 1; row < m_grid.height(); ++row) {
        if (VirtualDesktop *vd = m_grid.at(QPoint(column, row))) {
            return vd;
        }
    }
    return nullptr;
}

void VirtualDesktopManager::load()
{
    s_loadingDesktopSettings = true;
    if (!m_config) {
        return;
    }

    KConfigGroup group(m_config, QStringLiteral("Desktops"));
    const int n = group.readEntry("Number", 1);
    setCount(n);

    for (int i = 1; i <= n; i++) {
        QString s = group.readEntry(QStringLiteral("Name_%1").arg(i), i18n("Desktop %1", i));
        m_desktops[i - 1]->setName(s);

        const QString sId = group.readEntry(QStringLiteral("Id_%1").arg(i), QString());

        if (m_desktops[i - 1]->id().isEmpty()) {
            m_desktops[i - 1]->setId(sId.isEmpty() ? generateDesktopId() : sId);
        } else {
            Q_ASSERT(sId.isEmpty() || m_desktops[i - 1]->id() == sId);
        }

        // TODO: update desktop focus chain, why?
        //         m_desktopFocusChain.value()[i-1] = i;
    }

    int rows = group.readEntry<int>("Rows", 2);
    m_rows = std::clamp(rows, 1, n);

    m_columnRows.clear();
    const QStringList columnRows = group.readEntry(QStringLiteral("ColumnRows"), QStringList());
    for (const QString &entry : columnRows) {
        bool ok = false;
        const uint row = entry.toUInt(&ok);
        m_columnRows.append(ok ? row : 0);
    }

    m_columnHeights.clear();
    m_columnHomes.clear();
    const QStringList heightEntries = group.readEntry(QStringLiteral("ColumnHeights"), QStringList());
    const QStringList homeEntries = group.readEntry(QStringLiteral("ColumnHomes"), QStringList());
    if (!heightEntries.isEmpty() && heightEntries.size() == homeEntries.size()) {
        for (int i = 0; i < heightEntries.size(); ++i) {
            bool heightOk = false;
            bool homeOk = false;
            const uint height = heightEntries.at(i).toUInt(&heightOk);
            const uint home = homeEntries.at(i).toUInt(&homeOk);
            if (!heightOk || !homeOk || height == 0 || home >= height) {
                m_columnHeights.clear();
                m_columnHomes.clear();
                break;
            }
            m_columnHeights.append(height);
            m_columnHomes.append(home);
        }
    }

    // No saved column layout, or one that no longer fits the desktops: pack them into
    // columns. The desktop order and the Rows entry stay as stock KWin left them.
    if (!isColumnLayoutValid()) {
        m_columnRows.clear();
        packColumnLayout();
    }

    updateLayout();

    s_loadingDesktopSettings = false;
}

void VirtualDesktopManager::save()
{
    if (s_loadingDesktopSettings) {
        return;
    }
    if (!m_config) {
        return;
    }
    KConfigGroup group(m_config, QStringLiteral("Desktops"));

    for (int i = count() + 1; group.hasKey(QStringLiteral("Id_%1").arg(i)); i++) {
        group.deleteEntry(QStringLiteral("Id_%1").arg(i));
        group.deleteEntry(QStringLiteral("Name_%1").arg(i));
    }

    group.writeEntry("Number", count());
    for (VirtualDesktop *desktop : std::as_const(m_desktops)) {
        const uint position = desktop->x11DesktopNumber();

        QString s = desktop->name();
        const QString defaultvalue = defaultName(position);
        if (s.isEmpty()) {
            s = defaultvalue;
        }

        if (s != defaultvalue) {
            group.writeEntry(QStringLiteral("Name_%1").arg(position), s);
        } else {
            QString currentvalue = group.readEntry(QStringLiteral("Name_%1").arg(position), QString());
            if (currentvalue != defaultvalue) {
                group.deleteEntry(QStringLiteral("Name_%1").arg(position));
            }
        }
        group.writeEntry(QStringLiteral("Id_%1").arg(position), desktop->id());
    }

    group.writeEntry("Rows", m_rows);

    QStringList columnRows;
    columnRows.reserve(m_columnRows.size());
    for (uint row : std::as_const(m_columnRows)) {
        columnRows.append(QString::number(row));
    }
    group.writeEntry(QStringLiteral("ColumnRows"), columnRows);

    QStringList columnHeights;
    QStringList columnHomes;
    columnHeights.reserve(m_columnHeights.size());
    columnHomes.reserve(m_columnHomes.size());
    for (uint height : std::as_const(m_columnHeights)) {
        columnHeights.append(QString::number(height));
    }
    for (uint home : std::as_const(m_columnHomes)) {
        columnHomes.append(QString::number(home));
    }
    if (columnHeights.isEmpty()) {
        group.deleteEntry(QStringLiteral("ColumnHeights"));
        group.deleteEntry(QStringLiteral("ColumnHomes"));
    } else {
        group.writeEntry(QStringLiteral("ColumnHeights"), columnHeights);
        group.writeEntry(QStringLiteral("ColumnHomes"), columnHomes);
    }

    // Save to disk
    group.sync();
}

QString VirtualDesktopManager::defaultName(int desktop) const
{
    return i18n("Desktop %1", desktop);
}

void VirtualDesktopManager::initShortcuts()
{
    initSwitchToShortcuts();

    addAction(QStringLiteral("Switch to Next Desktop"), i18n("Switch to Next Desktop"), QKeySequence(), &VirtualDesktopManager::slotNext);
    addAction(QStringLiteral("Switch to Previous Desktop"), i18n("Switch to Previous Desktop"), QKeySequence(), &VirtualDesktopManager::slotPrevious);

    // shortcuts
    addAction(QStringLiteral("Switch One Desktop to the Right"), i18n("Switch One Desktop to the Right"), QKeySequence(Qt::CTRL | Qt::META | Qt::Key_Right), &VirtualDesktopManager::slotRight);
    addAction(QStringLiteral("Switch One Desktop to the Left"), i18n("Switch One Desktop to the Left"), QKeySequence(Qt::CTRL | Qt::META | Qt::Key_Left), &VirtualDesktopManager::slotLeft);
    addAction(QStringLiteral("Switch One Desktop Up"), i18n("Switch One Desktop Up"), QKeySequence(Qt::CTRL | Qt::META | Qt::Key_Up), &VirtualDesktopManager::slotUp);
    addAction(QStringLiteral("Switch One Desktop Down"), i18n("Switch One Desktop Down"), QKeySequence(Qt::CTRL | Qt::META | Qt::Key_Down), &VirtualDesktopManager::slotDown);

    // Gestures
    // These connections decide which desktop to end on after gesture ends
    connect(m_swipeGestureReleasedX.get(), &QAction::triggered, this, &VirtualDesktopManager::gestureReleasedX);
    connect(m_swipeGestureReleasedY.get(), &QAction::triggered, this, &VirtualDesktopManager::gestureReleasedY);
    const auto emitCurrentChanging = [this]() {
        if (m_perOutputVirtualDesktops) {
            LogicalOutput *output = workspace()->activeOutput();
            Q_EMIT currentChanging(currentDesktop(output), m_currentDesktopOffset, output);
        } else {
            const auto outputs = workspace()->outputs();
            for (LogicalOutput *output : outputs) {
                Q_EMIT currentChanging(currentDesktop(output), m_currentDesktopOffset, output);
            }
        }
    };

    const auto left = [this, emitCurrentChanging](qreal cb) {
        if (grid().width() > 1) {
            m_currentDesktopOffset.setX(cb);
            emitCurrentChanging();
        }
    };
    const auto right = [this, emitCurrentChanging](qreal cb) {
        if (grid().width() > 1) {
            m_currentDesktopOffset.setX(-cb);
            emitCurrentChanging();
        }
    };
    input()->registerTouchpadSwipeShortcut(SwipeDirection::Left, 3, m_swipeGestureReleasedX.get(), left);
    input()->registerTouchpadSwipeShortcut(SwipeDirection::Right, 3, m_swipeGestureReleasedX.get(), right);
    input()->registerTouchpadSwipeShortcut(SwipeDirection::Left, 4, m_swipeGestureReleasedX.get(), left);
    input()->registerTouchpadSwipeShortcut(SwipeDirection::Right, 4, m_swipeGestureReleasedX.get(), right);
    input()->registerTouchpadSwipeShortcut(SwipeDirection::Down, 3, m_swipeGestureReleasedY.get(), [this, emitCurrentChanging](qreal cb) {
        if (grid().height() > 1) {
            m_currentDesktopOffset.setY(-cb);
            emitCurrentChanging();
        }
    });
    input()->registerTouchpadSwipeShortcut(SwipeDirection::Up, 3, m_swipeGestureReleasedY.get(), [this, emitCurrentChanging](qreal cb) {
        if (grid().height() > 1) {
            m_currentDesktopOffset.setY(cb);
            emitCurrentChanging();
        }
    });
    input()->registerTouchscreenSwipeShortcut(SwipeDirection::Left, 3, m_swipeGestureReleasedX.get(), left);
    input()->registerTouchscreenSwipeShortcut(SwipeDirection::Right, 3, m_swipeGestureReleasedX.get(), right);

    // axis events
    input()->registerAxisShortcut(Qt::MetaModifier | Qt::AltModifier, PointerAxisDown,
                                  findChild<QAction *>(QStringLiteral("Switch to Next Desktop")));
    input()->registerAxisShortcut(Qt::MetaModifier | Qt::AltModifier, PointerAxisUp,
                                  findChild<QAction *>(QStringLiteral("Switch to Previous Desktop")));
}

void VirtualDesktopManager::gestureReleasedY()
{
    auto current = currentDesktop();
    // Note that if desktop wrapping is disabled and there's no desktop above or below,
    // above() and below() will return the current desktop.
    VirtualDesktop *target = current;
    if (m_currentDesktopOffset.y() <= -GESTURE_SWITCH_THRESHOLD) {
        target = above(current, isNavigationWrappingAround());
    } else if (m_currentDesktopOffset.y() >= GESTURE_SWITCH_THRESHOLD) {
        target = below(current, isNavigationWrappingAround());
    }

    // If the current desktop has not changed, consider that the gesture has been canceled.
    if (current != target) {
        setCurrent(target);
    } else {
        Q_EMIT currentChangingCancelled();
    }
    m_currentDesktopOffset = QPointF(0, 0);
}

void VirtualDesktopManager::gestureReleasedX()
{
    // Note that if desktop wrapping is disabled and there's no desktop to left or right,
    // toLeft() and toRight() will return the current desktop.
    VirtualDesktop *current = currentDesktop();
    VirtualDesktop *target = current;
    if (m_currentDesktopOffset.x() <= -GESTURE_SWITCH_THRESHOLD) {
        target = toLeft(current, isNavigationWrappingAround());
    } else if (m_currentDesktopOffset.x() >= GESTURE_SWITCH_THRESHOLD) {
        target = toRight(current, isNavigationWrappingAround());
    }

    // If the current desktop has not changed, consider that the gesture has been canceled.
    if (current != target) {
        setCurrent(target);
    } else {
        Q_EMIT currentChangingCancelled();
    }
    m_currentDesktopOffset = QPointF(0, 0);
}

void VirtualDesktopManager::initSwitchToShortcuts()
{
    const QString toDesktop = QStringLiteral("Switch to Desktop %1");
    const KLocalizedString toDesktopLabel = ki18n("Switch to Desktop %1");
    // TODO Plasma 7: Remove Ctrl keybindings
    addAction(toDesktop, toDesktopLabel, 1, QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_F1), QKeySequence(Qt::CTRL | Qt::Key_F1)}, &VirtualDesktopManager::slotSwitchTo);
    addAction(toDesktop, toDesktopLabel, 2, QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_F2), QKeySequence(Qt::CTRL | Qt::Key_F2)}, &VirtualDesktopManager::slotSwitchTo);
    addAction(toDesktop, toDesktopLabel, 3, QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_F3), QKeySequence(Qt::CTRL | Qt::Key_F3)}, &VirtualDesktopManager::slotSwitchTo);
    addAction(toDesktop, toDesktopLabel, 4, QList<QKeySequence>{QKeySequence(Qt::META | Qt::Key_F4), QKeySequence(Qt::CTRL | Qt::Key_F4)}, &VirtualDesktopManager::slotSwitchTo);

    for (uint i = 5; i <= maximum(); ++i) {
        addAction(toDesktop, toDesktopLabel, i, QKeySequence(), &VirtualDesktopManager::slotSwitchTo);
    }
}

void VirtualDesktopManager::updateLegacyPlasmaVirtualDesktops(VirtualDesktop *activeDesktop)
{
    const QList<PlasmaVirtualDesktopInterface *> deskIfaces = m_virtualDesktopManagement->desktops();
    for (auto *deskInt : deskIfaces) {
        if (deskInt->id() == activeDesktop->id()) {
            deskInt->setActive(true);
        } else {
            deskInt->setActive(false);
        }
    }
}

QAction *VirtualDesktopManager::addAction(const QString &name, const KLocalizedString &label, uint value, const QList<QKeySequence> &key, void (VirtualDesktopManager::*slot)())
{
    QAction *a = new QAction(this);
    a->setProperty("componentName", QStringLiteral("kwin"));
    a->setObjectName(name.arg(value));
    a->setText(label.subs(value).toString());
    a->setData(value);
    KGlobalAccel::setGlobalShortcut(a, key);
    connect(a, &QAction::triggered, this, slot);
    return a;
}

QAction *VirtualDesktopManager::addAction(const QString &name, const KLocalizedString &label, uint value, const QKeySequence &key, void (VirtualDesktopManager::*slot)())
{
    QAction *a = new QAction(this);
    a->setProperty("componentName", QStringLiteral("kwin"));
    a->setObjectName(name.arg(value));
    a->setText(label.subs(value).toString());
    a->setData(value);
    KGlobalAccel::setGlobalShortcut(a, key);
    connect(a, &QAction::triggered, this, slot);
    return a;
}

QAction *VirtualDesktopManager::addAction(const QString &name, const QString &label, const QKeySequence &key, void (VirtualDesktopManager::*slot)())
{
    QAction *a = new QAction(this);
    a->setProperty("componentName", QStringLiteral("kwin"));
    a->setObjectName(name);
    a->setText(label);
    KGlobalAccel::setGlobalShortcut(a, key);
    connect(a, &QAction::triggered, this, slot);
    return a;
}

VirtualDesktop *VirtualDesktopManager::initCurrentDesktopForOutput(LogicalOutput *output)
{
    VirtualDesktop *current = m_currentDesktops.value(output, nullptr);
    if (current) {
        return current;
    }
    return m_currentDesktops[output] = initialDesktopForNewOutput(output);
}

VirtualDesktop *VirtualDesktopManager::initialDesktopForNewOutput(LogicalOutput *output) const
{
    if (!m_perOutputVirtualDesktops && !m_currentDesktops.empty()) {
        return *m_currentDesktops.begin();
    }
#if KWIN_BUILD_ACTIVITIES
    if (workspace()->activities()) {
        if (const auto desktopId = workspace()->activities()->findLastDesktopForOutput(output)) {
            if (VirtualDesktop *desktop = desktopForId(desktopId.value())) {
                return desktop;
            }
        }
    }
#endif
    return m_desktops.first();
}

void VirtualDesktopManager::slotSwitchTo()
{
    QAction *act = qobject_cast<QAction *>(sender());
    if (!act) {
        return;
    }
    bool ok = false;
    const uint i = act->data().toUInt(&ok);
    if (!ok) {
        return;
    }
    setCurrent(i);
}

void VirtualDesktopManager::setNavigationWrappingAround(bool enabled)
{
    if (enabled == m_navigationWrapsAround) {
        return;
    }
    m_navigationWrapsAround = enabled;
    Q_EMIT navigationWrappingAroundChanged();
}

void VirtualDesktopManager::setPerOutputVirtualDesktops(bool enabled)
{
    if (enabled == m_perOutputVirtualDesktops) {
        return;
    }
    m_perOutputVirtualDesktops = enabled;
    if (!enabled) {
        VirtualDesktop *newDesktop = currentDesktop(workspace()->activeOutput());
        const auto outputs = workspace()->outputs();
        for (const auto output : outputs) {
            setCurrent(newDesktop, output);
        }
    }
    Q_EMIT perOutputVirtualDesktopsChanged();
}

void VirtualDesktopManager::slotDown()
{
    moveTo(Direction::Down, isNavigationWrappingAround());
}

void VirtualDesktopManager::slotLeft()
{
    moveTo(Direction::Left, isNavigationWrappingAround());
}

void VirtualDesktopManager::slotPrevious()
{
    moveTo(Direction::Previous, isNavigationWrappingAround());
}

void VirtualDesktopManager::slotNext()
{
    moveTo(Direction::Next, isNavigationWrappingAround());
}

void VirtualDesktopManager::slotRight()
{
    moveTo(Direction::Right, isNavigationWrappingAround());
}

void VirtualDesktopManager::slotUp()
{
    moveTo(Direction::Up, isNavigationWrappingAround());
}

} // KWin

#include "moc_virtualdesktops.cpp"
