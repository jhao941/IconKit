<h1 align="center">IconKit</h1>

<p align="center">
  <a href="README.md">English</a> | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src=".github/images/appearances.png" alt="One icon in Default, Dark, Clear Light, Clear Dark, Tinted Light and Tinted Dark" width="720">
</p>

IconKit draws app icons made with Icon Composer. Give it an `.icon` document,
and it draws the icon with Liquid Glass in any of its six appearances, in
SwiftUI on Apple platforms and with WebGPU on the web. Use it to show icons
where the system doesn’t draw them for you, such as in an icon picker, a
design tool or a web page.

It also makes icons like the ones in the Settings app from a symbol or an SVG file and a
color, so the settings of your own app can look at home on the system.

## Features

- **Draw every appearance.** Show an icon in all six, directly from the document that
  Icon Composer saves.
- **Match the system.** Glass, shadows, blend modes and HDR highlights follow the
  system’s renderer. In a test of 189 icons at 512 pixels, no icon differs from the
  system’s by more than 1.2 levels out of 255 on average, in the look of iOS 27.
- **Choose the look.** Draw icons as iOS 27 does, or as iOS 26 does.
- **Make icons for your settings.** Turn an SF Symbol, a symbol of your own or an SVG
  file into an icon like the ones in the Settings app.
- **Animate icons.** Turn the light on the glass, or fade from one appearance to
  another.
- **Place glass over content.** Draw Clear and Tinted icons over a picture or the
  system’s Liquid Glass.
- **Take an icon apart.** Separate the layers in 3D and view them from any angle.
- **Use public API only.** IconKit doesn’t use private frameworks or contain Apple code.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/images/layers-dark.png">
    <img src=".github/images/layers-light.png" alt="An icon seen from the front, half open, and with its layers apart" width="720">
  </picture>
</p>

## Requirements

For apps:

- iOS 17, iPadOS 17 or macOS 14, or later. IconKit is tested on a Mac with
  macOS 27, on an iPad with iPadOS 27 and in the iOS 26 and iOS 27
  simulators.
- For the system’s Liquid Glass and HDR highlights, iOS 26, iPadOS 26 or macOS 26, or
  later.
- Xcode 27. Earlier versions haven’t been tested.

For websites:

- A browser that supports WebGPU. IconKit is tested on a Mac, in Chrome and in
  WebKit, the engine of Safari. It hasn’t been tested in Firefox, on Windows
  or on phones.
- A page served over HTTPS or from `localhost`. Browsers don’t offer WebGPU
  elsewhere.
- Node.js 24 or later, to build the JavaScript files and to run the demo.

## Getting started

### Add IconKit to your app

1. In Xcode, choose File > Add Package Dependencies.
2. Enter `https://github.com/jhao941/IconKit`, then add the IconKit library to
   your app’s target.
3. Put your `.icon` documents in a folder, such as `Icons`, and add the folder to
   your app’s target.
4. Select the folder. In the File inspector, set Build Rules to Apply Once to
   Folder.

The last step is important. Otherwise, Xcode compiles the documents into the
asset catalog, and your app can’t open them.

### Show an icon

`IconView` draws an icon as large as its frame. Without an appearance, it
follows the app’s light or dark appearance.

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

To choose an appearance, pass one of these values:

| Appearance | Swift | Web |
| --- | --- | --- |
| Default | `.light` | `'default'` |
| Dark | `.dark` | `'dark'` |
| Clear Light | `.clearLight` | `'clear-light'` |
| Clear Dark | `.clearDark` | `'clear-dark'` |
| Tinted Light | `.tintedLight` | `'tinted-light'` |
| Tinted Dark | `.tintedDark` | `'tinted-dark'` |

For Tinted, the opacity of the color sets the strength of the tint:

```swift
IconView(icon, appearance: .tintedDark, tint: .green.opacity(0.6))
```

When the appearance changes, the icon changes at once. To have it fade, animate the
change as you would any other in SwiftUI:

```swift
IconView(icon, appearance: isDark ? .dark : .light)
    .animation(.easeInOut(duration: 0.3), value: isDark)
```

There are two kinds of glass for a Clear or Tinted icon:

- **IconKit’s glass** looks like the glass of the system’s icons. Its bright rim gets
  wider with the icon, and follows the light. The dark line around it follows the
  light too, but stays 0.5 points wide. It needs the picture that lies behind the icon.
- **The system’s Liquid Glass** works over any content. It’s made for controls: its
  rim stays thin on a large icon and doesn’t follow the light, and on the Mac it’s
  more blurred.

For IconKit’s glass, use `on: .picture` and pass a `CGImage` and the area that it fills.
You can move the icon or animate its position, and the glass shows what’s behind it:

```swift
Image(decorative: photo, scale: 1)
    .resizable()
    .scaledToFill()
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }

IconView(icon, appearance: .clearLight, on: .picture(photo, filling: area))
```

The dark line is drawn just outside the view’s frame, so leave a little room if you
clip the view. Icons on the Home Screen have it, and icons in Icon Composer don’t.
IconKit draws icons as on the Home Screen. To match Icon Composer instead, pass
`matching`:

```swift
IconView(icon, appearance: .clearLight, matching: .iconComposer, on: .picture(photo, filling: area))
```

For the system’s glass, use `on: .glass`. In earlier versions than iOS 26 and
macOS 26, the icon appears on a plain background instead.

```swift
IconView(icon, appearance: .clearLight, on: .glass)
```

> [!IMPORTANT]
> The system’s glass always has the look of the system your app runs on. Don’t combine it
> with an icon in another look, such as one with `generation: .ios26` on iOS 27. Use
> IconKit’s glass there.

To turn the light, pass an angle, measured clockwise from the top:

```swift
IconView(icon, light: isTurned ? .degrees(180) : .zero)
    .animation(.smooth, value: isTurned)
```

### Use the look of iOS 26

Icons have the look of iOS 27 by default. To draw a document as iOS 26 does, pass a
generation:

```swift
IconView(icon, generation: .ios26)
```

In that look, highlights are wider and brighter, and the layers of an icon don’t bend
what’s behind them. On a picture, IconKit’s glass has no dark line around it.

By default, icons look as they do on the Home Screen. To match Icon Composer instead, pass
`matching`:

```swift
IconView(icon, generation: .ios26, matching: .iconComposer)
```

Two things are different there:

- **Light.** On the Home Screen, it comes from a little left of the top. It follows the
  iPhone, and this is where it is without motion. In Icon Composer, it comes from the top
  left. You can also pass an angle of your own as `light`.
- **IconKit’s glass.** The Home Screen’s is darker and blurs the picture more. Icon
  Composer’s is clearer.

A `SymbolIcon` always has the light of icons in Settings, which is the same as in Icon
Composer.

For an image, pass the generation to `IconDocument`, which also takes `matching`:

```swift
let icon = try IconDocument(contentsOf: url, appearance: .dark, generation: .ios26)
```

To take an icon apart in that look, pass the generation to `IconStackView`. It also takes
`matching`, which only changes the light there:

```swift
IconStackView(icon, camera: isOpen ? .init() : .flat, generation: .ios26)
```

Small icons have a different light on their edges in iOS 26, depending on their size in
points. `IconView` takes care of this. For an image, also pass the number of pixels in a
point:

```swift
let image = try renderer.render(icon, pixels: 120, scale: 3)   // 40 points
```

One thing is different on purpose. iOS 26 fills every shape in an SVG file, even strokes
without a fill and shapes that can’t be seen. Most icons look the same, but in a few a
line turns into a solid shape, or a box appears. IconKit draws SVG files as they are. To
fill the shapes as iOS 26 does, pass `fillsShapes`:

```swift
IconView(icon, generation: .ios26, fillsShapes: true)
```

`IconStackView` and `IconDocument` take it too. It does nothing in the look of iOS 27.

### Make icons for your settings

`SymbolIcon` combines an SF Symbol and a color into an icon like the ones in the
Settings app. You don’t need an `.icon` document or any artwork. This is a whole list
of settings:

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
  <img src=".github/images/settings.png" alt="The list in the light and in the dark appearance, with an icon in front of each setting" width="720">
</p>

The icons follow the light or dark appearance of your app. To choose another
appearance, pass it to `IconView`, as you would for an `.icon` document. In small
icons, the symbol has no highlights and can be slightly larger, as in the system’s own.
For icons like those in the Settings app of iOS 26, pass `generation: .ios26`. There the
symbol has highlights at every size.

There are 15 colors: `.red`, `.orange`, `.yellow`, `.green`, `.mint`, `.teal`, `.cyan`,
`.blue`, `.indigo`, `.purple`, `.pink`, `.brown`, `.gray`, `.black` and `.white`. To
use your own, create an `IconColor` with one color for Default and one for Dark. In
Dark, the symbol takes the color and the background turns dark.

On a white background, give the symbol a color of its own. If a symbol doesn’t
look right by itself, adjust its size and position:

```swift
SymbolIcon("heart.fill", on: .white, color: .red)
SymbolIcon("key.fill", on: .gray, scale: 1.05, offset: CGPoint(x: 0, y: -0.01))
```

Symbols have the weight Regular, as nearly all of the system’s own icons do. The
system draws some symbols with thin outlines, such as `lock`, a little thicker. To
come close to that, use `.medium`. All nine weights of SF Symbols are available:

```swift
SymbolIcon("lock", on: .blue, weight: .medium)
```

Don’t use these icons as your app’s icon or logo. The license of SF Symbols doesn’t
allow it.

#### Use your own symbols

For a symbol from an asset catalog (a Symbol Image Set), also pass the bundle that it’s
in. It gets the same size and position as an SF Symbol, and `weight` works too:

```swift
SymbolIcon("my.symbol", bundle: .main, on: .orange)
```

This also works with packages that add symbols to your app, such as
[SF Giant](https://sfgiant.app). Set it up as its documentation says, and name each symbol
that you use in your code, so that it’s added to your app. In SF Giant 1.0.0, the names in
the asset catalog begin with `sfgiant.custom.`:

```swift
SFGiant.include(.bee.fill)
SymbolIcon("sfgiant.custom.bee.fill", bundle: .main, on: .orange)
```

#### Use SVG files

You can also use icons from other sets, if they are SVG files:

```swift
let folder = Bundle.main.url(forResource: "folder", withExtension: "svg")!

SymbolIcon(svg: folder, on: .cyan)
```

Add the files to your app’s target as they are, not to an asset catalog.

<p align="center">
  <img src=".github/images/svg-icons.png" alt="Eight line icons, and the same eight in two tones" width="720">
</p>

- **Color.** The icon takes only the shapes from the file, not their colors. What’s opaque
  becomes the first tone. What’s partly transparent becomes a lighter second tone below
  it, as in many two-tone sets. To make the second tone lighter or stronger, pass
  `secondaryOpacity`. Sets that tell their tones apart by color instead of opacity show as
  one tone.
- **Size.** The page of the file takes up 73% of the icon. With the margins that icon sets
  usually have, the artwork is then about as large as Apple’s symbols. If a file has no
  margins, make it smaller with `scale`.
- **Position.** The page is centered, so the balance that its designer gave the icon stays.
  To move it, use `offset`.
- **Weight.** Strokes are as wide as in the file. In a set with a page of 24 units, a
  width of about 1.5 comes close to the weight Regular of SF Symbols.

With `glass`, you choose which parts of a two-tone icon are glass:

<p align="center">
  <img src=".github/images/glass.png" alt="Two icons, each with the four kinds of glass" width="720">
</p>

```swift
SymbolIcon(svg: folder, on: .cyan, glass: .layered)
```

- `.combined`: both tones are one piece of glass, with light along its outer edges. This is
  the default.
- `.layered`: each tone is a piece of its own.
- `.primaryOnly`: only the first tone is glass, and the second is flat.
- `.none`: nothing is glass.

You see the difference in large icons. Below 48 points, icons have no highlights in the look
of iOS 27, so all four look almost the same. In the look of iOS 26, every layer has its own
light, so `.combined` looks much like `.layered`.

### Take an icon apart

`IconStackView` separates the layers of an icon. The camera sets the angle and
how far apart the layers are, and `.flat` shows the icon as it usually looks:

```swift
IconStackView(icon, camera: isOpen ? .init() : .flat)
    .animation(.smooth, value: isOpen)
```

While the layers are apart, two options change how they look. Both are on by
default:

- `rimOnLayers` gives every layer that reaches the edge of the icon its own
  bright rim. When it’s off, only the background has one.
- `glassThroughGlass` lets you see one piece of glass through another in the same
  group. When it’s off, the front one hides the one behind it, as in the flat
  icon.

### Create an image

To get an image instead of a view, use `IconRenderer`:

```swift
let renderer = try IconRenderer()
let icon = try IconDocument(contentsOf: url, appearance: .clearLight)

let image = try renderer.render(icon, pixels: 512)
let overWallpaper = try renderer.render(icon, pixels: 512, behind: .picture(wallpaper))
```

If you draw the same icon many times, for example while the light turns, prepare
it once and reuse the result:

```swift
let prepared = try renderer.prepare(icon, pixels: 512)
let frame = try renderer.render(prepared, light: angle)
```

A prepared icon takes about 35 MB of memory at 512 pixels, so keep it only as long
as you need it.

### Use IconKit on the web

1. Clone the repository. In the `web` folder, run:

   ```bash
   node tools/build.mjs
   ```

2. Copy the `dist` folder to your website. It has no dependencies.
3. Copy your `.icon` documents to your website as they are, as folders.
4. Draw an icon in a canvas:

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

`IconFile` also reads documents that people drop on the page or choose, as a
folder or as a ZIP file. To take an icon apart, use `IconStack`:

```js
import { IconStack, camera } from './dist/index.js'

const stack = await IconStack.make(renderer, icon, 1024)
const view = stack.draw(camera({ yaw: 0.4 }), canvas.width, canvas.height)
renderer.show(view, context.getCurrentTexture())
```

To draw an icon as iOS 26 does, pass a generation when you read it. To match Icon Composer
instead of the Home Screen, also pass `matching: 'icon-composer'`. As the light on small
icons depends on their size in points, tell the renderer how many pixels a point has:

```js
const old = await read(await IconFile.at('icons/Sunset.icon'), 'default', { generation: 26 })
const drawn = renderer.render(old, canvas.width, { scale: devicePixelRatio })
```

To fill the shapes in SVG files as iOS 26 does, also pass `fillsShapes: true` when you read
the icon.

For what is different in that look, see [Use the look of iOS 26](#use-the-look-of-ios-26).

#### Make icons for the settings on your website

As in Swift, `SymbolIcon` makes an icon like the ones in the Settings app. On the web, it
takes an SVG file or a glyph from an icon font, but not SF Symbols: their license doesn’t
allow them on websites.

```js
import { SymbolIcon } from './dist/index.js'

const bell = await SymbolIcon.svg('icons/bell.svg', { on: 'red' })
const icon = bell.document('default', { points: 29 })

const drawn = renderer.render(icon, canvas.width, { scale: devicePixelRatio })
```

`points` is the size at which the icon shows, in CSS pixels. With it, small icons get a
larger symbol, and in the look of iOS 27 no highlights. For the look of iOS 26, add
`generation: 26`.

The options are the same as [for SVG files in Swift](#use-svg-files): `on`, `color`, `glass`
(`'combined'`, `'layered'`, `'primary-only'` or `'none'`), `secondaryOpacity`, `scale` and
`offset`. Colors have the same 15 names. You can also pass a color of your own, such as
`'#ff383c'`, or one each for light and dark: `{ light: '#ff383c', dark: '#ff4245' }`. Instead
of an address, `svg` also takes the code of an SVG file.

For an icon font, load the font on the page with CSS. Then name the font and the glyph, by
its name or its character:

```js
await SymbolIcon.glyph('settings', { font: 'Material Symbols Rounded', on: 'gray' })
await SymbolIcon.glyph('\uf0f3', { font: 'Font Awesome 7 Free', weight: 900, on: 'red', scale: 0.85 })
```

- Glyphs have one tone.
- All glyphs of a font get the same scale. In fonts without margins, such as Font Awesome,
  they come out large. Make them smaller with `scale`.
- Check that the license of an icon set or a font allows you to use it on a website.

The icons need WebGPU, like everything that IconKit draws on the web. If yours never
change, you can also save them as pictures beforehand. They then show in every browser.

### Try the demos

There’s a demo app for iPhone, iPad and Mac, and one for the web. Both show an icon
in its six appearances and in the looks of iOS 27 and iOS 26, and take its layers
apart. You can drag the icon over a photo, turn the light and open your own `.icon`
documents. They stay on your device. Both also make icons for settings from SVG files.

**App.** The app also makes icons from SF Symbols, and lets you compare IconKit’s glass with
the system’s. It requires iOS 18, iPadOS 18 or macOS 15, or later.

1. Open `Demo/IconKitDemo.xcodeproj` in Xcode.
2. Choose your Mac, a simulator or your device, then click Run. For your device,
   first choose your team and enter a bundle identifier of your own under Signing &
   Capabilities.

**Web.** In the `web` folder, run the demo, then open `http://127.0.0.1:8024`:

```bash
node tools/serve.mjs
```

To put the web demo on a website, run `node tools/site.mjs` and copy the `site` folder
to any web server.

## How it works

**Icons.** IconKit reads the groups, layers and settings of a document and draws
them on the GPU, with Metal or WebGPU. It finds the outline of each layer, places
highlights, dark edges and refraction along it, and adds shadows and blur. The
formulas and numbers behind these effects were measured from finished pictures
that the system draws. The web version uses the same ones, and on average none
of the test icons differs between the two by as much as one level.

**Layers in 3D.** When you take an icon apart, IconKit draws each layer once and
then only reassembles them for every frame. The glass bends and blurs what’s
behind it from where you look, and when the layers close, they form the flat
icon again. In the look of iOS 26, glass only blurs.

For details, see:

- [Measurements](docs/Measurements.md): accuracy and speed, by appearance and size
- [Development](docs/Development.md): how to compare IconKit with the system and
  change its shaders

## Limitations

- Icons have the look of iOS 27 and macOS 27, or of iOS 26, and the shape of an iOS
  icon. Settings for a single platform or for right-to-left languages are ignored.
- Text, patterns, filters and markers in SVG files aren’t drawn. Convert them
  to shapes first.
- IconKit’s glass doesn’t work over live content, such as a list that scrolls, or in
  rotated views. Use the system’s glass there.
- The web version doesn’t have fades between appearances or the dark line around glass.

For small differences from the system’s icons, see
[Known differences](docs/Measurements.md#known-differences).

## Related projects

[Vitro](https://github.com/jhao941/Vitro) is a Mac app for designing Liquid Glass
app icons. IconKit was developed alongside it and is checked against it.

## Disclaimer

IconKit is an independent project. It isn’t affiliated with, sponsored by or
endorsed by Apple Inc.

This repository contains no Apple icons, artwork or other assets, apart from the SF
Symbols in the picture of a settings list. Icons from other apps belong to their
owners; make sure that you have the right to show them before you use them.

Apple, iOS, iPadOS, Mac, macOS, Metal, Safari, SwiftUI, watchOS and Xcode are
trademarks of Apple Inc. Other names are trademarks of their respective owners.
If you’re a rights holder and want something changed or removed, open an issue.

## License

The code in this repository is available under the [MIT License](LICENSE). The
license doesn’t cover the icons in `web/demo/icons`, including IconKit’s own, or
the pictures of them in `web/demo` and in this README. Don’t use them in your own
projects.

The SVG files in `Demo/IconKitDemo/Kubai`, which the web demo also uses, are from
[Kubai Icons](https://github.com/kubai087/kubai-icons), under the MIT License of that
project. Its notices are in the same folder.

The photos in `web/demo/walls` are from Unsplash and are available under the
[Unsplash License](https://unsplash.com/license), not the MIT License. They were
taken or made by [Marek Piwnicki](https://unsplash.com/photos/fTUiG6S_YSA),
[Eugene Golovesov](https://unsplash.com/photos/PY3K_L7O4sI),
[David Marquez](https://unsplash.com/photos/CgzXeZtdv2E) and
[Universtock](https://unsplash.com/photos/spmU0phaFDc).
