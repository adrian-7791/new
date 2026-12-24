import Foundation
import CoreBluetooth
import ActivityKit

let names = ["01": "ACSM", "10": "ZGM", "12": "DDE", "18": "EGS", "1C": "ICM", "29": "DSC", "30": "EPS",
             "40": "FEM", "43": "FLEL", "44": "FLER", "5E": "GWS", "60": "KOMBI", "61": "TCB", "63": "HU-H",
             "67": "CON", "72": "REM", "78": "IHKA"]

enum Link { case off, connecting, on }

final class OBD: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var link = Link.off
    @Published var values = Values()
    @Published var found = UserDefaults.standard.stringArray(forKey: "modules") ?? []
    @Published var progress: Double?
    @Published var log = ""

    private var central: CBCentralManager!
    private var device: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var buffer = ""
    private var pending: CheckedContinuation<String, Never>?
    private var sequence = 0
    private var locked = false
    private var started = false
    private var stopScan = false
    private var bmwMode = false
    private var activity: Activity<CarAttributes>?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: conectare doar manuală
    func connect() {
        guard central.state == .poweredOn else { note("Pornește Bluetooth"); return }
        link = .connecting
        startActivity()
        central.scanForPeripherals(withServices: nil)
    }

    func disconnect() {
        central.stopScan()
        if let d = device { central.cancelPeripheralConnection(d) }
        reset()
    }

    private func reset() {
        device = nil; writeChar = nil; started = false; link = .off
        values = Values(); progress = nil
        finish("")
        for a in Activity<CarAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
    }

    private func startActivity() {
        do {
            activity = try Activity.request(attributes: CarAttributes(), content: .init(state: values, staleDate: nil))
        } catch { note("Live Activity: \(error.localizedDescription)") }
    }

    private func publish(_ change: (inout Values) -> Void) {
        var v = values
        change(&v)
        guard v != values else { return }
        values = v
        if let a = activity { Task { await a.update(.init(state: v, staleDate: nil)) } }
    }

    // MARK: Bluetooth
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state != .poweredOn { reset() }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let name = ((advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? "").lowercased()
        guard link == .connecting, device == nil, name.contains("vlinker") || name.contains("vgate") else { return }
        device = p; p.delegate = self
        c.stopScan(); c.connect(p)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { p.discoverServices(nil) }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { reset() }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        if p === device { reset() }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] where !s.uuid.uuidString.hasPrefix("18") { p.discoverCharacteristics(nil, for: s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        let preferred = ["FFF0", "FFE0", "BEEF"].contains { s.uuid.uuidString.contains($0) }
        for ch in s.characteristics ?? [] {
            if ch.properties.contains(.notify) || ch.properties.contains(.indicate) { p.setNotifyValue(true, for: ch) }
            if ch.properties.contains(.write) || ch.properties.contains(.writeWithoutResponse) {
                if writeChar == nil || preferred { writeChar = ch }
            }
        }
        if writeChar != nil && !started {
            started = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Task { await self.run() } }
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let data = ch.value else { return }
        buffer += String(decoding: data, as: UTF8.self)
        if buffer.contains(">") { finish(buffer) }
    }

    // MARK: comenzi
    private func note(_ text: String) { log = String((log + text + "\n").suffix(30000)) }

    private func finish(_ text: String) {
        let waiting = pending
        pending = nil; buffer = ""
        waiting?.resume(returning: text)
    }

    @MainActor @discardableResult
    private func send(_ command: String, wait: Double = 4) async -> String {
        guard let d = device, let ch = writeChar else { return "" }
        sequence += 1
        let number = sequence
        let reply: String = await withCheckedContinuation { c in
            buffer = ""; pending = c
            let type: CBCharacteristicWriteType = ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            d.writeValue(Data((command + "\r").utf8), for: ch, type: type)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                if self.sequence == number { self.finish(self.buffer) }
            }
        }
        let clean = reply.replacingOccurrences(of: ">", with: "").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        note("→ \(command)\n← \(clean)")
        return clean
    }

    @MainActor private func lock() async {
        while locked { try? await Task.sleep(for: .milliseconds(50)) }
        locked = true
    }

    @MainActor private func mode(bmw: Bool) async {
        if bmw == bmwMode { return }
        bmwMode = bmw
        for c in bmw ? ["ATSH6F1", "ATCAF0"] : ["ATSH7DF", "ATAR", "ATCAF1"] { await send(c) }
    }

    private func word(after marker: String, in text: String, count: Int) -> Int? {
        guard let r = text.range(of: marker) else { return nil }
        let hex = text[r.upperBound...].prefix(count)
        return hex.count == count ? Int(hex, radix: 16) : nil
    }

    @MainActor private func run() async {
        await lock()
        for c in ["ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP6", "ATCAF1", "ATSH7DF", "ATST64"] { await send(c) }
        bmwMode = false
        locked = false
        guard device != nil else { return }
        link = .on
        let session = device
        var round = 0
        while device != nil && device === session {
            await lock()
            await mode(bmw: false)
            let water = await send("0105")
            let volts = await send("ATRV")
            let oil = await send("015C")   // PID standard; dacă mașina nu răspunde, rămâne --
            publish {
                $0.coolant = word(after: "4105", in: water, count: 2).map { $0 - 40 }
                $0.oil = word(after: "415C", in: oil, count: 2).map { $0 - 40 }
                $0.battery = Double(volts.replacingOccurrences(of: "V", with: ""))
            }
            if round % 4 == 0 {
                await mode(bmw: true)
                await send("ATCRA618")
                let t = await send("180322DA12")
                publish { $0.trans = word(after: "62DA12", in: t, count: 4).map { $0 - 48 } }
            }
            locked = false
            round += 1
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    // MARK: module și erori (doar citire)
    func cancelScan() { stopScan = true }

    @MainActor func scan() async {
        guard link == .on, progress == nil else { return }
        progress = 0; stopScan = false
        await lock()
        await mode(bmw: true)
        await send("ATST20")
        var list: [String] = []
        for n in 1...0xEF {
            if stopScan || device == nil { break }
            let a = String(format: "%02X", n)
            await send("ATCRA6\(a)")
            if await send(a + "023E00").contains("6\(a)F1") { list.append(a) }
            progress = Double(n) / Double(0xEF)
        }
        await send("ATST64")
        if !stopScan && device != nil {
            found = list
            UserDefaults.standard.set(list, forKey: "modules")
        }
        progress = nil
        locked = false
    }

    @MainActor func faults(_ a: String) async -> String {
        guard link == .on else { return "Conectează-te mai întâi" }
        await lock()
        await mode(bmw: false)
        for c in ["ATSH6F1", "ATCEA\(a)", "ATCRA6\(a)", "ATFCSH6F1", "ATFCSD\(a)300000", "ATFCSM1"] { await send(c) }
        let reply = await send("19020C", wait: 8)
        for c in ["ATFCSM0", "ATCEA", "ATAR", "ATSH7DF"] { await send(c) }
        locked = false
        return decode(reply, a)
    }

    private func decode(_ reply: String, _ a: String) -> String {
        var data = "", length = 0
        for line in reply.split(separator: "\n") where line.hasPrefix("6\(a)F1") {
            let f = String(line.dropFirst(5))
            if f.hasPrefix("0") { length = Int(f.prefix(2), radix: 16) ?? 0; data = String(f.dropFirst(2)) }
            else if f.hasPrefix("1") { length = Int(f.dropFirst().prefix(3), radix: 16) ?? 0; data = String(f.dropFirst(4)) }
            else if f.hasPrefix("2") { data += f.dropFirst(2) }
        }
        guard data.hasPrefix("5902"), length >= 3, data.count >= length * 2 else {
            return "Răspuns neclar:\n" + (reply.isEmpty ? "(nimic)" : reply)
        }
        let body = Array(data.prefix(length * 2).dropFirst(6))
        let codes = stride(from: 0, to: body.count - 7, by: 8).map { String(body[$0..<$0 + 6]) }
        return codes.isEmpty ? "Nicio eroare memorată" : codes.joined(separator: "\n")
    }
}
