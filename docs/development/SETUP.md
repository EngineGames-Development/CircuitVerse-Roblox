# Development setup

1. Rojo 7.7.1: `tools/bin/rojo.exe` (gitignored) or `rokit install` (see rokit.toml). Studio plugin: `rojo plugin install`.
2. `rojo serve default.project.json` → Studio: Plugins → Rojo → Connect.
3. Lighting.Technology = Future (Properties panel; not scriptable).
4. Build world: `require(game.ServerStorage.CircuitVerseBuilders:Clone().World).Build()`.
5. Tests: `require(game.ServerStorage.CircuitVerseTests:Clone().TestRunner).RunAll()`.
6. Blender kit: `blender --background --python tools/blender/build_assets.py`.
7. Studio MCP permissions used: Network (none required with Rojo), asset:read/write + upload folder
   `assets/blender/export`, Save & load data scopes + Studio API access for DataStores.
