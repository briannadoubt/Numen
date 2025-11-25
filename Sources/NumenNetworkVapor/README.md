# Vapor WebSocket Transport

Adds a Vapor-backed WebSocket implementation of `NetworkTransport` used by the headless server path.

## TLS
- Configure via `VaporWebSocketSecurity(tls: VaporWebSocketTLSConfiguration(...))`.
- Set `requiresTLS: true` to force TLS; provide `certificatePath`/`privateKeyPath` for servers and `caCertificatePath` for custom roots.
- `verifyHost` defaults to `true`; set to `false` for internal/self-signed testing only.

## Auth Hooks
- Supply `authValidator: (IncomingRequestMetadata) async throws -> Void` on `VaporWebSocketSecurity`.
- Validator runs before the server accepts a WebSocket and can throw to reject; the transport publishes `.disconnected(.authenticationFailed)`.
- Client headers can be set with `outgoingHeaders` and are forwarded on connection attempts.

## Failure Mapping
- TLS handshake/config errors surface as `.tlsFailure`.
- Auth rejection surfaces as `.authenticationFailed`.
- Decode errors trigger `.disconnect` and close the socket.
