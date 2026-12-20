import SpriteKit
import UIKit

/// 素材图鉴：52 组图集分页浏览，点开逐帧播放，用于核对提取结果
final class GalleryScene: SKScene {

    private let gold = SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 1)
    private let cat = AssetCatalog.shared

    private var page = 0
    private let perPage = 9
    private var hitRects: [(String, CGRect)] = []
    private var pageLabel = SKLabelNode()
    private var titleLabel = SKLabelNode()

    // 播放态
    private var playing = false
    private var playAtlas = ""
    private var playFrames: [SKTexture] = []
    private var playIndex = 0
    private var playSprite: SKSpriteNode?
    private var playInfo = SKLabelNode()
    private var playTimer: TimeInterval = 0

    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.02, green: 0.03, blue: 0.045, alpha: 1)
        cat.load()
        rebuild()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard abs(oldSize.width - size.width) > 1 else { return }
        rebuild()
    }

    private func label(_ s: String, size fs: CGFloat, color: SKColor, bold: Bool = false) -> SKLabelNode {
        let l = SKLabelNode(fontNamed: bold ? "PingFangSC-Semibold" : "PingFangSC-Regular")
        l.text = s
        l.fontSize = fs
        l.fontColor = color
        l.verticalAlignmentMode = .center
        l.horizontalAlignmentMode = .center
        return l
    }

    private func rebuild() {
        removeAllChildren()
        hitRects.removeAll()
        if playing { buildPlayer() } else { buildList() }
    }

    // MARK: - 列表
    private func buildList() {
        let names = cat.atlasNames
        let pages = max(1, Int(ceil(Double(names.count) / Double(perPage))))
        page = min(page, pages - 1)

        titleLabel = label("素材 · \(names.count) 组 / \(cat.totalFrames) 帧", size: 15, color: gold, bold: true)
        titleLabel.horizontalAlignmentMode = .left
        titleLabel.position = CGPoint(x: 24, y: size.height - 28)
        addChild(titleLabel)

        let back = label("返回", size: 13, color: SKColor(white: 0.8, alpha: 1))
        back.horizontalAlignmentMode = .right
        back.position = CGPoint(x: size.width - 24, y: size.height - 28)
        addChild(back)
        hitRects.append(("back", CGRect(x: size.width - 80, y: size.height - 50, width: 70, height: 40)))

        let cols = 3, rows = 3
        let top: CGFloat = size.height - 70
        let bottom: CGFloat = 78
        let marginX: CGFloat = 20
        let gap: CGFloat = 10
        let cellW = (size.width - marginX * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let cellH = (top - bottom - gap * CGFloat(rows - 1)) / CGFloat(rows)

        let start = page * perPage
        for i in 0..<perPage {
            let idx = start + i
            guard idx < names.count else { break }
            let name = names[idx]
            let frames = cat.frames(name)
            let col = i % cols, row = i / cols
            let cx = marginX + cellW / 2 + CGFloat(col) * (cellW + gap)
            let cy = top - cellH / 2 - CGFloat(row) * (cellH + gap)
            let rect = CGRect(x: cx - cellW / 2, y: cy - cellH / 2, width: cellW, height: cellH)

            let box = SKSpriteNode(color: SKColor(white: 0.09, alpha: 1),
                                   size: CGSize(width: cellW, height: cellH))
            box.position = CGPoint(x: cx, y: cy)
            box.zPosition = 1
            addChild(box)

            let border = SKShapeNode(rectOf: CGSize(width: cellW, height: cellH), cornerRadius: 6)
            border.strokeColor = SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 0.22)
            border.lineWidth = 1
            border.fillColor = .clear
            box.addChild(border)

            if let f = frames.first {
                let tex = cat.texture(f)
                let img = SKSpriteNode(texture: tex)
                let maxW = cellW * 0.62, maxH = cellH * 0.58
                let s = min(maxW / max(1, tex.size().width), maxH / max(1, tex.size().height))
                img.size = CGSize(width: tex.size().width * s, height: tex.size().height * s)
                img.position = CGPoint(x: 0, y: cellH * 0.10)
                img.zPosition = 2
                box.addChild(img)
            }

            let nm = label(name, size: 9.5, color: SKColor(white: 0.85, alpha: 1))
            nm.position = CGPoint(x: 0, y: -cellH * 0.28)
            nm.zPosition = 3
            box.addChild(nm)

            let meta = label("\(frames.count) 帧 · \(frames.first?.width ?? 0)×\(frames.first?.height ?? 0)",
                             size: 8.5, color: SKColor(white: 0.5, alpha: 1))
            meta.position = CGPoint(x: 0, y: -cellH * 0.40)
            meta.zPosition = 3
            box.addChild(meta)

            hitRects.append((name, rect))
        }

        // 翻页
        let prev = label("◀ 上一页", size: 13, color: page > 0 ? gold : SKColor(white: 0.28, alpha: 1))
        prev.position = CGPoint(x: size.width * 0.22, y: 42)
        addChild(prev)
        hitRects.append(("prev", CGRect(x: size.width * 0.22 - 60, y: 24, width: 120, height: 36)))

        pageLabel = label("\(page + 1) / \(pages)", size: 12, color: SKColor(white: 0.6, alpha: 1))
        pageLabel.position = CGPoint(x: size.width / 2, y: 42)
        addChild(pageLabel)

        let next = label("下一页 ▶", size: 13, color: page < pages - 1 ? gold : SKColor(white: 0.28, alpha: 1))
        next.position = CGPoint(x: size.width * 0.78, y: 42)
        addChild(next)
        hitRects.append(("next", CGRect(x: size.width * 0.78 - 60, y: 24, width: 120, height: 36)))
    }

    // MARK: - 播放
    private func buildPlayer() {
        guard let first = playFrames.first else { return }
        backgroundColor = SKColor(red: 0.02, green: 0.03, blue: 0.045, alpha: 1)

        let s = SKSpriteNode(texture: first)
        let maxW = size.width * 0.7, maxH = size.height * 0.72
        let k = min(maxW / max(1, first.size().width), maxH / max(1, first.size().height), 10)
        s.size = CGSize(width: first.size().width * k, height: first.size().height * k)
        s.position = CGPoint(x: size.width / 2, y: size.height * 0.46)
        s.zPosition = 2
        addChild(s)
        playSprite = s

        let t = label(playAtlas, size: 15, color: gold, bold: true)
        t.position = CGPoint(x: size.width / 2, y: size.height - 30)
        addChild(t)

        playInfo = label("", size: 12, color: SKColor(white: 0.65, alpha: 1))
        playInfo.position = CGPoint(x: size.width / 2, y: 34)
        addChild(playInfo)

        let hint = label("点击任意处返回列表", size: 11, color: SKColor(white: 0.4, alpha: 1))
        hint.position = CGPoint(x: size.width / 2, y: 14)
        addChild(hint)
    }

    private func startPlay(_ name: String) {
        playAtlas = name
        let frames = cat.frames(name)
        playFrames = Array(frames.prefix(240)).map { cat.texture($0) }
        playIndex = 0
        playing = true
        playTimer = 0
        rebuild()
        updatePlayInfo()
    }

    private func updatePlayInfo() {
        guard let img = playFrames.first else { return }
        playInfo.text = "\(playIndex + 1) / \(playFrames.count)   \(Int(img.size().width))×\(Int(img.size().height))"
    }

    override func update(_ currentTime: TimeInterval) {
        guard playing, !playFrames.isEmpty else { return }
        playTimer += 1.0 / 60.0
        let fps: TimeInterval = playFrames.count > 200 ? 1.0 / 30.0 : 1.0 / 12.0
        if playTimer >= fps {
            playTimer = 0
            playIndex = (playIndex + 1) % playFrames.count
            playSprite?.texture = playFrames[playIndex]
            updatePlayInfo()
        }
    }

    // MARK: - 触摸
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)

        if playing {
            playing = false
            playSprite = nil
            playFrames = []
            rebuild()
            return
        }

        for (name, rect) in hitRects where rect.contains(p) {
            switch name {
            case "back":
                Router.go(MenuScene(size: size), from: self)
            case "prev":
                if page > 0 { page -= 1; rebuild() }
            case "next":
                let pages = max(1, Int(ceil(Double(cat.atlasNames.count) / Double(perPage))))
                if page < pages - 1 { page += 1; rebuild() }
            default:
                startPlay(name)
            }
            return
        }
    }
}