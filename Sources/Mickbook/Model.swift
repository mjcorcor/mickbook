import AppKit
import CoreImage
import Observation
import UniformTypeIdentifiers

/// Tracks the newest render request so stale ones can be skipped off the main thread.
final class Generation {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
    func isCurrent(_ v: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return v == value }
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var photos: [PhotoItem] = []
    var current: Int? = nil
    var imported: [Look] = []
    var favorites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? []) {
        didSet { UserDefaults.standard.set(Array(favorites), forKey: "favorites") }
    }
    var category: String = UserDefaults.standard.string(forKey: "category") ?? "All" {
        didSet { UserDefaults.standard.set(category, forKey: "category") }
    }
    var query = ""
    var compare = false
    var preview: NSImage? = nil
    var original: NSImage? = nil
    var thumbs: [String: NSImage] = [:]
    var showExport = false
    var exportAll = false
    var message: String? = nil
    var loading = 0

    @ObservationIgnored private let queue = DispatchQueue(label: "mickbook.render", qos: .userInitiated)
    @ObservationIgnored private let thumbQueue = DispatchQueue(label: "mickbook.thumbs", qos: .utility)
    @ObservationIgnored private let previewGen = Generation()
    @ObservationIgnored private let thumbGen = Generation()
    @ObservationIgnored private var messageTask: Task<Void, Never>? = nil

    init() {
        loadImportedLUTs()
        if !Look.categories.contains(category) || (category == "My LUTs" && imported.isEmpty) { category = "All" }
        renderThumbs()
    }

    // MARK: Derived state

    var allLooks: [Look] { [Look.none] + Look.builtins + imported }

    var visibleLooks: [Look] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return allLooks.filter { l in
            if category == "Favorites" && !favorites.contains(l.id) { return false }
            if category != "All" && category != "Favorites" && !l.cats.contains(category) { return false }
            if !q.isEmpty && !(l.name + " " + l.about + " " + l.cats.joined(separator: " ")).lowercased().contains(q) { return false }
            return true
        }
    }

    var categories: [String] { Look.categories.filter { $0 != "My LUTs" || !imported.isEmpty } }

    var photo: PhotoItem? {
        guard let i = current, photos.indices.contains(i) else { return nil }
        return photos[i]
    }

    func look(_ id: String) -> Look { allLooks.first { $0.id == id } ?? Look.none }
    var look: Look { look(photo?.lookID ?? "none") }

    var adj: Adjust {
        get { photo?.adj ?? Adjust() }
        set {
            guard let i = current, photos.indices.contains(i), photos[i].adj != newValue else { return }
            photos[i].adj = newValue
            renderPreview()
        }
    }

    // MARK: Opening

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Photos"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        var types: [UTType] = [.image]
        if let cube = UTType(filenameExtension: "cube") { types.append(cube) }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK { open(panel.urls) }
    }

    func open(_ urls: [URL]) {
        let cubes = urls.filter { $0.pathExtension.lowercased() == "cube" }
        let images = urls.filter { $0.pathExtension.lowercased() != "cube" }
        if !cubes.isEmpty { importLUTs(cubes) }
        guard !images.isEmpty else { return }
        loading += images.count
        Task {
            var firstNew: Int? = nil
            var failed: [String] = []
            for url in images {
                let item = await Task.detached(priority: .userInitiated) { PhotoItem.load(url) }.value
                loading -= 1
                if let item {
                    photos.append(item)
                    if firstNew == nil { firstNew = photos.count - 1 }
                } else {
                    failed.append(url.lastPathComponent)
                }
            }
            if !failed.isEmpty { say("Couldn’t open " + failed.joined(separator: ", ") + ".") }
            if let firstNew { select(firstNew) }
        }
    }

    func select(_ i: Int) {
        guard photos.indices.contains(i) else { return }
        current = i
        compare = false
        renderOriginal()
        renderPreview()
        renderThumbs()
    }

    func close(_ i: Int) {
        guard photos.indices.contains(i) else { return }
        photos.remove(at: i)
        if photos.isEmpty {
            current = nil; preview = nil; original = nil
            renderThumbs()
        } else {
            select(min(max(0, (current ?? 0) > i ? (current ?? 0) - 1 : (current ?? 0)), photos.count - 1))
        }
    }

    func step(photo d: Int) {
        guard photos.count > 1, let i = current else { return }
        select((i + d + photos.count) % photos.count)
    }

    // MARK: Styles

    func setLook(_ id: String) {
        guard let i = current, photos.indices.contains(i) else { return }
        let l = look(id)
        photos[i].lookID = l.id
        photos[i].adj = Adjust.defaults(for: l, keeping: photos[i].adj)
        renderPreview()
    }

    func step(style d: Int) {
        let list = visibleLooks
        guard !list.isEmpty, photo != nil else { return }
        let i = list.firstIndex { $0.id == look.id } ?? -1
        setLook(list[(i + d + list.count) % list.count].id)
    }

    func toggleFavorite(_ id: String? = nil) {
        let id = id ?? look.id
        guard id != "none" else { return }
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
    }

    func resetAdjustments() {
        guard photo != nil else { return }
        adj = Adjust.defaults(for: look)
    }

    func applyToAll() {
        guard let p = photo else { return }
        for i in photos.indices { photos[i].lookID = p.lookID; photos[i].adj = p.adj }
        say("Applied \(look.name) to all \(photos.count) photos.")
    }

    // MARK: Rendering

    func renderPreview() {
        guard let p = photo else { preview = nil; return }
        let gen = previewGen.next()
        let look = self.look, adj = p.adj, img = p.preview, g = previewGen
        queue.async {
            guard g.isCurrent(gen) else { return }
            let cg = Renderer.shared.cgImage(Renderer.shared.apply(img, look: look, adj: adj))
            Task { @MainActor in
                guard g.isCurrent(gen), let cg else { return }
                self.preview = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }

    private func renderOriginal() {
        guard let p = photo else { original = nil; return }
        let img = p.preview
        queue.async {
            let cg = Renderer.shared.cgImage(img)
            Task { @MainActor in
                if let cg { self.original = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
            }
        }
    }

    func renderThumbs() {
        let base = photo?.square ?? Renderer.sample
        let looks = allLooks
        let gen = thumbGen.next(), g = thumbGen
        thumbQueue.async {
            var batch: [String: NSImage] = [:]
            for (n, l) in looks.enumerated() {
                guard g.isCurrent(gen) else { return }
                let out = Renderer.shared.apply(base, look: l, adj: Adjust.defaults(for: l))
                if let cg = Renderer.shared.cgImage(out) {
                    batch[l.id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
                if batch.count >= 6 || n == looks.count - 1 {
                    let ready = batch
                    batch = [:]
                    Task { @MainActor in
                        guard g.isCurrent(gen) else { return }
                        self.thumbs.merge(ready) { $1 }
                    }
                }
            }
        }
    }

    // MARK: LUTs

    private var lutFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Mickbook/LUTs", isDirectory: true)
    }

    private func loadImportedLUTs() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: lutFolder, includingPropertiesForKeys: nil) else { return }
        for url in files.filter({ $0.pathExtension.lowercased() == "cube" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if let text = try? String(contentsOf: url, encoding: .utf8), let lut = try? Cubes.parse(text) {
                imported.append(lutLook(url: url, lut: lut))
            }
        }
    }

    private func lutLook(url: URL, lut: CubeLUT) -> Look {
        Look(id: "lut:" + url.lastPathComponent, name: url.deletingPathExtension().lastPathComponent, cats: ["My LUTs"],
             about: "Imported .cube LUT (\(lut.size)³).", params: StyleParams(), lut: lut, fileURL: url)
    }

    func showImportLUTPanel() {
        let panel = NSOpenPanel()
        panel.title = "Import LUTs"
        panel.allowsMultipleSelection = true
        if let cube = UTType(filenameExtension: "cube") { panel.allowedContentTypes = [cube] }
        if panel.runModal() == .OK { importLUTs(panel.urls) }
    }

    func importLUTs(_ urls: [URL]) {
        let fm = FileManager.default
        try? fm.createDirectory(at: lutFolder, withIntermediateDirectories: true)
        var added: Look? = nil
        for url in urls {
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                let lut = try Cubes.parse(text)
                let dest = Exporter.uniqueURL(in: lutFolder, name: url.lastPathComponent)
                try fm.copyItem(at: url, to: dest)
                let l = lutLook(url: dest, lut: lut)
                imported.append(l)
                added = l
            } catch {
                say("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if let added {
            category = "My LUTs"
            renderThumbs()
            if photo != nil { setLook(added.id) }
            say(urls.count == 1 ? "Added \(added.name) to My LUTs." : "Added LUTs to My LUTs.")
        }
    }

    func removeLUT(_ id: String) {
        guard let l = imported.first(where: { $0.id == id }) else { return }
        if let url = l.fileURL { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        imported.removeAll { $0.id == id }
        Cubes.forget(id)
        favorites.remove(id)
        for i in photos.indices where photos[i].lookID == id { photos[i].lookID = "none" }
        if imported.isEmpty && category == "My LUTs" { category = "All" }
        renderPreview()
    }

    func saveCube(_ id: String? = nil) {
        let l = look(id ?? look.id)
        guard l.id != "none" else { return }
        let panel = NSSavePanel()
        panel.title = "Save Style as LUT"
        panel.nameFieldStringValue = l.name + ".cube"
        if let cube = UTType(filenameExtension: "cube") { panel.allowedContentTypes = [cube] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Cubes.text(for: l).write(to: url, atomically: true, encoding: .utf8); say("Saved \(url.lastPathComponent).") }
        catch { say("Couldn’t save the LUT: \(error.localizedDescription)") }
    }

    // MARK: Export

    var exportFolder: URL = {
        if let p = UserDefaults.standard.string(forKey: "exportFolder") { return URL(fileURLWithPath: p, isDirectory: true) }
        return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Mickbook", isDirectory: true)
    }() {
        didSet { UserDefaults.standard.set(exportFolder.path, forKey: "exportFolder") }
    }

    func beginExport(all: Bool) {
        guard photo != nil else { return }
        exportAll = all && photos.count > 1
        showExport = true
    }

    func runExport(format: ExportFormat, quality: Double, maxEdge: Int, reveal: Bool, progress: @escaping (Int, Int) -> Void) async -> Bool {
        let list = exportAll ? photos : (photo.map { [$0] } ?? [])
        let jobs = list.map { ExportJob(photo: $0, look: look($0.lookID)) }
        let folder = exportFolder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            say("Couldn’t create \(folder.path): \(error.localizedDescription)")
            return false
        }
        var written: [URL] = []
        for (i, job) in jobs.enumerated() {
            progress(i + 1, jobs.count)
            let dest = Exporter.uniqueURL(in: folder, name: Exporter.fileName(for: job, format: format))
            do {
                try await Task.detached(priority: .userInitiated) {
                    try Exporter.write(job, to: dest, format: format, quality: quality, maxEdge: maxEdge)
                }.value
                written.append(dest)
            } catch {
                say(error.localizedDescription)
                return false
            }
        }
        say("Exported \(written.count) photo\(written.count == 1 ? "" : "s") to \(folder.lastPathComponent).")
        if reveal { NSWorkspace.shared.activateFileViewerSelecting(written) }
        return true
    }

    // MARK: Messages

    func say(_ text: String) {
        message = text
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { message = nil }
        }
    }
}
