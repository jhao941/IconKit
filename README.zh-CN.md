<h1 align="center">IconKit</h1>

<p align="center">
  <a href="README.md">English</a> | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src=".github/images/appearances.png" alt="同一个图标的六种外观：Default、Dark、Clear Light、Clear Dark、Tinted Light 和 Tinted Dark" width="720">
</p>

IconKit 用于绘制 Icon Composer 制作的 App 图标。只需提供一个 `.icon` 文件，它就能绘制出带 Liquid Glass 效果的图标，并支持全部六种外观。在 Apple 平台上使用 SwiftUI，在网页上使用 WebGPU。在图标选择器、设计工具或网页等场景中，系统不会代为绘制图标，此时可以使用 IconKit。

它还可以用符号或 SVG 文件加上颜色，生成“设置”App 风格的图标，让你的设置页面与系统风格保持一致。

## 功能

- **支持全部外观。** 直接读取 Icon Composer 保存的文件，绘制全部六种外观。
- **效果贴近系统。** 玻璃、阴影、混合模式和 HDR 高光都按系统的渲染效果实现。在 512 像素下对比了 189 个图标，在 iOS 27 样式下，每个图标与系统画面的平均差异都不超过 1.2 级（色阶范围 0–255）。
- **可以选择样式。** 图标可以画成 iOS 27 的样子，也可以画成 iOS 26 的样子。
- **生成设置图标。** 用 SF Symbol、自己的符号或 SVG 文件生成“设置”App 风格的图标。
- **支持动画。** 可以转动玻璃上的光照，也可以在不同外观之间平滑过渡。
- **在内容上叠加玻璃。** Clear 和 Tinted 图标可以放在图片或系统的 Liquid Glass 上。
- **拆开图层。** 在 3D 空间中拆开图标的图层，从任意角度查看。
- **仅使用公开 API。** 不依赖私有框架，也不包含 Apple 的代码。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/images/layers-dark.png">
    <img src=".github/images/layers-light.png" alt="图标的正面、半展开和图层完全拆开的样子" width="720">
  </picture>
</p>

## 环境要求

在 App 中使用：

- iOS 17、iPadOS 17、macOS 14 或更高版本。已在 macOS 27 的 Mac、iPadOS 27 的 iPad，以及 iOS 26 和 iOS 27 模拟器上测试。
- 系统的 Liquid Glass 和 HDR 高光需要 iOS 26、iPadOS 26、macOS 26 或更高版本。
- Xcode 27。更早的版本未经测试。

在网页中使用：

- 支持 WebGPU 的浏览器。已在 Mac 上的 Chrome 和 WebKit（Safari 的内核）中测试，尚未在 Firefox、Windows 和手机上测试。
- 网页需要通过 HTTPS 或 `localhost` 访问，否则浏览器不会开放 WebGPU。
- Node.js 24 或更高版本，用于构建 JavaScript 文件和运行演示。

## 快速开始

### 添加到 App

1. 在 Xcode 中选择 File > Add Package Dependencies。
2. 输入 `https://github.com/jhao941/IconKit`，把 IconKit 库添加到 App 的 target。
3. 把 `.icon` 文件放进一个文件夹（例如 `Icons`），再把这个文件夹添加到 App 的 target。
4. 选中这个文件夹，在 File Inspector 中把 Build Rules 设为 Apply Once to Folder。

最后一步很重要，否则 Xcode 会把这些文件编译进 Asset Catalog，导致 App 无法打开它们。

### 显示图标

`IconView` 按照 frame 的大小绘制图标。不指定外观时，图标会跟随 App 的浅色或深色模式。

```swift
import IconKit
import SwiftUI

struct ContentView: View {
    let icon = Bundle.main.url(forResource: "Sunset", withExtension: "icon", subdirectory: "Icons")!

    var body: some View {
        IconView(icon)
            .frame(width: 64, height: 64)
    }
}
```

要指定外观，传入下表中的值：

| 外观 | Swift | 网页 |
| --- | --- | --- |
| Default | `.light` | `'default'` |
| Dark | `.dark` | `'dark'` |
| Clear Light | `.clearLight` | `'clear-light'` |
| Clear Dark | `.clearDark` | `'clear-dark'` |
| Tinted Light | `.tintedLight` | `'tinted-light'` |
| Tinted Dark | `.tintedDark` | `'tinted-dark'` |

Tinted 外观的着色强度由颜色的不透明度决定：

```swift
IconView(icon, appearance: .tintedDark, tint: .green.opacity(0.6))
```

外观变化时，图标默认立即切换。如需淡入淡出，可以像其他 SwiftUI 动画一样添加 `.animation`：

```swift
IconView(icon, appearance: isDark ? .dark : .light)
    .animation(.easeInOut(duration: 0.3), value: isDark)
```

Clear 和 Tinted 图标有两种玻璃可选：

- **IconKit 的玻璃**与系统图标的玻璃外观相近。图标越大，亮边越宽；外圈的暗线则始终是 0.5 点宽。两者都会随光照变化。使用时需要提供图标背后的图片。
- **系统的 Liquid Glass** 可以放在任何内容上。它是为控件设计的，因此即使图标较大，边缘仍然很细，也不随光照变化；在 Mac 上，它的模糊程度更高。

使用 IconKit 的玻璃时，传入 `on: .picture`，并提供一张 `CGImage` 和它铺满的区域。移动图标或给位置加动画时，玻璃中的画面会随之更新：

```swift
Image(decorative: photo, scale: 1)
    .resizable()
    .scaledToFill()
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }

IconView(icon, appearance: .clearLight, on: .picture(photo, filling: area))
```

暗线绘制在视图的 frame 之外，如果要裁剪视图，请预留一些空间。主屏幕上的图标有这条暗线，Icon Composer 里的没有。IconKit 默认按主屏幕的样子绘制。要画成 Icon Composer 里的样子，传入 `matching`：

```swift
IconView(icon, appearance: .clearLight, matching: .iconComposer, on: .picture(photo, filling: area))
```

使用系统的玻璃时，传入 `on: .glass`。在 iOS 26 和 macOS 26 之前的系统上，图标会改用纯色背景。

```swift
IconView(icon, appearance: .clearLight, on: .glass)
```

> [!IMPORTANT]
> 系统玻璃的样式始终由 App 所在的系统决定。不要把它和另一种样式的图标搭配使用，例如在 iOS 27 上搭配 `generation: .ios26` 的图标。这种情况请改用 IconKit 的玻璃。

要改变光照方向，传入一个角度，从正上方开始顺时针计算：

```swift
IconView(icon, light: isTurned ? .degrees(180) : .zero)
    .animation(.smooth, value: isTurned)
```

### 使用 iOS 26 样式

图标默认是 iOS 27 的样式。要按 iOS 26 的样子绘制，传入 `generation`：

```swift
IconView(icon, generation: .ios26)
```

在这种样式下，高光更宽、更亮，图标里的图层也不会折射背后的内容。放在图片上时，IconKit 的玻璃外圈没有暗线。

默认画成主屏幕上的样子。要画成 Icon Composer 里的样子，传入 `matching`：

```swift
IconView(icon, generation: .ios26, matching: .iconComposer)
```

两者有两处不同：

- **光照**：主屏幕上的光从正上方略偏左的位置照来，并会跟随 iPhone 转动，这是没有运动数据时的位置。在 Icon Composer 里，光从左上方照来。也可以用 `light` 自己指定角度。
- **IconKit 的玻璃**：主屏幕的玻璃更暗，背后的画面也更模糊；Icon Composer 的更通透。

`SymbolIcon` 始终使用“设置”里图标的光照，它和 Icon Composer 里的相同。

需要图片时，把样式传给 `IconDocument`，它同样支持 `matching`：

```swift
let icon = try IconDocument(contentsOf: url, appearance: .dark, generation: .ios26)
```

要拆开 iOS 26 样式的图标，把 `generation` 传给 `IconStackView`。它也支持 `matching`，在这里只影响光的方向：

```swift
IconStackView(icon, camera: isOpen ? .init() : .flat, generation: .ios26)
```

在 iOS 26 中，小图标边缘的光会随图标的点数变化。`IconView` 会自动处理。生成图片时，还需要传入每个点对应的像素数：

```swift
let image = try renderer.render(icon, pixels: 120, scale: 3)   // 40 点
```

有一处是有意与系统不同的：iOS 26 会填充 SVG 中的所有形状，没有填充的描边和看不见的形状也不例外。大多数图标看不出区别，但有少数图标的线条会变成实心，或多出一个方框。IconKit 默认按文件原样绘制。要像 iOS 26 那样填充，传入 `fillsShapes`：

```swift
IconView(icon, generation: .ios26, fillsShapes: true)
```

`IconStackView` 和 `IconDocument` 也支持这个参数。它对 iOS 27 样式不起作用。

### 生成设置图标

`SymbolIcon` 把一个 SF Symbol 和一种颜色组合成“设置”App 风格的图标，无需准备 `.icon` 文件或其他素材。下面是一个完整的设置列表：

```swift
import IconKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        List {
            SettingsRow(title: "Airplane Mode", symbol: "airplane", color: .orange)
            SettingsRow(title: "Notifications", symbol: "bell.badge.fill", color: .red)
            SettingsRow(title: "Focus", symbol: "moon.fill", color: .indigo)
            SettingsRow(title: "Downloads", symbol: "arrow.down.circle.fill", color: .green)
            SettingsRow(title: "Privacy", symbol: "hand.raised.fill", color: .blue)
            SettingsRow(title: "Storage", symbol: "externaldrive.fill", color: .gray)
        }
    }
}

struct SettingsRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: IconColor

    var body: some View {
        Label {
            Text(title)
        } icon: {
            IconView(SymbolIcon(symbol, on: color))
                .frame(width: 29, height: 29)
        }
    }
}
```

<p align="center">
  <img src=".github/images/settings.png" alt="设置列表的浅色和深色效果，每一行前面都有图标" width="720">
</p>

图标会跟随 App 的浅色或深色模式。如需使用其他外观，可以像显示 `.icon` 文件时一样，将外观传给 `IconView`。图标较小时，符号没有高光，有时会略大一些，与系统图标的处理方式一致。如需 iOS 26“设置”App 里的样子，传入 `generation: .ios26`，那里的符号在任何尺寸下都有高光。

内置了 15 种颜色：`.red`、`.orange`、`.yellow`、`.green`、`.mint`、`.teal`、`.cyan`、`.blue`、`.indigo`、`.purple`、`.pink`、`.brown`、`.gray`、`.black` 和 `.white`。如需自定义颜色，可以创建一个 `IconColor`，分别设置 Default 和 Dark 下的颜色。在 Dark 外观下，符号会显示为这个颜色，背景变成深色。

使用白色背景时，需要单独指定符号的颜色。如果某个符号看起来不够协调，可以微调它的大小和位置：

```swift
SymbolIcon("heart.fill", on: .white, color: .red)
SymbolIcon("key.fill", on: .gray, scale: 1.05, offset: CGPoint(x: 0, y: -0.01))
```

符号默认使用 Regular 字重，几乎所有系统图标也是如此。不过，对于 `lock` 这类线条较细的符号，系统会绘制得稍粗一些，使用 `.medium` 可以接近这种效果。SF Symbols 的九种字重均受支持：

```swift
SymbolIcon("lock", on: .blue, weight: .medium)
```

请勿将这类图标用作 App 图标或 Logo，SF Symbols 的许可协议不允许这样做。

#### 使用自己的符号

如果符号在 Asset Catalog 里（Symbol Image Set），再传入它所在的 bundle 即可。它的大小和位置与 SF Symbol 一致，`weight` 也同样有效：

```swift
SymbolIcon("my.symbol", bundle: .main, on: .orange)
```

[SF Giant](https://sfgiant.app) 这类为 App 添加符号的包也可以这样用。先按照它的文档完成设置，并在代码中写出要用的每个符号，这样符号才会被打包进 App。在 SF Giant 1.0.0 中，Asset Catalog 里的名称以 `sfgiant.custom.` 开头：

```swift
SFGiant.include(.bee.fill)
SymbolIcon("sfgiant.custom.bee.fill", bundle: .main, on: .orange)
```

#### 使用 SVG 文件

其他图标库的图标，只要是 SVG 文件，也可以使用：

```swift
let folder = Bundle.main.url(forResource: "folder", withExtension: "svg")!

SymbolIcon(svg: folder, on: .cyan)
```

请把文件直接添加到 App 的 target，不要放进 Asset Catalog。

<p align="center">
  <img src=".github/images/svg-icons.png" alt="八个线条图标，以及同样八个图标的双色版本" width="720">
</p>

- **颜色。** 图标只使用文件中的形状，不使用文件中的颜色。不透明的部分是主色调；半透明的部分是较浅的次色调，位于主色调下方，许多双色图标库都是这样制作的。如需调整次色调的深浅，传入 `secondaryOpacity`。如果图标库用不同颜色而不是透明度来区分两种色调，会显示为单色。
- **大小。** 文件的画布占图标边长的 73%。图标库的画布通常自带留白，这样图形的大小就与 Apple 的符号相近。如果文件没有留白，可以用 `scale` 缩小。
- **位置。** 画布居中放置，保留设计师原本调好的视觉平衡。如需移动，使用 `offset`。
- **粗细。** 线条粗细由文件决定。对于画布为 24 单位的图标库，1.5 左右的线宽接近 SF Symbols 的 Regular 字重。

双色图标的哪些部分是玻璃，可以用 `glass` 选择：

<p align="center">
  <img src=".github/images/glass.png" alt="两个图标分别使用四种玻璃效果的样子" width="720">
</p>

```swift
SymbolIcon(svg: folder, on: .cyan, glass: .layered)
```

- `.combined`：两种色调合为一块玻璃，高光沿着最外面的轮廓。这是默认效果。
- `.layered`：每种色调各是一块玻璃。
- `.primaryOnly`：只有主色调是玻璃，次色调是平的。
- `.none`：没有玻璃。

区别主要体现在大图标上。在 iOS 27 样式中，小于 48 点的图标没有高光，四种效果看起来几乎一样。在 iOS 26 样式中，每个图层都有自己的高光，因此 `.combined` 与 `.layered` 很接近。

### 拆开图标

`IconStackView` 可以把图标的图层逐层拆开。`camera` 控制观看角度和图层间距，`.flat` 则显示图标未拆开时的样子：

```swift
IconStackView(icon, camera: isOpen ? .init() : .flat)
    .animation(.smooth, value: isOpen)
```

图层拆开后，还有两个选项可以调整效果，默认均为开启：

- `rimOnLayers`：为每个延伸到图标边缘的图层添加亮边。关闭后，只有背景有亮边。
- `glassThroughGlass`：在同一组中，可以透过前面的玻璃看到后面的玻璃。关闭后，后面的玻璃会被遮挡，与平面图标一致。

### 生成图片

如果需要的是图片而不是视图，可以使用 `IconRenderer`：

```swift
let renderer = try IconRenderer()
let icon = try IconDocument(contentsOf: url, appearance: .clearLight)

let image = try renderer.render(icon, pixels: 512)
let overWallpaper = try renderer.render(icon, pixels: 512, behind: .picture(wallpaper))
```

如果要反复绘制同一个图标（例如转动光照时），可以先准备一次，再重复使用：

```swift
let prepared = try renderer.prepare(icon, pixels: 512)
let frame = try renderer.render(prepared, light: angle)
```

在 512 像素下，一个准备好的图标大约占用 35 MB 内存，不用时请及时释放。

### 在网页中使用

1. 克隆仓库，在 `web` 文件夹中运行：

   ```bash
   node tools/build.mjs
   ```

2. 把 `dist` 文件夹复制到你的网站。它没有任何依赖。
3. 把 `.icon` 文件原样复制到网站。它们实际上是文件夹，请完整复制。
4. 在 canvas 中绘制图标：

   ```js
   import { IconFile, IconRenderer, read } from './dist/index.js'

   const renderer = await IconRenderer.make()
   const icon = await read(await IconFile.at('icons/Sunset.icon'), 'default')

   const canvas = document.querySelector('canvas')
   const context = canvas.getContext('webgpu')
   context.configure({
     device: renderer.device,
     format: 'rgba16float',
     colorSpace: 'display-p3',
     alphaMode: 'premultiplied',
   })

   const drawn = renderer.render(icon, canvas.width)
   renderer.show(drawn, context.getCurrentTexture())
   renderer.release(drawn)
   ```

`IconFile` 也能读取用户拖进网页或手动选择的 `.icon` 文件，支持文件夹和 ZIP 格式。如需拆开图标，可以使用 `IconStack`：

```js
import { IconStack, camera } from './dist/index.js'

const stack = await IconStack.make(renderer, icon, 1024)
const view = stack.draw(camera({ yaw: 0.4 }), canvas.width, canvas.height)
renderer.show(view, context.getCurrentTexture())
```

要按 iOS 26 的样子绘制，在读取图标时传入 `generation`。默认画成主屏幕上的样子；要画成 Icon Composer 里的样子，再传入 `matching: 'icon-composer'`。小图标边缘的光会随图标的点数变化，因此还要告诉渲染器每个点对应多少像素：

```js
const old = await read(await IconFile.at('icons/Sunset.icon'), 'default', { generation: 26 })
const drawn = renderer.render(old, canvas.width, { scale: devicePixelRatio })
```

要像 iOS 26 那样填充 SVG 中的形状，在读取图标时再传入 `fillsShapes: true`。

这种样式有哪些不同，请参阅[使用 iOS 26 样式](#使用-ios-26-样式)。

#### 为网站生成设置图标

和 Swift 版一样，`SymbolIcon` 可以生成“设置”App 风格的图标。网页版支持 SVG 文件和图标字体，不支持 SF Symbols，因为它的许可不允许在网站上使用。

```js
import { SymbolIcon } from './dist/index.js'

const bell = await SymbolIcon.svg('icons/bell.svg', { on: 'red' })
const icon = bell.document('default', { points: 29 })

const drawn = renderer.render(icon, canvas.width, { scale: devicePixelRatio })
```

`points` 是图标显示的大小，以 CSS 像素为单位。传入后，小图标里的符号会稍大一些，在 iOS 27 样式中也没有高光。如需 iOS 26 样式，再传入 `generation: 26`。

选项与 [Swift 版的 SVG 图标](#使用-svg-文件)相同：`on`、`color`、`glass`（`'combined'`、`'layered'`、`'primary-only'` 或 `'none'`）、`secondaryOpacity`、`scale` 和 `offset`。15 种内置颜色的名称也相同。你还可以使用自己的颜色，例如 `'#ff383c'`，或者分别指定浅色和深色：`{ light: '#ff383c', dark: '#ff4245' }`。`svg` 除了文件地址，也可以直接传入 SVG 代码。

使用图标字体时，先用 CSS 在网页中加载字体，再指定字体，以及图标的名称或字符：

```js
await SymbolIcon.glyph('settings', { font: 'Material Symbols Rounded', on: 'gray' })
await SymbolIcon.glyph('\uf0f3', { font: 'Font Awesome 7 Free', weight: 900, on: 'red', scale: 0.85 })
```

- 字体图标只有一种色调。
- 同一字体的所有图标按相同比例缩放。Font Awesome 这类没有留白的字体，图标会偏大，可以用 `scale` 缩小。
- 使用前，请确认图标库或字体的许可允许用于网站。

与网页版的其他功能一样，这些图标需要浏览器支持 WebGPU。如果图标固定不变，也可以事先导出成图片，这样在所有浏览器中都能显示。

### 运行演示

演示有两个版本：一个是 iPhone、iPad 和 Mac 上的 App，一个是网页。两个版本都可以查看图标的六种外观、在 iOS 27 和 iOS 26 样式之间切换、拆开图层、在照片上拖动图标、转动光照，也能打开你自己的 `.icon` 文件。这些文件只会保留在你的设备上。两个版本也都可以用 SVG 文件生成设置图标。

**App。** App 版还可以用 SF Symbols 生成设置图标，并对比 IconKit 和系统的玻璃。需要 iOS 18、iPadOS 18、macOS 15 或更高版本。

1. 用 Xcode 打开 `Demo/IconKitDemo.xcodeproj`。
2. 选择你的 Mac、模拟器或真机，然后点击 Run。使用真机运行时，需要先在 Signing & Capabilities 中选择你的开发团队，并填写一个自己的 Bundle Identifier。

**网页。** 在 `web` 文件夹中启动演示，然后打开 `http://127.0.0.1:8024`：

```bash
node tools/serve.mjs
```

如需将网页演示部署到网站，运行 `node tools/site.mjs`，再把 `site` 文件夹复制到任意 Web 服务器即可。

## 实现原理

**图标。** IconKit 读取文件中的分组、图层和设置，用 Metal 或 WebGPU 在 GPU 上绘制。它先找出每个图层的轮廓，沿着轮廓加上高光、暗边和折射，再加上阴影和模糊。这些效果的公式和数值，均根据系统绘制的成品图测量得出。网页版使用同一套公式和数值，在所有测试图标上，两个版本的平均差异都不到 1 级。

**3D 图层。** 拆开图标时，每个图层只需要绘制一次，之后的每一帧只是重新组合。玻璃会根据观看角度折射和模糊后面的内容；图层合拢后，会恢复为平面图标。在 iOS 26 样式中，玻璃只有模糊，没有折射。

更多细节请参阅以下英文文档：

- [Measurements](docs/Measurements.md)：不同外观和尺寸下的精度与速度
- [Development](docs/Development.md)：如何与系统对比，以及如何修改着色器

## 限制

- 图标有 iOS 27（macOS 27）和 iOS 26 两种样式，形状固定为 iOS 图标的形状。针对单个平台或从右到左语言的设置会被忽略。
- 不支持 SVG 文件中的文字、图案、滤镜和标记（marker），需要先把它们转换成形状。
- IconKit 的玻璃不能叠加在实时变化的内容上（例如滚动的列表），也不支持旋转的视图。遇到这些情况，请改用系统的玻璃。
- 网页版没有外观之间的过渡，也没有玻璃外圈的暗线。

与系统图标的细微差别，请参阅 [Known differences](docs/Measurements.md#known-differences)（英文）。

## 相关项目

[Vitro](https://github.com/jhao941/Vitro) 是一款设计 Liquid Glass App 图标的 Mac App。IconKit 与它同步开发，并通过它检验绘制效果。

## 免责声明

IconKit 是独立项目，与 Apple Inc. 没有关联，也未获得其赞助或认可。

除了设置列表配图中的 SF Symbols，本仓库不包含任何 Apple 图标、图稿或其他素材。其他 App 的图标归各自的所有者所有，使用前请确认你有权展示。

Apple、iOS、iPadOS、Mac、macOS、Metal、Safari、SwiftUI、watchOS 和 Xcode 是 Apple Inc. 的商标，其他名称是各自所有者的商标。如果你是权利人，希望修改或移除某些内容，请提交 issue。

## 许可证

本仓库的代码采用 [MIT 许可证](LICENSE)。`web/demo/icons` 中的图标（包括 IconKit 自己的图标），以及 `web/demo` 和本 README 中的图标图片不在授权范围内，请勿用于你自己的项目。

`Demo/IconKitDemo/Kubai` 中的 SVG 文件来自 [Kubai Icons](https://github.com/kubai087/kubai-icons)，采用该项目的 MIT 许可证，相关声明放在同一个文件夹中。

`web/demo/walls` 中的照片来自 Unsplash，采用 [Unsplash 许可证](https://unsplash.com/license)，不适用 MIT 许可证。作者是 [Marek Piwnicki](https://unsplash.com/photos/fTUiG6S_YSA)、[Eugene Golovesov](https://unsplash.com/photos/PY3K_L7O4sI)、[David Marquez](https://unsplash.com/photos/CgzXeZtdv2E) 和 [Universtock](https://unsplash.com/photos/spmU0phaFDc)。
