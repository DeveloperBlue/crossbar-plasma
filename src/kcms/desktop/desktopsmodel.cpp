/*
    SPDX-FileCopyrightText: 2018 Eike Hein <hein@kde.org>
    SPDX-FileCopyrightText: 2018 Marco Martin <mart@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/

#include "desktopsmodel.h"

#include <algorithm>
#include <cmath>

#include <KLocalizedString>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QMetaEnum>
#include <QRegularExpression>
#include <QUuid>

namespace KWin
{

static const QString s_serviceName(QStringLiteral("org.kde.KWin"));
static const QString s_virtualDesktopsInterface(QStringLiteral("org.kde.KWin.VirtualDesktopManager"));
static const QString s_virtDesktopsPath(QStringLiteral("/VirtualDesktopManager"));
static const QString s_fdoPropertiesInterface(QStringLiteral("org.freedesktop.DBus.Properties"));

// Column lists arrive from D-Bus as a QDBusArgument (or wrapped in a QDBusVariant), not a QVariantList.
static QList<int> intListFromDBus(const QVariant &variant)
{
    QList<int> out;
    QVariant value = variant;
    if (value.userType() == qMetaTypeId<QDBusVariant>()) {
        value = value.value<QDBusVariant>().variant();
    }
    if (value.userType() == qMetaTypeId<QDBusArgument>()) {
        const QDBusArgument argument = value.value<QDBusArgument>();
        argument.beginArray();
        while (!argument.atEnd()) {
            uint entry = 0;
            argument >> entry;
            out.append(int(entry));
        }
        argument.endArray();
        return out;
    }
    if (value.canConvert<QList<uint>>()) {
        const QList<uint> values = value.value<QList<uint>>();
        out.reserve(values.size());
        for (uint entry : values) {
            out.append(int(entry));
        }
        return out;
    }
    if (value.canConvert<QVariantList>()) {
        const QVariantList values = value.toList();
        out.reserve(values.size());
        for (const QVariant &entry : values) {
            out.append(entry.toUInt());
        }
    }
    return out;
}

DesktopsModel::DesktopsModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_userModified(false)
    , m_serverModified(false)
    , m_serverSideRows(-1)
    , m_rows(-1)
{
    qDBusRegisterMetaType<KWin::DBusDesktopDataStruct>();
    qDBusRegisterMetaType<KWin::DBusDesktopDataVector>();

    m_serviceWatcher = new QDBusServiceWatcher(s_serviceName,
                                               QDBusConnection::sessionBus(), QDBusServiceWatcher::WatchForOwnerChange);

    QObject::connect(m_serviceWatcher, &QDBusServiceWatcher::serviceRegistered,
                     this, [this]() {
                         reset();
                     });

    QObject::connect(m_serviceWatcher, &QDBusServiceWatcher::serviceUnregistered,
                     this, [this]() {
                         QDBusConnection::sessionBus().disconnect(
                             s_serviceName,
                             s_virtDesktopsPath,
                             s_virtualDesktopsInterface,
                             QStringLiteral("desktopCreated"),
                             this,
                             SLOT(desktopCreated(QString, KWin::DBusDesktopDataStruct)));

                         QDBusConnection::sessionBus().disconnect(
                             s_serviceName,
                             s_virtDesktopsPath,
                             s_virtualDesktopsInterface,
                             QStringLiteral("desktopRemoved"),
                             this,
                             SLOT(desktopRemoved(QString)));

                         QDBusConnection::sessionBus().disconnect(
                             s_serviceName,
                             s_virtDesktopsPath,
                             s_virtualDesktopsInterface,
                             QStringLiteral("desktopDataChanged"),
                             this,
                             SLOT(desktopDataChanged(QString, KWin::DBusDesktopDataStruct)));

                         QDBusConnection::sessionBus().disconnect(
                             s_serviceName,
                             s_virtDesktopsPath,
                             s_virtualDesktopsInterface,
                             QStringLiteral("rowsChanged"),
                             this,
                             SLOT(desktopRowsChanged(uint)));

                         QDBusConnection::sessionBus().disconnect(
                             s_serviceName,
                             s_virtDesktopsPath,
                             s_virtualDesktopsInterface,
                             QStringLiteral("columnLayoutChanged"),
                             this,
                             SLOT(desktopColumnLayoutChanged()));
                     });

    // Derived views for the layout builder: cell ids and id → name.
    connect(this, &DesktopsModel::columnLayoutChanged, this, &DesktopsModel::updateColumnDesktopIds);
    connect(this, &DesktopsModel::desktopCountChanged, this, &DesktopsModel::updateColumnDesktopIds);
    connect(this, &QAbstractItemModel::modelReset, this, &DesktopsModel::updateColumnDesktopIds);
    connect(this, &QAbstractItemModel::dataChanged, this, &DesktopsModel::updateColumnDesktopIds);
    connect(this, &QAbstractItemModel::modelReset, this, &DesktopsModel::desktopNamesChanged);
    connect(this, &QAbstractItemModel::rowsInserted, this, &DesktopsModel::desktopNamesChanged);
    connect(this, &QAbstractItemModel::rowsRemoved, this, &DesktopsModel::desktopNamesChanged);
    connect(this, &QAbstractItemModel::dataChanged, this, &DesktopsModel::desktopNamesChanged);

    reset();
}

DesktopsModel::~DesktopsModel()
{
}

QHash<int, QByteArray> DesktopsModel::roleNames() const
{
    QHash<int, QByteArray> roles = QAbstractItemModel::roleNames();

    QMetaEnum e = metaObject()->enumerator(metaObject()->indexOfEnumerator("AdditionalRoles"));

    for (int i = 0; i < e.keyCount(); ++i) {
        roles.insert(e.value(i), e.key(i));
    }

    return roles;
}

QVariant DesktopsModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() > (m_desktops.count() - 1)) {
        return QVariant();
    }

    if (role == Qt::DisplayRole) {
        return m_names.value(m_desktops.at(index.row()));
    } else if (role == Id) {
        return m_desktops.at(index.row());
    } else if (role == DesktopRow) {
        if (hasColumnLayout()) {
            // Flat list while editing an irregular layout
            return 1;
        }
        const int rows = std::max(m_rows, 1);
        const int perRow = std::ceil((qreal)m_desktops.count() / (qreal)rows);

        return (index.row() / perRow) + 1;

    } else if (role == IsDefault) {
        // According to defaults(), first desktop is default
        return index.row() == 0;
    }

    return QVariant();
}

int DesktopsModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }

    return m_desktops.count();
}

bool DesktopsModel::ready() const
{
    return !m_desktops.isEmpty();
}

QString DesktopsModel::error() const
{
    return m_error;
}

bool DesktopsModel::userModified() const
{
    return m_userModified;
}

bool DesktopsModel::serverModified() const
{
    return m_serverModified;
}

int DesktopsModel::rows() const
{
    return m_rows;
}

void DesktopsModel::setRows(int rows)
{
    if (!ready()) {
        return;
    }

    const bool clearingLayout = !m_columnHeights.isEmpty();
    if (!clearingLayout && m_rows == rows) {
        return;
    }

    if (clearingLayout) {
        m_columnHeights.clear();
        m_columnHomes.clear();
        Q_EMIT columnLayoutChanged();
    }

    m_rows = rows;

    Q_EMIT rowsChanged();
    Q_EMIT dataChanged(index(0, 0), index(m_desktops.count() - 1, 0), QList<int>{DesktopRow});

    updateModifiedState();
}

int DesktopsModel::desktopCount() const
{
    return rowCount();
}

bool DesktopsModel::supportsColumnLayout() const
{
    return m_supportsColumnLayout;
}

bool DesktopsModel::hasColumnLayout() const
{
    return !m_columnHeights.isEmpty() && m_columnHeights.size() == m_columnHomes.size();
}

QVariantList DesktopsModel::columnHeightsVariant() const
{
    QVariantList list;
    list.reserve(m_columnHeights.size());
    for (int height : m_columnHeights) {
        list.append(height);
    }
    return list;
}

QVariantList DesktopsModel::columnHomesVariant() const
{
    QVariantList list;
    list.reserve(m_columnHomes.size());
    for (int home : m_columnHomes) {
        list.append(home);
    }
    return list;
}

int DesktopsModel::desktopIndexAt(int column, int localRow) const
{
    if (column < 0 || column >= m_columnHeights.size() || localRow < 0) {
        return -1;
    }
    int index = 0;
    for (int c = 0; c < column; ++c) {
        index += m_columnHeights.at(c);
    }
    if (localRow >= m_columnHeights.at(column)) {
        return -1;
    }
    return index + localRow;
}

void DesktopsModel::insertDesktopAt(int listIndex)
{
    listIndex = std::clamp(listIndex, 0, int(m_desktops.count()));
    beginInsertRows(QModelIndex(), listIndex, listIndex);
    const QString dummyId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_desktops.insert(listIndex, dummyId);
    m_names[dummyId] = createDesktopName();
    endInsertRows();
    Q_EMIT desktopCountChanged();
}

void DesktopsModel::removeDesktopAt(int listIndex)
{
    if (listIndex < 0 || listIndex >= m_desktops.count() || m_desktops.count() <= 1) {
        return;
    }
    beginRemoveRows(QModelIndex(), listIndex, listIndex);
    const QString id = m_desktops.takeAt(listIndex);
    m_names.remove(id);
    endRemoveRows();
    Q_EMIT desktopCountChanged();
}

void DesktopsModel::ensureColumnLayoutProjection()
{
    if (!ready() || hasColumnLayout()) {
        return;
    }

    // Keep desktop order as-is. Pack into columns of height == rows so the
    // builder can edit without a mode switch or list reorder.
    m_columnHeights.clear();
    m_columnHomes.clear();

    if (m_desktops.isEmpty()) {
        m_columnHeights.append(1);
        m_columnHomes.append(0);
        insertDesktopAt(0);
    } else {
        const int rows = std::max(m_rows, 1);
        const int columns = std::max(1, int(std::ceil(qreal(m_desktops.count()) / qreal(rows))));
        int remaining = m_desktops.count();
        for (int column = 0; column < columns; ++column) {
            const int height = std::min(rows, remaining);
            m_columnHeights.append(height);
            m_columnHomes.append(0);
            remaining -= height;
        }
    }

    Q_EMIT columnLayoutChanged();
    Q_EMIT dataChanged(index(0, 0), index(m_desktops.count() - 1, 0), QList<int>{DesktopRow});
}

bool DesktopsModel::isRectangularProjection() const
{
    if (!hasColumnLayout() || m_desktops.isEmpty()) {
        return false;
    }
    const int rows = std::max(m_rows, 1);
    const int columns = std::max(1, int(std::ceil(qreal(m_desktops.count()) / qreal(rows))));
    if (m_columnHeights.size() != columns || m_columnHomes.size() != columns) {
        return false;
    }
    int remaining = m_desktops.count();
    for (int column = 0; column < columns; ++column) {
        const int height = std::min(rows, remaining);
        if (m_columnHeights.at(column) != height || m_columnHomes.at(column) != 0) {
            return false;
        }
        remaining -= height;
    }
    return remaining == 0;
}

void DesktopsModel::addColumn()
{
    if (!ready()) {
        return;
    }
    if (!hasColumnLayout()) {
        ensureColumnLayoutProjection();
    }
    m_columnHeights.append(1);
    m_columnHomes.append(0);
    insertDesktopAt(m_desktops.count());
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::removeColumn(int column)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size() || m_columnHeights.size() <= 1) {
        return;
    }
    const int height = m_columnHeights.at(column);
    const int start = desktopIndexAt(column, 0);
    for (int i = 0; i < height; ++i) {
        removeDesktopAt(start);
    }
    m_columnHeights.removeAt(column);
    m_columnHomes.removeAt(column);
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::addAbove(int column)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size()) {
        return;
    }
    const int insertAt = desktopIndexAt(column, 0);
    insertDesktopAt(insertAt);
    m_columnHeights[column] += 1;
    m_columnHomes[column] += 1;
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::addBelow(int column)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size()) {
        return;
    }
    const int insertAt = desktopIndexAt(column, 0) + m_columnHeights.at(column);
    insertDesktopAt(insertAt);
    m_columnHeights[column] += 1;
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::removeAbove(int column)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size()) {
        return;
    }
    if (m_columnHeights.at(column) <= 1 || m_columnHomes.at(column) <= 0) {
        return;
    }
    removeDesktopAt(desktopIndexAt(column, 0));
    m_columnHeights[column] -= 1;
    m_columnHomes[column] -= 1;
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::removeBelow(int column)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size()) {
        return;
    }
    const int height = m_columnHeights.at(column);
    const int home = m_columnHomes.at(column);
    if (height <= 1 || home >= height - 1) {
        return;
    }
    removeDesktopAt(desktopIndexAt(column, height - 1));
    m_columnHeights[column] -= 1;
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::setHome(int column, int localIndex)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size()) {
        return;
    }
    if (localIndex < 0 || localIndex >= m_columnHeights.at(column)) {
        return;
    }
    if (m_columnHomes.at(column) == localIndex) {
        return;
    }
    m_columnHomes[column] = localIndex;
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

void DesktopsModel::removeCell(int column, int localIndex)
{
    if (!hasColumnLayout() || column < 0 || column >= m_columnHeights.size()) {
        return;
    }
    if (localIndex < 0 || localIndex >= m_columnHeights.at(column)) {
        return;
    }
    if (m_desktops.count() <= 1) {
        return;
    }

    if (m_columnHeights.at(column) == 1) {
        if (m_columnHeights.size() <= 1) {
            return;
        }
        removeColumn(column);
        return;
    }

    removeDesktopAt(desktopIndexAt(column, localIndex));
    m_columnHeights[column] -= 1;
    if (localIndex < m_columnHomes.at(column)) {
        m_columnHomes[column] -= 1;
    }
    if (m_columnHomes.at(column) >= m_columnHeights.at(column)) {
        m_columnHomes[column] = m_columnHeights.at(column) - 1;
    }
    Q_EMIT columnLayoutChanged();
    updateModifiedState();
}

QVariantList DesktopsModel::columnDesktopIds() const
{
    return m_columnDesktopIds;
}

void DesktopsModel::updateColumnDesktopIds()
{
    QVariantList columns;
    columns.reserve(m_columnHeights.size());
    for (int column = 0; column < m_columnHeights.size(); ++column) {
        QStringList ids;
        for (int localIndex = 0; localIndex < m_columnHeights.at(column); ++localIndex) {
            ids.append(desktopIdAt(column, localIndex));
        }
        columns.append(ids);
    }
    // Only notify on real changes: the builder recreates panels when this changes.
    if (columns != m_columnDesktopIds) {
        m_columnDesktopIds = columns;
        Q_EMIT columnDesktopIdsChanged();
    }
}

QVariantMap DesktopsModel::desktopNames() const
{
    QVariantMap names;
    for (auto it = m_names.cbegin(); it != m_names.cend(); ++it) {
        names.insert(it.key(), it.value());
    }
    return names;
}

QString DesktopsModel::desktopIdAt(int column, int localIndex) const
{
    const int deskIndex = desktopIndexAt(column, localIndex);
    if (deskIndex < 0 || deskIndex >= m_desktops.count()) {
        return {};
    }
    return m_desktops.at(deskIndex);
}

QString DesktopsModel::createDesktopName() const
{
    const QStringList nameValues = m_names.values();
    for (int index = 1;; ++index) {
        const QString desktopName = i18ncp("A numbered name for virtual desktops", "Desktop %1", "Desktop %1", index);
        if (!nameValues.contains(desktopName)) {
            return desktopName;
        }
    }
}

void DesktopsModel::createDesktop()
{
    if (!ready()) {
        return;
    }

    beginInsertRows(QModelIndex(), m_desktops.count(), m_desktops.count());

    const QString &dummyId = QUuid::createUuid().toString(QUuid::WithoutBraces);

    m_desktops.append(dummyId);
    m_names[dummyId] = createDesktopName();

    endInsertRows();
    Q_EMIT desktopCountChanged();

    updateModifiedState();
}

void DesktopsModel::removeDesktop(const QString &id)
{
    if (!ready() || !m_desktops.contains(id)) {
        return;
    }

    const int desktopIndex = m_desktops.indexOf(id);

    beginRemoveRows(QModelIndex(), desktopIndex, desktopIndex);

    m_desktops.removeAt(desktopIndex);
    m_names.remove(id);

    endRemoveRows();
    Q_EMIT desktopCountChanged();

    updateModifiedState();
}

void DesktopsModel::setDesktopName(const QString &id, const QString &name)
{
    if (!ready() || !m_desktops.contains(id)) {
        return;
    }

    m_names[id] = name;

    const QModelIndex &idx = index(m_desktops.indexOf(id), 0);

    Q_EMIT dataChanged(idx, idx, QList<int>{Qt::DisplayRole});

    updateModifiedState();
}

void DesktopsModel::syncWithServer()
{
    auto callFinished = [this](QDBusPendingCallWatcher *call) {
        QDBusPendingReply<void> reply = *call;

        if (reply.isError()) {
            handleCallError();
        }

        --m_pendingCalls;

        call->deleteLater();
    };

    // KWin renumbers the desktops after an added or removed one, and those changes reach
    // us before desktopCreated/desktopRemoved does; syncing on them would add or remove
    // the same desktop again. KWin replies after the signal, so no signal by the reply
    // means KWin refused (for example at its maximum).
    if (m_desktopCallAwaitingSignal) {
        return;
    }
    auto desktopCallFinished = [this, callFinished](QDBusPendingCallWatcher *call) {
        if (m_desktopCallAwaitingSignal == call) {
            m_desktopCallAwaitingSignal = nullptr;
            if (!call->isError()) {
                handleCallError();
            }
        }
        callFinished(call);
    };

    // Create before removing, so KWin never has to drop its last desktop; but once the
    // counts match, remove first, so KWin never goes over its maximum.
    const int dummyIndex = firstDummyIndex();
    if (dummyIndex >= 0 && (m_desktops.count() > m_serverSideDesktops.count() || m_serverSideDesktops.count() == 1)) {
        auto call = QDBusMessage::createMethodCall(
            s_serviceName,
            s_virtDesktopsPath,
            s_virtualDesktopsInterface,
            QStringLiteral("createDesktop"));

        // Insert it before the next desktop KWin already has, as on this page.
        int newIndex = m_serverSideDesktops.count();
        for (int i = dummyIndex + 1; i < m_desktops.count(); ++i) {
            const int serverIndex = m_serverSideDesktops.indexOf(m_desktops.at(i));
            if (serverIndex >= 0) {
                newIndex = serverIndex;
                break;
            }
        }

        call.setArguments({(uint)newIndex, m_names.value(m_desktops.at(dummyIndex))});

        ++m_pendingCalls;
        QDBusPendingCall pending = QDBusConnection::sessionBus().asyncCall(call);

        const auto *watcher = new QDBusPendingCallWatcher(pending, this);
        m_desktopCallAwaitingSignal = watcher;
        QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, desktopCallFinished);

        return; // The change-handling slot will call syncWithServer() again,
                // until everything is in sync.
    }

    if (std::any_of(m_serverSideDesktops.cbegin(), m_serverSideDesktops.cend(), [this](const QString &id) {
            return !m_desktops.contains(id);
        })) {
        QStringListIterator i(m_serverSideDesktops);

        i.toBack();

        while (i.hasPrevious()) {
            const QString &previous = i.previous();

            if (!m_desktops.contains(previous)) {
                auto call = QDBusMessage::createMethodCall(
                    s_serviceName,
                    s_virtDesktopsPath,
                    s_virtualDesktopsInterface,
                    QStringLiteral("removeDesktop"));

                call.setArguments({previous});

                ++m_pendingCalls;
                QDBusPendingCall pending = QDBusConnection::sessionBus().asyncCall(call);

                const QDBusPendingCallWatcher *watcher = new QDBusPendingCallWatcher(pending, this);
                m_desktopCallAwaitingSignal = watcher;
                QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, desktopCallFinished);

                return; // The change-handling slot will call syncWithServer() again,
                        // until everything is in sync.
            }
        }
    }

    // Sync names.
    if (m_names != m_serverSideNames) {
        QHashIterator<QString, QString> i(m_names);

        while (i.hasNext()) {
            i.next();

            if (i.value() != m_serverSideNames.value(i.key())) {
                auto call = QDBusMessage::createMethodCall(
                    s_serviceName,
                    s_virtDesktopsPath,
                    s_virtualDesktopsInterface,
                    QStringLiteral("setDesktopName"));

                call.setArguments({i.key(), i.value()});

                ++m_pendingCalls;
                QDBusPendingCall pending = QDBusConnection::sessionBus().asyncCall(call);

                const QDBusPendingCallWatcher *watcher = new QDBusPendingCallWatcher(pending, this);
                QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, callFinished);

                break;
            }
        }

        return; // The change-handling slot will call syncWithServer() again,
                // until everything is in sync..
    }

    // Sync column layout / rows.
    if (!layoutMatchesServer()) {
        syncColumnLayoutToServer();
        return;
    }

    if (!hasColumnLayout() && m_rows != m_serverSideRows) {
        auto call = QDBusMessage::createMethodCall(
            s_serviceName,
            s_virtDesktopsPath,
            s_fdoPropertiesInterface,
            QStringLiteral("Set"));

        call.setArguments({s_virtualDesktopsInterface,
                           QStringLiteral("rows"), QVariant::fromValue(QDBusVariant(QVariant((uint)m_rows)))});

        ++m_pendingCalls;
        QDBusPendingCall pending = QDBusConnection::sessionBus().asyncCall(call);

        const QDBusPendingCallWatcher *watcher = new QDBusPendingCallWatcher(pending, this);
        QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, callFinished);
    }
}

int DesktopsModel::firstDummyIndex() const
{
    for (int i = 0; i < m_desktops.count(); ++i) {
        if (!m_serverSideDesktops.contains(m_desktops.at(i))) {
            return i;
        }
    }
    return -1;
}

bool DesktopsModel::layoutMatchesServer() const
{
    if (m_columnHeights == m_serverSideColumnHeights && m_columnHomes == m_serverSideColumnHomes) {
        return true;
    }
    // Local rectangular projection of a still-rectangular server: not dirty yet.
    return m_supportsColumnLayout
        && m_serverSideColumnHeights.isEmpty()
        && m_serverSideColumnHomes.isEmpty()
        && isRectangularProjection();
}

void DesktopsModel::syncColumnLayoutToServer()
{
    auto call = QDBusMessage::createMethodCall(
        s_serviceName,
        s_virtDesktopsPath,
        s_virtualDesktopsInterface,
        QStringLiteral("setColumnLayout"));

    QList<uint> heights;
    QList<uint> homes;
    heights.reserve(m_columnHeights.size());
    homes.reserve(m_columnHomes.size());
    for (int height : m_columnHeights) {
        heights.append(uint(height));
    }
    for (int home : m_columnHomes) {
        homes.append(uint(home));
    }
    call.setArguments({QVariant::fromValue(heights), QVariant::fromValue(homes)});

    ++m_pendingCalls;
    QDBusPendingCall pending = QDBusConnection::sessionBus().asyncCall(call);
    const auto *watcher = new QDBusPendingCallWatcher(pending, this);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, heights = m_columnHeights, homes = m_columnHomes](QDBusPendingCallWatcher *call) {
        const bool ok = !QDBusPendingReply<void>(*call).isError();
        if (!ok) {
            handleCallError();
        } else {
            m_serverSideColumnHeights = heights;
            m_serverSideColumnHomes = homes;
        }
        --m_pendingCalls;
        call->deleteLater();
        updateModifiedState(/* server */ true);
    });
}

void DesktopsModel::reset()
{
    auto getAllAndConnectCall = QDBusMessage::createMethodCall(
        s_serviceName,
        s_virtDesktopsPath,
        s_fdoPropertiesInterface,
        QStringLiteral("GetAll"));

    getAllAndConnectCall.setArguments({s_virtualDesktopsInterface});

    QDBusConnection::sessionBus().callWithCallback(
        getAllAndConnectCall,
        this,
        SLOT(getAllAndConnect(QDBusMessage)),
        SLOT(handleCallError()));
}

bool DesktopsModel::needsSave() const
{
    return m_userModified;
}

bool DesktopsModel::isDefaults() const
{
    if (m_desktops.count() != 1) {
        return false;
    }
    if (m_supportsColumnLayout) {
        return m_columnHeights == QList<int>{1} && m_columnHomes == QList<int>{0};
    }
    return m_rows == 2 && !hasColumnLayout();
}

void DesktopsModel::defaults()
{
    beginResetModel();
    // default is 1 desktop with 2 rows
    // see kwin/virtualdesktops.cpp  VirtualDesktopGrid::VirtualDesktopGrid
    while (m_desktops.count() > 1) {
        const auto desktop = m_desktops.takeLast();
        m_names.remove(desktop);
    }
    m_rows = 2;
    if (m_supportsColumnLayout) {
        m_columnHeights = {1};
        m_columnHomes = {0};
    } else {
        m_columnHeights.clear();
        m_columnHomes.clear();
    }

    endResetModel();

    Q_EMIT columnLayoutChanged();
    Q_EMIT rowsChanged();
    m_userModified = true;
    updateModifiedState();
}

void DesktopsModel::load()
{
    beginResetModel();
    m_desktops = m_serverSideDesktops;
    m_names = m_serverSideNames;
    m_rows = m_serverSideRows;
    m_columnHeights = m_serverSideColumnHeights;
    m_columnHomes = m_serverSideColumnHomes;
    endResetModel();

    if (m_supportsColumnLayout && !hasColumnLayout()) {
        ensureColumnLayoutProjection();
    }

    Q_EMIT rowsChanged();
    Q_EMIT columnLayoutChanged();
    m_userModified = true;
    updateModifiedState();
}

void DesktopsModel::getAllAndConnect(const QDBusMessage &msg)
{
    const QVariantMap &data = qdbus_cast<QVariantMap>(msg.arguments().at(0).value<QDBusArgument>());

    const KWin::DBusDesktopDataVector &desktops = qdbus_cast<KWin::DBusDesktopDataVector>(
        data.value(QStringLiteral("desktops")).value<QDBusArgument>());

    const int newServerSideRows = data.value(QStringLiteral("rows")).toUInt();
    QStringList newServerSideDesktops;
    QHash<QString, QString> newServerSideNames;

    for (const KWin::DBusDesktopDataStruct &d : desktops) {
        newServerSideDesktops.append(d.id);
        newServerSideNames[d.id] = d.name;
    }

    const bool supportsColumns = data.contains(QStringLiteral("columnHeights"));
    if (m_supportsColumnLayout != supportsColumns) {
        m_supportsColumnLayout = supportsColumns;
        Q_EMIT supportsColumnLayoutChanged();
    }

    QList<int> newServerSideHeights = intListFromDBus(data.value(QStringLiteral("columnHeights")));
    QList<int> newServerSideHomes = intListFromDBus(data.value(QStringLiteral("columnHomes")));
    if (newServerSideHeights.size() != newServerSideHomes.size()) {
        newServerSideHeights.clear();
        newServerSideHomes.clear();
    }

    // If the server-side state changed during a KWin restart, and the
    // user had made notifications, the model should notify about the
    // change.
    if (m_serverSideDesktops != newServerSideDesktops
        || m_serverSideNames != newServerSideNames
        || m_serverSideRows != newServerSideRows
        || m_serverSideColumnHeights != newServerSideHeights
        || m_serverSideColumnHomes != newServerSideHomes) {
        if (!m_serverSideDesktops.isEmpty() || m_userModified) {
            m_serverModified = true;
            Q_EMIT serverModifiedChanged();
        }

        m_serverSideDesktops = newServerSideDesktops;
        m_serverSideNames = newServerSideNames;
        m_serverSideRows = newServerSideRows;
        m_serverSideColumnHeights = newServerSideHeights;
        m_serverSideColumnHomes = newServerSideHomes;
    }

    // For the case KWin restarts while the KCM was open: If the user had
    // made no modifications, just reset to the server data. E.g. perhaps
    // the user intentionally nuked the KWin config while it was down, so
    // we should follow.
    if (!m_userModified || m_desktops.empty()) {
        beginResetModel();
        m_desktops = m_serverSideDesktops;
        m_names = m_serverSideNames;
        m_rows = m_serverSideRows;
        m_columnHeights = m_serverSideColumnHeights;
        m_columnHomes = m_serverSideColumnHomes;
        endResetModel();

        if (m_supportsColumnLayout && !hasColumnLayout()) {
            ensureColumnLayoutProjection();
        }

        Q_EMIT rowsChanged();
        Q_EMIT columnLayoutChanged();
    }

    Q_EMIT readyChanged();

    auto handleConnectionError = [this]() {
        m_error = i18n("There was an error connecting to the compositor.");
        Q_EMIT errorChanged();
    };

    bool connected = QDBusConnection::sessionBus().connect(
        s_serviceName,
        s_virtDesktopsPath,
        s_virtualDesktopsInterface,
        QStringLiteral("desktopCreated"),
        this,
        SLOT(desktopCreated(QString, KWin::DBusDesktopDataStruct)));

    if (!connected) {
        handleConnectionError();

        return;
    }

    connected = QDBusConnection::sessionBus().connect(
        s_serviceName,
        s_virtDesktopsPath,
        s_virtualDesktopsInterface,
        QStringLiteral("desktopRemoved"),
        this,
        SLOT(desktopRemoved(QString)));

    if (!connected) {
        handleConnectionError();

        return;
    }

    connected = QDBusConnection::sessionBus().connect(
        s_serviceName,
        s_virtDesktopsPath,
        s_virtualDesktopsInterface,
        QStringLiteral("desktopDataChanged"),
        this,
        SLOT(desktopDataChanged(QString, KWin::DBusDesktopDataStruct)));

    if (!connected) {
        handleConnectionError();

        return;
    }

    connected = QDBusConnection::sessionBus().connect(
        s_serviceName,
        s_virtDesktopsPath,
        s_virtualDesktopsInterface,
        QStringLiteral("rowsChanged"),
        this,
        SLOT(desktopRowsChanged(uint)));

    if (!connected) {
        handleConnectionError();

        return;
    }

    connected = QDBusConnection::sessionBus().connect(
        s_serviceName,
        s_virtDesktopsPath,
        s_virtualDesktopsInterface,
        QStringLiteral("columnLayoutChanged"),
        this,
        SLOT(desktopColumnLayoutChanged()));

    if (!connected) {
        handleConnectionError();
    }
}

void DesktopsModel::desktopCreated(const QString &id, const KWin::DBusDesktopDataStruct &data)
{
    m_serverSideDesktops.insert(data.position, id);
    m_serverSideNames[data.id] = data.name;

    // If the user didn't make any changes, we can just stay in sync.
    if (!m_userModified) {
        beginInsertRows(QModelIndex(), data.position, data.position);

        m_desktops = m_serverSideDesktops;
        m_names = m_serverSideNames;

        endInsertRows();
    } else {
        // Replace the dummy it was created for. syncWithServer() creates them in
        // order, and its position on the server need not be its position here.
        const int dummyIndex = firstDummyIndex();
        if (dummyIndex >= 0 && m_desktopCallAwaitingSignal) {
            m_desktopCallAwaitingSignal = nullptr;
            const QString dummyId = m_desktops.at(dummyIndex);
            m_desktops[dummyIndex] = id;
            m_names.remove(dummyId);
            m_names[id] = data.name;
            const QModelIndex &idx = index(dummyIndex, 0);
            Q_EMIT dataChanged(idx, idx, QList<int>{Id});
        }

        updateModifiedState(/* server */ true);
    }
}

void DesktopsModel::desktopRemoved(const QString &id)
{
    const int desktopIndex = m_serverSideDesktops.indexOf(id);

    m_serverSideDesktops.removeAt(desktopIndex);
    m_serverSideNames.remove(id);

    // If the user didn't make any changes, we can just stay in sync.
    if (!m_userModified) {
        beginRemoveRows(QModelIndex(), desktopIndex, desktopIndex);

        m_desktops = m_serverSideDesktops;
        m_names = m_serverSideNames;

        endRemoveRows();
    } else {
        m_desktopCallAwaitingSignal = nullptr;
        updateModifiedState(/* server */ true);
    }
}

void DesktopsModel::desktopDataChanged(const QString &id, const KWin::DBusDesktopDataStruct &data)
{
    const int desktopIndex = m_serverSideDesktops.indexOf(id);

    m_serverSideDesktops[desktopIndex] = id;
    m_serverSideNames[id] = data.name;

    // If the user didn't make any changes, we can just stay in sync.
    if (!m_userModified) {
        m_desktops = m_serverSideDesktops;
        m_names = m_serverSideNames;

        const QModelIndex &idx = index(desktopIndex, 0);

        Q_EMIT dataChanged(idx, idx, QList<int>{Qt::DisplayRole});
    } else {
        updateModifiedState(/* server */ true);
    }
}

void DesktopsModel::desktopRowsChanged(uint rows)
{
    // Unfortunately we sometimes get this signal from the server with an unchanged value.
    if ((int)rows == m_serverSideRows) {
        return;
    }

    m_serverSideRows = rows;

    // If the user didn't make any changes, we can just stay in sync.
    if (!m_userModified) {
        m_rows = m_serverSideRows;

        Q_EMIT rowsChanged();
        Q_EMIT dataChanged(index(0, 0), index(m_desktops.count() - 1, 0), QList<int>{DesktopRow});
    } else {
        updateModifiedState(/* server */ true);
    }
}

void DesktopsModel::desktopColumnLayoutChanged()
{
    auto getCall = QDBusMessage::createMethodCall(
        s_serviceName,
        s_virtDesktopsPath,
        s_fdoPropertiesInterface,
        QStringLiteral("GetAll"));
    getCall.setArguments({s_virtualDesktopsInterface});

    QDBusPendingCall pending = QDBusConnection::sessionBus().asyncCall(getCall);
    const auto *watcher = new QDBusPendingCallWatcher(pending, this);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        QDBusPendingReply<QVariantMap> reply = *call;
        call->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QVariantMap data = reply.value();
        QList<int> heights = intListFromDBus(data.value(QStringLiteral("columnHeights")));
        QList<int> homes = intListFromDBus(data.value(QStringLiteral("columnHomes")));
        if (heights.size() != homes.size()) {
            heights.clear();
            homes.clear();
        }
        if (heights == m_serverSideColumnHeights && homes == m_serverSideColumnHomes) {
            return;
        }
        m_serverSideColumnHeights = heights;
        m_serverSideColumnHomes = homes;
        m_serverSideRows = data.value(QStringLiteral("rows")).toInt();

        if (!m_userModified) {
            m_columnHeights = m_serverSideColumnHeights;
            m_columnHomes = m_serverSideColumnHomes;
            m_rows = m_serverSideRows;
            if (m_supportsColumnLayout && !hasColumnLayout()) {
                ensureColumnLayoutProjection();
            }
            Q_EMIT columnLayoutChanged();
            Q_EMIT rowsChanged();
        } else {
            updateModifiedState(/* server */ true);
        }
    });
}

void DesktopsModel::updateModifiedState(bool server)
{
    // A desktop removed and a new one added in the same edit stay a removal and an
    // addition: reusing the removed desktop would keep its windows, in a new column.

    // With a column layout KWin derives the row count from the columns, so only the layout is compared.
    if (m_desktops == m_serverSideDesktops
        && m_names == m_serverSideNames
        && (hasColumnLayout() || m_rows == m_serverSideRows)
        && layoutMatchesServer()) {
        if (m_rows != m_serverSideRows) {
            m_rows = m_serverSideRows;
            Q_EMIT rowsChanged();
        }
        m_userModified = false;
        Q_EMIT userModifiedChanged();

        m_serverModified = false;
        Q_EMIT serverModifiedChanged();
    } else {
        if (m_pendingCalls > 0) {
            m_serverModified = false;
            Q_EMIT serverModifiedChanged();

            syncWithServer();
        } else if (server) {
            m_serverModified = true;
            Q_EMIT serverModifiedChanged();
        } else {
            m_userModified = true;
            Q_EMIT userModifiedChanged();
        }
    }
}

void DesktopsModel::handleCallError()
{
    if (m_pendingCalls > 0) {

        m_serverModified = false;
        Q_EMIT serverModifiedChanged();

        m_error = i18n("There was an error saving the settings to the compositor.");
        Q_EMIT errorChanged();
    } else {
        m_error = i18n("There was an error requesting information from the compositor.");
        Q_EMIT errorChanged();
    }
}

}

#include "moc_desktopsmodel.cpp"
