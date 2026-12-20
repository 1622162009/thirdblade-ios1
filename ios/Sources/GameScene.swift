import SpriteKit
import UIKit

/// 横版战斗场景（SpriteKit 重建）
final class GameScene: SKScene {

    private enum C {
        static let playerAtlas = "kale_2hsword"
        static let bgAtlas = "forest_01"
        static let gravity: CGFloat = 2000
        static let moveSpeed: CGFloat = 240
        static let jumpSpeed: CGFloat = 880
        static let worldWidth: CGFloat = 4200
    }

    private struct Kind {
        let atlas: String
        let hp: CGFloat
        let speed: CGFloat
        let scale: CGFloat
    }

    private let kinds: [Kind] = [
        Kind(atlas: "zombie_male", hp: 3, speed: 46, scale: 1.9),
        Kind(atlas: "zombie_female", hp: 4, speed: 62, scale: 1.9),
        Kind(atlas: "zombie_hunter", hp: 5, speed: 78, scale: 1.9),
        Kind(atlas: "mon_mutant", hp: 8, speed: 38, scale: 1.7)
    ]

    // MARK: - 战斗单位
    private final class Fighter: SKSpriteNode {
        var seg: [String: [SKTexture]] = [:]
        var stateName = ""
        var stateTime: CGFloat = 0
        var hp: CGFloat = 1
        var maxHp: CGFloat = 1
        var face: CGFloat = 1
        var moveSpeed: CGFloat = 0
        var vy: CGFloat = 0
        var height: CGFloat = 0
        var groundY: CGFloat = 0
        var cooldown: CGFloat = 0
        var isDead = false
        var hitFlash: CGFloat = 0
        var isPlayer = false
        var atlasName = ""      // 该单位的图集名，用于查引擎判定脉冲
        var hitDone = false     // 本次挥砍是否已结算过伤害
        var hitAt: CGFloat = 0.10   // 命中时刻（秒），由判定脉冲换算

        func play(_ name: String, loop: Bool, frameRate: TimeInterval = 0.07) {
            guard stateName != name, let frames = seg[name], !frames.isEmpty else { return }
            stateName = name
            stateTime = 0
            removeAction(forKey: "anim")
            let anim = SKAction.animate(with: frames, timePerFrame: frameRate, resize: false, restore: false)
            run(loop ? SKAction.repeatForever(anim) : anim, withKey: "anim")
        }

        func setFace(_ f: CGFloat) {
            face = f < 0 ? -1 : 1
            xScale = abs(xScale) * face
        }
    }

    // MARK: - 节点
    private let cam = SKCameraNode()
    private let world = SKNode()
    private var player: Fighter?
    private var enemies: [Fighter] = []
    private var pool: [(Kind, [String: [SKTexture]])] = []
    private var bgTextures: [SKTexture] = []
    private var bgSprites: [SKSpriteNode] = []
    private var groundY: CGFloat = 0
    private var lastTime: TimeInterval = 0
    private var spawnTimer: TimeInterval = 0.6
    private var score = 0
    private var combo = 0
    private var comboTimer: TimeInterval = 0
    private var running = false
    private var ready = false

    private var hpFill = SKSpriteNode()
    private var hpLabel = SKLabelNode()
    private var scoreLabel = SKLabelNode()
    private var comboLabel = SKLabelNode()
    private var stickBase = SKSpriteNode()
    private var stickKnob = SKSpriteNode()
    private var atkBtn = SKSpriteNode()
    private var jumpBtn = SKSpriteNode()
    private var backBtn = SKSpriteNode()
    private var statusLabel = SKLabelNode()

    private var stickTouch: UITouch?
    private var stickCenter: CGPoint = .zero
    private var moveDir: CGFloat = 0
    private var bgFrameTimer: TimeInterval = 0
    private var bgIndex = 0

    // MARK: - 生命周期
    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.02, green: 0.03, blue: 0.04, alpha: 1)
        addChild(world)
        addChild(cam)
        camera = cam
        groundY = size.height * 0.24
        AssetCatalog.shared.loadActionMap()
        AudioManager.shared.prepare()
        buildHud()
        buildGround()
        loadAssets()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard abs(oldSize.width - size.width) > 1 || abs(oldSize.height - size.height) > 1 else { return }
        groundY = size.height * 0.24
        layoutHud()
        layoutGround()
        if let p = player { p.groundY = groundY; p.position.y = groundY + p.height }
    }

    // MARK: - 素材
    private func loadAssets() {
        let cat = AssetCatalog.shared
        cat.load()
        statusLabel.text = "载入战斗素材…"
        statusLabel.isHidden = false

        let playerFrames = cat.frames(C.playerAtlas)
        let bgFrames = cat.frames(C.bgAtlas)
        let enemySpecs = kinds.map { ($0, cat.frames($0.atlas)) }

        DispatchQueue.global(qos: .userInitiated).async {
            let playerTex = playerFrames.map { cat.texture($0) }
            let bgTex = bgFrames.map { cat.texture($0) }
            var enemyTex: [(Kind, [SKTexture])] = []
            for (kind, frames) in enemySpecs {
                let limit = min(64, frames.count)
                enemyTex.append((kind, Array(frames.prefix(limit)).map { cat.texture($0) }))
            }
            DispatchQueue.main.async {
                self.applyAssets(player: playerTex, bg: bgTex, enemies: enemyTex)
            }
        }
    }

    private func applyAssets(player playerFrames: [SKTexture], bg: [SKTexture], enemies: [(Kind, [SKTexture])]) {
        guard let canvas = self.view else { return }

        // 背景
        bgTextures = bg
        guard let firstBg = bg.first else { return }
        let scale = max(size.width / max(1, firstBg.size().width), size.height * 0.85 / max(1, firstBg.size().height))
        let w = firstBg.size().width * scale
        let count = Int(ceil(size.width / max(1, w))) + 2
        for i in 0..<count {
            let s = SKSpriteNode(texture: firstBg)
            s.size = CGSize(width: w, height: firstBg.size().height * scale)
            s.anchorPoint = CGPoint(x: 0, y: 0)
            s.position = CGPoint(x: CGFloat(i) * w, y: groundY - s.size.height * 0.12)
            s.zPosition = -20
            s.alpha = 0.85
            world.addChild(s)
            bgSprites.append(s)
        }

        // 玩家
        let p = Fighter(texture: playerFrames.first, color: .clear, size: playerFrames.first?.size() ?? CGSize(width: 64, height: 64))
        p.anchorPoint = CGPoint(x: 0.5, y: 0)
        p.size = p.texture?.size() ?? CGSize(width: 64, height: 64)
        p.seg = self.segments(playerFrames, atlas: C.playerAtlas)
        p.atlasName = C.playerAtlas
        p.hp = 100
        p.maxHp = 100
        p.groundY = groundY
        p.position = CGPoint(x: 220, y: groundY)
        p.zPosition = 5
        p.isPlayer = true
        p.xScale = 2.2
        p.yScale = 2.2
        p.play("idle", loop: true, frameRate: 0.12)
        world.addChild(p)
        player = p

        // 敌人素材池
        pool = enemies.map { ($0.0, self.segments($0.1, atlas: $0.0.atlas)) }

        statusLabel.isHidden = true
        // 场景坐标原点在左下角，内容铺在 0...size.height；相机必须抬到屏幕中心，否则只露出顶部一条
        cam.position = CGPoint(x: p.position.x, y: size.height / 2)
        ready = true
        running = true
        lastTime = 0
        _ = canvas
    }

    private func segments(_ frames: [SKTexture], atlas: String) -> [String: [SKTexture]] {
        let spec: [(String, CGFloat, CGFloat, Int)] = [
            ("idle", 0.00, 0.12, 8),
            ("run", 0.12, 0.30, 10),
            ("atk1", 0.30, 0.42, 6),
            ("atk2", 0.42, 0.54, 6),
            ("atk3", 0.54, 0.66, 7),
            ("jump", 0.66, 0.74, 4),
            ("hit", 0.74, 0.84, 3),
            ("die", 0.84, 1.00, 10)
        ]
        let cat = AssetCatalog.shared
        let hasMap = cat.hasActionMap(atlas)
        var out: [String: [SKTexture]] = [:]
        for (name, a, b, cap) in spec {
            if hasMap, let real = cat.actionTextures(atlas, label: name), real.count >= 2 {
                // 真实动作段：整段均匀采样，避免一帧 4 秒的长镜头
                out[name] = AssetCatalog.sample(real, limit: max(4, min(20, cap * 2)))
                continue
            }
            let seg = AssetCatalog.segment(frames, from: a, to: b)
            out[name] = seg.count > cap ? Array(seg.prefix(cap)) : seg
        }
        return out
    }

    // MARK: - 场景搭建
    private func buildGround() {
        layoutGround()
    }

    private func layoutGround() {
        world.childNode(withName: "ground")?.removeFromParent()
        let g = SKSpriteNode(color: SKColor(red: 0.06, green: 0.07, blue: 0.06, alpha: 1),
                             size: CGSize(width: C.worldWidth, height: 400))
        g.anchorPoint = CGPoint(x: 0, y: 1)
        g.position = CGPoint(x: 0, y: groundY + 1)
        g.name = "ground"
        g.zPosition = -5
        world.addChild(g)

        let line = SKShapeNode(rectOf: CGSize(width: C.worldWidth, height: 1))
        line.strokeColor = SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 0.25)
        line.fillColor = line.strokeColor
        line.position = CGPoint(x: C.worldWidth / 2, y: groundY)
        line.zPosition = -4
        world.addChild(line)
    }

    private func hudLabel(_ text: String, size fs: CGFloat, color: SKColor, bold: Bool = false) -> SKLabelNode {
        let l = SKLabelNode(fontNamed: bold ? "PingFangSC-Semibold" : "PingFangSC-Regular")
        l.text = text
        l.fontSize = fs
        l.fontColor = color
        l.verticalAlignmentMode = .center
        return l
    }

    private func buildHud() {
        let halfW = size.width / 2, halfH = size.height / 2

        let hpHolder = SKSpriteNode(color: SKColor(white: 0.12, alpha: 0.9),
                                    size: CGSize(width: 220, height: 16))
        hpHolder.anchorPoint = CGPoint(x: 0, y: 0.5)
        hpHolder.position = CGPoint(x: -halfW + 24, y: halfH - 26)
        hpHolder.zPosition = 100
        cam.addChild(hpHolder)

        hpFill = SKSpriteNode(color: SKColor(red: 0.22, green: 0.72, blue: 0.34, alpha: 1),
                              size: CGSize(width: 220, height: 16))
        hpFill.anchorPoint = CGPoint(x: 0, y: 0.5)
        hpFill.position = CGPoint(x: -halfW + 24, y: halfH - 26)
        hpFill.zPosition = 101
        cam.addChild(hpFill)

        hpLabel = hudLabel("100", size: 11, color: SKColor(white: 0.92, alpha: 1))
        hpLabel.horizontalAlignmentMode = .right
        hpLabel.position = CGPoint(x: -halfW + 236, y: halfH - 26)
        hpLabel.zPosition = 102
        cam.addChild(hpLabel)

        scoreLabel = hudLabel("SCORE 0", size: 13, color: SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 1))
        scoreLabel.horizontalAlignmentMode = .right
        scoreLabel.position = CGPoint(x: halfW - 20, y: halfH - 26)
        scoreLabel.zPosition = 102
        cam.addChild(scoreLabel)

        comboLabel = hudLabel("", size: 30, color: SKColor(red: 1, green: 0.85, blue: 0.48, alpha: 1), bold: true)
        comboLabel.position = CGPoint(x: 0, y: halfH * 0.18)
        comboLabel.zPosition = 102
        comboLabel.alpha = 0
        cam.addChild(comboLabel)

        // 摇杆
        stickBase = SKSpriteNode(color: SKColor(white: 1, alpha: 0.07),
                                 size: CGSize(width: 116, height: 116))
        stickBase.position = CGPoint(x: -halfW + 100, y: -halfH + 100)
        stickBase.zPosition = 100
        stickBase.name = "stick"
        cam.addChild(stickBase)

        stickKnob = SKSpriteNode(color: SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 0.65),
                                 size: CGSize(width: 48, height: 48))
        stickKnob.position = .zero
        stickKnob.zPosition = 101
        stickBase.addChild(stickKnob)

        // 动作按钮
        atkBtn = button("斩", color: SKColor(red: 0.55, green: 0.16, blue: 0.13, alpha: 0.92),
                        size: CGSize(width: 84, height: 84))
        atkBtn.position = CGPoint(x: halfW - 76, y: -halfH + 82)
        atkBtn.name = "btn.atk"
        cam.addChild(atkBtn)

        jumpBtn = button("跳", color: SKColor(white: 0.16, alpha: 0.92),
                         size: CGSize(width: 70, height: 70))
        jumpBtn.position = CGPoint(x: halfW - 178, y: -halfH + 66)
        jumpBtn.name = "btn.jump"
        cam.addChild(jumpBtn)

        backBtn = button("×", color: SKColor(white: 0.14, alpha: 0.9), size: CGSize(width: 34, height: 34))
        backBtn.position = CGPoint(x: -halfW + 22, y: -halfH + 24)
        backBtn.name = "btn.back"
        cam.addChild(backBtn)

        statusLabel = hudLabel("载入中…", size: 15, color: SKColor(white: 0.7, alpha: 1))
        statusLabel.position = .zero
        statusLabel.zPosition = 110
        cam.addChild(statusLabel)
    }

    private func button(_ text: String, color: SKColor, size bs: CGSize) -> SKSpriteNode {
        let n = SKSpriteNode(color: color, size: bs)
        let ring = SKShapeNode(circleOfRadius: bs.width / 2)
        ring.strokeColor = SKColor(red: 0.85, green: 0.71, blue: 0.42, alpha: 0.35)
        ring.fillColor = .clear
        ring.lineWidth = 1.5
        n.addChild(ring)
        let l = hudLabel(text, size: bs.width * 0.28, color: SKColor(white: 0.95, alpha: 1), bold: true)
        n.addChild(l)
        n.zPosition = 100
        return n
    }

    private func layoutHud() {
        cam.removeAllChildren()
        buildHud()
        if let p = player { updateHp(p) }
    }

    // MARK: - 主循环
    override func update(_ currentTime: TimeInterval) {
        guard ready, running, let p = player else { return }
        if lastTime == 0 { lastTime = currentTime; return }
        var dt = CGFloat(currentTime - lastTime)
        lastTime = currentTime
        if dt > 0.05 { dt = 0.05 }

        step(dt, p: p)
        updateCamera()
        updateBackground()
    }

    private func step(_ dt: CGFloat, p: Fighter) {
        p.cooldown = max(0, p.cooldown - dt)
        p.stateTime += dt

        let moving = moveDir != 0
        let attacking = p.stateName.hasPrefix("atk")

        if !attacking && !p.isDead {
            if moving {
                p.position.x += moveDir * C.moveSpeed * dt
                p.setFace(moveDir)
                if p.height <= 0 { p.play("run", loop: true, frameRate: 0.06) }
            } else if p.height <= 0 {
                p.play("idle", loop: true, frameRate: 0.12)
            }
        }
        p.position.x = max(60, min(C.worldWidth - 60, p.position.x))

        // 跳跃物理
        p.vy -= C.gravity * dt
        p.height += p.vy * dt
        if p.height <= 0 {
            p.height = 0
            if p.vy < 0 { p.vy = 0 }
            if p.stateName == "jump" { p.play(moving ? "run" : "idle", loop: true) }
        }
        p.position.y = p.groundY + p.height

        // 攻击判定：命中时刻由引擎判定脉冲决定，每次挥砍只结算一次
        if attacking && !p.hitDone && p.stateTime >= p.hitAt && !p.isDead {
            p.hitDone = true
            let hx = p.position.x + p.face * 80
            for e in enemies where !e.isDead {
                if abs(e.position.x - hx) < 110 && abs(e.position.y - p.position.y) < 130 {
                    hit(e, by: p)
                }
            }
            if p.stateTime > 0.30 && (p.stateName == "atk1" || p.stateName == "atk2") {
                // 连击窗口结束后接回站姿（攻击键在窗口内按下会续下一段）
            }
        }
        if attacking && p.stateTime > 0.42 {
            p.play(moving ? "run" : "idle", loop: true)
        }
        if p.stateName == "hit" && p.stateTime > 0.30 {
            p.play("idle", loop: true)
        }

        // 敌人
        for e in enemies {
            if e.isDead { continue }
            e.stateTime += dt
            let dir: CGFloat = p.position.x >= e.position.x ? 1 : -1
            e.setFace(dir)
            if !(e.stateName == "hit" && e.stateTime < 0.22) {
                e.position.x += dir * e.moveSpeed * dt
                e.play("run", loop: true, frameRate: 0.09)
            }
            if abs(e.position.x - p.position.x) < 60 && abs(e.position.y - p.position.y) < 90 && p.cooldown <= 0 {
                p.hp -= 6
                p.cooldown = 0.6
                p.play("hit", loop: false, frameRate: 0.06)
                AudioManager.shared.play(.hurt, volume: 0.9)
                updateHp(p)
                if p.hp <= 0 { defeat() }
            }
        }
        enemies.removeAll { $0.isDead && $0.alpha <= 0.01 }

        // 连击计时
        if comboTimer > 0 {
            comboTimer -= Double(dt)
            if comboTimer <= 0 {
                combo = 0
                comboLabel.alpha = 0
            }
        }

        // 刷怪
        spawnTimer -= Double(dt)
        if spawnTimer <= 0 && enemies.count < 6 {
            spawnEnemy()
            spawnTimer = 1.1 + Double.random(in: 0...1)
        }
    }

    private func hit(_ e: Fighter, by p: Fighter) {
        e.hp -= 1
        e.hitFlash = 0.18
        e.stateTime = 0
        e.play("hit", loop: false, frameRate: 0.05)
        AudioManager.shared.play(.hit, volume: 0.9)
        if e.hp <= 0 {
            e.isDead = true
            AudioManager.shared.play(.monsterDie, volume: 0.8)
            e.removeAction(forKey: "anim")
            if let die = e.seg["die"], !die.isEmpty {
                e.run(SKAction.sequence([
                    SKAction.animate(with: die, timePerFrame: 0.07, resize: false, restore: false),
                    SKAction.fadeOut(withDuration: 0.25)
                ]))
            } else {
                e.run(SKAction.fadeOut(withDuration: 0.3))
            }
            combo += 1
            comboTimer = 1.4
            score += 100 + combo * 10
            showCombo()
            scoreLabel.text = "SCORE \(score)"
        }
    }

    private func showCombo() {
        guard combo >= 2 else { comboLabel.alpha = 0; return }
        comboLabel.text = "\(combo) HIT"
        comboLabel.removeAllActions()
        comboLabel.alpha = 1
        comboLabel.setScale(1.25)
        comboLabel.run(SKAction.scale(to: 1.0, duration: 0.12))
    }

    private func updateHp(_ p: Fighter) {
        let pct = max(0, min(1, p.hp / p.maxHp))
        hpFill.xScale = pct
        hpLabel.text = "\(max(0, Int(p.hp)))"
        hpFill.color = pct > 0.5 ? SKColor(red: 0.22, green: 0.72, blue: 0.34, alpha: 1)
                                 : SKColor(red: 0.78, green: 0.26, blue: 0.2, alpha: 1)
    }

    private func defeat() {
        guard running else { return }
        running = false
        AudioManager.shared.play(.die)
        comboLabel.text = "败北"
        comboLabel.alpha = 1
        comboLabel.setScale(1.4)
        run(SKAction.sequence([
            SKAction.wait(forDuration: 1.5),
            SKAction.run { [weak self] in
                guard let self = self else { return }
                Router.go(MenuScene(size: self.size), from: self)
            }
        ]))
    }

    private func spawnEnemy() {
        guard let spec = pool.randomElement() else { return }
        let (kind, seg) = spec
        let first = seg["run"]?.first ?? seg["idle"]?.first
        let e = Fighter(texture: first, color: .clear, size: first?.size() ?? CGSize(width: 64, height: 64))
        e.anchorPoint = CGPoint(x: 0.5, y: 0)
        e.size = first?.size() ?? CGSize(width: 64, height: 64)
        e.seg = seg
        e.atlasName = kind.atlas
        e.hp = kind.hp
        e.maxHp = kind.hp
        e.moveSpeed = kind.speed
        e.groundY = groundY
        let dir: CGFloat = Bool.random() ? 1 : -1
        e.position = CGPoint(x: player!.position.x + dir * (size.width * 0.55 + CGFloat.random(in: 0...200)),
                             y: groundY)
        e.xScale = kind.scale
        e.yScale = kind.scale
        e.zPosition = 4
        e.play("run", loop: true, frameRate: 0.09)
        world.addChild(e)
        enemies.append(e)
    }

    private func updateCamera() {
        guard let p = player else { return }
        let halfW = size.width / 2
        let target = max(halfW, min(C.worldWidth - halfW, p.position.x))
        cam.position.x += (target - cam.position.x) * 0.18
        cam.position.y = size.height / 2
    }

    private func updateBackground() {
        guard let first = bgTextures.first else { return }
        let w = bgSprites.first?.size.width ?? first.size().width
        guard w > 1 else { return }
        let par: CGFloat = 0.35
        var off = (cam.position.x * par).truncatingRemainder(dividingBy: w)
        if off < 0 { off += w }
        let left = cam.position.x - size.width / 2
        if bgTextures.count > 1 {
            bgFrameTimer += 1.0 / 60.0
            if bgFrameTimer > 0.07 {
                bgFrameTimer = 0
                bgIndex = (bgIndex + 1) % bgTextures.count
                let tex = bgTextures[bgIndex]
                for s in bgSprites { s.texture = tex }
            }
        }
        for (i, s) in bgSprites.enumerated() {
            s.position.x = left + CGFloat(i) * w - off
        }
    }

    // MARK: - 输入
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: cam)
            if atkBtn.contains(p) || boxHit(p, atkBtn) { attack(); continue }
            if boxHit(p, jumpBtn) { jump(); continue }
            if boxHit(p, backBtn) {
                running = false
                Router.go(MenuScene(size: size), from: self)
                return
            }
            if boxHit(p, stickBase) {
                stickTouch = t
                stickCenter = stickBase.position
                stickKnob.position = .zero
            }
        }
    }

    private func boxHit(_ p: CGPoint, _ node: SKNode) -> Bool {
        let s = node.calculateAccumulatedFrame().size
        return abs(p.x - node.position.x) < s.width / 2 * 1.4
            && abs(p.y - node.position.y) < s.height / 2 * 1.4
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let st = stickTouch, touches.contains(st) else { return }
        let p = st.location(in: cam)
        var dx = p.x - stickCenter.x
        let dy = p.y - stickCenter.y
        let radius = stickBase.size.width / 2.3
        let len = max(1, sqrt(dx * dx + dy * dy))
        dx = dx / len * min(len, radius)
        stickKnob.position = CGPoint(x: dx, y: CGFloat(0))
        moveDir = dx > 14 ? 1 : (dx < -14 ? -1 : 0)
        _ = dy
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let st = stickTouch, touches.contains(st) {
            stickTouch = nil
            stickKnob.position = .zero
            moveDir = 0
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let st = stickTouch, touches.contains(st) {
            stickTouch = nil
            stickKnob.position = .zero
            moveDir = 0
        }
    }

    private func attack() {
        guard running, let p = player, !p.isDead else { return }
        if p.stateName.hasPrefix("atk") {
            // 连招：命中窗口内再次按下推进下一段
            if p.stateTime > 0.16 {
                let next = p.stateName == "atk1" ? "atk2" : "atk3"
                p.play(next, loop: false, frameRate: 0.05)
                beginHitWindow(p, label: next)
                AudioManager.shared.play(.swing, volume: 0.85)
            }
            return
        }
        guard p.height <= 0.5 else { return }
        p.play("atk1", loop: false, frameRate: 0.05)
        beginHitWindow(p, label: "atk1")
        p.cooldown = 0.34
        AudioManager.shared.play(.swing)
    }

    /// 把引擎判定脉冲投影到动画时长上，得到本次挥砍的命中时刻；无脉冲回退 0.10 秒
    private func beginHitWindow(_ p: Fighter, label: String) {
        p.hitDone = false
        var t: CGFloat = 0.10
        if let seg = AssetCatalog.shared.actionMaps[p.atlasName]?[label],
           let pos = AssetCatalog.shared.pulsePos(p.atlasName, from: seg.from, count: seg.count) {
            let dur = CGFloat(seg.count) * 0.05   // 与 attack() 的 frameRate 对齐
            t = max(0.04, min(0.6, CGFloat(pos) * dur))
        }
        p.hitAt = t
    }

    private func jump() {
        guard running, let p = player, p.height <= 0.5, !p.isDead else { return }
        p.vy = C.jumpSpeed
        p.play("jump", loop: false, frameRate: 0.08)
        AudioManager.shared.play(.jump, volume: 0.7)
    }
}