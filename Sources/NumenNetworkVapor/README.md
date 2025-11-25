# Vapor WebSocket Transport

Vapor + NIO-backed implementation of `NetworkTransport`, intended for the headless `NumenServer` path and other server-side deployments that need WebSocket reachability.

## Quick Start
- **NumenServer CLI:** pass WebSocket endpoints; the bootstrap that maps `NetworkEndpoint.transport == .webSocket` should instantiate `VaporWebSocketTransport`:
  - `swift run --disable-sandbox --target NumenServer -- --commands ws://0.0.0.0:9700/ws --snapshots ws://0.0.0.0:9701/ws --time-sync ws://0.0.0.0:9702/ws --log-level info`
- **Programmatic host:**
  ```swift
  import Vapor
  import NumenNetworkVapor

  let security = VaporWebSocketSecurity(
      tls: .init(requiresTLS: true, certificatePath: "/etc/ssl/certs/numen.crt", privateKeyPath: "/etc/ssl/private/numen.key"),
      authValidator: { metadata in
          guard metadata.headers["Authorization"] == "Bearer $TOKEN" else { throw Abort(.unauthorized) }
      }
  )

  let transport = VaporWebSocketTransport(
      configuration: .init(role: .host, localPeer: NetworkPeer(label: "authority")),
      mode: .server(host: "0.0.0.0", port: 9700, path: "/ws"),
      security: security
  )
  await transport.setEventHandler(runtime.handleNetworkEvent)
  await transport.connect()
  ```

## Configuration Surfaces
- **Engine JSON / CLI:** `NetworkEndpoint` accepts `ws://` and `wss://` schemes; `wss` sets `usesTLS = true` and preserves the path. Example JSON fragment: `{"host":"0.0.0.0","port":9700,"transport":"webSocket","usesTLS":true,"path":"/ws"}`. CLI mirrors this: `--commands wss://game.example.com:443/ws`.
- **Security + headers:** provide `VaporWebSocketSecurity` when constructing the transport. Clients attach outgoing auth headers via `outgoingHeaders`; servers attach validators via `authValidator`.
- **Paths:** the `path` component must match on both sides (e.g., `/ws`); omit for root.

## TLS Setup (macOS/Linux)
- **Recommended: terminate TLS at the edge** (nginx/Caddy/ALB) and run the transport on `ws://127.0.0.1:<port>` behind the proxy. Sample nginx block:
  ```nginx
  server {
    listen 443 ssl;
    server_name game.example.com;
    ssl_certificate /etc/letsencrypt/live/game.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/game.example.com/privkey.pem;

    location /ws {
      proxy_http_version 1.1;
      proxy_set_header Upgrade $http_upgrade;
      proxy_set_header Connection "Upgrade";
      proxy_pass http://127.0.0.1:9700;
    }
  }
  ```
- **Direct TLS from the transport:** set `requiresTLS: true`, `certificatePath`, and `privateKeyPath`. For a local self-signed pair: `openssl req -x509 -newkey rsa:2048 -keyout /tmp/numen.key -out /tmp/numen.crt -days 365 -nodes -subj "/CN=localhost"` then point the fields at those files. Add `caCertificatePath` on clients that need to trust a custom CA and leave `verifyHost = true` in production.

## Auth Hooks
- Register `authValidator` on the server to gate WebSocket upgrades. It receives headers, the request path, and peer description. Throwing rejects the handshake and emits `.authenticationFailed` to the runtime.
- Set `outgoingHeaders` on clients to forward `Authorization`, `X-Session`, or short-lived bearer tokens. Prefer header-based tokens over query params to keep URLs clean in logs.

## Scaling & Backpressure
- The transport limits concurrent sends with a 32-permit async semaphore; combine this with runtime caps such as `NetworkConfiguration.SnapshotBroadcastConfiguration.maxBytesPerTick` to keep per-client throughput bounded.
- Bind each endpoint to its own port (`9700` commands, `9701` snapshots, `9702` time-sync) to simplify firewall rules and load-balancer health checks. Keep paths stable (`/ws`) so reverse proxies can route without regexes.
- Use `--log-level` (CLI) or `debug.logVerbosity`/`debug.enableRuntimeMetrics` in the JSON config to surface traffic/memory/latency signals alongside your system logs.
- For multi-instance deployments, place `NumenServer` behind an L4/L7 balancer with sticky sessions per match ID; Vapor runs in a single process with a multi-threaded event loop, so scale by adding processes/hosts and pinning each to available cores. Raise file-descriptor limits (`LimitNOFILE=65535`) when expecting many clients.

## Service Definitions
- **systemd (Linux):**
  ```ini
  [Unit]
  Description=Numen Vapor WebSocket transport
  After=network.target

  [Service]
  Type=simple
  User=numen
  WorkingDirectory=/opt/numen
  ExecStart=/opt/numen/.build/release/NumenServer \
    --commands ws://127.0.0.1:9700/ws \
    --snapshots ws://127.0.0.1:9701/ws \
    --time-sync ws://127.0.0.1:9702/ws
  Restart=on-failure
  LimitNOFILE=65535

  [Install]
  WantedBy=multi-user.target
  ```
- **launchd (macOS):**
  ```xml
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
    <dict>
      <key>Label</key><string>com.numen.websocket</string>
      <key>ProgramArguments</key>
      <array>
        <string>/usr/local/bin/NumenServer</string>
        <string>--commands</string><string>ws://127.0.0.1:9700/ws</string>
        <string>--snapshots</string><string>ws://127.0.0.1:9701/ws</string>
        <string>--time-sync</string><string>ws://127.0.0.1:9702/ws</string>
      </array>
      <key>RunAtLoad</key><true/>
      <key>KeepAlive</key><true/>
      <key>StandardOutPath</key><string>/tmp/numen-ws.log</string>
      <key>StandardErrorPath</key><string>/tmp/numen-ws.err</string>
    </dict>
  </plist>
  ```

## Failure Mapping
- TLS handshake/config errors surface as `.tlsFailure`.
- Auth rejection surfaces as `.authenticationFailed`.
- Decode errors trigger `.disconnect` and close the socket.
