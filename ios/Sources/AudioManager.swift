import AVFoundation
import Foundation

/// 音效层：优先播 bundle 里的 m4a（需先在 Mac 上把 ogg 转码），
/// 没有则退到程序合成音，保证任何时候都有反馈声音。
enum Cue: String, CaseIterable {
    case swing        // 挥刀
    case hit          // 命中敌人
    case monsterHit   // 敌人受击
    case monsterDie   // 敌人倒下
    case jump         // 起跳
    case hurt         // 自己受伤
    case die          // 自己死亡
    case combo        // 连击
    case uiOk         // 菜单确认
    case uiMove       // 菜单移动

    /// 对应原版 ogg 文件名（转成 m4a 后同名）
    var assetName: String {
        switch self {
        case .swing: return "BigSword_miss"
        case .hit: return "Critical_Hit"
        case .monsterHit: return "Monster_Hit"
        case .monsterDie: return "Monster_Die"
        case .jump: return "Foot"
        case .hurt: return "Damage"
        case .die: return "Voice_Die"
        case .combo: return "Coin"
        case .uiOk: return "Menu_Ok"
        case .uiMove: return "Menu_Move"
        }
    }
}

final class AudioManager {

    static let shared = AudioManager()

    var muted = false

    private var players: [String: AVAudioPlayer] = [:]
    private var synth: SynthEngine?
    private var hasRealAudio = false
    private var prepared = false

    private init() {}

    /// 第一帧前调用一次
    func prepare() {
        guard !prepared else { return }
        prepared = true

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // 会话配置失败不影响合成音
        }

        // 探测是否已放入转码后的 m4a
        if Bundle.main.path(forResource: Cue.swing.assetName, ofType: "m4a", inDirectory: "Assets/m4a") != nil {
            hasRealAudio = true
        }

        if !hasRealAudio {
            synth = SynthEngine()
        }
    }

    func play(_ cue: Cue, volume: Float = 1.0) {
        guard !muted else { return }
        if !prepared { prepare() }

        if hasRealAudio, let p = player(for: cue) {
            p.volume = volume
            p.currentTime = 0
            p.play()
            return
        }
        synth?.play(cue, volume: volume)
    }

    private func player(for cue: Cue) -> AVAudioPlayer? {
        if let cached = players[cue.assetName] { return cached }
        guard let path = Bundle.main.path(forResource: cue.assetName, ofType: "m4a", inDirectory: "Assets/m4a"),
              let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        p.prepareToPlay()
        players[cue.assetName] = p
        return p
    }
}

/// 程序合成音：不依赖任何音频文件，据 cue 生成短 PCM 并播放
private final class SynthEngine {

    private let engine = AVAudioEngine()
    private var nodes: [AVAudioPlayerNode] = []
    private var nextNode = 0
    private let format: AVAudioFormat
    private var cache: [Cue: AVAudioPCMBuffer] = [:]

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let mixer = engine.mainMixerNode
        for _ in 0..<4 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: mixer, format: format)
            nodes.append(n)
        }
        do { try engine.start() } catch { }
        for c in Cue.allCases { cache[c] = SynthEngine.build(c, format: format) }
    }

    func play(_ cue: Cue, volume: Float) {
        guard let buf = cache[cue], !nodes.isEmpty else { return }
        let n = nodes[nextNode]
        nextNode = (nextNode + 1) % nodes.count
        if !engine.isRunning { try? engine.start() }
        n.volume = volume
        n.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
        if !n.isPlaying { n.play() }
    }

    // MARK: 合成
    /// 合成一段 PCM（同文件内 AudioManager 也需要调用，故不加 private）
    static func build(_ cue: Cue, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sr = format.sampleRate
        let dur: Double
        switch cue {
        case .swing: dur = 0.20
        case .hit: dur = 0.18
        case .monsterHit: dur = 0.12
        case .monsterDie: dur = 0.35
        case .jump: dur = 0.16
        case .hurt: dur = 0.22
        case .die: dur = 0.60
        case .combo: dur = 0.10
        case .uiOk: dur = 0.08
        case .uiMove: dur = 0.05
        }
        let frames = AVAudioFrameCount(dur * sr)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buf.frameLength = frames
        guard let ch = buf.floatChannelData?[0] else { return nil }

        var rng = SystemRandomNumberGenerator()
        var phase = 0.0
        var lp = 0.0

        for i in 0..<Int(frames) {
            let t = Double(i) / sr
            let p = t / dur                       // 0..1 归一化进度
            let env = pow(1.0 - p, 2.2)           // 统一快速衰减包络
            var s = 0.0

            switch cue {
            case .swing:
                // 噪声 + 高通，频率感下扫：模拟刀刃破风
                let noise = Double.random(in: -1...1, using: &rng)
                let cutoff = 0.45 - 0.35 * p
                lp += (noise - lp) * cutoff
                let hp = noise - lp
                s = hp * env * 0.9
            case .hit:
                // 低频 thump + 噪声冲击
                phase += 2 * .pi * (150 - 90 * p) / sr
                let sine = sin(phase)
                let noise = Double.random(in: -1...1, using: &rng) * 0.5
                s = (sine * 0.8 + noise * 0.4) * env
            case .monsterHit:
                phase += 2 * .pi * (320 - 140 * p) / sr
                s = sin(phase) * env * 0.7 + Double.random(in: -0.3...0.3, using: &rng) * env
            case .monsterDie:
                phase += 2 * .pi * (220 - 150 * p) / sr
                s = (sin(phase) * 0.6 + Double.random(in: -0.4...0.4, using: &rng) * 0.4) * env
            case .jump:
                phase += 2 * .pi * (220 + 520 * p) / sr
                s = sin(phase) * env * 0.6
            case .hurt:
                phase += 2 * .pi * (420 - 220 * p) / sr
                s = sin(phase) * env * 0.8
            case .die:
                phase += 2 * .pi * (380 - 300 * p) / sr
                s = sin(phase) * env * 0.9 + Double.random(in: -0.2...0.2, using: &rng) * env * 0.6
            case .combo:
                phase += 2 * .pi * 1320 / sr
                s = sin(phase) * env * 0.55
            case .uiOk:
                phase += 2 * .pi * 880 / sr
                s = sin(phase) * env * 0.5
            case .uiMove:
                phase += 2 * .pi * 620 / sr
                s = sin(phase) * env * 0.35
            }
            ch[i] = Float(max(-1.0, min(1.0, s)))
        }
        return buf
    }
}