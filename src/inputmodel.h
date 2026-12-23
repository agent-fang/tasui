#ifndef TASUI_INPUTMODEL_H
#define TASUI_INPUTMODEL_H

#include <QAbstractTableModel>
#include <QHash>
#include <QStringList>
#include <QVariantList>
#include <QVector>

/* Frame-by-frame game inputs, mirrored from the libTAS backend.
 * Columns 0 and 1 show the savestate and frame; input columns follow. */
class InputModel : public QAbstractTableModel
{
    Q_OBJECT
    Q_PROPERTY(QVariantList savestateFrames READ savestateFrames NOTIFY savestateFramesChanged)

public:
    enum Roles {
        ValueRole = Qt::UserRole + 1,
        RecordedRole,
    };

    explicit InputModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    int columnCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QVariant headerData(int section, Qt::Orientation orientation, int role = Qt::DisplayRole) const override;
    Qt::ItemFlags flags(const QModelIndex &index) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool applyMeta(int frameCount, const QVariantList &columns);
    void applyRows(int start, const QVariantList &rows);
    void setSavestateFrames(QVariantList frames);
    QVariantList savestateFrames() const { return m_savestateFrames; }
    void clear();

    int frameCount() const { return m_frameCount; }
    Q_INVOKABLE int columnType(int column) const;
    Q_INVOKABLE int columnWhich(int column) const;
    Q_INVOKABLE QString columnName(int column) const;
    int valueAt(int frame, int column) const;
    bool columnLocked(int column) const;
    Q_INVOKABLE int plusColumn() const { return m_columns.size() + 2; }
    Q_INVOKABLE int frames() const { return m_frameCount; }
    Q_INVOKABLE bool columnFlag(int column, const QString &flag) const;
    Q_INVOKABLE void setColumnFlag(int column, const QString &flag, bool on);

signals:
    void savestateFramesChanged();

private:
    struct Column {
        QString name;
        QString displayName;
        int type = -1;
        int which = -1;
        bool locked = false;
        bool autohold = false;
        bool autofire = false;
        bool operator==(const Column &other) const
        {
            return name == other.name && displayName == other.displayName && type == other.type
                && which == other.which && locked == other.locked && autohold == other.autohold
                && autofire == other.autofire;
        }
    };

    QVector<Column> m_columns;
    QVector<QVector<int>> m_rows;
    QVariantList m_savestateFrames;
    QHash<int, QString> m_savestateLabels;
    int m_frameCount = 0;
    static constexpr int ExtraRows = 10;
    bool m_hasMovie = false;
};

#endif
