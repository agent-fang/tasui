import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

ComboBox {
    Material.roundedScale: Material.NotRounded
    id: control
    implicitWidth: Math.max(140, contentItem.implicitWidth + leftPadding + rightPadding)
    implicitHeight: theme.controlHeight
    height: theme.controlHeight
    font.pixelSize: theme.fontSizeBody
    padding: 0
    leftPadding: 10
    rightPadding: 28

    contentItem: Text {
        text: control.displayText
        font: control.font
        color: control.enabled ? Material.foreground : Material.hintTextColor
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: 0
        border.width: 0
        color: theme.surface
        opacity: control.enabled ? 1.0 : 0.45
    }
}
