pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services

Item {
    id: root

    readonly property var defaults: ({
            debounceDelay: 300,
            incusBinary: "incus",
            terminalApp: "alacritty --hold",
            shellPath: "/bin/sh"
        })

    readonly property string pluginId: "incusManager"

    property bool systemdRunAvailable: false
    property bool incusAvailable: false
    property int debounceDelay: defaults.debounceDelay
    property string incusBinary: defaults.incusBinary
    property string terminalApp: defaults.terminalApp
    property string shellPath: defaults.shellPath
    property var remoteOptions: ["local"]
    property string selectedRemote: "local"

    function shellEscape(value) {
        return "'" + String(value === undefined || value === null ? "" : value).replace(/'/g, "'\\''") + "'";
    }

    function getRemoteTarget(name) {
        const remote = String(selectedRemote || "local");
        if (!name)
            return remote + ":";
        return remote + ":" + name;
    }

    function setSelectedRemote(remoteName) {
        const next = String(remoteName || "local");
        if (selectedRemote === next)
            return;
        selectedRemote = next;
    }

    function buildInstanceId(remoteName, projectName, instanceName) {
        return [String(remoteName || "local"), String(projectName || "default"), String(instanceName || "")].join("\u001f");
    }

    function parseInstanceId(instanceId) {
        const parts = String(instanceId || "").split("\u001f");
        if (parts.length === 3) {
            return {
                remote: parts[0] || "local",
                project: parts[1] || "default",
                name: parts[2] || ""
            };
        }

        return {
            remote: "local",
            project: "default",
            name: String(instanceId || "")
        };
    }

    function buildProjectId(remoteName, projectName) {
        return [String(remoteName || "local"), String(projectName || "default")].join("\u001f");
    }

    function parseProjectId(projectId) {
        const parts = String(projectId || "").split("\u001f");
        if (parts.length === 2) {
            return {
                remote: parts[0] || "local",
                project: parts[1] || "default"
            };
        }

        return {
            remote: "local",
            project: String(projectId || "default")
        };
    }

    function loadSettings() {
        const load = key => PluginService.loadPluginData(pluginId, key) || defaults[key];
        debounceDelay = load("debounceDelay");
        incusBinary = load("incusBinary");
        terminalApp = load("terminalApp");
        shellPath = load("shellPath");
        selectedRemote = PluginService.loadPluginData(pluginId, "selectedRemote") || "local";

        refreshRemotes();
        refresh();
    }

    Component.onCompleted: {
        loadSettings();
        initialize();
    }

    Connections {
        target: PluginService
        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === root.pluginId)
                loadSettings();
        }
    }

    function getIncusEventCommand() {
        return [incusBinary, "monitor", getRemoteTarget(""), "--type=lifecycle", "--format=json", "--all-projects"];
    }

    onSelectedRemoteChanged: {
        PluginService.savePluginData(pluginId, "selectedRemote", selectedRemote);
        PluginService.setGlobalVar(pluginId, "selectedRemote", selectedRemote);
        refresh();
        eventsProcess.running = false;
        eventsProcess.command = getIncusEventCommand();
        eventsProcess.running = true;
    }

    onIncusBinaryChanged: {
        eventsProcess.running = false;
        eventsProcess.command = getIncusEventCommand();
        eventsProcess.running = true;
    }

    property var debounceTimer: Timer {
        interval: root.debounceDelay
        running: false
        repeat: false
        onTriggered: fetchInstances()
    }

    property var eventsProcess: Process {
        command: getIncusEventCommand()
        running: false

        stdout: SplitParser {
            onRead: data => {
                if (!data || !data.trim())
                    return;

                try {
                    const event = JSON.parse(data);
                    const action = event?.metadata?.action || event?.type || "lifecycle";
                    console.log(`IncusManager: Lifecycle event detected - ${action}`);
                } catch (e) {
                    console.error("IncusManager: Failed to parse lifecycle event:", e, data);
                }

                debounceTimer.restart();
            }
        }

        onRunningChanged: {
            if (!running) {
                console.log("IncusManager: Incus events process not running");
                restartTimer.start();
            }
        }
    }

    property var restartTimer: Timer {
        interval: 5000
        running: false
        repeat: false
        onTriggered: {
            if (incusAvailable) {
                console.log("IncusManager: Attempting to restart lifecycle listener...");
                eventsProcess.running = true;
            }
        }
    }

    property var multiRemoteRefreshTimer: Timer {
        interval: 15000
        running: root.incusAvailable && root.remoteOptions.length > 1
        repeat: true
        onTriggered: fetchInstances()
    }

    function initialize() {
        Proc.runCommand(`${pluginId}.systemdRunCheck`, ["which", "systemd-run"], (stdout, exitCode) => {
            systemdRunAvailable = exitCode === 0;
        }, 100);

        refreshRemotes();
        refresh();
        eventsProcess.running = true;
    }

    function refreshRemotes() {
        Proc.runCommand(`${pluginId}.incusRemotes`, [incusBinary, "remote", "list", "--format", "json"], (stdout, exitCode) => {
            if (exitCode !== 0) {
                remoteOptions = ["local"];
                PluginService.setGlobalVar(pluginId, "remoteOptions", remoteOptions);
                return;
            }

            try {
                const parsed = JSON.parse(stdout);
                const options = Object.keys(parsed)
                    .filter(name => {
                        const remote = parsed[name];
                        return remote && remote.Protocol === "incus";
                    })
                    .sort((a, b) => {
                if (a === "local")
                            return -1;
                        if (b === "local")
                            return 1;
                        return a.localeCompare(b);
                    });

                remoteOptions = options.length > 0 ? options : ["local"];
                PluginService.setGlobalVar(pluginId, "remoteOptions", remoteOptions);
                if (!remoteOptions.includes(selectedRemote))
                    selectedRemote = remoteOptions[0];
            } catch (e) {
                console.error("IncusManager: Failed to parse remote list output:", e);
                remoteOptions = ["local"];
                PluginService.setGlobalVar(pluginId, "remoteOptions", remoteOptions);
                selectedRemote = "local";
            }
        }, 100);
    }

    function refresh() {
        Proc.runCommand(`${pluginId}.incusCheck`, [incusBinary, "info", getRemoteTarget("")], (stdout, exitCode) => {
            root.incusAvailable = exitCode === 0;
            PluginService.setGlobalVar(pluginId, "incusAvailable", incusAvailable);
            PluginService.setGlobalVar(pluginId, "selectedRemote", selectedRemote);

            if (incusAvailable)
                fetchInstances();
            else
                updateData();
        }, 100);
    }

    function formatTypeLabel(type) {
        if (type === "virtual-machine")
            return "Virtual Machine";
        if (type === "container")
            return "Container";
        return String(type || "Instance");
    }

    function buildSecondaryText(instance, projectName) {
        const fromImage = instance.config?.["image.description"] || "";
        const description = instance.description || fromImage;
        const pieces = [];

        if (description)
            pieces.push(description);
        else
            pieces.push(formatTypeLabel(instance.type));

        if (projectName && projectName !== "default")
            pieces.push(`Project: ${projectName}`);

        return pieces.join(" • ");
    }

    function extractIPv4(instance) {
        const output = [];
        const network = instance.state?.network || {};

        for (const ifaceName in network) {
            const iface = network[ifaceName];
            const addresses = iface?.addresses || [];

            for (let i = 0; i < addresses.length; i += 1) {
                const address = addresses[i];
                if (address?.family === "inet" && address?.scope !== "link" && address?.address) {
                    output.push({
                        address: address.address,
                        interface: ifaceName
                    });
                }
            }
        }

        return output;
    }

    function fetchInstances() {
        Proc.runCommand(`${pluginId}.incusList`, [incusBinary, "list", getRemoteTarget(""), "--format", "json", "--all-projects"], (stdout, exitCode) => {
            if (exitCode !== 0) {
                updateData();
                return;
            }

            try {
                const remoteName = selectedRemote || "local";
                const instances = JSON.parse(stdout).map(instance => {
                    try {
                        const projectName = instance.project || "default";
                        const status = instance.status || instance.state?.status || "";
                        const state = String(status).toLowerCase();
                        const createdAt = new Date(instance.created_at || 0).getTime();
                        const lastUsedAt = new Date(instance.last_used_at || 0).getTime();
                        const lastActivity = Math.max(createdAt, lastUsedAt);

                        return {
                            id: buildInstanceId(remoteName, projectName, instance.name || ""),
                            name: instance.name || "",
                            remote: remoteName,
                            project: projectName,
                            status: status,
                            statusCode: instance.status_code || instance.state?.status_code || 0,
                            state: state,
                            type: instance.type || "container",
                            image: buildSecondaryText(instance, projectName),
                            isRunning: state === "running",
                            isFrozen: state === "frozen" || state === "paused",
                            isPaused: state === "frozen" || state === "paused",
                            created: instance.created_at || "",
                            lastActivity: lastActivity,
                            ipv4Addresses: extractIPv4(instance),
                            profiles: instance.profiles || []
                        };
                    } catch (e) {
                        console.error("IncusManager: Failed to parse instance data:", e, instance);
                        return null;
                    }
                }).filter(instance => instance !== null).sort((a, b) => {
                    const priority = {
                        running: 1,
                        frozen: 2,
                        paused: 2,
                        stopped: 3,
                        default: 4
                    };
                    const aPriority = priority[a.state] || priority.default;
                    const bPriority = priority[b.state] || priority.default;
                    if (aPriority !== bPriority)
                        return aPriority - bPriority;
                    if (a.lastActivity !== b.lastActivity)
                        return b.lastActivity - a.lastActivity;
                    return a.name.localeCompare(b.name);
                });

                const projectMap = {};
                instances.forEach(instance => {
                    const projectId = buildProjectId(instance.remote, instance.project);
                    if (!projectMap[projectId]) {
                        projectMap[projectId] = {
                            id: projectId,
                            remote: instance.remote,
                            projectName: instance.project,
                            name: instance.project,
                            instances: [],
                            runningCount: 0,
                            totalCount: 0,
                            typeSummary: {}
                        };
                    }

                    const project = projectMap[projectId];
                    project.instances.push(instance);
                    project.totalCount += 1;
                    project.typeSummary[instance.type] = (project.typeSummary[instance.type] || 0) + 1;
                    project.containerCount = project.typeSummary["container"] || 0;
                    project.vmCount = project.typeSummary["virtual-machine"] || 0;

                    if (instance.isRunning)
                        project.runningCount += 1;
                });

                updateData(
                    instances,
                    instances.filter(instance => instance.isRunning).length,
                    Object.values(projectMap).sort((a, b) => {
                        if (a.runningCount !== b.runningCount)
                            return b.runningCount - a.runningCount;
                        return a.projectName.localeCompare(b.projectName);
                    })
                );
            } catch (e) {
                console.error("IncusManager: Failed to parse incus list output:", e);
                updateData();
            }
        }, 100);
    }

    function updateData(instances = [], runningInstances = 0, projects = [], remoteGroups = []) {
        PluginService.setGlobalVar(pluginId, "instances", instances);
        PluginService.setGlobalVar(pluginId, "runningInstances", runningInstances);
        PluginService.setGlobalVar(pluginId, "projects", projects);
        PluginService.setGlobalVar(pluginId, "remoteGroups", remoteGroups);
    }

    function buildProjectInstanceLoop(projectName, action) {
        const parsed = parseProjectId(projectName);
        const qProject = shellEscape(parsed.project);
        const qBinary = shellEscape(incusBinary);
        const qRemote = shellEscape(getRemoteTarget(""));

        if (action === "logs") {
            return `for name in $(${qBinary} list ${qRemote} --project ${qProject} -f csv -c n); do printf '\\n===== %s =====\\n' "$name"; ${qBinary} --project ${qProject} info ${qRemote}"$name" --show-log; done`;
        }

        return `for name in $(${qBinary} list ${qRemote} --project ${qProject} -f csv -c n); do ${qBinary} --project ${qProject} ${action} ${qRemote}"$name"; done`;
    }

    function executeAction(nameOrId, projectOrAction, maybeAction) {
        const parsed = maybeAction === undefined
            ? parseInstanceId(nameOrId)
            : { name: String(nameOrId || ""), project: String(projectOrAction || "default") };
        const action = maybeAction === undefined ? projectOrAction : maybeAction;
        const commands = {
            start: [incusBinary, "--project", parsed.project, "start", getRemoteTarget(parsed.name)],
            stop: [incusBinary, "--project", parsed.project, "stop", getRemoteTarget(parsed.name)],
            restart: [incusBinary, "--project", parsed.project, "restart", getRemoteTarget(parsed.name)],
            pause: [incusBinary, "--project", parsed.project, "pause", getRemoteTarget(parsed.name)],
            resume: [incusBinary, "--project", parsed.project, "resume", getRemoteTarget(parsed.name)],
            unpause: [incusBinary, "--project", parsed.project, "resume", getRemoteTarget(parsed.name)]
        };

        if (!commands[action])
            return false;

        const cmdArray = systemdRunAvailable ? ["systemd-run", "--user", "--scope", "--", ...commands[action]] : commands[action];
        Quickshell.execDetached(cmdArray);
        Qt.callLater(() => root.refresh());
        return true;
    }

    function executeProjectAction(projectName, action) {
        if (!projectName) {
            console.error("IncusManager: Cannot execute project action without project name");
            return false;
        }

        if (action === "logs") {
            const loop = buildProjectInstanceLoop(projectName, action);
            Quickshell.execDetached(["sh", "-c", `${terminalApp} -e sh -lc ${shellEscape(loop)}`]);
            return true;
        }

        if (!["start", "stop", "restart"].includes(action))
            return false;

        const loop = buildProjectInstanceLoop(projectName, action);
        const cmd = ["sh", "-lc", loop];
        const cmdArray = systemdRunAvailable ? ["systemd-run", "--user", "--scope", "--", ...cmd] : cmd;
        Quickshell.execDetached(cmdArray);
        Qt.callLater(() => root.refresh());
        return true;
    }

    function openLogs(nameOrId, maybeProject) {
        const parsed = maybeProject === undefined
            ? parseInstanceId(nameOrId)
            : { name: String(nameOrId || ""), project: String(maybeProject || "default") };
        const cmd = `${terminalApp} -e ${incusBinary} --project ${shellEscape(parsed.project)} info ${shellEscape(getRemoteTarget(parsed.name))} --show-log`;
        Quickshell.execDetached(["sh", "-c", cmd]);
    }

    function openExec(nameOrId, maybeProject) {
        const parsed = maybeProject === undefined
            ? parseInstanceId(nameOrId)
            : { name: String(nameOrId || ""), project: String(maybeProject || "default"), remote: "local" };
        const cmd = `${terminalApp} -e ${incusBinary} --project ${shellEscape(parsed.project)} exec ${shellEscape(getRemoteTarget(parsed.name))} -- ${shellEscape(shellPath)}`;
        Quickshell.execDetached(["sh", "-c", cmd]);
    }
}
