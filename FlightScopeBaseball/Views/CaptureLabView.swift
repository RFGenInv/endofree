import SwiftUI
import UniformTypeIdentifiers

/// Records every notification frame the unit sends, so the wire format can be
/// worked out from real swings.
///
/// The workflow this screen is built around: connect, hit a ball, look at which
/// frames arrived at that moment, find the bytes that track your exit velocity,
/// then map them in the Frame Decoder. Grouping by characteristic matters
/// because devices typically stream heartbeat traffic on one and shot data on
/// another, and the shot frames are the rare ones.
struct CaptureLabView: View {
    @EnvironmentObject private var connection: MevoConnection
    @State private var filterCharacteristic: String?
    @State private var showExport = false
    @State private var exportDocument: JSONDocument?

    private var frames: [CapturedFrame] {
        let all = connection.frames.reversed()
        guard let filterCharacteristic else { return Array(all) }
        return all.filter { $0.characteristicUUID == filterCharacteristic }
    }

    private var characteristicCounts: [(uuid: String, count: Int)] {
        Dictionary(grouping: connection.frames, by: \.characteristicUUID)
            .map { (uuid: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    var body: some View {
        List {
            Section {
                Toggle("Recording", isOn: $connection.isCapturing)
                LabeledContent("Frames captured", value: "\(connection.frames.count)")
                Button("Clear", role: .destructive) { connection.clearFrames() }
                    .disabled(connection.frames.isEmpty)
                Button {
                    exportDocument = connection.exportCaptureJSON().map(JSONDocument.init)
                    showExport = exportDocument != nil
                } label: {
                    Label("Export capture", systemImage: "square.and.arrow.up")
                }
                .disabled(connection.frames.isEmpty)
            } header: {
                Text("Capture")
            } footer: {
                Text("Hit a ball, then look for a frame that only shows up when you make contact. That is almost certainly the shot message.")
            }

            if !characteristicCounts.isEmpty {
                Section("Filter by characteristic") {
                    Button {
                        filterCharacteristic = nil
                    } label: {
                        HStack {
                            Text("All").font(.callout)
                            Spacer()
                            if filterCharacteristic == nil { Image(systemName: "checkmark") }
                        }
                    }
                    .buttonStyle(.plain)
                    ForEach(characteristicCounts, id: \.uuid) { entry in
                        Button {
                            filterCharacteristic = entry.uuid
                        } label: {
                            HStack {
                                Text(entry.uuid).font(.caption.monospaced())
                                Spacer()
                                Text("\(entry.count)").font(.caption).foregroundStyle(.secondary)
                                if filterCharacteristic == entry.uuid {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section("Frames") {
                if frames.isEmpty {
                    Text(connection.state.isConnected
                         ? "Connected, but nothing has arrived yet. Check that at least one characteristic is subscribed on the Device screen."
                         : "Connect to your Mevo+ first.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(frames.prefix(200)) { frame in
                    FrameRow(frame: frame)
                }
            }
        }
        .navigationTitle("Capture Lab")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $showExport, document: exportDocument,
                      contentType: .json, defaultFilename: "mevo-capture") { _ in }
    }
}

struct FrameRow: View {
    let frame: CapturedFrame
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(frame.timestamp.formatted(date: .omitted, time: .standard))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Text("\(frame.data.count) bytes")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Text(frame.hex)
                .font(.caption2.monospaced())
                .lineLimit(isExpanded ? nil : 2)
            if let ascii = frame.asciiPreview {
                Text(ascii)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.green)
                    .lineLimit(isExpanded ? nil : 1)
            }
            if isExpanded {
                ByteInspector(data: frame.data)
                    .padding(.top, 4)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy) { isExpanded.toggle() } }
    }
}

/// Renders the same bytes under every plausible numeric interpretation.
///
/// This is the workhorse of protocol discovery: swing a bat, look down the
/// column for a number near your actual exit velocity, and read off the offset
/// and type to enter in the decoder.
struct ByteInspector: View {
    let data: Data

    private let types: [NumericType] = [.uint16le, .uint16be, .float32le, .float32be]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Interpretations").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
                    GridRow {
                        Text("off").font(.caption2.weight(.semibold))
                        ForEach(types) { type in
                            Text(type.rawValue).font(.caption2.weight(.semibold))
                        }
                    }
                    ForEach(Array(stride(from: 0, to: min(data.count, 40), by: 2)), id: \.self) { offset in
                        GridRow {
                            Text("\(offset)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            ForEach(types) { type in
                                Text(format(data.number(at: offset, as: type)))
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                    }
                }
            }
        }
    }

    private func format(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        // Huge magnitudes are almost never a real metric; dimming them makes
        // the plausible candidates easier to spot.
        if abs(value) >= 100_000 { return "·" }
        return value.formatted(decimals: abs(value) < 1000 ? 1 : 0)
    }
}
