# AsKept brand guidelines

AsKept is the living record of a physical property. Treat the interface like an architectural archive. Give its owner a clear way to see what the property contains, what has happened, and where the supporting records are kept.

**AsKept** is the name, with a capital A and K. The tagline is **The living record of your home.** The supporting statement is **Your property. Its history. Your records.**

## The Floor Plan

The approved mark is a filled architectural outline. The drawing is 100 units wide and 84 units tall, with an 11-unit wall weight on its orthogonal edges. The upper-left chamfer runs from `(0, 21)` to `(28, 0)`. The inner offset at the chamfer keeps it optically even with the vertical and horizontal walls. A stepped interior wall sits above the lower-right opening.

![Floor Plan mark](logo/askept-mark-light.svg)

Use the [Graphite mark](logo/askept-mark-light.svg) on Limestone or light surfaces. Use the [Limestone mark](logo/askept-mark-dark.svg) on Graphite or dark surfaces. [Black](logo/askept-mark-black.svg) and [white](logo/askept-mark-white.svg) are available for single-ink reproduction.

![AsKept lockup](logo/askept-lockup-light.svg)

The horizontal lockup has a 26-unit gap between the mark and outlined wordmark. The wordmark sits on a baseline 68.5 units below the top of the grid. Keep at least 22 units of clear space around the visible artwork, scaled proportionally. Use the lockup at 96 px or wider on screen or 26 mm or wider in print. Use the standalone mark at 16 px or wider on screen or 5 mm or wider in print. At smaller sizes, use the product name as text where a label is needed.

Use the supplied horizontal, [dark](logo/askept-lockup-dark.svg), [black](logo/askept-lockup-black.svg), or [white](logo/askept-lockup-white.svg) artwork when presenting the official signature. Keep the drawing upright and preserve the open lower-right passage. Avoid stretching, rotating, outlining, cropping or adding effects. On photography, choose an area with quiet detail and sufficient contrast. In native UI, the adjacent AsKept label uses the system typeface with semibold weight. Keep the mark out of the VoiceOver reading order when the name appears beside it.

## Architectural Neutral

| Color | sRGB | Use |
| --- | --- | --- |
| Graphite | `#222624` | Light-mode ink and primary app icon field |
| Limestone | `#F5F3EE` | Light canvas and mark on dark fields |
| Stone | `#D6D0C4` | Secondary detailing and subtle divisions |
| Sage | `#858F82` | Restrained positive and informational accents |
| Bronze | `#A88C68` | Small editorial details |

Use the SwiftUI [semantic colors](../App/AsKept/Design/BrandAppearance.swift) for interface roles. Light Mode pairs Limestone with warm raised surfaces and Graphite text. Dark Mode uses Graphite-inspired surfaces, warm off-white text, and lighter status colors. Preserve system contrast settings, native selection, alerts, keyboard focus, and control behavior. Use words and meaningful symbols for status. Use the brighter brand swatches in artwork and check semantic colors against their intended surfaces before using them for text.

## Typography and layout

Use the platform system font through SwiftUI. Property and record names use a semibold large title. Section titles use the native headline scale. Record titles use medium body text, with subheadline or caption for dates, categories, and provenance. Use monospaced styling for serial numbers and tabular numerals for counts. Preserve Dynamic Type, wrapping, and a readable order when a layout narrows.

Use native lists for records and native forms for editing. Let whitespace and section headings do most of the grouping. Use existing record photography where it helps identify evidence. Present dates at the precision recorded. Maintain keyboard shortcuts, standard touch targets, VoiceOver labels, and system motion behavior. On iPad and Mac, use the native split view for the sidebar and keep access to property selection.

## Application and record icons

The [primary icon master](icons/askept-app-icon-primary.svg) uses a Graphite field with a Limestone mark. The mark spans 576 units on the 1024-unit icon canvas. The [inverse master](icons/askept-app-icon-inverse.svg) is for brand materials. Use the shared Icon Composer project for platform delivery. Its opaque field and transparent mark layer let the system apply the platform mask and appearance treatments. At actual icon sizes, check the chamfer and opening on both light and dark backgrounds. [Apple app icon guidance](https://developer.apple.com/design/human-interface-guidelines/app-icons)

Use the [folded-corner document](icons/askept-document.svg) for `.askept` files. It uses Limestone paper, a Stone fold, and Graphite ink. The Mac bundle carries an `.icns` representation. On iPhone and iPad, the system can assemble the badge and fill on its native folded-corner silhouette. Review the document in Finder or Files where the system displays its registered icon. [Apple document icon registration](https://developer.apple.com/documentation/bundleresources/information-property-list/utexportedtypedeclarations/uttypeicons)

## Licensing

The name, mark, icons, official artwork, and their app resource copies are reserved under the [branding license](LICENSE) and [trademark policy](../TRADEMARKS.md). The application code and file specification have their own licenses. Portable lockups contain outlined artwork and require no font files. The native app uses Apple’s installed system font.
