/*
    SPDX-FileCopyrightText: 2026 CrossBar contributors
    SPDX-License-Identifier: GPL-2.0-or-later

    Fixture 1-2-2-1 with homes {0,1,0,0}:
      col0   col1   col2   col3
       [A]    [B]    [D]    [F]
              [C]*   [E]
    * = col1 home (lower). col2 home = [D] (upper).
*/

#include "kwin_wayland_test.h"

#include "main.h"
#include "virtualdesktops.h"
#include "wayland_server.h"
#include "window.h"
#include "workspace.h"

#include <KConfigGroup>
#include <KWayland/Client/surface.h>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDBusVariant>

#include <vector>

using namespace KWin;

namespace
{
const QList<uint> kHeights{1, 2, 2, 1};
const QList<uint> kHomes{0, 1, 0, 0};

const QList<QColor> kDesktopColors{
    Qt::red,
    Qt::green,
    Qt::blue,
    Qt::cyan,
    Qt::magenta,
    Qt::yellow,
};

const QString kVdmDest{QStringLiteral("org.kde.KWin")};
const QString kVdmPath{QStringLiteral("/VirtualDesktopManager")};
const QString kVdmIface{QStringLiteral("org.kde.KWin.VirtualDesktopManager")};

QVariant vdmGetProperty(const QString &name)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(kVdmDest, kVdmPath,
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Get"));
    msg.setArguments({kVdmIface, name});
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return {};
    }
    return qvariant_cast<QDBusVariant>(reply.arguments().constFirst()).variant();
}

QList<uint> vdmGetUIntList(const QString &name)
{
    const QVariant value = vdmGetProperty(name);
    if (value.canConvert<QList<uint>>()) {
        return value.value<QList<uint>>();
    }
    return qdbus_cast<QList<uint>>(value);
}

bool vdmSetProperty(const QString &name, const QVariant &value)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(kVdmDest, kVdmPath,
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Set"));
    msg.setArguments({kVdmIface, name, QVariant::fromValue(QDBusVariant(value))});
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg);
    return reply.type() == QDBusMessage::ReplyMessage;
}

KConfigGroup desktopsConfig()
{
    return kwinApp()->config()->group(QStringLiteral("Desktops"));
}

QStringList toStringList(const QList<uint> &values)
{
    QStringList out;
    for (uint value : values) {
        out.append(QString::number(value));
    }
    return out;
}

// Saves the current desktops, overrides the given entries and loads the config again.
void reloadDesktops(uint number, uint rows, const QList<uint> &heights = {}, const QList<uint> &homes = {})
{
    auto *vds = VirtualDesktopManager::self();
    vds->save();
    KConfigGroup group = desktopsConfig();
    group.writeEntry("Number", number);
    group.writeEntry("Rows", rows);
    if (heights.isEmpty()) {
        group.deleteEntry(QStringLiteral("ColumnHeights"));
        group.deleteEntry(QStringLiteral("ColumnHomes"));
    } else {
        group.writeEntry(QStringLiteral("ColumnHeights"), toStringList(heights));
        group.writeEntry(QStringLiteral("ColumnHomes"), toStringList(homes));
    }
    vds->load();
}
}

class CrossbarColumnLayoutTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void initTestCase();
    void init();
    void cleanup();

    void applyFixtureLayout();
    void navigationHomesAndColumns();
    void coloredWindowsFollowDesktopSwitch();
    void clearColumnLayout();
    void dbusFixtureLayoutAndSwitch(); // Layer B: session-bus VirtualDesktopManager path

    void loadPacksPlainGridIntoColumns();
    void loadPacksSingleRowIntoOneColumnPerDesktop();
    void loadKeepsSavedLayout();
    void loadReplacesStaleLayout();
    void columnLayoutKeepsRowsEntry();

    void addColumn();
    void addDesktopAboveMovesSpine();
    void addDesktopBelow();
    void addPacksPlainGridFirst();
    void addAtMaximumDoesNothing();
    void createDesktopKeepsColumnLayout();
    void createDesktopAtEndAddsColumn();
    void setCountKeepsColumnLayout();
    void setColumnLayoutKeepsCurrentRow();
    void removedDesktopWindowsStayInColumn();
    void removeFromTwoDesktopColumn();
    void removeHomeDesktop();
    void removeOneDesktopColumnKeepsRememberedDesktops();
    void removeCurrentGoesBelow();
    void removeCurrentBottomGoesAbove();
    void removeCurrentOnlyDesktopInColumn();
    void dbusAddAndRemove(); // Layer B

private:
    struct ClientWindow {
        std::unique_ptr<KWayland::Client::Surface> surface;
        std::unique_ptr<Test::XdgToplevel> shellSurface;
        Window *window = nullptr;
    };

    VirtualDesktop *desktopAtIndex(int index) const;
    ClientWindow placeColoredWindow(VirtualDesktop *desktop, const QColor &color);

    std::vector<ClientWindow> m_clients;
};

void CrossbarColumnLayoutTest::initTestCase()
{
    qRegisterMetaType<KWin::Window *>();
    QVERIFY(waylandServer()->init(qAppName()));

    kwinApp()->setConfig(KSharedConfig::openConfig(QString(), KConfig::SimpleConfig));
    qputenv("KWIN_XKB_DEFAULT_KEYMAP", "1");
    qputenv("XKB_DEFAULT_RULES", "evdev");

    kwinApp()->start();
    Test::setOutputConfig({
        Rect(0, 0, 1280, 1024),
    });
}

void CrossbarColumnLayoutTest::init()
{
    QVERIFY(Test::setupWaylandConnection());
    workspace()->setActiveOutput(QPoint(640, 512));
    m_clients.clear();
    VirtualDesktopManager::self()->setColumnLayout({}, {});
    VirtualDesktopManager::self()->setCount(1);
}

void CrossbarColumnLayoutTest::cleanup()
{
    m_clients.clear();
    Test::destroyWaylandConnection();
}

VirtualDesktop *CrossbarColumnLayoutTest::desktopAtIndex(int index) const
{
    const auto desks = VirtualDesktopManager::self()->desktops();
    Q_ASSERT(index >= 0 && index < desks.size());
    return desks.at(index);
}

CrossbarColumnLayoutTest::ClientWindow CrossbarColumnLayoutTest::placeColoredWindow(VirtualDesktop *desktop, const QColor &color)
{
    VirtualDesktopManager::self()->setCurrent(desktop);
    ClientWindow client;
    client.surface = Test::createSurface();
    client.shellSurface = Test::createXdgToplevelSurface(client.surface.get());
    client.window = Test::renderAndWaitForShown(client.surface.get(), QSize(80, 60), color);
    return client;
}

void CrossbarColumnLayoutTest::applyFixtureLayout()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);

    QCOMPARE(vds->count(), 6u);
    QCOMPARE(vds->columnHeights(), kHeights);
    QCOMPARE(vds->columnHomes(), kHomes);
    QCOMPARE(vds->columnRows().size(), 4);
    // Homes sit on the spine row (y = maxHome = 1)
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 1, 1, 1}));
    QCOMPARE(vds->grid().width(), 4);
    QCOMPARE(vds->grid().height(), 3);
}

void CrossbarColumnLayoutTest::navigationHomesAndColumns()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);

    VirtualDesktop *A = desktopAtIndex(0);
    VirtualDesktop *B = desktopAtIndex(1);
    VirtualDesktop *C = desktopAtIndex(2);
    VirtualDesktop *D = desktopAtIndex(3);
    VirtualDesktop *E = desktopAtIndex(4);
    VirtualDesktop *F = desktopAtIndex(5);

    // setCurrent returns false when already on that desktop (common after setColumnLayout).
    vds->setCurrent(A);
    QCOMPARE(vds->currentDesktop(), A);

    // Right -> col1 home (C)
    vds->moveTo(VirtualDesktopManager::Direction::Right, false);
    QCOMPARE(vds->currentDesktop(), C);

    // Up within col1 -> B
    vds->moveTo(VirtualDesktopManager::Direction::Up, false);
    QCOMPARE(vds->currentDesktop(), B);

    // Right: col2 still at home row -> D
    vds->moveTo(VirtualDesktopManager::Direction::Right, false);
    QCOMPARE(vds->currentDesktop(), D);

    // Down in col2 -> E
    vds->moveTo(VirtualDesktopManager::Direction::Down, false);
    QCOMPARE(vds->currentDesktop(), E);

    // Right -> F
    vds->moveTo(VirtualDesktopManager::Direction::Right, false);
    QCOMPARE(vds->currentDesktop(), F);

    // From D, left prefers col1 remembered row (0 after visiting B) -> B
    QVERIFY(vds->setCurrent(D));
    vds->moveTo(VirtualDesktopManager::Direction::Left, false);
    QCOMPARE(vds->currentDesktop(), B);

    // From C, left -> A
    QVERIFY(vds->setCurrent(C));
    vds->moveTo(VirtualDesktopManager::Direction::Left, false);
    QCOMPARE(vds->currentDesktop(), A);
}

void CrossbarColumnLayoutTest::coloredWindowsFollowDesktopSwitch()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);

    m_clients.clear();
    for (int i = 0; i < 6; ++i) {
        ClientWindow client = placeColoredWindow(desktopAtIndex(i), kDesktopColors.at(i));
        QVERIFY(client.window);
        QCOMPARE(client.window->desktops(), (QList<VirtualDesktop *>{desktopAtIndex(i)}));
        m_clients.push_back(std::move(client));
    }

    const QList<int> pathIndices{0, 2, 1, 3, 4, 5};
    for (int deskIndex : pathIndices) {
        VirtualDesktop *desk = desktopAtIndex(deskIndex);
        vds->setCurrent(desk);
        QCOMPARE(vds->currentDesktop(), desk);
        for (size_t i = 0; i < m_clients.size(); ++i) {
            QCOMPARE(m_clients.at(i).window->isOnCurrentDesktop(), int(i) == deskIndex);
        }
    }
}

void CrossbarColumnLayoutTest::clearColumnLayout()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    QCOMPARE(vds->count(), 6u);
    QVERIFY(!vds->columnHeights().isEmpty());

    vds->setColumnLayout({}, {});
    QVERIFY(vds->columnHeights().isEmpty());
    QVERIFY(vds->columnHomes().isEmpty());
}

void CrossbarColumnLayoutTest::dbusFixtureLayoutAndSwitch()
{
    // Same fixture as Layer A, but only through org.kde.KWin.VirtualDesktopManager on the session bus.
    QDBusInterface vdm(kVdmDest, kVdmPath, kVdmIface, QDBusConnection::sessionBus());
    QVERIFY(vdm.isValid());

    QDBusReply<void> apply = vdm.call(QStringLiteral("setColumnLayout"),
                                      QVariant::fromValue(kHeights),
                                      QVariant::fromValue(kHomes));
    QVERIFY2(apply.isValid(), qPrintable(apply.error().message()));

    auto *vds = VirtualDesktopManager::self();
    QCOMPARE(vds->columnHeights(), kHeights);
    QCOMPARE(vds->columnHomes(), kHomes);
    QCOMPARE(vds->count(), 6u);

    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHeights")), kHeights);
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHomes")), kHomes);
    QCOMPARE(vdmGetProperty(QStringLiteral("count")).toUInt(), 6u);
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnRows")), (QList<uint>{1, 1, 1, 1}));

    const auto desks = vds->desktops();
    QCOMPARE(desks.size(), 6);

    for (VirtualDesktop *desk : desks) {
        QVERIFY(vdmSetProperty(QStringLiteral("current"), desk->id()));
        QCOMPARE(vdmGetProperty(QStringLiteral("current")).toString(), desk->id());
        QCOMPARE(vds->currentDesktop(), desk);
    }

    QDBusReply<void> clear = vdm.call(QStringLiteral("setColumnLayout"),
                                      QVariant::fromValue(QList<uint>{}),
                                      QVariant::fromValue(QList<uint>{}));
    QVERIFY2(clear.isValid(), qPrintable(clear.error().message()));
    QVERIFY(vdmGetUIntList(QStringLiteral("columnHeights")).isEmpty());
    QVERIFY(vdmGetUIntList(QStringLiteral("columnHomes")).isEmpty());
}

void CrossbarColumnLayoutTest::loadPacksPlainGridIntoColumns()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setCount(5);
    const auto desktops = vds->desktops();

    reloadDesktops(5, 2);

    // Desktop order is unchanged; columns take them in order, home on top.
    QCOMPARE(vds->desktops(), desktops);
    QCOMPARE(vds->columnHeights(), (QList<uint>{2, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 0, 0}));
    QCOMPARE(vds->rows(), 2u);
    QCOMPARE(vds->grid().at(QPoint(0, 1)), desktops.at(1));
    QCOMPARE(vds->grid().at(QPoint(1, 0)), desktops.at(2));
    QCOMPARE(vds->grid().at(QPoint(2, 0)), desktops.at(4));

    vds->save();
    QCOMPARE(desktopsConfig().readEntry("Rows", 0), 2);
}

void CrossbarColumnLayoutTest::loadPacksSingleRowIntoOneColumnPerDesktop()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setCount(3);

    reloadDesktops(3, 1);

    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 1, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 0, 0}));
    QCOMPARE(vds->rows(), 1u);
}

void CrossbarColumnLayoutTest::loadKeepsSavedLayout()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setCount(6);

    reloadDesktops(6, 2, kHeights, kHomes);

    QCOMPARE(vds->columnHeights(), kHeights);
    QCOMPARE(vds->columnHomes(), kHomes);
    QCOMPARE(vds->rows(), 3u);
}

void CrossbarColumnLayoutTest::loadReplacesStaleLayout()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setCount(4);

    // Saved for three desktops, e.g. before a desktop was added in a stock session
    reloadDesktops(4, 2, {1, 2}, {0, 1});

    QCOMPARE(vds->columnHeights(), (QList<uint>{2, 2}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 0}));
}

void CrossbarColumnLayoutTest::columnLayoutKeepsRowsEntry()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setCount(6);
    reloadDesktops(6, 2);

    // The fixture grid is three rows tall; stock's Rows entry stays 2.
    vds->setColumnLayout(kHeights, kHomes);
    QCOMPARE(vds->rows(), 3u);
    QCOMPARE(vdmGetProperty(QStringLiteral("rows")).toUInt(), 3u);
    QCOMPARE(desktopsConfig().readEntry("Rows", 0), 2);

    // Without a column layout the plain grid uses stock's rows again.
    vds->setColumnLayout({}, {});
    QCOMPARE(vds->rows(), 2u);
    QCOMPARE(vds->grid().height(), 2);
    QCOMPARE(desktopsConfig().readEntry("Rows", 0), 2);
}

void CrossbarColumnLayoutTest::addColumn()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *B = desktopAtIndex(1);
    QVERIFY(vds->setCurrent(B));

    VirtualDesktop *G = vds->addColumn();
    QVERIFY(G);
    QCOMPARE(vds->count(), 7u);
    QCOMPARE(vds->desktops().constLast(), G);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 2, 1, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0, 0, 0}));
    QCOMPARE(vds->grid().at(QPoint(4, 1)), G);
    // Column 1 still remembers B, the new column starts on the spine
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 0, 1, 1, 1}));
    QCOMPARE(vds->currentDesktop(), B);
}

void CrossbarColumnLayoutTest::addDesktopAboveMovesSpine()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *A = desktopAtIndex(0);
    VirtualDesktop *B = desktopAtIndex(1);
    VirtualDesktop *C = desktopAtIndex(2);
    VirtualDesktop *E = desktopAtIndex(4);
    vds->setColumnRow(1, 0);
    QVERIFY(vds->setCurrent(E));

    // Column 1's home goes from 1 to 2, so the spine moves down a row
    VirtualDesktop *G = vds->addDesktopAbove(C);
    QVERIFY(G);
    QCOMPARE(vds->desktops().at(1), G);
    QCOMPARE(vds->desktops().at(2), B);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 3, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 2, 0, 0}));
    QCOMPARE(vds->grid().height(), 4);
    QCOMPARE(vds->grid().at(QPoint(1, 0)), G);
    QCOMPARE(vds->grid().at(QPoint(0, 2)), A);
    // Remembered desktops: A, B, E and F, on their new rows
    QCOMPARE(vds->columnRows(), (QList<uint>{2, 1, 3, 2}));
    QCOMPARE(vds->currentDesktop(), E);
}

void CrossbarColumnLayoutTest::addDesktopBelow()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *A = desktopAtIndex(0);
    VirtualDesktop *B = desktopAtIndex(1);
    vds->setCurrent(A);

    VirtualDesktop *G = vds->addDesktopBelow(B);
    QVERIFY(G);
    QCOMPARE(vds->desktops().at(3), G);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 3, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0, 0}));
    QCOMPARE(vds->grid().at(QPoint(1, 2)), G);
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 1, 1, 1}));
    QCOMPARE(vds->currentDesktop(), A);
}

void CrossbarColumnLayoutTest::addPacksPlainGridFirst()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setCount(5);
    vds->setRows(2);
    QVERIFY(vds->columnHeights().isEmpty());
    const auto desktops = vds->desktops();

    VirtualDesktop *F = vds->addColumn();
    QVERIFY(F);
    QCOMPARE(vds->desktops(), desktops + QList<VirtualDesktop *>{F});
    QCOMPARE(vds->columnHeights(), (QList<uint>{2, 2, 1, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 0, 0, 0}));
}

void CrossbarColumnLayoutTest::addAtMaximumDoesNothing()
{
    auto *vds = VirtualDesktopManager::self();
    const QList<uint> heights{5, 5, 5, 5, 5};
    const QList<uint> homes{0, 0, 0, 0, 0};
    vds->setColumnLayout(heights, homes);
    QCOMPARE(vds->count(), vds->maximum());

    QVERIFY(!vds->addColumn());
    QVERIFY(!vds->addDesktopAbove(desktopAtIndex(0)));
    QVERIFY(!vds->addDesktopBelow(desktopAtIndex(0)));
    QCOMPARE(vds->count(), vds->maximum());
    QCOMPARE(vds->columnHeights(), heights);
    QCOMPARE(vds->columnHomes(), homes);
}

void CrossbarColumnLayoutTest::createDesktopKeepsColumnLayout()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *B = desktopAtIndex(1);
    VirtualDesktop *D = desktopAtIndex(3);
    VirtualDesktop *E = desktopAtIndex(4);
    vds->setColumnRow(1, 0);
    QVERIFY(vds->setCurrent(E));

    // Position 3 holds D, the top and home of column 2: the new desktop goes above it
    // in column 2, and D stays the column's home
    VirtualDesktop *G = vds->createVirtualDesktop(3, QStringLiteral("G"));
    QVERIFY(G);
    QCOMPARE(vds->desktops().at(3), G);
    QCOMPARE(vds->desktops().at(4), D);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 3, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 1, 0}));
    QCOMPARE(vds->grid().at(QPoint(2, 0)), G);
    QCOMPARE(vds->grid().at(QPoint(2, 1)), D);
    // Column 1 still remembers B, column 2 still shows E
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 0, 2, 1}));
    QCOMPARE(vds->currentDesktop(), E);
    QCOMPARE(vds->grid().at(QPoint(1, 0)), B);
}

void CrossbarColumnLayoutTest::createDesktopAtEndAddsColumn()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);

    VirtualDesktop *G = vds->createVirtualDesktop(vds->count(), QStringLiteral("G"));
    QVERIFY(G);
    QCOMPARE(vds->desktops().constLast(), G);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 2, 1, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0, 0, 0}));
    QCOMPARE(vds->grid().at(QPoint(4, 1)), G);
}

void CrossbarColumnLayoutTest::setCountKeepsColumnLayout()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *B = desktopAtIndex(1);
    QVERIFY(vds->setCurrent(B));

    // Task Manager's "New Desktop" and _NET_NUMBER_OF_DESKTOPS add at the end: a column each
    vds->setCount(8);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 2, 1, 1, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0, 0, 0, 0}));
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 0, 1, 1, 1, 1}));
    QCOMPARE(vds->currentDesktop(), B);

    // Removing from the end takes the last columns, then shortens the one before
    vds->setCount(4);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0}));
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 0, 1}));
    QCOMPARE(vds->currentDesktop(), B);
}

void CrossbarColumnLayoutTest::setColumnLayoutKeepsCurrentRow()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *E = desktopAtIndex(4);
    vds->setColumnRow(1, 0);
    QVERIFY(vds->setCurrent(E));

    // Columns go home, except the current desktop's column, which stays on it
    vds->setColumnLayout(kHeights, kHomes);
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 1, 2, 1}));
    QCOMPARE(vds->currentDesktop(), E);
}

void CrossbarColumnLayoutTest::removedDesktopWindowsStayInColumn()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *D = desktopAtIndex(3);
    VirtualDesktop *E = desktopAtIndex(4);
    ClientWindow client = placeColoredWindow(E, kDesktopColors.at(4));
    QVERIFY(client.window);

    // E is the bottom of column 2: its windows go up to D with the screen, not to F
    vds->removeVirtualDesktop(E);
    QCOMPARE(vds->currentDesktop(), D);
    QCOMPARE(client.window->desktops(), (QList<VirtualDesktop *>{D}));
}

void CrossbarColumnLayoutTest::removeFromTwoDesktopColumn()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *C = desktopAtIndex(2);

    // B sits above column 1's home, so the home index drops to keep C as home
    vds->removeVirtualDesktop(desktopAtIndex(1));
    QCOMPARE(vds->count(), 5u);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 1, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 0, 0, 0}));
    QCOMPARE(vds->grid().at(QPoint(1, 0)), C);
}

void CrossbarColumnLayoutTest::removeHomeDesktop()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *B = desktopAtIndex(1);

    vds->removeVirtualDesktop(desktopAtIndex(2));
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 1, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 0, 0, 0}));
    QCOMPARE(vds->grid().at(QPoint(1, 0)), B);
}

void CrossbarColumnLayoutTest::removeOneDesktopColumnKeepsRememberedDesktops()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *E = desktopAtIndex(4);
    VirtualDesktop *F = desktopAtIndex(5);
    vds->setColumnRow(2, 2);
    QVERIFY(vds->setCurrent(F));

    vds->removeVirtualDesktop(desktopAtIndex(0));
    QCOMPARE(vds->columnHeights(), (QList<uint>{2, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{1, 0, 0}));
    // The old column 2 is now column 1 and still remembers E
    QCOMPARE(vds->grid().at(QPoint(1, 2)), E);
    QCOMPARE(vds->columnRows(), (QList<uint>{1, 2, 1}));
    QCOMPARE(vds->currentDesktop(), F);
}

void CrossbarColumnLayoutTest::removeCurrentGoesBelow()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *D = desktopAtIndex(3);
    VirtualDesktop *E = desktopAtIndex(4);
    QVERIFY(vds->setCurrent(D));

    vds->removeVirtualDesktop(D);
    QCOMPARE(vds->currentDesktop(), E);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 1, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0, 0}));
}

void CrossbarColumnLayoutTest::removeCurrentBottomGoesAbove()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *D = desktopAtIndex(3);
    VirtualDesktop *E = desktopAtIndex(4);
    QVERIFY(vds->setCurrent(E));

    vds->removeVirtualDesktop(E);
    QCOMPARE(vds->currentDesktop(), D);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 1, 1}));
}

void CrossbarColumnLayoutTest::removeCurrentOnlyDesktopInColumn()
{
    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    VirtualDesktop *D = desktopAtIndex(3);
    VirtualDesktop *E = desktopAtIndex(4);
    VirtualDesktop *F = desktopAtIndex(5);
    QVERIFY(vds->setCurrent(D));

    // Once E is gone D is alone in its column, so removing it goes to the next desktop, F
    vds->removeVirtualDesktop(E);
    vds->removeVirtualDesktop(D);
    QCOMPARE(vds->currentDesktop(), F);
    QCOMPARE(vds->columnHeights(), (QList<uint>{1, 2, 1}));
    QCOMPARE(vds->columnHomes(), (QList<uint>{0, 1, 0}));
}

void CrossbarColumnLayoutTest::dbusAddAndRemove()
{
    QDBusInterface vdm(kVdmDest, kVdmPath, kVdmIface, QDBusConnection::sessionBus());
    QVERIFY(vdm.isValid());

    auto *vds = VirtualDesktopManager::self();
    vds->setColumnLayout(kHeights, kHomes);
    const QString cId = desktopAtIndex(2)->id();
    const QString dId = desktopAtIndex(3)->id();

    QDBusReply<void> reply = vdm.call(QStringLiteral("addColumn"));
    QVERIFY2(reply.isValid(), qPrintable(reply.error().message()));
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHeights")), (QList<uint>{1, 2, 2, 1, 1}));
    const QString newId = vds->desktops().constLast()->id();

    reply = vdm.call(QStringLiteral("addDesktopAbove"), cId);
    QVERIFY2(reply.isValid(), qPrintable(reply.error().message()));
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHeights")), (QList<uint>{1, 3, 2, 1, 1}));
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHomes")), (QList<uint>{0, 2, 0, 0, 0}));

    reply = vdm.call(QStringLiteral("addDesktopBelow"), dId);
    QVERIFY2(reply.isValid(), qPrintable(reply.error().message()));
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHeights")), (QList<uint>{1, 3, 3, 1, 1}));

    reply = vdm.call(QStringLiteral("removeDesktop"), newId);
    QVERIFY2(reply.isValid(), qPrintable(reply.error().message()));
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHeights")), (QList<uint>{1, 3, 3, 1}));
    QCOMPARE(vdmGetUIntList(QStringLiteral("columnHomes")), (QList<uint>{0, 2, 0, 0}));
    QCOMPARE(vdmGetProperty(QStringLiteral("count")).toUInt(), 8u);
}

WAYLANDTEST_MAIN(CrossbarColumnLayoutTest)
#include "crossbar_column_layout_test.moc"
