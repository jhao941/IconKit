# Measurements

This page lists how closely IconKit matches the system, how closely its
versions match each other, and how fast they draw.

Differences are given in levels of 255: the average over the whole icon of how
far the colors of two pictures are apart in Display P3. Unless noted
otherwise, the tests use 189 app icons in all six appearances, which makes 1134
pictures at each size. The icons aren’t part of this repository. Times were
measured on a Mac or an iPad Pro with M4.

## Compared with the system

The system’s pictures come from the renderer in macOS 27, and the icons have the look
of iOS 27. Each cell shows the median and the worst icon.

| Pixels | Default | Dark | Clear Light | Clear Dark | Tinted Light | Tinted Dark | Under 2 levels |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 512 | 0.54 / 1.02 | 0.48 / 0.77 | 0.71 / 1.17 | 0.41 / 1.10 | 0.49 / 1.01 | 0.23 / 0.37 | All |
| 256 | 0.64 / 1.13 | 0.59 / 0.99 | 0.84 / 1.34 | 0.57 / 1.40 | 0.61 / 1.13 | 0.27 / 0.42 | All |
| 180 | 0.71 / 1.26 | 0.66 / 1.16 | 0.93 / 1.72 | 0.69 / 2.38 | 0.68 / 1.57 | 0.31 / 0.53 | 1132 |
| 120 | 0.81 / 1.62 | 0.74 / 1.52 | 0.99 / 2.15 | 0.83 / 2.41 | 0.75 / 1.94 | 0.36 / 0.75 | 1129 |
| 60 | 1.28 / 2.77 | 1.20 / 3.31 | 1.55 / 4.29 | 1.55 / 5.85 | 1.29 / 4.07 | 0.61 / 1.28 | 973 |

- At 1024 pixels, 48 of the icons have a median of 0.44 and a worst case of 0.88.
- About 0.5 of any median is rounding: the system’s pictures come in steps of
  about 2 levels in their bright half.
- Nearly all of the remaining difference is in the single row of pixels along the
  edges of layers. Small icons have more edge for their size, so they differ
  more. Icons made of bitmap images whose edges run through the middle of a
  pixel differ most.
- With two other tint colors, 13 icons at 512 pixels have medians from 0.32 to
  0.54 and a worst case of 0.89.

**Glass over a picture.** This was tested with two icons over one picture: the
median is 0.71 and the worst case 1.46. If you draw only the artwork
(`behind: .nothing`) and place it over glass yourself, the result differs from
an icon drawn in one step by less than 1 level in Clear Light and Tinted Light,
1.5 to 3 levels in Clear Dark, and 5 to 7 levels in Tinted Dark.

**The dark line around glass.** This was tested against the glass of iOS 27.3 in 180
pictures of 60 to 200 points at 2× and 3×, with three photos and three
directions of the light. In the 2.5 pixels around the icon, the average difference is
1 to 2 levels in light appearances and 3 to 4 in dark ones. Without the line, it’s 5
to 13 levels and 11 to 22.

**Fading between appearances.** This was tested on the Mac and in the simulator with iOS
26.5, with a recording of each frame, for three pairs of appearances on each kind of
background. Eleven changes within 1.1 seconds interrupted each other.

- On the Mac, each frame is within 0.7 level of an exact mix of the two appearances on
  average, and within 1.9 on the system’s glass. With interruptions, the glass differs
  by up to 2.7.
- In the simulator, it’s within 2.2 levels, and within 7.2 on the system’s glass. This
  includes the compression of the recording, about 1 level.
- No frame goes back toward the old appearance, and highlights stay as bright as they
  are without a fade.

**Icons made of a symbol.** This was tested with 273 combinations of a symbol and a
color that the system uses for its own icons.

- Size: half of the symbols are within 4.7% of the system’s, nine out of ten
  within 10.2%, and all within 19%.
- Position: half of the symbols are within 0.2% of the side of the icon, nine out
  of ten within 2.6%, and all within 5.6%.
- Weight: of the 227 symbols in these icons, 206 cover the same area as the
  system’s within 1.5% when both are the same size. The strokes of 15 are thinner,
  by 5% to 15% of that area. With the weight Medium, those 15 are within 6.5%.
- When the symbol has the same size and position as the system’s, the median in
  Default is 0.8 level at 256 points, 1.9 at 64 points and 1.7 at 29 points, at
  2×. The first number comes from 18 icons.

**SVG files.** IconKit reads SVG files itself. In a test of 642 files, none differs
from what `NSImage` draws by more than 0.1 level.

**The look of iOS 26.** This was tested with 189 icons against the renderer of iOS 26.5
in the simulator, drawn as in Settings, like the renderer’s own pictures. Each cell shows
the median, and how many icons are under 2 levels.

| Points | Default | Dark | Clear Light | Clear Dark | Tinted Light | Tinted Dark |
| --- | --- | --- | --- | --- | --- | --- |
| 512 at 1× | 0.54 / 185 | 0.56 / 186 | 0.72 / 187 | 0.53 / 187 | 0.45 / 187 | 0.26 / 187 |
| 128 at 2× | 0.62 / 185 | 0.69 / 186 | 0.78 / 187 | 0.65 / 187 | 0.51 / 187 | 0.30 / 187 |
| 60 at 3× | 0.93 / 179 | 0.79 / 181 | 0.83 / 187 | 0.74 / 183 | 0.57 / 187 | 0.34 / 187 |
| 40 at 3× | 1.03 / 170 | 0.94 / 178 | 0.94 / 187 | 0.88 / 179 | 0.68 / 187 | 0.40 / 187 |
| 29 at 3× | 1.24 / 161 | 1.14 / 168 | 1.04 / 185 | 1.03 / 172 | 0.79 / 187 | 0.48 / 187 |
| 29 at 2× | 1.46 / 147 | 1.50 / 138 | 1.23 / 173 | 1.35 / 152 | 1.00 / 178 | 0.64 / 187 |
| 20 at 3× | 1.36 / 151 | 1.34 / 147 | 1.23 / 168 | 1.25 / 152 | 0.96 / 180 | 0.56 / 187 |
| 20 at 2× | 1.69 / 117 | 1.81 / 113 | 1.42 / 150 | 1.58 / 131 | 1.21 / 162 | 0.72 / 182 |

- At 512 pixels, four icons differ by more than 2 levels. Three have strokes without a
  fill, which iOS 26 fills and IconKit doesn’t by default. They differ by up to 32
  levels. The fourth is made of bitmap images and differs by 2.3.
- With `fillsShapes`, these three differ by 2.0 levels at most at 512 pixels and by 3.0 at
  the small sizes. The worst of them has a bitmap image as its background, which makes up
  most of that. The other 186 icons stay the same. 145 test files with all kinds of
  strokes, fills, opacities, clips and masks have a median of 0.43 and a worst case of 2.3.
- Among small icons, those made of finely detailed bitmap images differ most, by up to 7
  levels. The system makes such images smaller in a softer way.
- With the light from four other directions, 24 icons have a median of 0.43 at 512 points
  and 0.56 at 60 points, and a worst case of 2.0.
- On IconKit’s glass, `IconView` was compared with the Home Screen of the iOS 26.5
  simulator. Six test icons in Clear Light and Clear Dark differ by 0.2 to 0.5 level in the
  middle and 0.6 to 1.5 levels where the glass bends the picture. The simulator’s Home
  Screen doesn’t light its icons from a direction, so this leaves out the rim’s light.
- To compare that too, the system’s own icon layer was shown on the system’s icon glass
  in a test app. Without a directed light it looks like the Home Screen, mostly within
  0.7 level. With light from −18°, −45° and 100°, 20 icons of 64 points in Clear Light,
  Clear Dark and Tinted Light have a median of 0.5 to 0.7 level inside and 0.9 to 1.0 at
  the edge, and a worst case of 1.5 and 5. At 24 and 40 points, two test icons differ by
  up to 0.6 inside and 1.6 at the edge. Above 84 points, IconKit’s glass bends and blurs
  more than the system’s, on purpose. Tinted Dark is left out: in the test app the artwork
  took the tint’s sRGB numbers, unlike on the Home Screen, so it differs by about 1.6
  inside.
- In six places over a busy picture, the same glass differs by 0.3 to 2.6 levels, and by 0.4
  to 4 levels within 4 points of the edge. This leaves out colors that are too vivid for the
  simulator’s sRGB pictures, which are nearly all of them in Clear Dark in one place.
- As in Icon Composer (`IconPlace.iconComposer`), 13 icons in Clear and Tinted were compared
  on IconKit’s glass over two photos, at 512 pixels, with the renderer that Icon Composer
  uses in its iOS 26 mode. The median is 0.6 to 1.0 level for each appearance and photo, and
  the worst case is 1.8. In the look of iOS 27, the same pictures have medians of 0.6 to 1.2
  and a worst case of 1.4.
- That glass alone, without artwork, was compared at 120, 192, 400 and 1024 pixels over a
  photo with a grid. It differs by 0.8 to 1.8 levels in Clear Light and 0.5 to 0.8 in
  Clear Dark.
- On the system’s glass, these icons differ from the Home Screen by 4 to 14 levels in Clear
  Light and 1 to 7 in Clear Dark. The tints for Tinted Light and Tinted Dark differ by about
  12 and 6 levels on plain colors.
- In 17 icons compared with their values above white, the brightest point is within 0.03
  of the system’s, where white is 1, and within 0.01 in 94 of the 102 pictures.
- A virtual iPhone with iOS 26.6.2 lights the icons on its Home Screen, from −18°. In
  Default and Dark, 19 icons of 64 points were compared there, and 12 of them in the other
  appearances. Most are test icons. This is the difference in levels, from the lowest to the
  highest:

  | | Default | Dark | Clear Light | Clear Dark | Tinted Light | Tinted Dark |
  | --- | --- | --- | --- | --- | --- | --- |
  | Inside | 0.0–1.0 | 0.0–1.5 | 0.2–0.6 | 0.3–0.8 | 0.2–1.2 | 0.3–0.7 |
  | At the edge | 0.5–1.0 | 0.5–0.9 | 1.0–1.7 | 1.0–2.0 | 1.2–2.0 | 0.9–1.7 |

  Tinted Dark leaves out icons without any effects, which differ by up to 2.7 inside (see
  “The tint in Tinted Dark” in [Development](Development.md#the-look-of-ios-26)). The tint
  isn’t known there, so it was worked out from one of the pictures.
- These pictures were taken when the Home Screen had no light left over from another
  appearance (see [Development](Development.md#the-look-of-ios-26)). In Clear Dark right
  after Default, the edge differs by 1.7 to 3.1 levels.
- In Icon Composer’s pictures, the highlights of a gray disk on white differ by 0.6 to 1.8
  levels at 29 to 80 points.
- In the Settings app of the same iPhone, two test icons in Dark differ by up to 2 levels at
  the edge.
- Icons made of a symbol were compared with those that iOS 26.5 makes, with the symbols of
  that version. Of 79 symbols, half are within 5% of the system’s size and nine out of ten
  within 12%. For seven symbols of nearly the same size, at 16 to 128 points and in Default,
  Dark, Clear Light and Clear Dark, the average is 1.2 to 3.5 levels. Most of that is
  from the size of the symbol: with only a minus sign on it, an icon differs by 0.6 to 1.3.
- None of this was compared with a physical iPhone.

### Known differences

- **Symbols.** A symbol can be slightly larger or smaller than in Settings, where Apple
  sets the size of many symbols by hand.
- **Highlights.** In a group with Combined lighting that contains only bitmap images,
  highlights can differ from the system’s.
- **Glass near the edge.** The glass on the Home Screen bends the background more there
  than IconKit’s does.
- **The dark line around glass.** It’s the one of iOS 27 on every platform. The Dock on the
  Mac draws it all the way around. `IconRenderer` doesn’t draw it.
- **The system’s glass behind Clear Dark and Tinted Dark icons.** Its darkness was chosen
  by eye and can differ from the Home Screen.
- **Fading.** Only `IconView` fades between appearances. The 3D view changes at once.

## Layers in 3D

**Closed.** When the layers of an icon lie flat, they differ from the flat icon by
0.03 level (median) and 0.20 level at most, at 512 pixels. In the look of iOS 26, it’s
0.02 and 0.12 level with the light of Settings, and 0.02 and 0.13 with that of the Home
Screen, where values above white were compared too. No single pixel differs by more than 4
levels there. `fillsShapes` doesn’t change that.

**Open.** The system has no picture of an icon with its layers apart. The closest
comparison is the 3D view in Vitro, which draws with the system’s own glass:
eight icons in Default, seen from four sides, differ by 0.87 level on average and
1.67 at most. This was measured before IconKit showed glass through glass. The
other appearances were compared by eye only, and so was the look of iOS 26.

**Rim on every layer.** With `rimOnLayers`, the outer edge of a closed icon differs
from the flat icon by 0.06 to 0.14 level on average, depending on the
appearance, and by 4.6 levels at most, where a layer that blurs what’s behind
it touches the edge. This difference fades out in the last third of the closing
movement.

**Glass through glass.** With `glassThroughGlass`, 40 of the 189 icons look different.
Blur and light are within 0.01 level of the same glass placed in two groups, where
the system shows one through the other itself. Edges can look slightly rough
where two pieces of glass bend the same place.

## Between platforms

| Compared with the Mac | Pictures | Largest average difference |
| --- | --- | --- |
| iOS 27.3 simulator, 256 pixels | 1134 | 0.03 (801 are identical) |
| iOS 27.3 simulator, 120 pixels | 567 | 0.02 (410 are identical) |
| iPad Pro (M4), iPadOS 27.3, 120 and 512 pixels | 1134 | 0.12 |
| iPad Pro (M4), layers apart, before glass through glass | 1134 | 0.07 |

The web version, in Chrome, compared with the Swift version (median / worst icon):

| Pixels | Default | Dark | Clear Light | Clear Dark | Tinted Light | Tinted Dark |
| --- | --- | --- | --- | --- | --- | --- |
| 512 | 0.06 / 0.21 | 0.03 / 0.12 | 0.01 / 0.07 | 0.02 / 0.11 | 0.01 / 0.07 | 0.01 / 0.04 |
| 120 | 0.07 / 0.21 | 0.05 / 0.15 | 0.02 / 0.13 | 0.03 / 0.20 | 0.02 / 0.12 | 0.03 / 0.10 |
| 48 | 0.10 / 0.34 | 0.09 / 0.33 | 0.03 / 0.26 | 0.04 / 0.41 | 0.03 / 0.25 | 0.05 / 0.22 |
| 24 | 0.12 / 0.47 | 0.12 / 0.44 | 0.03 / 0.37 | 0.05 / 0.56 | 0.03 / 0.34 | 0.07 / 0.28 |
| Layers apart | 0.10 / 0.27 | 0.06 / 0.27 | 0.03 / 0.21 | 0.03 / 0.27 | 0.02 / 0.21 | 0.02 / 0.09 |

- With other light, over a picture and without a background, 168 more pictures
  differ by 0.21 level at most. With the layers closed, half open, seen from the
  other side and with both 3D options off, 288 more differ by 0.15 at most.
- In WebKit, 126 flat pictures have a median of 0.06 and a worst case of 0.27, and
  130 with the layers apart have 0.04 and 0.27.

The same in the look of iOS 26, at 1×:

| Pixels | Default | Dark | Clear Light | Clear Dark | Tinted Light | Tinted Dark |
| --- | --- | --- | --- | --- | --- | --- |
| 512 | 0.06 / 0.20 | 0.04 / 0.12 | 0.01 / 0.06 | 0.03 / 0.10 | 0.02 / 0.06 | 0.01 / 0.04 |
| 120 | 0.07 / 0.19 | 0.07 / 0.16 | 0.03 / 0.14 | 0.05 / 0.23 | 0.04 / 0.14 | 0.03 / 0.10 |
| 48 | 0.12 / 0.36 | 0.13 / 0.35 | 0.06 / 0.31 | 0.11 / 0.52 | 0.07 / 0.31 | 0.05 / 0.22 |
| 24 | 0.15 / 0.54 | 0.19 / 0.49 | 0.08 / 0.40 | 0.16 / 0.68 | 0.11 / 0.41 | 0.08 / 0.29 |
| Layers apart | 0.11 / 0.48 | 0.06 / 0.63 | 0.03 / 0.49 | 0.04 / 0.81 | 0.03 / 0.46 | 0.02 / 0.40 |

- With the layers apart, the worst case is the same icon in every appearance. The two versions
  cut out its bitmap image at different pixels, so they smooth its edges a little
  differently. All other icons are within 0.4 level.
- With other light, over a picture as on the Home Screen and as in Icon Composer, and at 3×,
  288 more pictures differ by 0.12 level at most, and 48 without a background by 0.27. With
  the layers closed, half open, seen from the other side and with both 3D options off, 288
  more differ by 0.15 at most.
- With `fillsShapes`, 150 icons and test files differ by 0.14 level at most at 512 pixels, and
  by 0.18 with the layers apart.
- In WebKit, 210 flat pictures have a worst case of 0.36, and 184 with the layers apart have
  0.31. The medians are 0.03 and 0.04.

## Speed on Apple platforms

Time to draw one icon and return it as an image. *Prepared* is the time to
draw it again from a prepared icon while the light turns.

| Mac (M4), 24 icons in Default | Median | Slowest tenth | Prepared |
| --- | --- | --- | --- |
| 128 pixels | 1.2 ms | 2.4 ms or more | 0.3 ms |
| 256 pixels | 3 ms | 7 ms or more | 0.5 ms |
| 512 pixels | 11 ms | 25 ms or more | 1.9 ms |

| iPad Pro (M4), 48 icons | Median | Slowest tenth | Prepared | Prepared, slowest tenth |
| --- | --- | --- | --- | --- |
| 152 pixels | 2.8 ms | 10.9 ms or more | 0.4 ms | 0.5 ms or more |
| 256 pixels | 4.5 ms | 14.5 ms or more | 0.6 ms | 1.2 ms or more |
| 512 pixels | 14.3 ms | 33.8 ms or more | 1.9 ms | 3.2 ms or more |
| 1024 pixels | 50.6 ms | 98.9 ms or more | 5.5 ms | 15.6 ms or more |

**Memory.** A prepared icon takes about 35 MB at 512 pixels, and up to 95 MB. `IconView`
keeps prepared icons only while they move, up to 192 MB in total, and releases
them about a second after the last change.

**Scrolling.** In a grid of 1134 icons on the iPad, none of them drawn before, 0.1% of
the places were still empty at 1200 points per second, 0.7% at 2500, 35% at 5000
and 61% at 9000. All icons were there 0.7 seconds after scrolling stopped.

**Glass that moves.** An icon on IconKit’s glass (`on: .picture`) takes about 0.4 ms of
the main thread for each frame on the Mac, from 120 to 960 pixels, also while the light
turns. On the iPad, one icon of 200 points and a grid of 24 icons of 60 points both
moved at 120 frames per second. The result differs from `behind: .picture` by 0.04
level on average at most, in 64 pictures.

**Layers in 3D.** The GPU time for one frame, with layers of 1024 pixels:

| | Median | Worst |
| --- | --- | --- |
| Mac, 1400 × 1500 pixels, 40 icons with glass through glass | 3.4 ms | 6.7 ms |
| The same, with `glassThroughGlass` off | 3.0 ms | 4.5 ms |
| iPad, 2420 × 1668 pixels, 76 views, before glass through glass | 2.3 ms | 5.5 ms |

In the look of iOS 26, 38 icons take about as long as in that of iOS 27: 1.5 ms instead of
1.9 for each frame on the Mac, and 65 ms instead of 61 to prepare (medians).

When the light turns as well, the worst case is 8.6 ms on the Mac, and the iPad needs
up to 1.5 ms more. Preparing an icon takes 60 to 210 ms and 90 to 220 MB of memory
for most of the icons tested. On the iPad, opening, turning and closing ran at 120
frames per second.

## Speed on the web

In Chrome on a Mac with M4:

- A flat icon of 512 pixels takes about 40 ms, including the time to read it back,
  and 4 to 5 ms from a prepared icon.
- A view of 1024 × 1024 pixels with the layers apart takes 0.7 to 3 ms, or up to
  5 ms while the light turns. Preparing the icon takes 40 to 260 ms and 90 to
  300 MB of memory. This was measured with four icons of 3 to 21 layers.
- Glass through glass adds 0.3 to 1.5 ms to a view, measured with five icons that
  use it.
- In the look of iOS 26, four icons took as long as in that of iOS 27. Its shaders are made
  when an icon first needs them. In the web demo, this took 1.8 seconds the first time, and 0.5
  after the page was loaded again.
