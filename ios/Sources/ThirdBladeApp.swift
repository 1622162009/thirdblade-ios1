import SwiftUI
import SpriteKit

/// 场景切换：所有场景统一 resizeFill，尺寸由 SpriteView 决定
enum Router {
    static func startScene() -> SKScene {
        let s = MenuScene(size: UIScreen.main.bounds.size)
        s.scaleMode = .resizeFill
        return s
    }

    static func go(_ scene: SKScene, from: SKScene) {
        scene.scaleMode = .resizeFill
        let t = SKTransition.fade(withDuration: 0.22)
        scene.view?.presentScene(scene, transition: t)
    }
}

@main
struct ThirdBladeApp: App {
    @State private var scene: SKScene = Router.startScene()

    var body: some Scene {
        WindowGroup {
            SpriteView(scene: scene,
                       preferredFramesPerSecond: 60,
                       options: [.ignoresSiblingOrder])
                .ignoresSafeArea()
                .statusBar(hidden: true)
                .background(Color.black)
        }
    }
}