import Foundation
import MultipeerConnectivity
import UIKit

/// Ölçüm telefonu ile ekran cihazları arasında yakın bağlantı (MultipeerConnectivity).
/// Aynı Wi-Fi ağı, cihazdan cihaza Wi-Fi ya da Bluetooth: iOS uygun olanı kendisi seçer.
/// Kimlik doğrulama (4 haneli kod) bu katmanda değil, Dart protokolünde yapılır; böylece Multipeer ve
/// laptop WebSocket bağlantısı aynı kurala tabi olur.
/// Olaylar (ana iş parçacığında): ["event": "found"|"lost"|"state"|"msg"|"error", "peer": anahtar, ...]
final class LinkService: NSObject, MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    static let serviceType = "spin-olcer"       // en fazla 15 karakter; Info.plist NSBonjourServices ile aynı
    var onEvent: (([String: Any]) -> Void)?

    private var me: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var keys = [MCPeerID: String]()      // eş -> kararlı olmayan anahtar (bu çalışma için)
    private var peers = [String: MCPeerID]()
    private var counter = 0
    private(set) var role = ""

    /// Cihaz adı kalıcı MCPeerID ile (Apple önerisi: her açılışta yeni kimlik oluşturma).
    private static func persistentPeer(name: String) -> MCPeerID {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "spin.peerID"), d.string(forKey: "spin.peerName") == name,
           let p = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: data) { return p }
        let p = MCPeerID(displayName: String(name.prefix(60)))
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: p, requiringSecureCoding: true) {
            d.set(data, forKey: "spin.peerID"); d.set(name, forKey: "spin.peerName") }
        return p
    }

    private func key(_ p: MCPeerID) -> String {
        if let k = keys[p] { return k }
        counter += 1; let k = "p\(counter)"; keys[p] = k; peers[k] = p; return k
    }

    private func emit(_ m: [String: Any]) { DispatchQueue.main.async { self.onEvent?(m) } }

    /// role: "measure" (yayın yapar, davet kabul eder) ya da "display" (arar, davet eder).
    func start(role: String, name: String) {
        stop()
        self.role = role
        let id = LinkService.persistentPeer(name: name)
        me = id
        let s = MCSession(peer: id, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        session = s
        if role == "measure" {
            let a = MCNearbyServiceAdvertiser(peer: id, discoveryInfo: ["role": "measure", "proto": "1"], serviceType: LinkService.serviceType)
            a.delegate = self; a.startAdvertisingPeer(); advertiser = a
        } else {
            let b = MCNearbyServiceBrowser(peer: id, serviceType: LinkService.serviceType)
            b.delegate = self; b.startBrowsingForPeers(); browser = b
        }
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        session?.disconnect(); session = nil
        keys.removeAll(); peers.removeAll()
    }

    /// Ekran cihazı: bulunan ölçüm telefonuna bağlan.
    func invite(_ peerKey: String) -> Bool {
        guard let p = peers[peerKey], let s = session, let b = browser else { return false }
        b.invitePeer(p, to: s, withContext: nil, timeout: 20)
        return true
    }

    /// Belirli eşe ya da (peerKey nil) tüm bağlı eşlere metin gönder. Dönüş: gönderilen eş sayısı.
    @discardableResult
    func send(_ text: String, to peerKey: String?) -> Int {
        guard let s = session, let data = text.data(using: .utf8) else { return 0 }
        let targets: [MCPeerID]
        if let k = peerKey { guard let p = peers[k], s.connectedPeers.contains(p) else { return 0 }; targets = [p] }
        else { targets = s.connectedPeers }
        guard !targets.isEmpty else { return 0 }
        do { try s.send(data, toPeers: targets, with: .reliable); return targets.count }
        catch { emit(["event": "error", "message": "Gönderilemedi: \(error.localizedDescription)"]); return 0 }
    }

    func disconnect(_ peerKey: String) {
        // MCSession tek eşi koparmayı desteklemez; ölçüm tarafında yanlış kodlu eşlere veri hiç gönderilmez.
        _ = peerKey
    }

    // MARK: MCSessionDelegate (arka plan kuyruğunda çağrılır)
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let st: String
        switch state { case .connected: st = "connected"; case .connecting: st = "connecting"; default: st = "disconnected" }
        DispatchQueue.main.async { self.onEvent?(["event": "state", "peer": self.key(peerID), "name": peerID.displayName, "state": st]) }
    }
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async { self.onEvent?(["event": "msg", "peer": self.key(peerID), "data": text]) }
    }
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
    func session(_ session: MCSession, didReceiveCertificate certificate: [Any]?, fromPeer peerID: MCPeerID, certificateHandler: @escaping (Bool) -> Void) {
        certificateHandler(true)
    }

    // MARK: Advertiser
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        DispatchQueue.main.async { invitationHandler(self.session != nil, self.session) }
    }
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        emit(["event": "error", "message": "Yayın başlatılamadı. Ayarlar › Gizlilik ve Güvenlik › Yerel Ağ iznini aç. (\(error.localizedDescription))", "code": "localNetwork"])
    }

    // MARK: Browser
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard info?["role"] == "measure" else { return }
        DispatchQueue.main.async { self.onEvent?(["event": "found", "peer": self.key(peerID), "name": peerID.displayName, "proto": info?["proto"] ?? ""]) }
    }
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { self.onEvent?(["event": "lost", "peer": self.key(peerID), "name": peerID.displayName]) }
    }
    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        emit(["event": "error", "message": "Arama başlatılamadı. Ayarlar › Gizlilik ve Güvenlik › Yerel Ağ iznini aç. (\(error.localizedDescription))", "code": "localNetwork"])
    }
}
