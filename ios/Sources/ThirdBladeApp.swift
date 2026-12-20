import SwiftUI
import SpriteKit

/// 场景切换：所有场景统一 resizeFill，尺寸跟随 SKView
enum Router {
    /// 唯一承载渲染的 SKView，由 SceneContainerView 创建并登记
    static weak var host: SKView?

    static func startScene() -> SKScene {
        let s = MenuScene(size: UIScreen.main.bounds.size)
        s.scaleMode = .resizeFill
        return s
    }

    static func go(_ scene: SKScene, from: SKScene) {
        // 新场景此时还没有 view，必须用承载中的 view 才能真正切换
        guard let view = host ?? from.view else { return }
        let b = view.bounds.size
        if b.width > 1 && b.height > 1 {
            scene.size = b
        }
        scene.scaleMode = .resizeFill
        view.presentScene(scene, transition: .fade(withDuration: 0.22))
    }
}

/// 用普通 UIView 做容器，SKView 铺满它：
/// 1) 容器自己没有任何 intrinsic size，SwiftUI 会给完整可用尺寸，不会压成一条
/// 2) SKView 的 contentScaleFactor 跟屏幕一致，画面不再发虚
final class SceneContainerView: UIView {
    let skView = SKView()
    private var started = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        skView.frame = bounds
        skView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        skView.contentScaleFactor = UIScreen.main.scale
        skView.ignoresSiblingOrder = true
        skView.preferredFramesPerSecond = 60
        skView.isMultipleTouchEnabled = true
        addSubview(skView)
        Router.host = skView
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        skView.contentScaleFactor = UIScreen.main.scale
        skView.frame = bounds
        // 等拿到真实窗口尺寸再启动首个场景，避免用 UIScreen 的竖屏尺寸布局横屏界面
        if !started, bounds.width > 1, bounds.height > 1 {
            started = true
            let s = Router.startScene()
            s.size = bounds.size
            skView.presentScene(s)
        }
    }
}

struct SceneHost: UIViewRepresentable {
    func makeUIView(context: Context) -> SceneContainerView {
        SceneContainerView()
    }

    func updateUIView(_ uiView: SceneContainerView, context: Context) {}
}

@main
struct ThirdBladeApp: App {
    var body: some Scene {
        WindowGroup {
            SceneHost()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .statusBar(hidden: true)
                .background(Color.black)
        }
    }
}