# Development

This page explains how IconKit is organized, how to check a change against the
system, and which rules of the system’s renderer it follows.

## Layout

| Path | Contents |
| --- | --- |
| `Sources/IconKit` | The Swift library |
| `Sources/IconKit/Pane.swift` | IconKit’s glass over a picture, drawn live |
| `Sources/IconKit/Look.swift` | The measured numbers |
| `Sources/IconKit/Shaders.metal` | The Metal shaders |
| `Sources/icon-compare` | A tool that compares IconKit with the system |
| `Sources/icon-reference` | A tool that writes reference pictures for the web version |
| `look.json` | The measured numbers, for other platforms |
| `web/src` | The web version, in TypeScript |
| `web/src/shaders.ts`, `web/src/stackShaders.ts` | The WebGPU shaders |
| `web/src/oldShaders.ts`, `web/src/oldStackShaders.ts` | Those for the look of iOS 26 |
| `Demo` | The demo app for iPhone, iPad and Mac. It uses the icons and photos in `web/demo` |
| `Demo/IconKitDemo/Kubai` | SVG files from Kubai Icons for both demos, with their license |
| `web/demo` | The web demo, with its example icons and background photos |
| `web/tools` | Tools that build, serve and compare the web version |

The Swift and web versions have to stay the same. When you change
`Shaders.metal`, make the same change in the WebGPU shaders. When you change
`Look.swift`, write `look.json` again:

```bash
swift run -c release icon-reference --look look.json
```

## Compare IconKit with the system

`icon-compare` draws icons, has the system’s renderer draw them through
[Vitro](https://github.com/jhao941/Vitro), and prints the average difference. In
the output folder, it saves IconKit’s picture, the system’s, and the difference
enlarged eight times.

```bash
swift run -c release icon-compare --vitro <path to the Vitro executable> --out <folder> <icon>…
```

Vitro and `ictool` write 8-bit PNG files. At sizes under about 150 pixels, these
are up to 2% too dark, which is more than the differences you want to see. The
numbers in [Measurements](Measurements.md) were taken with a version of Vitro
changed to write 16-bit pictures. With the usual version, compare at 256
pixels or more.

To compare the look of iOS 26, add `--generation 26`. The Mac’s renderer and the one in
iOS 26.5 don’t draw it the same (see [The look of iOS 26](#the-look-of-ios-26)). IconKit
follows iOS, so for exact numbers, put pictures from iOS in the output folder first:
`icon-compare` uses the ones that it finds there. For an icon at 2× or 3×, add `--scale`.

To compare the closed layers of an `IconStack` with the flat icon instead, use
`--layers`, also with `--generation 26`. This doesn’t need Vitro. To turn on `fillsShapes`,
add `--fills`.

## Compare the web version with the Swift version

1. Write the reference pictures. For the icons that you name after `--more`,
   the tool also draws other light, other backgrounds and other angles.

   ```bash
   swift run -c release icon-reference <folder>/pictures --more <name>,<name> <icon>…
   ```

2. Copy the same icons to `<folder>/icons`.
3. In the `web` folder, run the comparison. It uses Chrome.

   ```bash
   node tools/compare.mjs <folder>
   ```

To compare the look of iOS 26, add `--generation 26` in the first step, and use another
folder. For the icons after `--more`, there are also pictures as in Icon Composer and of an
icon at 3×. With `--bright`, the comparison includes values above white. To compare
`fillsShapes`, add `--fills` in the first step.

To check the types in the web version, install TypeScript and run `tsc -p .` in
the `web` folder.

## Rules of the system’s renderer

These rules were measured on pictures and aren’t documented by Apple.

**Size.** The system draws small icons with different light than large ones. The look
changes at 256, 60 and 25 pixels. It depends on the number of pixels, not
points: 60 points at 3× give the same picture as 180 points at 1×. This was
measured on exported pictures, not on the Home Screen.

**Values for one appearance.** In `icon.json`, a list such as `fill-specializations`
can hold a value for `light`, `dark` and `tinted`. `light` is the Default appearance,
and `tinted` is Clear and Tinted. The value without an appearance is for those that
have none of their own.

**Blend modes.** All ten modes of Icon Composer were checked with charts of 64 colors,
for layers and for groups. Beyond the usual formulas:

- Soft Light limits its result to sRGB.
- Plus Darker and Plus Lighter add coverage as well as color, except for a bitmap
  image with a fill.
- In Clear and Tinted, shadows and dark edges are blended with the same formulas.
- A shadow in the color of the layer is multiplied with what’s below it. If the
  background of the icon is dark (a lightness of 0.2 or less), it’s placed over
  it instead.

**The dark line around glass.** The icon renderer doesn’t draw this line. It belongs to
the Liquid Glass below the icons on the Home Screen, and was measured on that glass
in iOS 27.3. `IconView` draws it for `.picture`.

- It lies outside the shape, has a hard edge and the same color across its width. It’s
  0.5 points wide on icons of every size, measured from 32 to 320 points (`Look.line`).
  When the glass is scaled, the line is scaled with it.
- Its strength is the square of the sine of the angle between the light and the
  direction in which the edge faces. With light from the top, it’s strongest at the
  left and right, and gone at the top and bottom.
- Its color comes from what’s behind it, by the formula in `Look.lineColor`. There’s
  one set of numbers for light glass, one for dark glass and one for light glass with
  a tint, which has the same line whatever its color.

**Fading between appearances.** `IconView` keeps the animation of the change until the new
picture is drawn, then puts the new icon over the old one and fades it in. The old one
stays whole until the new one is, or the background would show through both. A change
during a fade adds a third icon on top.

- Icons on the system’s glass are half clear, so they can’t cover each other, and
  Core Animation cuts highlights at white where it fades such a picture. IconKit mixes
  the two pictures itself, for each frame.
- SwiftUI doesn’t animate the glass from one look to another, so there are two pieces of
  glass during the fade. The upper one also shows the lower one. The order and the
  opacity that come closest to an exact mix differ between macOS and iOS.
- The old icon is removed when the new one is opaque on the screen. The completion of
  an animation in SwiftUI sometimes comes too early for that.

**Glass in one group.** Where two pieces of glass in the same group overlap, the front
one hides the one behind it. Glass in different groups shows through.

**SVG files.** The system ignores `display`, `visibility`, `clip-rule` and blend modes in
SVG files, and so does IconKit.

**Icons in Settings.** An icon made of a symbol and a color has one piece of glass on
an automatic gradient.

- The symbol has the weight Regular, unless `weight` says otherwise, and the scale
  Medium, at every size of the icon. The system uses about the scale Small for
  symbols that Apple hasn’t placed by hand, which makes thin outlines thicker.
- The visual center of the symbol is in the middle of the icon: across, the middle
  of its alignment rectangle; down, the middle of the capital letters beside it.
- Below 48 points, the symbol has no highlights and a translucency of 0.1 instead
  of 0.3. It keeps its shadow.
- Up to 26 points, most symbols are about 5% larger, and up to 20 points about 15%.
- In Dark, the symbol takes the color of the background, unless the background is
  white or black. In Clear, the symbol is white.
- The system makes 8-bit pictures of these icons without HDR, and white is a little
  darker in them (0.973).

Apple sets the size and position of some 650 symbols by hand. `Look.symbolSize` and
`Look.symbolShift` are formulas that come close to them. Don’t add Apple’s table to
this repository.

The system doesn’t make such icons from SVG files, so these rules are IconKit’s own:

- The page of the file takes up 73% of the icon (`Look.page`). With it, the longest side of
  a typical icon in Kubai’s line set takes up 67% of the icon, and in its two-tone set
  64%. For 32 common SF Symbols, it’s also 67% (medians).
- A shape belongs to the second tone if less than 99% of it can be seen, by its own opacity,
  those of the groups around it, and that of its color. Masks and clips don’t count for this.
- Small icons follow the rules above: they grow up to 26 points and have no highlights
  below 48.
- With `.layered`, the tones are in two groups. In one group, the glass of the first tone
  would hide the second (see “Glass in one group”) and look darker.

The web version has the same rules for SVG files, but not those for SF Symbols. It also draws
glyphs of icon fonts:

- The size of the font counts as the page, so all glyphs of a font have the same scale. For
  a glyph that is wider, its own width counts.
- A glyph is centered across by its width, and down by the middle of the font’s line.
- It’s drawn as text in a canvas, so the browser’s font renderer makes its shape.

**Highlights.** Highlights are up to 1.2 times as bright as white. In iOS 26, macOS 26 or
later, `IconView` shows them on HDR displays; to turn this off, use
`.allowedDynamicRange(.standard)`. Earlier versions limit them to white.

### The look of iOS 26

`Generation.ios26` was measured on pictures of the renderer in iOS 26.5, at 512 pixels and
at 20 to 128 points, with their values above white. It has its own shaders, whose names
end in `Old`, so that a change to them can’t affect the look of iOS 27. Only Icon
Composer’s glass below Clear and Tinted is shared. Its numbers are in `Look.swift`, in
`look.json` under `old`, and in these shaders. What only icons in Settings have is under
`symbols`, apart from the strength of their thin line (`line` in `old.edges`). Lengths are in
units of the canvas, which is 1024 wide.

- **Three places.** iOS 26 draws an icon anew on the Home Screen and in the App Library.
  Icon Composer draws it the same way, apart from the light and the glass below Clear and
  Tinted. In Settings and similar lists, iOS shows finished pictures, which differ from the
  Home Screen in three ways: they have a thin line, the light comes from −45°, and
  highlights on a pale background lie nearer to the edge below 128 points. `IconPlace`
  chooses between the first two. The third is only for `SymbolIcon` and for `icon-compare`
  (`IconDocument.isInSettings`), since the renderer in the simulator makes such pictures.
- **Light.** On the Home Screen it follows the iPhone. When iOS can’t measure motion, it’s
  fixed at −18°, and so is IconKit’s. In Icon Composer it comes from −45°, the top left.
- **Brighter than white.** Pictures from iOS 26.5 state a headroom of 1, though some
  have values up to 1.9. `IconRenderer` states the same, so what’s above white is cut in
  an ordinary picture. `IconView` shows it. Whether an iPhone with iOS 26 does wasn’t
  checked.
- **Size.** The light on the edges goes by the size of the icon in points, so an icon of
  40 points looks the same at 2× and 3×. It changes at 25, 60 and 128 points
  (`Look.oldEdges`). Everything else is the same at every size.
- **Rim.** It reaches 22 units into the icon and has no dark edge. It’s brightest where
  the edge faces the light, less bright on the opposite side, and goes up to 1.084. Below
  60 points it’s wider and weaker: it reaches 30 units, and 39 below 25 points. In Dark,
  Clear Dark and Tinted Dark, it has about two thirds of its strength.
- **Highlights.** They are added to the color below, without an upper limit, in a band
  from 6 to 18 units inside the edge. Below 128 points the band begins nearer to the
  edge. It can be thinner than a pixel, so what counts is how much of each pixel it covers.
  On a pale background, highlights are weaker and always begin 6 to 10 units inside. In the
  finished pictures, they have 62% of the strength there and lie where they always do.
- **Thin line.** Only finished pictures have it. On a background with a color of 0.99 or
  lighter, a line of 12% black lies along the edge of the icon, and one of 15% white if
  all of its colors are darker than 0.196. It’s 4/3 points wide, 1 point below 128
  points, and 2/3 below 60. It lies over the rim. Each group hides it where the group is
  opaque, unless the group has a bitmap image that doesn’t reach beyond the canvas.
  Clear and Tinted don’t have it.
- **Icons in Settings.** Unlike in iOS 27, nothing about the glass changes with the size:
  highlights, a translucency of 0.1 and a neutral shadow of 0.2 are there from 12 to 256
  points and in every appearance. The symbol is larger up to 26 and up to 20 points, as in
  iOS 27. The system’s pictures aren’t limited to 8 bits, and white is white.
- **Shadow.** Each group casts one, from all of its layers together. It’s moved by 16
  units to the right and 16 down, and lies under the whole group.
- **Glass.** The glass of the layers doesn’t bend what’s behind it. Combined and
  Individual lighting look the same.
- **The glass below Clear and Tinted, on the Home Screen.** It was measured on the glass
  that iOS 26.5 puts below its icons. Its lengths are in points and the same for icons of
  every size: it bends the picture by up to 41.5 points at the edge, 10 points deep, and
  blurs it by about 3. Its colors are linear in sRGB (`paneOld`). There’s no dark line around
  it, and it doesn’t change with the light. If the Home Screen dims its wallpaper, Clear
  Light still shows it undimmed, so pass that picture. The artwork is screened over the
  glass in sRGB, and the rim is part of the artwork.
- **Larger than on the Home Screen.** On an icon of 200 points, that glass would hardly seem
  to bend anything. Icons on the Home Screen are at most about 84 points, so IconKit
  enlarges the glass along with the icon above that (`Look.oldLargest`). The system’s glass
  doesn’t do this.
- **The glass in Icon Composer.** It’s the same as in iOS 27 (`pane`), and bends and blurs
  in proportion to the icon. The light from the top is part of the artwork, and so is the
  rim. The artwork is screened over it in Display P3. There’s no dark line around it here
  either.
- **The tint in Tinted Dark.** The artwork is multiplied by the tint before it’s screened
  over the glass. The glass takes the tint’s numbers in sRGB. The artwork takes its numbers
  in Display P3 but uses them as sRGB, so its color is a little paler. The Home Screen does
  the same, except in icons without glass, highlights or shadows, where the artwork takes
  the sRGB numbers too. IconKit doesn’t make this exception. In Icon Composer, the glass
  takes the numbers in Display P3 too.
- **The system’s glass in `IconView`.** The clear glass that apps get in iOS 26 is lighter
  than the one below icons on the Home Screen, so `GlassPlate` darkens it with a tint.
  This is only done in iOS 26 and macOS 26, and the tints were chosen in iOS 26.5. The
  glass always has the look of the running system, whatever the icon’s `Generation`.
- **Backgrounds.** System Light goes from 1 to 0.923, and System Dark from 0.192 to
  0.078. Clear and Tinted have a light on the background that fades from the top.
  Automatic gradients keep the color of the file over 30% of the height, and can
  be brighter than white.

**Filled shapes.** With `fillsShapes`, IconKit takes the shape of an SVG layer as iOS 26
does. This was measured with 145 test files.

- Every path is filled by its own fill rule, whatever its fill, and its stroke is added,
  with its dashes. The opacity of a shape or of a `use` doesn’t count, and neither does that
  of its fill or stroke. A group with an opacity of 0 is still hidden, and an `image` keeps
  its opacity. Clips and masks work as usual.
- If the layer has a fill in Icon Composer, all of that shape gets it. Otherwise, the colors
  are drawn as in the file, and only the light on the edges and the shadow follow the shape.
- iOS cuts the layer off at a box that it finds from the shapes and their strokes. For `path`,
  `line`, `polyline` and `polygon`, it takes the width of the stroke from the file and doesn’t
  scale it. If the layer is larger than that, thick strokes at its edges are cut straight.
- The gradient of a layer covers all shapes, also those without a fill, at their real size.
  Where a curve ends without a cap, iOS lets it reach half a stroke further. IconKit doesn’t.

Don’t draw a light and a dark appearance in one process when you make pictures with the
renderer of iOS 26.5. The first one decides how strong the rim is in all that follow, so
Dark after Default gets the rim of Default. The Home Screen has a similar bug: after a
change of appearance, some of the light can keep its old strength. Clear Dark right after
Default is too bright all around, and after Dark it isn’t. So before you take a screenshot
of a dark appearance, change to Dark first.

In Clear Light and Clear Dark at 60 points, Icon Composer’s highlights are up to 24 levels
brighter where they face the light. Neither the Home Screen nor the finished pictures show
this, so IconKit doesn’t either.

**Layers apart.** `IconStack` draws this look with shaders of its own (`stackOld` and those
around it). It shares the camera, the planes and the blur with the look of iOS 27, and leaves
out the lens. iOS has no such view, so these are IconKit’s own choices:

- **Shadow.** A group casts one shadow, but its layers lie on different planes. So each layer
  has two: a whole one of its own, for when they are apart, and the part that it adds to the
  group’s shadow. When the layers lie together, these parts add up to exactly that shadow. As
  in the flat icon, a shadow falls on what lies below the group, not on the group’s own layers.
- **What shows through.** In the flat icon, the topmost glass decides how much shows through
  the whole group. Apart, each layer goes by its own glass. A layer without glass lets through
  what the group does beside its glass.
- **Rim.** It’s stored as the light that it adds and how much it hides of what’s below, so that
  each layer can have its share. In Clear and Tinted, the rim of a layer stays white and doesn’t
  take the tint, as in the flat icon.
- **Beside the plate.** In Clear and Tinted, the stage takes the plate’s place where a layer lies
  beside the plate. White artwork turns it into the tint, and shadows darken it.
- **Size.** `IconStackView` always has the light of a large icon, from 128 points on.

The renderer in macOS 27 has a mode for this look too. It differs from iOS 26.5: its rim
is weaker, it draws a faint glow on glass that has no highlights, and it limits
highlights to 1.083 and automatic gradients to 1.
