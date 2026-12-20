import Foundation
import UIKit
import SpriteKit

/// 一帧的描述，对应提取器写入 manifest.json 的 atlas 条目
struct AtlasFrame {
    let atlas: String
    let index: Int
    let file: String       // 例如 "png/kale_2hsword_000.png"
    let width: Int
    let height: Int
}

/// 素材目录：读 Resources/Assets/manifest.json（目录以 folder reference 方式打进包内）
final class AssetCatalog {
    static let shared = AssetCatalog()

    private struct Manifest: Decodable {
        struct Entry: Decodable {
            let atlas: String
            let index: Int
            let file: String
            let width: Int
            let height: Int
            let bytes: Int
        }
        let atlases: [Entry]
    }

    private(set) var groups: [String: [AtlasFrame]] = [:]
    private var cache: [String: SKTexture] = [:]
    private let lock = NSLock()
    private var didLoad = false

    private init() {}

    func load() {
        guard !didLoad else { return }
        didLoad = true
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Assets"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(Manifest.self, from: data) else {
            return
        }
        var g: [String: [AtlasFrame]] = [:]
        for e in m.atlases {
            g[e.atlas, default: []].append(
                AtlasFrame(atlas: e.atlas, index: e.index, file: e.file, width: e.width, height: e.height)
            )
        }
        for k in g.keys { g[k]?.sort { $0.index < $1.index } }
        groups = g
    }

    var atlasNames: [String] {
        groups.keys.sorted { (groups[$0]?.count ?? 0) > (groups[$1]?.count ?? 0) }
    }

    func frames(_ atlas: String) -> [AtlasFrame] { groups[atlas] ?? [] }

    var totalFrames: Int { groups.values.reduce(0) { $0 + $1.count } }

    func image(_ f: AtlasFrame) -> UIImage? {
        let ns = f.file as NSString
        let dir = "Assets/" + ns.deletingLastPathComponent
        let base = (ns.lastPathComponent as NSString).deletingPathExtension
        if let p = Bundle.main.path(forResource: base, ofType: "png", inDirectory: dir) {
            return UIImage(contentsOfFile: p)
        }
        return UIImage(named: f.file)
    }

    func texture(_ f: AtlasFrame) -> SKTexture {
        lock.lock(); defer { lock.unlock() }
        if let t = cache[f.file] { return t }
        let t: SKTexture
        if let img = image(f) {
            t = SKTexture(image: img)
        } else {
            t = SKTexture(imageNamed: f.file)
        }
        t.filteringMode = .nearest
        cache[f.file] = t
        return t
    }

    func textures(_ atlas: String, limit: Int = Int.max) -> [SKTexture] {
        Array(frames(atlas).prefix(limit)).map { texture($0) }
    }

    /// 均匀采样：保持整段姿态变化，同时把帧数压到 limit
    static func sample(_ list: [SKTexture], limit: Int) -> [SKTexture] {
        guard limit > 1, list.count > limit else { return list }
        let step = Double(list.count - 1) / Double(limit - 1)
        return (0..<limit).map { list[Int((Double($0) * step).rounded())] }
    }

    /// 把整段帧序列按比例切成动作段（原版动作索引未公开，这里给出可调近似）
    static func segment(_ list: [SKTexture], from: CGFloat, to: CGFloat) -> [SKTexture] {
        guard !list.isEmpty else { return [] }
        let n = CGFloat(list.count)
        let a = min(list.count - 1, Int((from * n).rounded(.down)))
        let b = max(a + 1, Int((to * n).rounded(.down)))
        return Array(list[a..<min(b, list.count)])
    }

    // MARK: - 自动推断的动作段（actions-map.json）

    struct ActionSeg {
        let label: String
        let from: Int
        let count: Int
    }

    private struct ActionMapFile: Decodable {
        struct Atlas: Decodable {
            struct Seg: Decodable {
                let from: Int
                let count: Int
                let label: String
            }
            let atlas: String
            let frameCount: Int
            let segments: [Seg]
        }
        let atlases: [Atlas]
    }

    private(set) var actionMaps: [String: [String: ActionSeg]] = [:]

    func loadActionMap() {
        guard actionMaps.isEmpty else { return }
        guard let url = Bundle.main.url(forResource: "actions-map", withExtension: "json", subdirectory: "Assets"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(ActionMapFile.self, from: data) else {
            return
        }
        var out: [String: [String: ActionSeg]] = [:]
        for a in m.atlases {
            var byLabel: [String: ActionSeg] = [:]
            for s in a.segments {
                // 同一 label 出现多次时保留帧数最多的一段
                if let old = byLabel[s.label], old.count >= s.count { continue }
                byLabel[s.label] = ActionSeg(label: s.label, from: s.from, count: s.count)
            }
            out[a.atlas] = byLabel
        }
        actionMaps = out
    }

    /// 取某一 atlas 的动作段纹理；label 不存在时返回 nil，调用方回退到等分近似
    func actionTextures(_ atlas: String, label: String) -> [SKTexture]? {
        loadActionMap()
        guard let seg = actionMaps[atlas]?[label], seg.count > 1 else { return nil }
        let all = frames(atlas)
        guard seg.from >= 0, seg.from < all.count else { return nil }
        let end = min(all.count, seg.from + seg.count)
        return (seg.from..<end).map { texture(all[$0]) }
    }

    /// 某 atlas 是否具备可用动作表
    func hasActionMap(_ atlas: String) -> Bool {
        loadActionMap()
        guard let m = actionMaps[atlas] else { return false }
        return m["idle"] != nil || m["run"] != nil || m["atk1"] != nil
    }

    // MARK: - 引擎判定脉冲（action-events.json）

    private struct ActionEventsFile: Decodable {
        struct Atlas: Decodable {
            let atlas: String
            let frames: Int
            let slotA: [Int]
            let slotB: [Int]
        }
        let atlases: [Atlas]
    }

    private(set) var actionEvents: [String: ActionEventsFile.Atlas] = [:]

    func loadActionEvents() {
        guard actionEvents.isEmpty else { return }
        guard let url = Bundle.main.url(forResource: "action-events", withExtension: "json", subdirectory: "Assets"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(ActionEventsFile.self, from: data) else { return }
        var out: [String: ActionEventsFile.Atlas] = [:]
        for a in m.atlases { out[a.atlas] = a }
        actionEvents = out
    }

    /// 某动作段里第一处判定帧的相对位置（0..1）；没有脉冲时返回 nil
    func pulsePos(_ atlas: String, from: Int, count: Int) -> Double? {
        loadActionEvents()
        guard let ev = actionEvents[atlas], count > 0 else { return nil }
        let hi = from + count
        var best: Int?
        for list in [ev.slotA, ev.slotB] {
            for f in list where f >= from && f < hi {
                if best == nil || f < (best ?? Int.max) { best = f }
            }
        }
        guard let b = best else { return nil }
        return Double(b - from) / Double(count)
    }
}