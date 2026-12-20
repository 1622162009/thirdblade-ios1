import SpriteKit
import UIKit

/// 主菜单
final class MenuScene: SKScene {

    private let gold = SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 1)
    private var hitRects: [(String, CGRect)] = []
    private var titleNode: SKLabelNode?

    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.02, green: 0.03, blue: 0.045, alpha: 1)
        AssetCatalog.shared.load()
        AssetCatalog.shared.loadActionMap()
        AudioManager.shared.prepare()
        buildBackground()
        buildTitle()
        buildButtons()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard abs(oldSize.width - size.width) > 1 || abs(oldSize.height - size.height) > 1 else { return }
        removeAllChildren()
        hitRects.removeAll()
        buildBackground()
        buildTitle()
        buildButtons()
    }

    private func buildBackground() {
        let cat = AssetCatalog.shared
        guard let first = cat.frames("forest_01").first else { return }
        let tex = cat.texture(first)
        let bg = SKSpriteNode(texture: tex)
        let s = max(size.width / max(1, tex.size().width), size.height / max(1, tex.size().height))
        bg.size = CGSize(width: tex.size().width * s, height: tex.size().height * s)
        bg.position = CGPoint(x: size.width / 2, y: size.height * 0.42)
        bg.alpha = 0.5
        bg.zPosition = -10
        addChild(bg)

        let shade = SKSpriteNode(color: SKColor(red: 0.01, green: 0.02, blue: 0.03, alpha: 0.72),
                                 size: size)
        shade.anchorPoint = .zero
        shade.zPosition = -9
        addChild(shade)
    }

    private func label(_ text: String, size fs: CGFloat, color: SKColor, bold: Bool = false) -> SKLabelNode {
        let l = SKLabelNode(fontNamed: bold ? "PingFangSC-Semibold" : "PingFangSC-Regular")
        l.text = text
        l.fontSize = fs
        l.fontColor = color
        l.verticalAlignmentMode = .center
        l.horizontalAlignmentMode = .center
        return l
    }

    private func buildTitle() {
        let t = label("第三把刀", size: min(64, size.width * 0.085), color: gold, bold: true)
        t.position = CGPoint(x: size.width / 2, y: size.height * 0.76)
        t.zPosition = 10
        addChild(t)
        titleNode = t

        let sub = label("THIRD BLADE  ·  iOS 重制版", size: 13, color: SKColor(white: 0.62, alpha: 1))
        sub.position = CGPoint(x: size.width / 2, y: size.height * 0.76 - 46)
        sub.zPosition = 10
        addChild(sub)

        let count = AssetCatalog.shared.totalFrames
        let info = label("原版素材 \(AssetCatalog.shared.groups.count) 组 / \(count) 帧", size: 11,
                         color: SKColor(white: 0.45, alpha: 1))
        info.position = CGPoint(x: size.width / 2, y: size.height * 0.13)
        info.zPosition = 10
        addChild(info)
    }

    private func buildButtons() {
        let items: [(String, String, SKColor)] = [
            ("btn.play", "开始战斗", SKColor(red: 0.62, green: 0.16, blue: 0.13, alpha: 1)),
            ("btn.gallery", "素材图鉴", SKColor(white: 0.16, alpha: 1)),
            ("btn.about", "关于本版本", SKColor(white: 0.12, alpha: 1))
        ]
        let h: CGFloat = 52
        let w: CGFloat = min(300, size.width * 0.42)
        let gap: CGFloat = 16
        var y = size.height * 0.50
        for (name, text, color) in items {
            let btn = SKSpriteNode(color: color, size: CGSize(width: w, height: h))
            btn.name = name
            btn.position = CGPoint(x: size.width / 2, y: y)
            btn.zPosition = 10
            btn.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            let border = SKShapeNode(rectOf: CGSize(width: w, height: h), cornerRadius: 8)
            border.strokeColor = SKColor(red: 0.72, green: 0.55, blue: 0.28, alpha: 0.5)
            border.lineWidth = 1
            border.fillColor = .clear
            btn.addChild(border)
            let l = label(text, size: 17, color: SKColor(white: 0.93, alpha: 1))
            btn.addChild(l)
            addChild(btn)
            hitRects.append((name, CGRect(x: size.width / 2 - w / 2, y: y - h / 2, width: w, height: h)))
            y -= (h + gap)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if childNode(withName: "about.cover") != nil { return }
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        for (name, rect) in hitRects where rect.contains(p) {
            switch name {
            case "btn.play":
                AudioManager.shared.play(.uiOk)
                Router.go(GameScene(size: size), from: self)
            case "btn.gallery":
                AudioManager.shared.play(.uiMove)
                Router.go(GalleryScene(size: size), from: self)
            case "btn.about":
                AudioManager.shared.play(.uiMove)
                showAbout()
            default: break
            }
            return
        }
    }

    private func showAbout() {
        let cover = SKSpriteNode(color: SKColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 0.94), size: size)
        cover.anchorPoint = .zero
        cover.position = .zero
        cover.zPosition = 50
        cover.name = "about.cover"
        addChild(cover)

        let lines = [
            "这是什么",
            "",
            "由 Android 包 com.com2us.thirdblade 的原始素材",
            "重建的 iOS 端工程（Swift + SpriteKit）。",
            "",
            "原版是 2011 年 com2us 自研 C++ 引擎：",
            "OpenGL ES 1.x 固定管线，仅 armeabi 32 位 ARM，",
            "iOS 无法加载这个 ELF，因此只能以素材重建。",
            "",
            "图集 52 组 / 5703 帧 / 39.7MB，逐帧 PNG 完整性已验证。",
            "",
            "（点击任意处返回）"
        ]
        var y = size.height * 0.82
        for (i, line) in lines.enumerated() {
            let l = label(line, size: i == 0 ? 18 : 12.5,
                          color: i == 0 ? gold : SKColor(white: 0.75, alpha: 1),
                          bold: i == 0)
            l.position = CGPoint(x: size.width / 2, y: y)
            l.zPosition = 51
            cover.addChild(l)
            y -= i == 0 ? 34 : 22
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        if let cover = childNode(withName: "about.cover") {
            let p = t.location(in: self)
            let l = cover.convert(p, from: self)
            if cover.frame.contains(l) || cover.contains(p) {
                cover.removeFromParent()
            }
        }
    }
}