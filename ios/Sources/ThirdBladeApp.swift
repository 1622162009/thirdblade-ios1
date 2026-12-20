import SwiftUI
import SpriteKit

/// 场景切换：所有场景统一 resizeFill，尺寸由 SKView 决定
enum Router {
    /// 由 SceneHost 创建并持有的唯一 SKView
    static weak var host: SKView?

    static func startScene() -> SKScene {
        let s = MenuScene(size: UIScreen.main.bounds.size)
        s.scaleMode = .resizeFill
        return s
    }

    static func go(_ scene: SKScene, from: SKScene) {
        scene.scaleMode = .resizeFill
        // 新场景此时还没有 view，必须用宿主 view（或当前场景的 view）才能切换
        guard let view = host ?? from.view else { return }
        view.presentScene(scene, transition: .fade(withDuration: 0.22))
    }
}

/// 自己托管 SKView，避免 SwiftUI 重建 body 时把场景切回菜单
struct SceneHost: UIViewRepresentable {
    func makeUIView(context: Context) -> SKView {
        let v = SKView()
        v.ignoresSiblingOrder = true
        v.preferredFramesPerSecond = 60
        v.isMultipleTouchEnabled = true
        v.allowsTransparency = false
        Router.host = v
        v.presentScene(Router.startScene())
        return v
    }

    func updateUIView(_ uiView: SKView, context: Context) {}
}

@main
struct ThirdBladeApp: App {
    var body: some Scene {
        WindowGroup {
            SceneHost()
                .ignoresSafeArea()
                .statusBar(hidden: true)
                .background(Color.black)
        }
    }
}