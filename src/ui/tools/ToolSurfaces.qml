import QtQuick

Item {
    id: root
    property var backend

    MemoryTools {
        id: memoryTools
        anchors.fill: parent
        backend: root.backend
    }
    RuntimeTools {
        id: runtimeTools
        anchors.fill: parent
        backend: root.backend
    }
    EncodingConfiguration {
        id: encodingConfiguration
        anchors.fill: parent
        backend: root.backend
    }

    function open(surfaceId) {
        if (surfaceId === "ram-search" || surfaceId === "ram-watch" || surfaceId === "ram-watch-edit" || surfaceId === "pointer-scan" || surfaceId === "hex-view")
            memoryTools.open(surfaceId)
        else if (surfaceId === "lua-console" || surfaceId === "time-trace" || surfaceId === "game-information")
            runtimeTools.open(surfaceId)
        else if (surfaceId === "encode")
            encodingConfiguration.open(surfaceId)
    }
}
