import Foundation
import NIOSSL
import NumenNetwork

public struct VaporWebSocketTLSConfiguration: Sendable {
    public var requiresTLS: Bool
    public var certificatePath: String?
    public var privateKeyPath: String?
    public var caCertificatePath: String?
    public var verifyHost: Bool

    public init(
        requiresTLS: Bool = false,
        certificatePath: String? = nil,
        privateKeyPath: String? = nil,
        caCertificatePath: String? = nil,
        verifyHost: Bool = true
    ) {
        self.requiresTLS = requiresTLS
        self.certificatePath = certificatePath
        self.privateKeyPath = privateKeyPath
        self.caCertificatePath = caCertificatePath
        self.verifyHost = verifyHost
    }

    enum TLSConfigurationError: Error {
        case missingCertificateOrKey
    }

    func makeServerTLSConfiguration() throws -> TLSConfiguration? {
        guard requiresTLS || certificatePath != nil || privateKeyPath != nil || caCertificatePath != nil else {
            return nil
        }
        var certificates: [NIOSSLCertificate] = []
        if let certificatePath {
            certificates = try NIOSSLCertificate.fromPEMFile(certificatePath)
        }

        var privateKey: NIOSSLPrivateKey?
        if let privateKeyPath {
            privateKey = try NIOSSLPrivateKey(file: privateKeyPath, format: .pem)
        }

        guard let privateKey, certificates.isEmpty == false else {
            throw TLSConfigurationError.missingCertificateOrKey
        }

        var trustRoots: NIOSSLTrustRoots = .default
        if let caCertificatePath {
            trustRoots = .file(caCertificatePath)
        }

        var config = TLSConfiguration.makeServerConfiguration(
            certificateChain: certificates.map { .certificate($0) },
            privateKey: .privateKey(privateKey)
        )
        config.trustRoots = trustRoots
        // Server-side TLS should not require client certificates unless explicitly provided by the caller.
        config.certificateVerification = .none
        return config
    }

    func makeClientTLSConfiguration() throws -> TLSConfiguration? {
        guard requiresTLS || caCertificatePath != nil else { return nil }
        var config = TLSConfiguration.makeClientConfiguration()
        if let caCertificatePath {
            config.trustRoots = .file(caCertificatePath)
        }
        config.certificateVerification = verifyHost ? .fullVerification : .none
        return config
    }
}

public struct VaporWebSocketSecurity: Sendable {
    public struct IncomingRequestMetadata: Sendable, Equatable {
        public var headers: [String: String]
        public var path: String
        public var peerDescription: String?

        public init(headers: [String: String], path: String, peerDescription: String?) {
            self.headers = headers
            self.path = path
            self.peerDescription = peerDescription
        }
    }

    public typealias AuthValidator = @Sendable (IncomingRequestMetadata) async throws -> Void

    public var tls: VaporWebSocketTLSConfiguration
    public var authValidator: AuthValidator?
    public var outgoingHeaders: [String: String]

    public init(
        tls: VaporWebSocketTLSConfiguration = VaporWebSocketTLSConfiguration(),
        authValidator: AuthValidator? = nil,
        outgoingHeaders: [String: String] = [:]
    ) {
        self.tls = tls
        self.authValidator = authValidator
        self.outgoingHeaders = outgoingHeaders
    }
}
