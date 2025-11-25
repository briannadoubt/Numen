# NumenServer

Headless executable that boots `NumenEngine` in dedicated-server mode with optional CLI overrides.

## Building & Running
- macOS (native): `make ACTION=run TARGET=NumenServer`
- Linux (container/VM): `make ACTION=run TARGET=NumenServer PLATFORM=linux`
- Direct SwiftPM: `swift run --disable-sandbox --target NumenServer -- --tick-rate 30 --commands udp://0.0.0.0:9700`

## Configuration
- Default config: `EngineConfiguration.defaultDedicatedServer` (renderer + prediction disabled).
- Provide a JSON config: `--config path/to/config.json`
- Override on the CLI:
  - `--tick-rate <hz>`
  - `--commands <endpoint>`
  - `--snapshots <endpoint>`
  - `--time-sync <endpoint>`
  - `--log-level trace|debug|info|warning|error|silent`
- Endpoints accept `udp://host:port`, `tcp://host:port`, `ws://host:port/path`, or `host:port` (defaults to UDP).

### Sample config
```json
{
  "simulation": {"ticksPerSecond": 30, "interpolationDelayTicks": 0, "maxStepBatchesPerFrame": 4, "jitterBufferTicks": 6},
  "prediction": {"isPredictionEnabled": false, "allowsStateReconciliation": false, "maxPredictionTicks": 0, "reconciliationLookbackTicks": 0, "correctionSmoothingTicks": 0, "correctionPositionThreshold": 0.0},
  "networking": {
    "authorityMode": "dedicatedServer",
    "commandEndpoint": {"host": "0.0.0.0", "port": 9700, "transport": "udp"},
    "snapshotEndpoint": {"host": "0.0.0.0", "port": 9701, "transport": "udp"},
    "timeSyncEndpoint": {"host": "0.0.0.0", "port": 9702, "transport": "udp"},
    "autoConnect": true,
    "supportsPeerToPeerFallback": false,
    "snapshotBroadcast": {"maxBytesPerTick": 65536}
  },
  "renderer": {"isRendererEnabled": false, "automaticallyCreatesDefaultScene": false, "interpolationDelayTicks": 0, "callbackDispatch": "detached"},
  "debug": {"logVerbosity": "info", "enableDeterminismChecks": true, "enableNetworkTracing": true, "enableRuntimeMetrics": true}
}
```

## Deployment snippets

### systemd (Linux)
`/etc/systemd/system/numen-server.service`
```ini
[Unit]
Description=Numen dedicated server
After=network.target

[Service]
Type=simple
User=numen
WorkingDirectory=/opt/numen
ExecStart=/opt/numen/.build/release/NumenServer --config /opt/numen/config/server.json
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

### launchd (macOS)
`~/Library/LaunchAgents/com.numen.server.plist`
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key><string>com.numen.server</string>
    <key>ProgramArguments</key>
    <array>
      <string>/usr/local/bin/NumenServer</string>
      <string>--config</string>
      <string>/usr/local/etc/numen/server.json</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>/tmp/numen-server.log</string>
    <key>StandardErrorPath</key><string>/tmp/numen-server.err</string>
  </dict>
</plist>
```

Reload after updates:
- systemd: `sudo systemctl daemon-reload && sudo systemctl restart numen-server`
- launchd: `launchctl unload ~/Library/LaunchAgents/com.numen.server.plist && launchctl load ~/Library/LaunchAgents/com.numen.server.plist`

## Tick loop parity & headless tuning
- `NumenServer` runs the same tick scheduler as the host-authority path in `EngineConfiguration.defaultDesktop`; only the config differs (renderer/prediction disabled, lower default tick rate). The runtime’s `runTestFrames` helper is used by parity tests to ensure scheduling shape stays aligned.
- Headless metrics: with `debug.enableRuntimeMetrics = true` (default for dedicated servers), the server logs aggregated tick-loop metrics every 5s under the `NumenServer.TickLoop` logger—no UI hooks required.
- For Linux pinning, use `taskset` to keep the event loop on specific cores: `taskset -c 0-3 /opt/numen/.build/release/NumenServer ...`. On macOS, prefer `launchd` `LimitLoadToSessionType` + `LowPriorityIO` keys instead of custom threads.
- Keep renderer disabled on headless nodes to avoid scheduling variance; use consistent `ticksPerSecond` across host/server during load tests when comparing cadence.

## Headless testing harness
- Run deterministic server sims in CI: `make ACTION=test TARGET=NumenServerHarness` (or `swift test --filter NumenServerHarness`).
- Local load sweeps: set `NUMEN_HARNESS_TICKS=<frames>` to lengthen the scripted run (default 10). Example: `NUMEN_HARNESS_TICKS=240 make ACTION=test TARGET=NumenServerHarness`.
- Network trace capture: set `NUMEN_HARNESS_TRACE_PATH=/tmp/numen-trace.json` to emit renderer frames, diagnostics snapshots, and loop metrics for post-run diffing.
- The harness seeds a single dedicated-server engine with recorded keyboard inputs (W/W/D/D) and asserts snapshot+delta parity across runs while logging tick duration + resident memory. Extend the script locally by editing `HeadlessServerHarness.CommandScript.baseline()` in `Tests/NumenServerHarness`.
