/*
    SPDX-FileCopyrightText: 2018 Eike Hein <hein@kde.org>
    SPDX-FileCopyrightText: 2018 Marco Martin <mart@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/

#pragma once

#include <QAbstractListModel>

#include "virtualdesktopsdbustypes.h"

class QDBusArgument;
class QDBusMessage;
class QDBusPendingCallWatcher;
class QDBusServiceWatcher;

namespace KWin
{

/**
 * @short An item model around KWin's D-Bus API for virtual desktops.
 *
 * The model initially gets the state from KWin and populates.
 *
 * As long as the user makes no changes, KWin-side changes are directly
 * exposed in the model.
 *
 * If the user makes changes (see the `userModified` property), it stops
 * exposing KWin-side changes live, but it keeps track of the KWin-side
 * changes, so it can figure out and apply the delta when `syncWithServer`
 * is called.
 *
 * When KWin-side changes happen while the model is user-modified, the
 * model signals this via the `serverModified` property. A call to
 * `syncWithServer` will overwrite the KWin-side changes.
 *
 * After synchronization, the model tracks Kwin-side changes again,
 * until the user makes further changes.
 *
 * @author Eike Hein <hein@kde.org>
 */

class DesktopsModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool userModified READ userModified NOTIFY userModifiedChanged)
    Q_PROPERTY(bool serverModified READ serverModified NOTIFY serverModifiedChanged)
    Q_PROPERTY(int rows READ rows WRITE setRows NOTIFY rowsChanged)
    Q_PROPERTY(int desktopCount READ desktopCount NOTIFY desktopCountChanged)
    Q_PROPERTY(bool supportsColumnLayout READ supportsColumnLayout NOTIFY supportsColumnLayoutChanged)
    Q_PROPERTY(bool hasColumnLayout READ hasColumnLayout NOTIFY columnLayoutChanged)
    Q_PROPERTY(QVariantList columnHeights READ columnHeightsVariant NOTIFY columnLayoutChanged)
    Q_PROPERTY(QVariantList columnHomes READ columnHomesVariant NOTIFY columnLayoutChanged)
    Q_PROPERTY(QVariantList columnDesktopIds READ columnDesktopIds NOTIFY columnDesktopIdsChanged)
    Q_PROPERTY(QVariantMap desktopNames READ desktopNames NOTIFY desktopNamesChanged)

public:
    enum AdditionalRoles {
        Id = Qt::UserRole + 1,
        DesktopRow,
        IsDefault,
    };
    Q_ENUM(AdditionalRoles)

    explicit DesktopsModel(QObject *parent = nullptr);
    ~DesktopsModel() override;

    QHash<int, QByteArray> roleNames() const override;

    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    int rowCount(const QModelIndex &parent = {}) const override;

    bool ready() const;
    QString error() const;

    bool userModified() const;
    bool serverModified() const;

    int rows() const;
    void setRows(int rows);

    int desktopCount() const;

    bool supportsColumnLayout() const;
    bool hasColumnLayout() const;
    QVariantList columnHeightsVariant() const;
    QVariantList columnHomesVariant() const;
    QVariantList columnDesktopIds() const;
    QVariantMap desktopNames() const;

    QString createDesktopName() const;
    Q_INVOKABLE void createDesktop();
    Q_INVOKABLE void removeDesktop(const QString &id);
    Q_INVOKABLE void setDesktopName(const QString &id, const QString &name);

    Q_INVOKABLE void addColumn();
    Q_INVOKABLE void removeColumn(int column);
    Q_INVOKABLE void addAbove(int column);
    Q_INVOKABLE void addBelow(int column);
    Q_INVOKABLE void removeAbove(int column);
    Q_INVOKABLE void removeBelow(int column);
    Q_INVOKABLE void removeCell(int column, int localIndex);
    Q_INVOKABLE void setHome(int column, int localIndex);
    Q_INVOKABLE QString desktopIdAt(int column, int localIndex) const;

    Q_INVOKABLE void syncWithServer();

    bool needsSave() const;
    void load();
    void defaults();
    bool isDefaults() const;

Q_SIGNALS:
    void readyChanged() const;
    void errorChanged() const;
    void userModifiedChanged() const;
    void serverModifiedChanged() const;
    void rowsChanged() const;
    void desktopCountChanged();
    void supportsColumnLayoutChanged();
    void columnLayoutChanged();
    void columnDesktopIdsChanged();
    void desktopNamesChanged();

protected Q_SLOTS:
    void reset();
    void getAllAndConnect(const QDBusMessage &msg);
    void desktopCreated(const QString &id, const KWin::DBusDesktopDataStruct &data);
    void desktopRemoved(const QString &id);
    void desktopDataChanged(const QString &id, const KWin::DBusDesktopDataStruct &data);
    void desktopRowsChanged(uint rows);
    void desktopColumnLayoutChanged();
    void updateModifiedState(bool server = false);
    void handleCallError();

private:
    int desktopIndexAt(int column, int localRow) const;
    void insertDesktopAt(int listIndex);
    void removeDesktopAt(int listIndex);
    int firstDummyIndex() const;
    void ensureColumnLayoutProjection();
    bool isRectangularProjection() const;
    bool layoutMatchesServer() const;
    void syncColumnLayoutToServer();
    void updateColumnDesktopIds();

    QDBusServiceWatcher *m_serviceWatcher;
    QString m_error;
    bool m_userModified;
    bool m_serverModified;
    bool m_supportsColumnLayout = false;
    QStringList m_serverSideDesktops;
    QHash<QString, QString> m_serverSideNames;
    int m_serverSideRows;
    QList<int> m_serverSideColumnHeights;
    QList<int> m_serverSideColumnHomes;
    QStringList m_desktops;
    QHash<QString, QString> m_names;
    int m_rows;
    QList<int> m_columnHeights;
    QList<int> m_columnHomes;
    QVariantList m_columnDesktopIds;
    int m_pendingCalls = 0;
    const QDBusPendingCallWatcher *m_desktopCallAwaitingSignal = nullptr; ///< createDesktop/removeDesktop sent, signal not yet seen
};

}
