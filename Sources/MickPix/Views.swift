import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var showStyles = true
    @State private var dropping = false
    @FocusState private var stageFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            StageView(model: model)
                .focusable()
                .focusEffectDisabled()
                .focused($stageFocused)
                .onKeyPress(phases: [.down, .up]) { press in handleKey(press) }
            if model.photos.count > 1 {
                Divider()
                Filmstrip(model: model)
            }
            Divider()
            AdjustPanel(model: model)
        }
        .inspector(isPresented: $showStyles) {
            StyleBrowser(model: model)
                .inspectorColumnWidth(min: 260, ideal: 340, max: 560)
        }
        .searchable(text: $model.query, placement: .toolbar, prompt: "Search styles")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { model.showOpenPanel() } label: { Label("Open", systemImage: "photo.badge.plus") }
                    .help("Open photos (⌘O)")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if model.photos.count > 1 {
                    Button { model.applyToAll() } label: { Label("Apply to All", systemImage: "square.stack.3d.down.right") }
                        .help("Give every open photo this style and these adjustments")
                }
                if let p = model.photo {
                    ShareLink(item: SharedPhoto(job: ExportJob(photo: p, look: model.look)),
                              preview: SharePreview(p.name, image: Image(nsImage: p.strip)))
                        .help("Share this photo with its style")
                }
                Button { model.beginExport(all: false) } label: { Label("Export", systemImage: "square.and.arrow.down") }
                    .help("Export (⌘E)")
                    .disabled(model.photo == nil)
                Button { showStyles.toggle() } label: { Label("Styles", systemImage: "sidebar.trailing") }
                    .help("Show or hide styles")
            }
        }
        .sheet(isPresented: $model.showExport) { ExportSheet(model: model) }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls)
            return !urls.isEmpty
        } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if let m = model.message {
                Text(m)
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.message)
        .onAppear { stageFocused = true }
        .onChange(of: model.current) { stageFocused = true }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        if press.key == .space {
            model.compare = press.phase == .down
            return .handled
        }
        guard press.phase == .down, press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch press.key {
        case .rightArrow: model.step(style: 1)
        case .leftArrow: model.step(style: -1)
        case .downArrow: model.step(photo: 1)
        case .upArrow: model.step(photo: -1)
        default:
            switch press.characters.lowercased() {
            case "f": model.toggleFavorite()
            case "0": model.setLook("none")
            case "=", "+": model.adj.strength = min(100, model.adj.strength + 10)
            case "-", "_": model.adj.strength = max(0, model.adj.strength - 10)
            default: return .ignored
            }
        }
        return .handled
    }
}

// MARK: - Stage

struct StageView: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            Color(white: 0.13)
            if model.photo == nil {
                if model.loading > 0 {
                    ProgressView().controlSize(.large)
                } else {
                    ContentUnavailableView {
                        Label("Open some photos", systemImage: "photo.on.rectangle.angled")
                    } description: {
                        Text("Drag photos here, or press ⌘O. JPEG, HEIC, PNG, TIFF and most camera RAW files work. You can drop .cube LUTs too.")
                    } actions: {
                        Button("Open Photos…") { model.showOpenPanel() }
                            .buttonStyle(.borderedProminent)
                    }
                    .environment(\.colorScheme, .dark)
                }
            } else if let img = (model.compare ? model.original : model.preview) ?? model.original {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
                    .padding(24)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in if !model.compare { model.compare = true } }
                        .onEnded { _ in model.compare = false })
                    .help("Press and hold to see the original")
                if model.compare {
                    Text("Original")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(.black.opacity(0.5), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(14)
                }
            } else {
                ProgressView()
            }
        }
        .frame(minHeight: 280)
    }
}

// MARK: - Filmstrip

struct Filmstrip: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(Array(model.photos.enumerated()), id: \.element.id) { i, p in
                        Image(nsImage: p.strip)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 78, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(i == model.current ? Color.accentColor : .clear, lineWidth: 2.5))
                            .contentShape(Rectangle())
                            .onTapGesture { model.select(i) }
                            .contextMenu {
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([p.url]) }
                                Button("Close Photo") { model.close(i) }
                            }
                            .help(p.name)
                            .id(p.id)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .frame(height: 72)
            .onChange(of: model.current) {
                if let p = model.photo { withAnimation { proxy.scrollTo(p.id, anchor: .center) } }
            }
        }
    }
}

// MARK: - Adjustments

struct AdjustPanel: View {
    @Bindable var model: AppModel

    var body: some View {
        let look = model.look
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(look.name).font(.title3.weight(.semibold))
                    Text(look.cats.isEmpty || look.lut != nil ? look.about : look.about + " · " + look.cats.joined(separator: ", "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button { model.toggleFavorite() } label: {
                    Image(systemName: model.favorites.contains(look.id) ? "star.fill" : "star")
                        .foregroundStyle(model.favorites.contains(look.id) ? Color.yellow : Color.primary)
                }
                .help("Favorite (F)")
                .disabled(look.id == "none")
                Button { model.saveCube() } label: { Image(systemName: "cube") }
                    .help("Save this style as a .cube LUT")
                    .disabled(look.id == "none")
                Button { model.resetAdjustments() } label: { Image(systemName: "arrow.counterclockwise") }
                    .help("Reset adjustments")
            }
            .buttonStyle(.bordered)

            SliderRow(title: "Strength", value: $model.adj.strength, range: 0...100, unit: "%", reset: 100)
            Grid(horizontalSpacing: 22, verticalSpacing: 8) {
                GridRow {
                    SliderRow(title: "Exposure", value: $model.adj.exposure, range: -50...50, reset: 0)
                    SliderRow(title: "Structure", value: $model.adj.structure, range: 0...100, reset: Adjust.defaults(for: look).structure)
                    SliderRow(title: "Sharpen", value: $model.adj.sharpen, range: 0...100, reset: 0)
                }
                GridRow {
                    SliderRow(title: "Vignette", value: $model.adj.vignette, range: 0...100, reset: Adjust.defaults(for: look).vignette)
                    SliderRow(title: "Grain", value: $model.adj.grain, range: 0...100, reset: Adjust.defaults(for: look).grain)
                    Color.clear.frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .disabled(model.photo == nil)
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = ""
    let reset: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.callout.weight(.medium))
                Spacer()
                Text("\(Int(value.rounded()))\(unit)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { value = reset }
            .help("Double-click to reset")
            Slider(value: $value, in: range)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Style browser

struct StyleBrowser: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.categories, id: \.self) { c in
                        Button(c) { model.category = c }
                            .buttonStyle(ChipStyle(on: model.category == c))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    let looks = model.visibleLooks
                    if looks.isEmpty {
                        Text(model.category == "Favorites" && model.query.isEmpty
                             ? "No favorites yet. Press F or the star to keep a style here."
                             : "No styles match.")
                            .foregroundStyle(.secondary)
                            .padding(24)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 12)], spacing: 14) {
                        ForEach(looks) { l in
                            StyleCard(model: model, look: l).id(l.id)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: model.look.id) { _, id in withAnimation { proxy.scrollTo(id) } }
            }
        }
    }
}

struct StyleCard: View {
    @Bindable var model: AppModel
    let look: Look

    var body: some View {
        let selected = model.photo != nil && model.look.id == look.id
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(.quaternary)
                if let t = model.thumbs[look.id] {
                    Image(nsImage: t).resizable().scaledToFill()
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3))
            HStack(spacing: 3) {
                if model.favorites.contains(look.id) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                Text(look.name).font(.callout.weight(.medium)).lineLimit(1)
                if look.lut != nil { Spacer(); Text("LUT").font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.setLook(look.id) }
        .help(look.about)
        .contextMenu {
            if look.id != "none" {
                Button(model.favorites.contains(look.id) ? "Remove from Favorites" : "Add to Favorites") { model.toggleFavorite(look.id) }
                Button("Save as .cube LUT…") { model.saveCube(look.id) }
            }
            if look.lut != nil {
                Divider()
                Button("Remove LUT") { model.removeLUT(look.id) }
            }
        }
    }
}

struct ChipStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(on ? Color.primary : Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08), in: Capsule())
            .foregroundStyle(on ? Color(nsColor: .windowBackgroundColor) : Color.primary)
    }
}

// MARK: - Export sheet

struct ExportSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var formatRaw = ExportFormat.jpeg.rawValue
    @AppStorage("exportQuality") private var quality = 92.0
    @AppStorage("exportMaxEdge") private var maxEdge = 0
    @AppStorage("exportReveal") private var reveal = true
    @State private var busy = false
    @State private var status = ""

    private var format: ExportFormat { ExportFormat(rawValue: formatRaw) ?? .jpeg }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export").font(.title2.weight(.semibold))
            Form {
                if model.photos.count > 1 {
                    Picker("Photos", selection: $model.exportAll) {
                        Text("This photo").tag(false)
                        Text("All \(model.photos.count) photos").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Format", selection: $formatRaw) {
                    ForEach(ExportFormat.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                if format.lossy {
                    LabeledContent("Quality") {
                        HStack {
                            Slider(value: $quality, in: 50...100)
                            Text("\(Int(quality))").monospacedDigit().frame(width: 30, alignment: .trailing)
                        }
                    }
                }
                Picker("Size", selection: $maxEdge) {
                    Text("Original size").tag(0)
                    Text("4096 px long edge").tag(4096)
                    Text("2048 px long edge").tag(2048)
                    Text("1080 px long edge").tag(1080)
                }
                LabeledContent("Save to") {
                    HStack {
                        Text(model.exportFolder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .lineLimit(1).truncationMode(.middle)
                        Button("Choose…") { chooseFolder() }
                    }
                }
                Toggle("Show in Finder when done", isOn: $reveal)
            }
            .formStyle(.grouped)
            .disabled(busy)
            HStack {
                Text(status).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Button("Export") { run() }.keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = model.exportFolder
        if panel.runModal() == .OK, let url = panel.url { model.exportFolder = url }
    }

    private func run() {
        busy = true
        Task {
            let ok = await model.runExport(format: format, quality: quality, maxEdge: maxEdge, reveal: reveal) { i, n in
                status = n > 1 ? "Exporting \(i) of \(n)…" : "Exporting…"
            }
            busy = false
            status = ""
            if ok { dismiss() }
        }
    }
}

// MARK: - Sharing

struct SharedPhoto: Transferable {
    let job: ExportJob
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .jpeg) { item in
            SentTransferredFile(try Exporter.temporaryJPEG(item.job))
        }
    }
}
