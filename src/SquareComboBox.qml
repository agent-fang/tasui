import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ComboBox {
    id: control
    implicitWidth: 140
    implicitHeight: theme.controlHeight
    height: theme.controlHeight
    font.pixelSize: theme.fontSizeBody
    padding: 0
    leftPadding: 10
    rightPadding: 28

    contentItem: Text {
        leftPadding: 10
        rightPadding: 28
        text: control.displayText
        font: control.font
        color: control.enabled ? Material.foreground : Material.hintTextColor
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: 0
        color: theme.surface
        border.width: 1
        border.color: theme.border
        opacity: control.enabled ? 1.0 : 0.45
    }
}
