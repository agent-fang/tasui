#ifndef TASUI_THEME_H
#define TASUI_THEME_H

#include <QFileSystemWatcher>
#include <QObject>
#include <QString>

/* Follows the Omarchy accent and Hyprland window rounding live. */
class Theme : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString background READ background NOTIFY changed)
    Q_PROPERTY(QString foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QString muted READ muted NOTIFY changed)
    Q_PROPERTY(QString selection READ selection NOTIFY changed)
    Q_PROPERTY(QString surface READ surface NOTIFY changed)
    Q_PROPERTY(QString border READ border NOTIFY changed)
    Q_PROPERTY(int fontSizeCaption READ fontSizeCaption NOTIFY changed)
    Q_PROPERTY(int fontSizeBody READ fontSizeBody NOTIFY changed)
    Q_PROPERTY(int fontSizeHeading READ fontSizeHeading NOTIFY changed)
    Q_PROPERTY(int fontSizeTitle READ fontSizeTitle NOTIFY changed)
    Q_PROPERTY(int spacing READ spacing NOTIFY changed)
    Q_PROPERTY(int controlHeight READ controlHeight NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)

public:
    explicit Theme(QObject *parent = nullptr);

    QString accent() const { return m_accent; }
    QString background() const { return m_background; }
    QString foreground() const { return m_foreground; }
    QString muted() const { return m_muted; }
    QString selection() const { return m_selection; }
    QString surface() const { return m_surface; }
    QString border() const { return m_border; }
    int fontSizeCaption() const { return 14; }
    int fontSizeBody() const { return 14; }
    int fontSizeHeading() const { return 14; }
    int fontSizeTitle() const { return 14; }
    int spacing() const { return 8; }
    int controlHeight() const { return 36; }
    int radius() const { return m_radius; }

signals:
    void changed();

private:
    void reload();
    void watchTheme();

    QString m_accent = QStringLiteral("#7aa2f7");
    QString m_background = QStringLiteral("#1a1b26");
    QString m_foreground = QStringLiteral("#a9b1d6");
    QString m_muted = QStringLiteral("#414868");
    QString m_selection = QStringLiteral("#292e42");
    QString m_surface = QStringLiteral("#24283b");
    QString m_border = QStringLiteral("#414868");
    int m_radius = 0;
    QFileSystemWatcher m_watcher;
};

#endif
