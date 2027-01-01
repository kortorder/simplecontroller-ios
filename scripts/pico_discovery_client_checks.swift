import Foundation
import ControllerCore

@MainActor final class TestFinder: PicoDiscovering {
    var names=[String]()
    var silent = false
    func permitsLegacyHost(_ host: String) -> Bool { silent }
    var handlers=[(String?) -> Void]()
    func find(id: String, completion: @escaping (String?) -> Void) {
        names.append(id)
        handlers.append(completion)
    }
    func cancel() {} // Deliver callbacks after cancellation to test fencing.
    func answer(_ address: String?) { handlers.last!(address) }
}
@MainActor final class PicoLink: BridgeTransporting {
    var onReady: (() -> Void)?
    var onMessage: ((Data) -> Void)?
    var onFailure: ((String) -> Void)?
    var opened=[String]()
    var sent=[SCX2Packet]()
    var stops=0
    func open(host: String, port: UInt16) { opened.append(host); onReady?() }
    func send(_ data: Data) { if let packet=try? SCX2Codec.decode(data) {sent.append(packet)} }
    func close(afterSending data: Data?) { if data != nil { stops += 1 } }
    func ready() {
        let h=sent.last!
        onMessage?(try! SCX2Codec.encode(.init(kind:.ready,session:h.session,
            boot:.init(uuid:UUID()),challenge:.init(uuid:UUID()),hidReady:true,revision:h.revision,
            usbButtonTriggerCapability:h.revision == .usbButtons)))
    }
    func ack() {
        let h=sent.last!
        onMessage?(try! SCX2Codec.encode(.init(kind:.ack,session:h.session,
            boot:h.boot,challenge:h.challenge,sequence:h.sequence,hidReady:true,revision:h.revision)))
    }
}
@main struct PicoTests {
    @MainActor static func main() throws {
        let domain="dev.sc.pico.\(UUID().uuidString)"
        let prefs=UserDefaults(suiteName:domain)!
        defer { prefs.removePersistentDomain(forName:domain) }
        let id="020001020304", old="192.168.1.54", first="192.168.1.27", second="192.168.1.44"
        let finder=TestFinder(), link=PicoLink()
        var time=123.0,n=0
        func check(_ value: Bool,_ desc:String){n+=1;precondition(value,desc)}
        func make(_ seed:String?=nil)->ControllerViewModel{
            ControllerViewModel(defaults:prefs,transport:link,clock:{time},automaticTimer:false,discovery:finder,
                                initialPico:seed,legacyBridge:old)
        }
        let model=make(id)
        model.host=old; model.setBridgeTriggerMode(.usbButtons); model.setForeground(true)
        check(model.autoPicoEnabled && model.offersPicoDiscovery,"private pairing")
        check(finder.names.isEmpty,"no practice lookup")
        model.setMode(.bridge);model.connect()
        check(finder.names==[id] && link.opened.isEmpty && model.findingPico,"exact id")
        finder.answer(nil)
        check(link.opened.isEmpty && !model.controlsEnabled,"conflict never falls back even before the first successful discovery")
        time+=1.1; model.tick()
        finder.silent=true
        finder.answer(nil)
        check(link.opened==[old],"old firmware on known address")
        link.ready(); check(link.sent.last!.output!.isNeutral && !model.controlsEnabled,"neutral on migration")
        link.ack();check(model.isReady,"compatible")
        link.onFailure?("lost")
        time+=1.1; model.tick()
        check(model.findingPico && !model.controlsEnabled,"lookup on retry")
        finder.answer(first)
        check(model.host==old && link.opened.last==first && prefs.string(forKey:"bridge.host")==old,"no premature save")
        link.ready()
        check(!model.controlsEnabled && model.host==old && link.sent.last?.revision == .usbButtons,"no control until ACK")
        link.ack()
        check(model.controlsEnabled && model.host==first && prefs.string(forKey:"bridge.host")==first,"learn new address")
        check(prefs.string(forKey:"bridge.autoPicoVerifiedID")==id,"id confirmed")
        let searches=finder.names.count
        model.cancelQueuedInput(reason:"Walk → Drive")
        check(finder.names.count==searches && link.opened.last==first,"instant page rearm")
        link.ready();link.ack()
        model.updateOutput(.init(gamepad:.init(rightStick:.init(x:0.75)),leftTrigger:1,rightTrigger:1),epoch:model.inputEpoch)
        check(link.sent.last?.output?.gamepad.rightStick.x ?? 0 > 0.7,"active right stick")
        let lastEpoch=model.inputEpoch
        link.onFailure?("DHCP")
        check(!model.controlsEnabled && model.outputState.isNeutral && model.inputEpoch != lastEpoch,"no held input after loss")
        time+=1.1;model.tick()
        let priorCount=link.opened.count
        finder.answer(nil)
        check(link.opened.count==priorCount && !model.isReady,"never guess a new address after pairing")
        time+=2.1;model.tick()
        let stale=finder.handlers.last!
        model.stop();stale(second)
        check(!model.connectionRequested && link.opened.count==priorCount,"manual disconnect wins")
        model.connect();finder.answer(second)
        check(link.opened.last==second,"new address discovered")
        link.ready();check(link.sent.last!.output!.isNeutral && !model.controlsEnabled,"fresh neutral")
        link.ack()
        check(model.controlsEnabled && model.host==second && model.outputState.isNeutral,"ack neutral")
        model.stop()
        let reopened=make()
        check(reopened.host==second && reopened.autoPicoEnabled && reopened.usesUSBButtonTriggers,"persisted after reopen")
        reopened.setForeground(true)
        let stale2=finder.handlers.last!
        reopened.setForeground(false,didEnterBackground:true)
        let opens=link.opened.count
        stale2(first)
        check(!reopened.controlsEnabled && link.opened.count==opens,"no background open")
        reopened.setForeground(true)
        finder.answer("224.0.0.251")
        check(!reopened.isReady && link.opened.count==opens,"bad address rejected")
        reopened.connect()
        let stale3=finder.handlers.last!
        reopened.autoPicoEnabled=false;reopened.host=old;reopened.saveSettings()
        check(link.opened.last==old,"explicit manual")
        stale3(first)
        check(link.opened.last==old && reopened.host==old,"settings override old lookup")
        reopened.stop()
        let manual=make(id);check(!manual.autoPicoEnabled,"manual setting persisted")
        manual.setForeground(true);check(link.opened.last==old && !manual.findingPico,"manual always available")
        manual.autoPicoEnabled=true;manual.saveSettings()
        check(manual.findingPico,"re-enabled")
        manual.setMode(.practice)
        finder.answer(first)
        check(!manual.connectionRequested && !manual.findingPico && manual.controlsEnabled,"practice wins")
        let found=finder.names.count
        for proto in [BridgeProtocolVersion.windowsPC,.macPC,.scx1] {
            manual.setBridgeProtocol(proto);manual.setMode(.bridge);manual.connect()
            check(finder.names.count==found && !manual.findingPico && !manual.offersPicoDiscovery,"only SCX2")
            manual.stop()
        }
        manual.setBridgeProtocol(.scx2);manual.portText="43000";manual.connect()
        check(!manual.findingPico && finder.names.count==found,"custom port unaffected")
        manual.stop()
        manual.portText="42736";manual.host=""
        check(!manual.settingsHost.isEmpty,"blank address does not force typing in paired mode")
        manual.connect()
        time+=4.5;manual.tick()
        check(!manual.findingPico && manual.connectionRequested && !manual.controlsEnabled,"timeout remains paused")
        manual.stop()
        // A public build starts with manual connection and no private seed.
        prefs.removePersistentDomain(forName:domain)
        let publicModel=make()
        let newID="02AA01020304"
        let newPeer="02BB01020304"
        let beforePairing=finder.names.count
        let priorOpens=link.opened.count
        check(!publicModel.autoPicoEnabled && publicModel.offersPicoDiscovery,"manual by default")
        check(!publicModel.hasConnectionAddress && publicModel.picoIDDraft.isEmpty,"blank manual destination")
        publicModel.autoPicoEnabled=true
        for malformed in ["", "000000000000", "013344556677", "FF:FF:FF:FF:FF:FF",
                          "02:AA-01:02:03:04", "02:A:A0:102:03:04", "02AA01020304x",
                          "02AA0102030Z", "02AA0102030", "02:AA:01:02:03:04:",
                          "Б2AA01020304", "SCX2-02AA01020304", "192.168.1.27"] {
            publicModel.picoIDDraft=malformed
            publicModel.saveSettings()
            check(publicModel.invalidPicoDraft && !publicModel.hasConnectionAddress,"reject malformed station ID")
        }
        check(finder.names.count==beforePairing && link.opened.count==priorOpens &&
              prefs.object(forKey:"bridge.autoPicoID")==nil,"malformed drafts have no side effects")
        for formatted in ["02:aa:01:02:03:04", " 02-Aa-01-02-03-04 ", "02aa01020304"] {
            publicModel.picoIDDraft=formatted
            check(!publicModel.invalidPicoDraft && publicModel.hasConnectionAddress,"accept normalized station ID")
        }
        publicModel.discardPicoDraft()
        check(!publicModel.autoPicoEnabled && publicModel.picoIDDraft.isEmpty &&
              prefs.object(forKey:"bridge.autoPicoID")==nil,"cancel pairing discards edits")
        publicModel.autoPicoEnabled=true
        publicModel.picoIDDraft=" 02-aa-01-02-03-04 "
        publicModel.setBridgeTriggerMode(.usbButtons)
        publicModel.saveSettings()
        check(publicModel.host.isEmpty && publicModel.picoIDDraft==newID &&
              prefs.string(forKey:"bridge.autoPicoID")==newID,"save normalized ID without guessing an address")
        check(finder.names.count==beforePairing && link.opened.count==priorOpens,
              "saving from Practice does not start discovery")
        publicModel.setMode(.bridge)
        publicModel.connect()
        check(finder.names.count==beforePairing+1 && finder.names.last==newID && publicModel.findingPico,
              "only the requested station is resolved")
        finder.answer(nil)
        check(link.opened.count==priorOpens && !publicModel.isReady,"new pairing has no address fallback")
        publicModel.stop()
        let pending=make()
        check(pending.connectionRequested && pending.hasConnectionAddress && pending.host.isEmpty,
              "persist first-time pairing through a failed lookup")
        pending.setForeground(true)
        check(pending.findingPico && finder.names.last==newID,"pending pairing restored")
        let abandoned=finder.handlers.last!
        pending.picoIDDraft="02:BB:01:02:03:04"
        check(finder.names.last==newID,"typing never changes the live target")
        pending.saveSettings()
        check(pending.findingPico && finder.names.last==newPeer,"saving replacement restarts lookup")
        abandoned(old)
        check(link.opened.count==priorOpens,"stale result ignored")
        finder.answer(first)
        check(link.opened.last==first && pending.host.isEmpty && !pending.controlsEnabled,
              "resolved address is provisional")
        link.ready()
        check(link.sent.last?.output?.isNeutral==true && !pending.controlsEnabled &&
              prefs.string(forKey:"bridge.autoPicoVerifiedID")==nil,"wait for neutral USB ACK")
        link.ack()
        check(pending.isReady && pending.host==first && prefs.string(forKey:"bridge.autoPicoVerifiedID")==newPeer,
              "neutral ACK verifies and saves address")
        pending.picoIDDraft=newID
        pending.discardPicoDraft()
        check(pending.autoPicoEnabled && pending.picoIDDraft==newPeer,"cancel keeps verified pairing")
        pending.stop()
        let stored=make(id)
        check(stored.picoIDDraft==newPeer && stored.autoPicoEnabled && stored.host==first,
              "explicit pairing survives a different private build seed")
        stored.setForeground(true)
        check(finder.names.last==newPeer,"only stored pairing is used after upgrade")
        stored.picoIDDraft=newID
        stored.saveSettings()
        check(stored.host.isEmpty && prefs.string(forKey:"bridge.autoPicoVerifiedID")==nil,
              "changing paired board discards old address and verification")
        finder.answer(nil)
        check(link.opened.count==priorOpens+1,"replacement cannot contact old bridge through fallback")
        stored.stop()
        let manualAgain=make()
        manualAgain.autoPicoEnabled=false
        manualAgain.picoIDDraft="invalid"
        manualAgain.host=second
        manualAgain.saveSettings()
        check(!manualAgain.autoPicoEnabled && manualAgain.picoIDDraft==newID && manualAgain.settingsHost==second,
              "manual mode ignores hidden edits and retains saved pairing")
        manualAgain.setForeground(true)
        check(!manualAgain.findingPico && link.opened.last==second,"manual IP remains usable")
        manualAgain.stop()
        let pc=make()
        pc.setBridgeProtocol(.macPC)
        pc.autoPicoEnabled=true
        pc.picoIDDraft=newPeer
        pc.host=first
        pc.saveSettings()
        check(!pc.offersPicoDiscovery && prefs.string(forKey:"bridge.autoPicoID")==newID &&
              !prefs.bool(forKey:"bridge.autoPicoEnabled"),"PC cannot replace a saved phone Pico")
        print("PASS \(n) Pico address recovery and preservation checks")
    }
}
