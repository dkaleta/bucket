import CryptoKit
import Foundation
@preconcurrency import Matter
import MatterSupport
import Security

final class FabricSigner: NSObject, MTRKeypair {
    private let signingKey: P256.Signing.PrivateKey
    private let publicPart: SecKey
    init(privateKey: Data) throws {
        signingKey = try P256.Signing.PrivateKey(rawRepresentation: privateKey)
        let attrs = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPublic]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(signingKey.publicKey.x963Representation as CFData, attrs as CFDictionary, &error) else {
            throw error!.takeRetainedValue()
        }
        publicPart = key
    }
    func copyPublicKey() -> SecKey { publicPart }
    func signMessageECDSA_DER(_ message: Data) -> Data {
        (try? signingKey.signature(for: message).derRepresentation) ?? Data()
    }
}

@MainActor final class MatterController {
    let storage = FabricStorage()
    private var active: MTRDeviceController?
    // App-local fabric with a single accessory. Node 1 is reserved for this controller.
    let socket: NSNumber = 2

    func start() throws -> MTRDeviceController {
        if let active { return active }
        let factory = MTRDeviceControllerFactory.sharedInstance()
        let params = MTRDeviceControllerFactoryParams(storage: storage)
        guard let url = Bundle.module.url(forResource: "ProductionRoots", withExtension: "pem") else {
            throw DiagnosticError("Missing commissioning trust roots.")
        }
        let pem = try String(contentsOf: url, encoding: .utf8)
        params.productAttestationAuthorityCertificates = try pem.components(separatedBy: "-----END CERTIFICATE-----")
            .compactMap { block in
                guard let start = block.range(of: "-----BEGIN CERTIFICATE-----") else { return nil }
                guard let der = Data(base64Encoded: String(block[start.upperBound...]), options: .ignoreUnknownCharacters),
                      SecCertificateCreateWithData(nil, der as CFData) != nil else { throw DiagnosticError("Invalid attestation root.") }
                return der
            }
        try factory.start(params)
        guard let fabrics = factory.knownFabrics else { throw DiagnosticError("Cannot load the controller's fabric table.") }
        let identity: Data
        if let saved = try storage.read("identity") {
            identity = saved
        } else {
            guard fabrics.isEmpty else { throw DiagnosticError("Existing fabric has no signing identity in Keychain.") }
            let ipk = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
            identity = ipk + P256.Signing.PrivateKey().rawRepresentation
            try storage.put(identity, key: "identity")
        }
        guard identity.count == 48 else { throw DiagnosticError("Invalid Keychain fabric identity.") }
        let signer = try FabricSigner(privateKey: Data(identity.suffix(32)))
        let setup = MTRDeviceControllerStartupParams(ipk: identity.prefix(16), fabricID: 1, nocSigner: signer)
        if fabrics.isEmpty {
            setup.rootCertificate = try storage.read("restoredRoot")
            setup.vendorID = 0xfff1 // CSA test vendor for this local diagnostic controller
            setup.nodeID = 1
            active = try factory.createController(onNewFabric: setup)
        } else {
            active = try factory.createController(onExistingFabric: setup)
        }
        return active!
    }
}

@MainActor final class MatterDeviceCommissioner: NSObject, @preconcurrency MTRDeviceControllerDelegate {
    private var completion: CheckedContinuation<Void, Error>?
    private var node: NSNumber = 2

    func pair(_ code: String, controller: MTRDeviceController, node: NSNumber) async throws {
        guard completion == nil, let payload = MTRSetupPayload(payload: code.filter { !$0.isWhitespace && $0 != "-" }) else {
            throw DiagnosticError("Enter the secondary pairing code from Apple Home.")
        }
        self.node = node
        controller.add(self, queue: .main)
        defer { controller.remove(self) }
        try await withCheckedThrowingContinuation { continuation in
            completion = continuation
            do { try controller.setupCommissioningSession(with: payload, newNodeID: node) }
            catch { finish(error) }
        }
    }
    func controller(_ controller: MTRDeviceController, commissioningSessionEstablishmentDone error: Error?) {
        if let error { finish(error); return }
        do { try controller.commissionNode(withID: node, commissioningParams: MTRCommissioningParameters()) }
        catch { finish(error) }
    }
    func controller(_ controller: MTRDeviceController, commissioningComplete error: Error?, nodeID: NSNumber?) {
        finish(error ?? (nodeID == node ? nil : DiagnosticError("Unexpected commissioned node identifier.")))
    }
    private func finish(_ error: Error?) {
        if let error { completion?.resume(throwing: error) } else { completion?.resume() }
        completion = nil
    }
}
