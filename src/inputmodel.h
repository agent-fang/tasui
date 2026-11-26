#ifndef TASUI_INPUTMODEL_H
#define TASUI_INPUTMODEL_H

#include <QAbstractTableModel>
#include <QStringList>
#include <QVariantList>
#include <QVector>

/* Frame-by-frame game inputs, mirrored from the libTAS backend.
 * Columns 0 and 1 show the savestate and frame; input columns follow. */
class InputModel : public QAbstractTableModel
{
    Q_OBJECT

public:
    enum Roles {
        ValueRole = Qt::UserRole + 1,
    };

    explicit InputModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    int columnCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QVariant headerData(int section, Qt::Orientation orientation, int role = Qt::DisplayRole) const override;
    Qt::ItemFlags flags(const QModelIndex &index) const override;
    bool setData(const QModelIndex &index, const QVariant &value, int role = Qt::EditRole) override;
    QHash<int, QByteArray> roleNames() const override;

    void applyMeta(int frameCount, const QVariantList &columns);
    void applyRows(int start, const QVariantList &rows);
    void clear();

    int frameCount() const { return m_frameCount; }
    Q_INVOKABLE int columnType(int column) const;
    int columnWhich(int column) const;
    Q_INVOKABLE QString columnName(int column) const;
    int valueAt(int frame, int column) const;
    bool columnLocked(int column) const;
    Q_INVOKABLE int plusColumn() const { return m_columns.size() + 2; }
    Q_INVOKABLE int frames() const { return m_frameCount; }
    Q_INVOKABLE bool columnFlag(int column, const QString &flag) const;
    Q_INVOKABLE void setColumnFlag(int column, const QString &flag, bool on);

signals:
    void inputEdited(int frame, int column, int value);

private:
    struct Column {
        QString name;
        QString displayName;
        int type = -1;
        int which = -1;
        bool locked = false;
        bool autohold = false;
        bool autofire = false;
    };

    QVector<Column> m_columns;
    QVector<QVector<int>> m_rows;
    int m_frameCount = 0;
};

#endif
