import SwiftUI

@main
struct MonitorApp: App {
    @StateObject private var obd = OBD()
    var body: some Scene {
        WindowGroup {
            TabView {
                Home(obd: obd).tabItem { Label("Mașina", systemImage: "car") }
                Modules(obd: obd).tabItem { Label("Module", systemImage: "cpu") }
                LogView(obd: obd).tabItem { Label("Jurnal", systemImage: "doc.text") }
            }
            .preferredColorScheme(.light)
        }
    }
}

struct Home: View {
    @ObservedObject var obd: OBD
    var body: some View {
        VStack(spacing: 12) {
            Text("320d").font(.title3.bold())
            Image("Car").resizable().scaledToFit().clipShape(.rect(cornerRadius: 16))
            HStack {
                Circle().fill(obd.link == .on ? .green : (obd.link == .off ? .red : .orange)).frame(width: 10)
                Text(obd.link == .on ? "Conectat" : (obd.link == .off ? "Deconectat" : "Se conectează..."))
                Spacer()
                Button(obd.link == .on ? "Deconectează" : (obd.link == .off ? "Conectează" : "Oprește")) {
                    if obd.link == .off { obd.connect() } else { obd.disconnect() }
                }
                .buttonStyle(.borderedProminent).tint(obd.link == .off ? .green : .red)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(obd.values.metrics) { m in
                    VStack(spacing: 4) {
                        Label(m.id, systemImage: m.icon).font(.subheadline).foregroundStyle(.secondary)
                        Text(m.text).font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(m.color ?? .primary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                }
            }
            HStack {
                Label("Carburant", systemImage: "fuelpump.fill")
                Spacer()
                Text(obd.values.fuel.map { "\($0) L" } ?? "--").font(.title2.bold())
            }
            .padding().background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
            Spacer(minLength: 0)
        }
        .padding()
    }
}

struct Modules: View {
    @ObservedObject var obd: OBD

    func rows(_ list: [String]) -> some View {
        ForEach(list, id: \.self) { a in
            NavigationLink(names[a].map { "\($0) (\(a))" } ?? "Modul \(a)") { Faults(obd: obd, address: a) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let p = obd.progress {
                        ProgressView(value: p)
                        Button("Oprește") { obd.cancelScan() }
                    } else {
                        Button("Identifică mașina") { Task { await obd.scan() } }.disabled(obd.link != .on)
                    }
                    if !obd.vin.isEmpty {
                        LabeledContent("VIN", value: obd.vin).textSelection(.enabled)
                    }
                }
                Section("Calculatoare găsite: \(obd.found.count)") { rows(obd.found) }
                Section("Cu erori: \(obd.faulty.count)") { rows(obd.faulty) }
            }
            .navigationTitle("Module")
        }
    }
}

struct Faults: View {
    @ObservedObject var obd: OBD
    let address: String
    @State private var text = "Citesc..."
    var body: some View {
        ScrollView {
            Text(text).font(.body.monospaced()).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .navigationTitle(names[address] ?? "Modul \(address)")
        .task { text = await obd.faults(address) }
    }
}

struct LogView: View {
    @ObservedObject var obd: OBD
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(obd.log).font(.caption2.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("Jurnal")
            .toolbar { ShareLink(item: obd.log) }
        }
    }
}
