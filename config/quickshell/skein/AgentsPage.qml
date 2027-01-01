import QtQuick
import Quickshell
import Quickshell.Io
import "AgentUsage.js" as Usage

// Settings > Agents: the switch for Skein's AI integration and, with it on, the default coding agent, the
// installed agents and each agent's rate limits and token usage. The list of agents and what is installed
// come from skein-core, as does usage, which is the same data as the bar's agents panel.
SettingsPage {
  id: root

  readonly property var sys: backend?.sysState ?? ({})
  property var providers: []
  property bool usageFailed: false
  property var agents: []
  property bool agentsFailed: false
  // "unknown" counts as installed: it is a script that downloads the agent when it starts
  readonly property var installed: agents.filter(a => a.installed !== "no")
  readonly property var missing: agents.filter(a => a.installed === "no")
  property real now: Date.now()

  function formatTokens(tokens: real): string {
    if (tokens >= 1e9) {
      return `${(tokens / 1e9).toFixed(1)}B`;
    }
    if (tokens >= 1e6) {
      return `${(tokens / 1e6).toFixed(1)}M`;
    }
    if (tokens >= 1e3) {
      return `${(tokens / 1e3).toFixed(1)}K`;
    }
    return `${tokens}`;
  }

  function formatReset(epoch: real): string {
    const minutes = Math.max(0, Math.round((epoch * 1000 - now) / 60000));
    const days = Math.floor(minutes / 1440);
    const hours = Math.floor((minutes % 1440) / 60);
    if (days > 0) {
      return `Resets in ${days}d ${hours}h`;
    }
    return hours > 0 ? `Resets in ${hours}h ${minutes % 60}m` : `Resets in ${minutes}m`;
  }

  function limitColor(percent: real): color {
    return percent >= 95 ? Skein.alert : (percent >= 80 ? Skein.warning : Skein.accent);
  }

  function refresh(): void {
    if (Skein.ai && !load.running) {
      load.running = true;
    }
  }

  // Not on the timer once there is a list: skein-core starts Claude to ask its version
  function loadAgents(): void {
    if (Skein.ai && !list.running) {
      list.running = true;
    }
  }

  function details(agent: var): string {
    const by = ({
        nix: "installed with Nix",
        mise: "installed with mise",
        homebrew: "installed with Homebrew",
        self: "installed in your home folder",
        script: "downloaded when it starts",
        unknown: "installed by the system"
      })[agent.managed_by];
    const version = agent.version ? `Version ${agent.version}` : "Version not known";
    const text = by ? `${version}, ${by}` : version;
    return agent.signed_in === "no" ? `${text}. Not signed in` : text;
  }

  // Start, sign in, install, update or remove. The terminal launcher hands its arguments to a shell, so only an
  // id from the list that is a plain word gets that far.
  function act(verb: string, id: string): void {
    if (!agents.some(a => a.id === id) || !/^[a-z0-9-]+$/.test(id)) {
      return;
    }
    const libexec = `${Skein.skeinPath}/libexec`;
    backend.external(verb === "start" ? [`${libexec}/skein-agent`, "--agent", id] : [`${libexec}/skein-launch-floating-terminal-with-presentation`, `${libexec}/skein-agent-core`, verb, id], false);
  }

  Component.onCompleted: {
    refresh();
    loadAgents();
  }

  Connections {
    target: Skein

    function onAiChanged(): void {
      if (!Skein.ai) {
        root.agents = [];
        root.agentsFailed = false;
        root.usageFailed = false;
      }
      root.refresh();
      root.loadAgents();
    }
  }

  Process {
    id: list

    command: [`${Skein.skeinPath}/libexec/skein-agent-core`, "agents", "--all", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!Skein.ai) {
          return;
        }
        try {
          const agents = JSON.parse(text.trim());
          root.agentsFailed = !(Array.isArray(agents) && agents.length > 0);
          root.agents = root.agentsFailed ? [] : agents;
        } catch (e) {
          root.agentsFailed = true;
          root.agents = [];
        }
      }
    }
  }

  Process {
    id: load

    command: [`${Skein.skeinPath}/libexec/skein-agent-core`, "usage", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.providers = JSON.parse(text.trim());
          root.usageFailed = false;
        } catch (e) {
          root.usageFailed = true;
        }
        root.now = Date.now();
      }
    }
  }

  Timer {
    interval: 60000
    running: Skein.ai
    repeat: true
    onTriggered: {
      root.refresh();
      if (root.agents.length === 0) {
        root.loadAgents();
      }
    }
  }

  SettingsSection {
    title: "AI integration"

    SwitchRow {
      label: "Enable Skein AI integration"
      description: "On: the Agents panel, its shortcut and usage, Skein's skills for your agents, and a diagnosis when a program crashes. It does not choose, install or sign in to an agent.\nOff: all of that is hidden and stopped. Your agents stay installed, and their settings, logins, skills and your choices here are kept."
      checked: Skein.ai
      onToggled: value => root.backend.run("skein-ai", [value ? "on" : "off"])
    }
  }

  SettingsSection {
    title: "Default agent"
    visible: Skein.ai

    ComboRow {
      label: "Coding agent"
      description: root.agentsFailed ? "The list of agents is not available. Build Skein's program for agents with: skein-exec skein-core-build" : "What the agent shortcut opens. Choosing one installs and starts nothing."
      // The chosen one stays listed when it is gone, so that its name still shows
      options: [
        {
          label: "None",
          value: "none"
        }
      ].concat(root.agents.filter(a => a.installed !== "no" || a.id === root.sys.agent).map(a => ({
            label: a.installed === "no" ? `${a.name} (not installed)` : (a.installed === "unknown" ? `${a.name} (downloads when it starts)` : a.name),
            value: a.id
          })))
      current: root.sys.agent || "none"
      onChosen: value => root.backend.set("agent", value === "none" ? "" : value, "skein-default-agent", [value])
    }
  }

  SettingsSection {
    title: "Crash help"
    visible: Skein.ai

    SwitchRow {
      label: "Crash capture"
      description: "Offer a diagnosis by your agent when a program crashes"
      checked: root.sys.crashCapture ?? true
      onToggled: value => root.backend.set("crashCapture", value, "skein-toggle-crash-capture")
    }
  }

  SettingsSection {
    title: "Installed agents"
    // Hidden until there is a list, so that nothing is said to be missing while it loads
    visible: Skein.ai && root.agents.length > 0

    Repeater {
      model: root.installed

      SettingsRow {
        id: agentRow

        required property var modelData

        label: modelData.name
        description: root.details(modelData)

        Row {
          spacing: 6

          SmallButton {
            visible: agentRow.modelData.signed_in === "no"
            text: "Sign in"
            onClicked: root.act("login", agentRow.modelData.id)
          }

          SmallButton {
            text: "Start"
            onClicked: root.act("start", agentRow.modelData.id)
          }

          SmallButton {
            text: "Update"
            onClicked: root.act("update", agentRow.modelData.id)
          }

          SmallButton {
            text: "Remove"
            onClicked: root.act("remove", agentRow.modelData.id)
          }
        }
      }
    }

    SettingsRow {
      visible: root.installed.length === 0
      label: "No agent is installed"
      description: "Install one with the row below."
    }

    ComboRow {
      visible: root.missing.length > 0
      label: "Install an agent"
      emptyLabel: "Choose…"
      options: root.missing.map(a => ({
            label: a.name,
            value: a.id
          }))
      onChosen: value => root.act("install", value)
    }
  }

  SettingsSection {
    title: "Claude Code limits"
    visible: Skein.ai && root.providers.some(p => p.id === "claude")

    SwitchRow {
      label: "Track session and weekly limits"
      description: "Claude Code only reports them to its status line, so Skein hooks into it. Your own status line keeps working."
      checked: root.sys.claudeHook ?? false
      onToggled: value => {
        root.backend.set("claudeHook", value, "agents/skein-agents-setup", value ? ["claude"] : ["claude", "--remove"]);
      }
    }
  }

  SettingsSection {
    title: "Usage"
    visible: Skein.ai && root.usageFailed

    SettingsRow {
      label: "Usage is not available"
      description: "Build Skein's program for agents with: skein-exec skein-core-build"
    }
  }

  Repeater {
    model: Skein.ai ? root.providers : []

    Column {
      id: provider

      required property var modelData

      width: root.width - 12
      spacing: 6

      SettingsSection {
        title: provider.modelData.plan ? `${provider.modelData.name} · ${provider.modelData.plan}` : provider.modelData.name

        Repeater {
          model: provider.modelData.limits

          SettingsRow {
            required property var modelData

            label: Usage.limitLabel(modelData.window_minutes)
            description: root.formatReset(modelData.resets_at)

            Row {
              spacing: Skein.spaceS

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(200 * Skein.textScale)
                height: 6
                radius: height / 2
                color: Skein.track

                Rectangle {
                  width: parent.width * Math.max(0, Math.min(1, modelData.used_percent / 100))
                  height: parent.height
                  radius: height / 2
                  color: root.limitColor(modelData.used_percent)
                }
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(40 * Skein.textScale)
                horizontalAlignment: Text.AlignRight
                text: `${Math.round(modelData.used_percent)}%`
                color: Skein.foreground
                font.family: Skein.fontFamily
                font.pointSize: Skein.textBody
              }
            }
          }
        }

        SettingsRow {
          visible: provider.modelData.limits.length === 0
          label: "Limits"
          description: Usage.limitsNote(provider.modelData) || "This agent doesn't report limits"
        }
      }

      SettingsSection {
        title: `${provider.modelData.name} tokens`

        SettingsRow {
          visible: provider.modelData.days === null
          label: "Usage"
          description: Usage.usageNote(provider.modelData)
        }

        Repeater {
          model: provider.modelData.days

          SettingsRow {
            required property var modelData

            label: Usage.dayLabel(modelData.date)
            implicitHeight: Math.round(36 * Skein.textScale)

            Text {
              width: Math.round(70 * Skein.textScale)
              horizontalAlignment: Text.AlignRight
              text: root.formatTokens(modelData.tokens)
              color: Usage.isToday(modelData.date) ? Skein.foreground : Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
              font.weight: Usage.isToday(modelData.date) ? Font.Medium : Font.Normal
            }
          }
        }

        Repeater {
          model: provider.modelData.models

          SettingsRow {
            required property var modelData

            label: Usage.modelName(modelData.name)
            description: "Last 7 days"

            Text {
              text: root.formatTokens(modelData.tokens)
              color: Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
            }
          }
        }
      }
    }
  }
}
