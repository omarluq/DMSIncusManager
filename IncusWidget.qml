import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    property var expandedInstances: ({})
    property var expandedProjects: ({})
    property bool groupByProject: pluginData.groupByProject || false

    property bool autoScrollOnExpand: pluginData.autoScrollOnExpand ?? true
    property string selectedItemId: ""
    property bool selectedIsInstance: false
    property string selectedParentProject: ""
    property int selectedActionIndex: -1
    property bool keyboardNavigationActive: false
    property var instanceListView: null
    property var projectListView: null
    property var currentActionsList: null

    Timer {
        id: scrollTimer
        interval: 16
        repeat: true
        property int iterations: 0
        property int maxIterations: Math.ceil((Theme.expressiveDurations["expressiveFastSpatial"] ?? 300) / interval) + 1
        onTriggered: {
            if (++iterations >= maxIterations) {
                stop();
                iterations = 0;
            }
            ensureVisible();
        }
        function restart() {
            iterations = 0;
            maxIterations = Math.ceil((Theme.expressiveDurations["expressiveFastSpatial"] ?? 300) / interval);
            start();
        }
    }

    onExpandedProjectsChanged: {
        if (keyboardNavigationActive && root.groupByProject)
            ensureValidSelection();
    }

    Component.onCompleted: {
        // Note: the import of IncusService here is necessary because Singletons are lazy-loaded in QML.
        console.log(IncusService.pluginId, "loaded.");
    }

    PluginGlobalVar {
        id: globalIncusAvailable
        varName: "incusAvailable"
        defaultValue: false
    }

    PluginGlobalVar {
        id: globalInstances
        varName: "instances"
        defaultValue: []
    }

    PluginGlobalVar {
        id: globalRunningInstances
        varName: "runningInstances"
        defaultValue: 0
    }

    PluginGlobalVar {
        id: globalProjects
        varName: "projects"
        defaultValue: []
        onValueChanged: {
            if (globalProjects.value.length === 0 && root.groupByProject) {
                root.groupByProject = false;
                root.pluginService?.savePluginData("incusManager", "groupByProject", false);
            }
        }
    }

    function toggleInstance(instanceId, parentProject) {
        const wasExpanded = root.expandedInstances[instanceId] || false;
        const expanded = root.expandedInstances;
        expanded[instanceId] = !expanded[instanceId];
        root.expandedInstances = expanded;
        root.expandedInstancesChanged();

        if (!wasExpanded && !keyboardNavigationActive && autoScrollOnExpand) {
            selectedItemId = instanceId;
            selectedIsInstance = true;
            selectedParentProject = parentProject || "";
            scrollTimer.restart();
        }
    }

    function toggleProject(projectName) {
        const wasExpanded = root.expandedProjects[projectName] || false;
        const expanded = root.expandedProjects;
        expanded[projectName] = !expanded[projectName];
        root.expandedProjects = expanded;
        root.expandedProjectsChanged();

        if (!wasExpanded && !keyboardNavigationActive && autoScrollOnExpand) {
            selectedItemId = projectName;
            selectedIsInstance = false;
            selectedParentProject = "";
            scrollTimer.restart();
        }
    }

    function executeAction(instanceId, action) {
        if (IncusService.executeAction(instanceId, action)) {
            ToastService.showInfo("Executing " + action + " on instance");
        }
    }

    function executeProjectAction(projectName, action) {
        if (IncusService.executeProjectAction(projectName, action)) {
            ToastService.showInfo("Executing " + action + " on project");
        }
    }

    function openLogs(instanceId) {
        IncusService.openLogs(instanceId);
    }

    function openExec(instanceId) {
        IncusService.openExec(instanceId);
    }

    function buildNavigableList() {
        if (!groupByProject) {
            return globalInstances.value.map(instance => ({ type: "instance", id: instance.id, data: instance }));
        }

        const list = [];
        globalProjects.value.forEach(project => {
            list.push({ type: "project", id: project.id, data: project });
            if (expandedProjects[project.id]) {
                project.instances.forEach(instance => {
                    list.push({
                        type: "instance",
                        id: instance.id,
                        data: instance,
                        parentProject: project.id
                    });
                });
            }
        });
        return list;
    }

    function findItemIndexById(itemId) {
        return buildNavigableList().findIndex(item => item.id === itemId);
    }

    function getSelectedIndex() {
        return selectedItemId ? findItemIndexById(selectedItemId) : -1;
    }

    function ensureValidSelection() {
        const list = buildNavigableList();
        if (!list.length) {
            selectedItemId = "";
            selectedIsInstance = false;
            selectedParentProject = "";
            return;
        }

        if (!selectedItemId || findItemIndexById(selectedItemId) === -1) {
            const first = list[0];
            selectedItemId = first.id;
            selectedIsInstance = first.type === "instance";
            selectedParentProject = first.parentProject || "";
        }
    }

    function isActionEnabled(actionIndex) {
        const list = buildNavigableList();
        const idx = getSelectedIndex();
        if (idx < 0 || idx >= list.length) return false;

        const data = list[idx].data;
        if (selectedIsInstance) {
            switch(actionIndex) {
                case 0: return !data.isPaused;
                case 1: return data.isRunning || data.isPaused;
                case 2: return data.isRunning || data.isPaused;
                case 3: return data.isRunning;
                case 4: return true;
            }
        } else {
            switch(actionIndex) {
                case 0: return data.runningCount < data.totalCount;
                case 1: return data.runningCount > 0;
                case 2: return data.runningCount > 0;
                case 3: return true;
            }
        }
        return false;
    }

    function findNextEnabledAction(fromIndex) {
        const maxActions = selectedIsInstance ? 4 : 3;
        for (let i = fromIndex + 1; i <= maxActions; i++) {
            if (isActionEnabled(i)) return i;
        }
        return -1;
    }

    function findPreviousEnabledAction(fromIndex) {
        for (let i = fromIndex - 1; i >= 0; i--) {
            if (isActionEnabled(i)) return i;
        }
        return -1;
    }

    function selectNext() {
        const list = buildNavigableList();
        if (!list.length) return;

        if (!keyboardNavigationActive) {
            keyboardNavigationActive = true;
            ensureValidSelection();
            return;
        }

        if (selectedActionIndex >= 0) {
            const nextAction = findNextEnabledAction(selectedActionIndex);
            if (nextAction >= 0) {
                selectedActionIndex = nextAction;
                return;
            }
            selectedActionIndex = -1;
        }

        const currentIndex = getSelectedIndex();
        if (currentIndex >= list.length - 1) return;

        const nextItem = list[currentIndex + 1];
        selectedItemId = nextItem.id;
        selectedIsInstance = nextItem.type === "instance";
        selectedParentProject = nextItem.parentProject || "";
        ensureVisible();
    }

    function selectPrevious() {
        const list = buildNavigableList();
        if (!list.length) return;

        if (!keyboardNavigationActive) {
            keyboardNavigationActive = true;
            ensureValidSelection();
            return;
        }

        if (selectedActionIndex >= 0) {
            const prevAction = findPreviousEnabledAction(selectedActionIndex);
            if (prevAction >= 0) {
                selectedActionIndex = prevAction;
                return;
            }
            selectedActionIndex = -1;
            ensureVisible();
            return;
        }

        const currentIndex = getSelectedIndex();
        if (currentIndex <= 0) return;

        const prevItem = list[currentIndex - 1];
        selectedItemId = prevItem.id;
        selectedIsInstance = prevItem.type === "instance";
        selectedParentProject = prevItem.parentProject || "";
        ensureVisible();
    }

    function getExpandedState(itemId) {
        return selectedIsInstance ? (expandedInstances[itemId] || false) : (expandedProjects[itemId] || false);
    }

    function toggleItem() {
        selectedIsInstance ? toggleInstance(selectedItemId, selectedParentProject) : toggleProject(selectedItemId);
    }

    function toggleSelected() {
        if (!selectedItemId) return;

        if (selectedActionIndex >= 0 && currentActionsList) {
            const actionButton = currentActionsList[selectedActionIndex];
            if (actionButton?.enabled) actionButton.triggered();
            return;
        }

        const wasExpanded = getExpandedState(selectedItemId);
        toggleItem();
        !wasExpanded && autoScrollOnExpand ? scrollTimer.restart() : Qt.callLater(ensureVisible);
    }

    function ensureVisible() {
        if (!selectedItemId) return;

        const listView = groupByProject ? projectListView : instanceListView;
        if (!listView) return;

        Qt.callLater(() => {
            const index = groupByProject ? getSelectedProjectIndex() : getSelectedIndex();
            if (index >= 0) {
                if (groupByProject && selectedIsInstance && getExpandedState(selectedItemId)) {
                    listView.positionViewAtIndex(index, ListView.End);
                } else {
                    listView.positionViewAtIndex(index, ListView.Contain);
                }
            }
        });
    }

    function enterActions() {
        if (!selectedItemId || selectedActionIndex >= 0) return;
        if (!getExpandedState(selectedItemId)) toggleSelected();
        selectedActionIndex = findNextEnabledAction(-1);
        if (selectedActionIndex < 0) selectedActionIndex = 0;
        ensureVisible();
    }

    function exitActions() {
        if (selectedActionIndex >= 0) {
            selectedActionIndex = -1;
            ensureVisible();
            return;
        }

        if (getExpandedState(selectedItemId)) {
            toggleItem();
            return;
        }

        if (groupByProject && selectedIsInstance && selectedParentProject) {
            selectedItemId = selectedParentProject;
            selectedIsInstance = false;
            selectedParentProject = "";
            ensureVisible();
        }
    }

    function toggleViewMode() {
        groupByProject = !groupByProject;
        pluginService?.savePluginData("incusManager", "groupByProject", groupByProject);
        selectedItemId = "";
        selectedIsInstance = false;
        selectedParentProject = "";
        selectedActionIndex = -1;
        ensureValidSelection();
    }

    function getSelectedProjectIndex() {
        if (!groupByProject || !selectedItemId) return -1;

        return findItemIndexById(selectedItemId);
    }

    component IncusIcon: DankSVGIcon {
        source: Qt.resolvedUrl("./assets/incus.svg")
        size: Theme.barIconSize(root.barThickness, -4)
    }

    component IncusCount: StyledText {
        text: globalRunningInstances.value.toString()
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.widgetTextColor || Theme.surfaceText
        visible: globalRunningInstances.value > 0
    }

    component ProjectHeader: StyledRect {
        id: projectHeader
        property string projectName: ""
        property int runningCount: 0
        property int totalCount: 0
        property int instanceCount: 0
        property bool isExpanded: false
        property bool isCurrentItem: false
        signal clicked

        width: parent.width
        height: 52
        radius: Theme.cornerRadius
        color: isCurrentItem ? Theme.surfaceContainerHighest : (projectMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
        border.width: 0

        DankIcon {
            name: "account_tree"
            size: Theme.iconSize + 2
            color: {
                if (projectHeader.runningCount === projectHeader.totalCount && projectHeader.totalCount > 0)
                    return Theme.primary;
                if (projectHeader.runningCount > 0)
                    return Theme.warning;
                return Theme.surfaceText;
            }
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingM
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingM * 2 + Theme.iconSize + 2
            anchors.right: parent.right
            anchors.rightMargin: Theme.spacingM * 2 + Theme.iconSize
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            StyledText {
                text: projectHeader.projectName
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Bold
                color: Theme.surfaceText
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                width: parent.width
            }

            Row {
                spacing: Theme.spacingS

                StyledText {
                    text: `${projectHeader.runningCount}/${projectHeader.totalCount} running`
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }

                StyledText {
                    text: "•"
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    visible: projectHeader.instanceCount > 0
                }

                StyledText {
                    text: `${projectHeader.instanceCount} instance${projectHeader.instanceCount !== 1 ? 's' : ''}`
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    visible: projectHeader.instanceCount > 0
                }
            }
        }

        DankIcon {
            name: isExpanded ? "expand_less" : "expand_more"
            size: Theme.iconSize
            color: Theme.surfaceText
            anchors.right: parent.right
            anchors.rightMargin: Theme.spacingM
            anchors.verticalCenter: parent.verticalCenter
        }

        MouseArea {
            id: projectMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.keyboardNavigationActive = false;
                projectHeader.clicked();
            }
        }
    }

    component RemoteHeader: StyledRect {
        id: remoteHeader
        property string remoteName: ""
        property int runningCount: 0
        property int totalCount: 0
        property bool isExpanded: false
        property bool isCurrentItem: false
        signal clicked

        width: parent.width
        height: 48
        radius: Theme.cornerRadius
        color: isCurrentItem ? Theme.surfaceContainerHighest : (remoteMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer)
        border.width: 0

        DankIcon {
            name: "storage"
            size: Theme.iconSize + 1
            color: runningCount > 0 ? Theme.primary : Theme.surfaceText
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingM
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.left: parent.left
            anchors.leftMargin: Theme.spacingM * 2 + Theme.iconSize + 1
            anchors.right: parent.right
            anchors.rightMargin: Theme.spacingM * 2 + Theme.iconSize
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            StyledText {
                text: remoteHeader.remoteName
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Bold
                color: Theme.surfaceText
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                width: parent.width
            }

            StyledText {
                text: `${remoteHeader.runningCount}/${remoteHeader.totalCount} running`
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                width: parent.width
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }

        DankIcon {
            name: isExpanded ? "expand_less" : "expand_more"
            size: Theme.iconSize
            color: Theme.surfaceText
            anchors.right: parent.right
            anchors.rightMargin: Theme.spacingM
            anchors.verticalCenter: parent.verticalCenter
        }

        MouseArea {
            id: remoteMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.keyboardNavigationActive = false;
                remoteHeader.clicked();
            }
        }
    }

    component InstanceHeader: StyledRect {
        id: instanceHeader
        property var instanceData: null
        property bool isExpanded: false
        property bool isCurrentItem: false
        property real leftIndent: Theme.spacingM
        property real iconSize: Theme.iconSize
        property real baseHeight: 48
        property color defaultColor: Theme.surfaceContainerHigh
        property color hoverColor: Theme.surfaceContainerHighest
        signal clicked

        width: parent.width
        height: baseHeight + (isExpanded && instanceData?.ipv4Addresses?.length > 0 ? Theme.spacingS + ipFlow.height + Theme.spacingXS : 0)
        radius: Theme.cornerRadius
        color: isCurrentItem ? hoverColor : (headerMouse.containsMouse ? hoverColor : defaultColor)
        border.width: 0

        Behavior on height {
            NumberAnimation {
                duration: Theme.expressiveDurations["expressiveFastSpatial"]
                easing.type: Theme.standardEasing
            }
        }

        DankIcon {
            id: instanceIcon
            name: instanceData?.type === "virtual-machine" ? "computer" : "deployed_code"
            size: instanceHeader.iconSize
            color: {
                if (instanceData?.isPaused)
                    return Theme.warning;
                if (instanceData?.isRunning)
                    return Theme.primary;
                return Theme.surfaceText;
            }
            anchors.left: parent.left
            anchors.leftMargin: instanceHeader.leftIndent
            anchors.top: parent.top
            anchors.topMargin: (instanceHeader.baseHeight - instanceIcon.height) / 2
        }

        Column {
            id: headerTextColumn
            anchors.left: parent.left
            anchors.leftMargin: instanceHeader.leftIndent + instanceHeader.iconSize + Theme.spacingM
            anchors.right: expandIcon.left
            anchors.rightMargin: Theme.spacingM
            anchors.top: parent.top
            anchors.topMargin: (instanceHeader.baseHeight - headerTextColumn.height) / 2
            spacing: 2

            Row {
                width: parent.width
                spacing: Theme.spacingXS

                StyledText {
                    text: instanceData?.name || ""
                    font.pixelSize: instanceHeader.baseHeight >= 48 ? Theme.fontSizeMedium : Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    width: parent.width - (remoteChip.visible ? remoteChip.width + parent.spacing : 0)
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledRect {
                    id: remoteChip
                    visible: !!instanceData?.remote
                    height: 20
                    width: remoteChipText.implicitWidth + Theme.spacingS * 2
                    radius: 10
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.14)
                    border.width: 1
                    border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.28)

                    StyledText {
                        id: remoteChipText
                        anchors.centerIn: parent
                        text: instanceData?.remote || ""
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: Theme.primary
                    }
                }
            }

            StyledText {
                text: instanceData?.image || ""
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                width: parent.width
            }
        }

        Flow {
            id: ipFlow
            anchors.left: parent.left
            anchors.leftMargin: instanceHeader.leftIndent
            anchors.right: parent.right
            anchors.rightMargin: instanceHeader.leftIndent
            anchors.top: headerTextColumn.bottom
            anchors.topMargin: Theme.spacingS
            spacing: Theme.spacingXS
            visible: isExpanded && instanceData?.ipv4Addresses?.length > 0
            opacity: isExpanded && instanceData?.ipv4Addresses?.length > 0 ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.expressiveDurations["expressiveEffects"]
                    easing.type: Theme.standardEasing
                }
            }

            Repeater {
                model: instanceData?.ipv4Addresses || []

                StyledRect {
                    height: 24
                    width: ipContent.width + Theme.spacingM
                    radius: 12
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.15)
                    border.width: 1
                    border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.3)

                    Row {
                        id: ipContent
                        anchors.centerIn: parent
                        spacing: Theme.spacingXS

                        DankIcon {
                            name: "lan"
                            size: 13
                            color: Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: modelData.address
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: modelData.interface
                            font.pixelSize: Theme.fontSizeSmall
                            color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.6)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }

        DankIcon {
            id: expandIcon
            name: isExpanded ? "expand_less" : "expand_more"
            size: instanceHeader.iconSize
            color: Theme.surfaceText
            anchors.right: parent.right
            anchors.rightMargin: instanceHeader.leftIndent
            anchors.top: parent.top
            anchors.topMargin: (instanceHeader.baseHeight - expandIcon.height) / 2
        }

        MouseArea {
            id: headerMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.keyboardNavigationActive = false;
                instanceHeader.clicked();
            }
        }
    }

    component InstanceActions: Column {
        property var instanceData: null
        property real leftIndent: Theme.spacingL
        property bool isExpanded: false
        property bool isCurrentItem: false
        property var actionButtons: [action0, action1, action2, action3, action4]

        width: parent.width
        spacing: 0
        clip: true

        height: isExpanded ? actionsColumn.height : 0
        opacity: isExpanded ? 1 : 0

        Behavior on height {
            NumberAnimation {
                duration: Theme.expressiveDurations["expressiveFastSpatial"]
                easing.type: Theme.standardEasing
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations["expressiveEffects"]
                easing.type: Theme.standardEasing
            }
        }

        Column {
            id: actionsColumn
            width: parent.width
            spacing: 0

            ActionButton {
                id: action0
                text: instanceData?.isRunning ? "Restart" : "Start"
                icon: instanceData?.isRunning ? "refresh" : "play_arrow"
                enabled: !instanceData?.isPaused
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 0
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeAction(instanceData.id || instanceData.name, instanceData.isRunning ? "restart" : "start")
            }

            ActionButton {
                id: action1
                text: instanceData?.isPaused ? "Resume" : "Pause"
                icon: instanceData?.isPaused ? "play_arrow" : "pause"
                enabled: instanceData?.isRunning || instanceData?.isPaused
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 1
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeAction(instanceData.id || instanceData.name, instanceData.isPaused ? "resume" : "pause")
            }

            ActionButton {
                id: action2
                text: "Stop"
                icon: "stop"
                enabled: instanceData?.isRunning || instanceData?.isPaused
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 2
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeAction(instanceData.id || instanceData.name, "stop")
            }

            ActionButton {
                id: action3
                text: "Shell"
                icon: "terminal"
                enabled: instanceData?.isRunning
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 3
                leftIndent: parent.parent.leftIndent
                onTriggered: root.openExec(instanceData.id || instanceData.name)
            }

            ActionButton {
                id: action4
                text: "Logs"
                icon: "description"
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 4
                leftIndent: parent.parent.leftIndent
                onTriggered: root.openLogs(instanceData.id || instanceData.name)
            }
        }
    }

    component ProjectActions: Column {
        property var projectData: null
        property real leftIndent: Theme.spacingL
        property bool isExpanded: false
        property bool isCurrentItem: false
        property var actionButtons: [action0, action1, action2, action3]

        width: parent.width
        spacing: 0
        clip: true

        height: isExpanded ? actionsColumn.height : 0
        opacity: isExpanded ? 1 : 0

        Behavior on height {
            NumberAnimation {
                duration: Theme.expressiveDurations["expressiveFastSpatial"]
                easing.type: Theme.standardEasing
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations["expressiveEffects"]
                easing.type: Theme.standardEasing
            }
        }

        Column {
            id: actionsColumn
            width: parent.width
            spacing: 0

            ActionButton {
                id: action0
                text: "Start All"
                icon: "play_arrow"
                enabled: projectData?.runningCount < projectData?.totalCount
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 0
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeProjectAction(projectData.name, "start")
            }

            ActionButton {
                id: action1
                text: "Restart All"
                icon: "refresh"
                enabled: projectData?.runningCount > 0
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 1
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeProjectAction(projectData.name, "restart")
            }

            ActionButton {
                id: action2
                text: "Stop All"
                icon: "stop"
                enabled: projectData?.runningCount > 0
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 2
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeProjectAction(projectData.name, "stop")
            }

            ActionButton {
                id: action3
                text: "View Logs"
                icon: "description"
                isSelected: parent.parent.isCurrentItem && root.selectedActionIndex === 3
                leftIndent: parent.parent.leftIndent
                onTriggered: root.executeProjectAction(projectData.name, "logs")
            }
        }
    }

    horizontalBarPill: Row {
        spacing: Theme.spacingS

        IncusIcon {
            anchors.verticalCenter: parent.verticalCenter
        }

        IncusCount {
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    verticalBarPill: Column {
        spacing: Theme.spacingS

        IncusIcon {
            anchors.horizontalCenter: parent.horizontalCenter
        }

        IncusCount {
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }

    popoutContent: Component {
        FocusScope {
            implicitWidth: popoutColumn.implicitWidth
            implicitHeight: popoutColumn.implicitHeight
            focus: true

            Component.onCompleted: {
                Qt.callLater(() => {
                    forceActiveFocus();
                });
            }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Down || (event.key === Qt.Key_J && event.modifiers & Qt.ControlModifier) ||
                    (event.key === Qt.Key_N && event.modifiers & Qt.ControlModifier)) {
                    root.selectNext();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_K && event.modifiers & Qt.ControlModifier) ||
                    (event.key === Qt.Key_P && event.modifiers & Qt.ControlModifier)) {
                    root.selectPrevious();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab) {
                    root.selectNext();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Backtab) {
                    root.selectPrevious();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    root.toggleSelected();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Right || (event.key === Qt.Key_L && event.modifiers & Qt.ControlModifier)) {
                    root.enterActions();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left || (event.key === Qt.Key_H && event.modifiers & Qt.ControlModifier)) {
                    root.exitActions();
                    event.accepted = true;
                } else if (event.key === Qt.Key_V) {
                    root.toggleViewMode();
                    event.accepted = true;
                }
            }

            Column {
                id: popoutColumn
                spacing: Theme.spacingS
                width: parent.width

                Item {
                    id: remoteRow
                    width: parent.width
                    height: (IncusService.remoteOptions?.length ?? 0) > 1 ? (40 + Theme.spacingS) : 0
                    visible: (IncusService.remoteOptions?.length ?? 0) > 1

                    DankDropdown {
                        id: remoteDropdown
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: Theme.spacingS
                        anchors.leftMargin: Theme.spacingM
                        anchors.rightMargin: Theme.spacingM
                        compactMode: true
                        dropdownWidth: parent.width - Theme.spacingM * 2
                        options: IncusService.remoteOptions || ["local"]
                        currentValue: IncusService.selectedRemote || "local"

                        onValueChanged: value => {
                            IncusService.setSelectedRemote(value);
                        }
                    }
                }

                Rectangle {
                    id: headerRow
                    width: parent.width
                    height: 46
                    color: "transparent"

                    StyledText {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingM
                        anchors.right: rightControls.left
                        anchors.rightMargin: Theme.spacingL
                        anchors.verticalCenter: parent.verticalCenter
                        text: globalIncusAvailable.value ? `${globalRunningInstances.value} running instance${globalRunningInstances.value !== 1 ? 's' : ''}` : "Incus not available"
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceVariantText
                        elide: Text.ElideRight
                    }

                    Row {
                        id: rightControls
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingXS

                        ViewToggleButton {
                            iconName: "view_list"
                            isActive: !root.groupByProject
                            onClicked: {
                                root.groupByProject = false;
                                root.pluginService?.savePluginData("incusManager", "groupByProject", false);
                            }
                        }

                        ViewToggleButton {
                            iconName: "account_tree"
                            isActive: root.groupByProject
                            onClicked: {
                                root.groupByProject = true;
                                root.pluginService?.savePluginData("incusManager", "groupByProject", true);
                            }
                        }
                    }
                }

                DankListView {
                    id: instanceList
                    readonly property real minListHeight: headerRow.height + Theme.spacingXL * 2
                    readonly property real maxListHeight: root.popoutHeight - headerRow.height - Theme.spacingXL
                    width: parent.width
                    height: visible ? Math.max(minListHeight, Math.min(maxListHeight, contentHeight + topMargin + bottomMargin)) : 0
                    topMargin: 0
                    bottomMargin: Theme.spacingS
                    leftMargin: Theme.spacingM
                    rightMargin: Theme.spacingM
                    spacing: 2
                    clip: true
                    visible: !root.groupByProject
                    model: globalInstances.value
                    currentIndex: root.keyboardNavigationActive && !root.groupByProject ? root.getSelectedIndex() : -1

                    Component.onCompleted: {
                        root.instanceListView = instanceList;
                    }

                    delegate: Column {
                        id: instanceDelegate
                        width: instanceList.width - instanceList.leftMargin - instanceList.rightMargin
                        spacing: 0

                        property bool isExpanded: root.expandedInstances[modelData.id] || false
                        property bool isCurrentItem: root.keyboardNavigationActive && !root.groupByProject && root.selectedItemId === modelData.id

                        InstanceHeader {
                            instanceData: modelData
                            isExpanded: instanceDelegate.isExpanded
                            isCurrentItem: instanceDelegate.isCurrentItem
                            onClicked: root.toggleInstance(modelData.id)
                        }

                        InstanceActions {
                            id: instanceActionsDelegate
                            instanceData: modelData
                            leftIndent: Theme.spacingL + Theme.spacingM
                            isExpanded: instanceDelegate.isExpanded
                            isCurrentItem: instanceDelegate.isCurrentItem
                            onIsCurrentItemChanged: {
                                if (isCurrentItem) {
                                    root.currentActionsList = actionButtons;
                                }
                            }
                        }
                    }
                }

                DankListView {
                    id: projectList
                    readonly property real minListHeight: headerRow.height + Theme.spacingXL * 2
                    readonly property real maxListHeight: root.popoutHeight - headerRow.height - remoteRow.height - Theme.spacingXL
                    width: parent.width
                    height: visible ? Math.max(minListHeight, Math.min(maxListHeight, contentHeight + topMargin + bottomMargin)) : 0
                    topMargin: 0
                    bottomMargin: Theme.spacingS
                    leftMargin: Theme.spacingM
                    rightMargin: Theme.spacingM
                    spacing: 2
                    clip: true
                    visible: root.groupByProject
                    model: globalProjects.value
                    currentIndex: root.keyboardNavigationActive && root.groupByProject ? root.getSelectedProjectIndex() : -1

                    Component.onCompleted: {
                        root.projectListView = projectList;
                    }

                    delegate: Column {
                        id: projectDelegate
                        width: projectList.width - projectList.leftMargin - projectList.rightMargin
                        spacing: 0

                        property bool isExpanded: root.expandedProjects[modelData.id] || false
                        property bool isCurrentItem: root.keyboardNavigationActive && root.groupByProject && !root.selectedIsInstance && root.selectedItemId === modelData.id

                        ProjectHeader {
                            projectName: modelData.name
                            runningCount: modelData.runningCount
                            totalCount: modelData.totalCount
                            instanceCount: modelData.instances.length
                            isExpanded: projectDelegate.isExpanded
                            isCurrentItem: projectDelegate.isCurrentItem
                            onClicked: root.toggleProject(modelData.id)
                        }

                        Column {
                            id: projectContent
                            width: parent.width
                            spacing: 2
                            clip: true

                            property var project: modelData

                            height: projectDelegate.isExpanded ? projectContentInner.height : 0
                            opacity: projectDelegate.isExpanded ? 1 : 0

                            Behavior on height {
                                NumberAnimation {
                                    duration: Theme.expressiveDurations["expressiveFastSpatial"]
                                    easing.type: Theme.standardEasing
                                }
                            }

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 200
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Column {
                                id: projectContentInner
                                width: parent.width
                                spacing: 2
                                topPadding: Theme.spacingXS

                                ProjectActions {
                                    projectData: projectContent.project
                                    leftIndent: Theme.spacingL
                                    isExpanded: projectDelegate.isExpanded
                                    isCurrentItem: projectDelegate.isCurrentItem
                                    onIsCurrentItemChanged: {
                                        if (isCurrentItem) {
                                            root.currentActionsList = actionButtons;
                                        }
                                    }
                                }

                                Rectangle {
                                    width: parent.width
                                    height: Theme.spacingXS
                                    color: "transparent"
                                }

                                Repeater {
                                    model: projectContent.project.instances

                                    Column {
                                        id: instanceInProjectDelegate
                                        width: parent.width
                                        spacing: 0

                                        property var instance: modelData
                                        property bool isExpanded: root.expandedInstances[instance.id] || false
                                        property bool isCurrentItem: root.keyboardNavigationActive && root.groupByProject && root.selectedIsInstance && root.selectedItemId === instance.id

                                        InstanceHeader {
                                            instanceData: instance
                                            isExpanded: instanceInProjectDelegate.isExpanded
                                            isCurrentItem: instanceInProjectDelegate.isCurrentItem
                                            leftIndent: Theme.spacingL
                                            iconSize: Theme.iconSize - 2
                                            baseHeight: 38
                                            defaultColor: Theme.surfaceContainer
                                            hoverColor: Theme.surfaceContainerHigh
                                            onClicked: root.toggleInstance(instance.id, projectContent.project.id)
                                        }

                                        InstanceActions {
                                            instanceData: instance
                                            leftIndent: Theme.spacingL * 2
                                            isExpanded: instanceInProjectDelegate.isExpanded
                                            isCurrentItem: instanceInProjectDelegate.isCurrentItem
                                            onIsCurrentItemChanged: {
                                                if (isCurrentItem) {
                                                    root.currentActionsList = actionButtons;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component ViewToggleButton: Rectangle {
        property string iconName: ""
        property bool isActive: false
        signal clicked

        width: 36
        height: 36
        radius: Theme.cornerRadius
        color: isActive ? Theme.primaryHover : mouseArea.containsMouse ? Theme.surfaceHover : "transparent"

        DankIcon {
            anchors.centerIn: parent
            name: iconName
            size: 18
            color: isActive ? Theme.primary : Theme.surfaceText
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    component ActionButton: Rectangle {
        id: actionButton
        property string text: ""
        property string icon: ""
        property bool enabled: true
        property bool isSelected: false
        property real leftIndent: Theme.spacingL + Theme.spacingM
        signal triggered

        width: parent.width
        height: 44
        radius: 0
        color: isSelected ? Theme.primaryHover : (actionMouse.containsMouse ? Theme.surfaceContainerHighest : "transparent")
        border.width: 0
        opacity: enabled ? 1.0 : 0.5

        Row {
            anchors.fill: parent
            anchors.leftMargin: actionButton.leftIndent
            spacing: Theme.spacingM

            DankIcon {
                name: actionButton.icon
                size: Theme.iconSize
                color: Theme.surfaceText
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: actionButton.text
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Normal
                color: Theme.surfaceText
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        MouseArea {
            id: actionMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: actionButton.enabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
            enabled: actionButton.enabled
            onClicked: {
                root.keyboardNavigationActive = false;
                actionButton.triggered();
            }
        }
    }

    popoutWidth: 400
    popoutHeight: 500
}
