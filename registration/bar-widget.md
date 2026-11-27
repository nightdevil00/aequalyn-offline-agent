# Bar icon (toggle)

Ships `plugins/localLLM/widgets/LocalLLMButton.qml`. Install it where the bar
reads widgets, e.g. copy to `~/.config/quickshell/plugins/bar/widgets/`, then:

1. `plugins/bar/widgets/Widgets.js`
   - `files`: `localllm: "LocalLLMButton.qml"`
   - `plugins`: `localllm: "localLLM"`   (hidden while the plugin is off)
2. `settings/AequalynSettings.qml`
   - `barRight` += `"localllm"`; `widgetLabels` += `localllm: "Local LLM"`
3. `~/.config/aequalyn/settings.json`
   - `appearance.barRight` += `"localllm"`; `appearance.pluginOrder` += `"localllm"`
4. `aequalyn-shell-restart`

The icon (nf-md-robot) calls `KitHost.get("localLLM").toggle()`; it highlights
while the app window is open. Same as `Super + Shift + A` / `qs ipc call
localLLM toggle`. The widget references my plugin, which must be registered
(`Plugins.js` + `PluginInfo.js`, id `localLLM`).
