#include "inputmodel.h"

#include <QCoreApplication>

InputModel::InputModel(QObject *parent)
    : QAbstractTableModel(parent)
{
}

int InputModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() || !m_hasMovie ? 0 : m_frameCount + ExtraRows;
}

int InputModel::columnCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_columns.size() + 3;
}

QVariant InputModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid())
        return {};

    const int row = index.row();
    const int column = index.column();
    if (role == RecordedRole)
        return row < m_frameCount;
    if (column >= m_columns.size() + 2)
        return {};
    const int value = column == 0 ? (row < m_frameCount ? m_rows.at(row).value(1, -1) : -1)
                                  : (column == 1 ? row : valueAt(row, column));

    if (role == Qt::DisplayRole)
        return value;
    if (role == ValueRole)
        return value;
    return {};
}

QVariant InputModel::headerData(int section, Qt::Orientation orientation, int role) const
{
    if (role != Qt::DisplayRole)
        return {};

    if (orientation == Qt::Vertical)
        return section;

    if (section == 0)
        return QString();
    if (section == 1)
        return tr("Frame");
    if (section - 2 < m_columns.size())
        return m_columns.at(section - 2).displayName;
    return QStringLiteral("+");
}

Qt::ItemFlags InputModel::flags(const QModelIndex &index) const
{
    if (!index.isValid() || index.column() < 2 || index.row() >= m_frameCount)
        return Qt::ItemIsSelectable | Qt::ItemIsEnabled;
    if (columnLocked(index.column()))
        return Qt::ItemIsSelectable;
    return Qt::ItemIsSelectable | Qt::ItemIsEnabled | Qt::ItemIsEditable;
}

QHash<int, QByteArray> InputModel::roleNames() const
{
    return {
        {Qt::DisplayRole, "display"},
        {ValueRole, "value"},
        {RecordedRole, "recorded"},
    };
}

bool InputModel::applyMeta(int frameCount, const QVariantList &columns)
{
    QVector<Column> newColumns;
    newColumns.reserve(columns.size());
    for (const QVariant &entry : columns) {
        const QVariantMap map = entry.toMap();
        Column column;
        column.name = map.value("description").toString();
        const QString defaultName = map.value("defaultDescription").toString();
        column.displayName = !defaultName.isEmpty() && column.name == defaultName
            ? QCoreApplication::translate("tasui", defaultName.toUtf8().constData())
            : column.name;
        column.type = map.value("type").toInt();
        column.which = map.value("which").toInt();
        column.locked = map.value("locked").toBool();
        column.autohold = map.value("autohold").toBool();
        column.autofire = map.value("autofire").toBool();
        newColumns.append(std::move(column));
    }
    if (m_hasMovie && newColumns == m_columns) {
        const int previous = m_frameCount;
        const int delta = frameCount - previous;
        if (delta == 0)
            return true;
        const int oldRows = rowCount();
        if (delta > 0)
            beginInsertRows({}, oldRows, oldRows + delta - 1);
        else
            beginRemoveRows({}, oldRows + delta, oldRows - 1);
        m_rows.resize(frameCount);
        m_frameCount = frameCount;
        if (delta > 0)
            endInsertRows();
        else
            endRemoveRows();
        const int first = qMin(previous, frameCount);
        const int last = qMin(qMax(previous, frameCount), qMin(oldRows, rowCount())) - 1;
        if (first <= last)
            emit dataChanged(index(first, 0), index(last, columnCount() - 1),
                             {Qt::DisplayRole, ValueRole, RecordedRole});
        return true;
    }

    beginResetModel();
    m_hasMovie = true;
    m_frameCount = frameCount;
    m_columns = std::move(newColumns);
    m_rows.clear();
    m_rows.resize(frameCount);
    endResetModel();
    return false;
}

void InputModel::applyRows(int start, const QVariantList &rows)
{
    if (rows.isEmpty() || start < 0)
        return;

    const int columns = m_columns.size() + 2;
    const int end = start + qMin(static_cast<int>(rows.size()), m_frameCount - start);
    int firstChanged = -1;
    int lastChanged = -1;
    for (int frame = start; frame < end; ++frame) {
        const QVariantList values = rows.at(frame - start).toList();
        QVector<int> &row = m_rows[frame];
        bool changed = row.size() != columns;
        if (changed)
            row.resize(columns);
        for (int c = 1; c < columns; ++c) {
            const int next = c < values.size() ? values.at(c).toInt() : 0;
            if (row[c] != next) {
                row[c] = next;
                changed = true;
            }
        }
        if (changed) {
            if (firstChanged < 0)
                firstChanged = frame;
            lastChanged = frame;
        }
    }
    if (firstChanged >= 0)
        emit dataChanged(index(firstChanged, 0), index(lastChanged, columns - 1),
                         {Qt::DisplayRole, ValueRole});
}

void InputModel::clear()
{
    beginResetModel();
    m_hasMovie = false;
    m_frameCount = 0;
    m_rows.clear();
    m_columns.clear();
    endResetModel();
}

int InputModel::columnType(int column) const
{
    if (column < 2 || column - 2 >= m_columns.size())
        return -1;
    return m_columns.at(column - 2).type;
}

int InputModel::columnWhich(int column) const
{
    return column >= 2 && column - 2 < m_columns.size() ? m_columns.at(column - 2).which : -1;
}

QString InputModel::columnName(int column) const
{
    return column >= 2 && column - 2 < m_columns.size() ? m_columns.at(column - 2).name : QString();
}

bool InputModel::columnLocked(int column) const
{
    if (column < 2 || column - 2 >= m_columns.size())
        return true;
    return m_columns.at(column - 2).locked;
}

bool InputModel::columnFlag(int column, const QString &flag) const
{
    if (column < 2 || column - 2 >= m_columns.size())
        return false;
    const Column &entry = m_columns.at(column - 2);
    if (flag == QStringLiteral("locked"))
        return entry.locked;
    if (flag == QStringLiteral("autohold"))
        return entry.autohold;
    if (flag == QStringLiteral("autofire"))
        return entry.autofire;
    return false;
}

void InputModel::setColumnFlag(int column, const QString &flag, bool on)
{
    if (column < 2 || column - 2 >= m_columns.size())
        return;
    Column &entry = m_columns[column - 2];
    if (flag == QStringLiteral("locked"))
        entry.locked = on;
    else if (flag == QStringLiteral("autohold"))
        entry.autohold = on;
    else if (flag == QStringLiteral("autofire"))
        entry.autofire = on;
    else
        return;
    const QModelIndex idx = index(0, column);
    emit dataChanged(idx, idx);
}

int InputModel::valueAt(int frame, int column) const
{
    if (frame < 0 || frame >= m_rows.size() || column < 2)
        return 0;
    return m_rows.at(frame).value(column);
}
