# 第三把刀 · iOS 版

原文件：`C:\Users\z\Desktop\第三把刀.apk`（51,598,790 字节，907 个 zip entry，解压后 55,253,775 字节）

> **先说结论**：APK 不能"一键转成" iOS 版。这不是工具不够，是两套运行时不通——
> Android 的 Java/Dalvik 字节码和 `lib/*.so` 里的原生 ELF 在 iOS 上根本没有执行环境，
> 而 iOS 不允许 JIT、不允许加载外部可执行代码。所以"做成 iOS 版"只有两条真实路径：
> **重写渲染层 + 复用素材**，或者**先出网页版**。这两条这里都做了。

---

## 原 APK 事实（已逆向确认）

| 项 | 值 |
|---|---|
| 包名 | `com.com2us.thirdblade.normal.freefull.google.global.android.common` |
| 入口 | `...android.common.MainActivity` |
| 引擎 | com2us 自研 C++ 引擎（无 Unity/UE 标记），逻辑在 `lib/` 下的 `.so` |
| 资源 | Android atlas 私有格式（`.atlas` + `.png` 分片），非标准 plist/TexturePacker |
| 音频 | `.ogg`（Vorbis） |

iOS 上 SpriteKit/AVFoundation 都不认这两种容器，所以素材必须先转。转换脚本与结果在
`Assets\Extracted\`（`manifest.json` + `png\` 5703 个分片 + `ogg\` 59 个音频 + `actions-map.json`）。

素材规模：**52 组图集 / 5703 帧 / 46.1 MB**（主角 `kale_2hsword` 一组 977 帧，
背景 `forest_01` 一组 400 帧，其余为敌人、UI、特效、过场）。

---

## 交付物一：网页版（现在就能在 iPhone 上玩）

`Web\` 是完整的 PWA，Canvas 2D 渲染，横扫全屏，支持触屏摇杆 + 攻击/跳跃按钮，
三连斩、跳跃、敌人刷新、连击计分、图鉴里逐帧回放全部实现，音效用 WebAudio 现场合成。

**本机起服务**（不要双击 index.html，`file://` 下 fetch 会被拦）：

```powershell
powershell -ExecutionPolicy Bypass -File tools\serve-web.ps1 -Port 8080
```

**iPhone 打开**：手机与电脑同一个 WiFi，Safari 访问 `http://<电脑局域网IP>:8080/`
→ 分享 → 添加到主屏幕，之后全屏启动，离线也能跑（Service Worker 已缓存外壳）。

**验证记录**：本机关键 URL 全部返回 200（index/style/assets.js/sfx.js/game.js/
manifest/图标/图集 PNG/manifest.json）。

---

## 交付物二：iOS 原生工程（SpriteKit，Mac 上出 ipa）

`ios\` 是同款玩法的原生重写：SpriteKit + Swift，图集走 `SKTexture`（nearest 过滤，
保住像素风），音频走 AVAudioPlayer + 程序合成兜底。

需要一台装了 Xcode 15+ 的 Mac：

```bash
cd ios
brew install xcodegen          # 只需一次
./build-ipa.sh                 # 模拟器构建自检
TEAM_ID=你的团队ID ./build-ipa.sh --with-ipa   # 出 build/ipa/ThirdBlade.ipa
```

工程结构：`project.yml`（XcodeGen 描述，无需手点 Xcode）→ `ThirdBlade.xcodeproj`。
素材以 **folder reference** 方式整目录打进 bundle（`Assets/png/...` 层级原样保留），
所以 `AssetCatalog.swift` 用 `Bundle.main.path(forResource:inDirectory:)` 定位，不需要
在工程里逐个拖 5703 个文件。

场景：

- `MenuScene` — 标题、开始、图鉴、说明（按钮音 uiOk / uiMove）
- `GameScene` — 横版战斗（摇杆、三连斩、跳跃、刷怪、连击、摄像机跟随、视差背景）
- `GalleryScene` — 52 组图集分页浏览，点开按原速逐帧播放

---

## 音频：59 个 ogg 的处境与出路

原版音频全是 Ogg Vorbis。**iOS 的 AVFoundation 和 Safari 的 `<audio>` 都不解 Vorbis**，
所以音频必须变成 AAC/m4a 才能直接用原声。本机的现实情况：

- 没有 ffmpeg / oggenc / VLC / Audacity / PotPlayer，也没有 Windows SDK 的 Media Foundation 转码器
  （`MFCreateSourceReaderFromURL` 对 ogg 返回 `0xC00D36C4`，即"没有 Vorbis 解码器"）；
- 外网不通，装不了工具，也下不了 ffmpeg 静态包。

所以这里做成**两条腿走路**：

1. **现在就能响**：`AudioManager.swift`（iOS）与 `Web/js/sfx.js`（Web）用程序合成
   挥刀、命中、怪物死、跳跃、受伤、死亡、连击、UI 音，参数两端口径一致，不依赖任何音频文件。
2. **要原声，一条命令**：在任意有 ffmpeg 的机器（Mac 就行）上转好丢进去，代码会自动优先用真声：

```bash
# 在 Mac 上，音频源在工程资源目录里
cd thirdblade_ios/ios/Resources/Assets
mkdir -p m4a
for f in ogg/*.ogg; do
  n=$(basename "$f" .ogg)
  ffmpeg -y -i "$f" -c:a aac -b:a 96k "m4a/$n.m4a"
done
```

`AudioManager.prepare()` 会探测 `Assets/m4a/<原版音名>.m4a`：找到就播原声，
找不到就用合成音。原版音名见 `AudioManager.Cue.assetName`
（swing→`BigSword_miss`、hit→`Critical_Hit`、monsterDie→`Monster_Die`、
die→`Voice_Die`、hurt→`Damage`、jump→`Foot`、combo→`Coin`、uiOk→`Menu_Ok`、uiMove→`Menu_Move`）。

---

## 动作段：从"按比例猜"到"按数据切"

原版帧名（`<action>_<dir>_<n>`）不在资源包里——57 个 `.dat` 全部扫过，没有任何 ASCII 字符串，
帧名只在 `.so` 的代码里。所以动作段用可测量的图像特征反推：

```powershell
powershell -ExecutionPolicy Bypass -File tools\build-action-map.ps1
# 可选：-Sigma 2.6 -Quantile 0.90 -MinSeg 4 -Size 16
```

做法：每帧缩到 16×16 灰度 + 算 alpha 重心 → 相邻帧 L1 差并做 3 帧平滑 →
取全局 90 分位作动作边界阈值（每部素材自适应）→ 短段按边界能量并入邻居 →
用「首末帧差（循环性）/ 重心水平位移 / 段长」启发式贴标签。

实测输出（`Assets\Extracted\actions-map.json`，33 KB）：

| 图集 | 帧数 | 推断段数 |
|---|---|---|
| kale_2hsword（主角） | 977 | 35 |
| zombie_male | 45 | 3 |
| zombie_female | 60 | 4 |
| zombie_hunter | 42 | 2 |
| mon_mutant | 86 | 5 |
| arcade_a_01 | 65 | 5 |

运行时优先用这张表（`AssetCatalog.actionTextures` / `AssetLib.actions`），
label 缺失的再回退到旧的按比例切分。想调手感就改 `Sigma`/`Quantile` 重跑，
表会立即替换，两端都吃到新数据。

---

## 已验证 / 未验证（别当没写）

已验证：
- APK 完整解包，资源格式与帧数逐项核对（5703 帧 / 52 组 / 59 音频）
- Web 版关键资源 URL 实测 200，四个 JS 文件括号结构自检通过
- iOS 素材完整复制进工程（5703 png + 59 ogg + manifest + actions-map，46.1 MB）
- AppIcon 1024 已生成，Swift 源码结构自检（括号/分块配平）通过
- 动作分段脚本实跑通过，两份动作表与 iOS 资源同步

未验证：
- **Swift 代码没有在本机编译过**——这台机器是 Windows，没有 Xcode。语法按 Swift 5.9
  写，用到的都是 SpriteKit 稳定 API；第一次在 Mac 上跑 `./build-ipa.sh` 若有报错，
  大概率是 SDK 版本差异，发我报错原文即可修。
- 浏览器实测未能进行：该沙箱禁止启动 Edge（named pipe 受限），所以 Web 版是靠代码
  审查而不是真机截图确认的。iPhone 上打开若哪里不对，告诉我现象。
- 原声未转码（本机无 Vorbis 解码器），当前听到的是合成音；转码步骤见上一节。

---

## 目录

```
thirdblade_ios\
├─ README.md                  ← 本文件
├─ Assets\Extracted\          ← 从 APK 拆出的素材
│  ├─ manifest.json           5703 帧索引
│  ├─ actions-map.json        动作段表（60 段，含引擎判定帧 hits）
│  ├─ actions-map.visual.json 纯视觉切分旧版（54 段，对比用）
│  ├─ action-events.json      52 图集的判定帧（按 f5 归并）
│  ├─ png\  (5703)            ogg\  (59)            data\  (244 原始 .dat/.str)
├─ Web\                       ← 网页版（PWA）
│  ├─ index.html  css\style.css
│  ├─ js\{assets,sfx,gallery,game,main}.js  sw.js  manifest.webmanifest
│  └─ assets\icon-180.png  icon-512.png
├─ ios\                       ← 原生 iOS 工程
│  ├─ project.yml  Info.plist  build-ipa.sh  exportOptions.plist
│  ├─ Sources\{ThirdBladeApp,AssetCatalog,MenuScene,GameScene,GalleryScene,AudioManager}.swift
│  └─ Resources\{Assets\(png 5703 + ogg 59 + manifest + actions-map), Icons.xcassets}
└─ tools\
   ├─ serve-web.ps1           本机静态服务器（免 URLACL）
   ├─ extract-assets.ps1      APK 资源首切（PNG chunk 解析）
   ├─ detect-actions.ps1      早期分段探测（比例/阈值调参用）
   ├─ build-action-map.ps1    视觉切分生成器（备用）
   ├─ build-action-events.ps1 引擎判定帧导出（res_wc f15/f17）
   ├─ refine-actions.ps1      按判定帧重划长段（当前使用）
   └─ elf-functions.json      libgame.so 函数边界表（2111 个函数）
```

## 精确对齐：引擎判定帧（res_wc）

最初 35 段是按 16x16 灰度重心 + 局部中位数切的视觉段，属于推断。逆向 `lib/armeabi/libgame.so` 与 `game_res` 之后确认了三件事：

1. **帧名表不存在**。`*_res_wc.dat` 977 帧 × 84 字节记录里可打印字符串为 0；`.rodata`（0xCCE08–0xF4738）与 `.data`（0x102000–0x102C68）里没有帧区间链；`.text` 扫出的所有"递增小整数链"都是步长 2 的指令编码噪声；`libgame.so` 里只有状态机函数名（`ReadyHero`/`RunHero`/`Skill1Hero`…），没有 `idle`/`walk`/`attack` 这类动画帧名。
2. **`*_res_wc.dat` 不是按帧一条，而是判定盒记录表**：kale_2hsword 195,536 字节 / 2327 条 × 84 字节，但按 f5（全局帧号）过滤后只有 1034 条落在 2489–3465 区间，正好覆盖 977/977 帧，平均 1.06 个盒/帧；其余 1293 条 f5 越界，是无效或跨图集的填充记录。f15 = 武器槽 A 启用标记，f17 = 武器槽 B（f19/f21 是对称副本），取值为 1 的帧就是引擎认定的命中帧：kale_2hsword A 21 个 + B 18 个，全 52 个图集按此法过滤后合计 180 个（此前未过滤得到 311 个，含噪声）。
3. **帧号没有硬编码在代码里**：`lib/armeabi` 是 ARMv5TE，只有 Thumb-1（不存在 `movw`）。线性扫 `ProcHeroAction`/`Skill*Hero`/`ProcessCombo`/`RunHero` 的 `ldr` 字面量池与 `movs` 立即数，落在 0–977 的常量只有 519/593/594/597/599/601/898，全部与段边界无关——帧区间完全由数据驱动。
4. **判定帧能切招**：相邻判定帧间隔大于 20 帧算新的一招。

据此落地两件事：

- `tools/build-action-events.ps1` 导出 `Assets/Extracted/action-events.json`（5862 字节）：每图集记 `frames`/`base`/`records`，按 `base = max(f5) - (frames-1)` 把记录归并成本地帧号，再取 `slotA`/`slotB` 的上升沿作为脉冲帧号。**记录顺序不可靠，必须先算 base**——早期版本直接读前 N 条，把 180 个真实脉冲放大成了 311 个。
- `tools/refine-actions.ps1` 把 `actions-map.json` 里 label 以 atk 开头、`count ≥ 40` 且含 ≥3 个判定帧的长段切开：kale_2hsword 由 35 段变 41 段（21 段带引擎判定帧），两个被合并的超长段（157 帧、240 帧）分别拆成 3 段与 5 段；全库 54 段 → 60 段。

两端都用上了它：

- Web：`js/assets.js` 新增 `events(atlas)` 与 `pulsePos(atlas, from, count)`；`js/game.js` 的 `hitDelay()` 优先取段内第一个引擎判定帧的相对位置，取不到才回退到 2/3 段长。
- iOS：`AssetCatalog.swift` 新增 `loadActionEvents()` 与 `pulsePos(_:from:count:)`；`GameScene.swift` 的 `beginHitWindow` 在每段攻击开始时算好 `hitAt`，`update` 按该时刻结算命中。

`actions-map.visual.json` 保留纯视觉切分的旧版（54 段），方便对比。

## 反汇编产物：libgame.so 函数边界

`.ARM.exidx`（off `0xF6F58`，2111 条）用 prel31 解出全部函数起点，范围 `0x2D2F0`–`0xCCDE4`。与 `.dynsym` 交叉验证：3028 个导出函数里 1992 个正好落在这些起点上（65.8%），`ProcessCombo`(348B)、`Skill1Hero`(1268B)、`ProcHeroAction`(5108B)、`AtkHeroToMon`(2316B) 的大小与符号表完全一致。

产物 `tools/elf-functions.json`（421,792 字符）：每条 `addr` / `size` / `name`（未导出的内部函数 `name` 为 null）。

手动解码 BL 的实测结果：

| 函数 | BL 总数 | 落在函数起点 | 落在函数内部 | 数据误判 |
|---|---|---|---|---|
| ProcHeroAction | 178 | 39 | 25 | 114 |
| Skill1Hero | 3 | 0 | 0 | 3 |
| BaseHitHero | 10 | 4 | 0 | 6 |

`RunHero` 里解出 `0x48F84 -> PlaySound r0=7`，与脚步音一一对应，说明解码本身正确；误差来自步长 2 扫描跨进 32 位指令中段，以及大量叶函数没有 unwind 条目。

**结论：帧号常量不从这条路取。** 要读 `Skill1Hero` 里的硬编码帧区间，需要指令级反汇编（`movw`/`movs` 立即数 + 参数寄存器追踪），在无 capstone 的 PowerShell 里手写解码成本远大于收益，而 `res_wc` 的判定帧已经给出等价的精确落点。

要继续时，在 Mac 上一条命令即可：`llvm-objdump -d --triple=armv7-none-eabi apk_dump/lib/armeabi/libgame.so`；或把 `libgame.so` 拖进 Ghidra，按 `0x04AC18`（ProcHeroAction）定位。

## 想继续做的

1. **帧名这条路已封死**：`res_wc` 977×84 字节里 0 个可打印串，`.rodata`/`.data` 无帧区间链，
   `libgame.so` 只有状态机函数名。还想再精确，只能跑原版 dump 运行期内存里的 atlas 表，
   或反汇编 `ProcHero`/`Skill*Hero` 读其中硬编码的帧号，手感最接近原版。
2. **连招分支对齐原版**：段长已按引擎判定帧对齐，但"哪一招收尾接哪一招"仍是我自己定的，
   原版在 `.so` 状态机里，需要继续读 `ProcessCombo` / `ProcHero` 才能复刻。
3. **关卡数据**：原版关卡在 `.so` 里加密，需要 dump 内存或还原解密函数才能拿到刷怪表。
4. **存档 / 排行榜**：目前最高分只在内存里，接 GameCenter 或本地 UserDefaults 很快。