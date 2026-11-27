# AsKept visual review

The captures use **Brīvības nams**, the existing fictional sample property. The approved Floor Plan identity, palette, artwork and icon geometry carry through to the refined interface.

The reviewed baseline is `2fdd47040787f488a5fd9ab3841f1e429516bc36`. The refinement app source is `7d36f74e32f73fd44dd6c90797ebb4ec2ae1ab8e`. The gallery commit follows the app commits.

## Before and after

| Screen | iPhone before | iPhone after | Mac before | Mac after |
| --- | --- | --- | --- | --- |
| First launch | [Before](iphone/first-launch.png) | [After](refinement/iphone/first-launch.png) | [Before](macos/first-launch.png) | [After](refinement/macos/first-launch.png) |
| Property dossier | [Before](iphone/property.png) | [After](refinement/iphone/property.png) | [Before](macos/property.png) | [Ordinary](refinement/macos/property.png) · [Wide](refinement/macos/property-wide.png) · [Dark](refinement/macos/property-dark.png) |
| Now | [Light](iphone/now-light.png) · [Dark](iphone/now-dark.png) | [Light](refinement/iphone/now-light.png) · [Dark](refinement/iphone/now-dark.png) | [Light](macos/now-light.png) · [Dark](macos/now-dark.png) | [Ordinary](refinement/macos/now-light.png) · [Wide](refinement/macos/now-wide.png) · [Dark](refinement/macos/now-dark.png) |
| Component | [Before](iphone/component.png) | [After](refinement/iphone/component.png) | [Before](macos/component.png) | [After](refinement/macos/component.png) |
| Timeline | [Before](iphone/timeline.png) | [After](refinement/iphone/timeline.png) | [Before](macos/timeline.png) | [After](refinement/macos/timeline.png) |
| Documents | [Before](iphone/documents.png) | [After](refinement/iphone/documents.png) | [Before](macos/documents.png) | [After](refinement/macos/documents.png) |
| Search | [Before](iphone/search.png) | [After](refinement/iphone/search.png) | [Before](macos/search.png) | [After](refinement/macos/search.png) |

| iPad layout | Before | Dossier after | Now after |
| --- | --- | --- | --- |
| Regular portrait | [Before](ipad/property-multicolumn.png) | [After](refinement/ipad/property-portrait.png) | [After](refinement/ipad/now-portrait.png) |
| Regular landscape | | [After](refinement/ipad/property-landscape.png) | [After](refinement/ipad/now-landscape.png) |
| Resized compact window | [Before](ipad/property-compact.png) | [After](refinement/ipad/property-compact.png) | |

## Design decisions

- The dossier puts identity and authoritative maintenance context first. The native links below it group the property structure, recent history and property-level documents. Actual width and accessibility text size determine the column count. The sample dossier uses its address, built year and record history as the visual anchor.
- Now uses a smaller property heading, explicit dates and status wording, and restrained warning symbols. Log work remains beside items that need attention. Upcoming work opens its existing rule detail, where Log work and Skip are available when allowed. Skip still presents its preview and confirmation.
- Timeline and Documents put records above filter and intake controls. The toolbars keep those actions available, active filters appear in the list, and Clear filters restores the default view. Documents retains Files, Photos, camera, Paste and drop. Timeline evidence comes from the event’s existing links.
- Desktop pages keep short labels and values within a readable column. Components use aligned metadata, and Search uses a concise component model, manufacturer, or serial when it matches the query. The Mac search field uses AppKit’s native field editor. The mobile tab and desktop sidebar destinations remain available.
- The earlier white Mac picker was a capture artifact. The [active baseline Dark Mode window](refinement/macos/baseline-active-now-dark.png) shows the native picker in Dark Mode. The refined sidebar gives long property names more room and keeps the picker mounted throughout selection.

## Baseline capture provenance

The captures use **Brīvības nams**, the existing fictional sample property. The screenshots show the running iPhone and iPad Simulator apps and the macOS app. The desktop captures use AppKit window snapshots from a temporary review build that loaded the same sample and opened each existing SwiftUI destination. The review harness stays outside the app source on this branch.

## App screenshots

| Screen | iPhone 18 Pro, iOS 27 | Mac, macOS 27.0.1 |
| --- | --- | --- |
| First launch | [iPhone](iphone/first-launch.png) | [Mac](macos/first-launch.png) |
| Now | [iPhone Light](iphone/now-light.png) · [iPhone Dark](iphone/now-dark.png) | [Mac Light](macos/now-light.png) · [Mac Dark](macos/now-dark.png) |
| Property overview | [iPhone](iphone/property.png) | [Mac](macos/property.png) |
| Component detail | [iPhone](iphone/component.png) | [Mac](macos/component.png) |
| Timeline | [iPhone](iphone/timeline.png) | [Mac](macos/timeline.png) |
| Documents | [iPhone](iphone/documents.png) | [Mac](macos/documents.png) |
| Search | [iPhone](iphone/search.png) | [Mac](macos/search.png) |

The 13-inch iPad Pro simulator shows the [multi-column property view](ipad/property-multicolumn.png) and the [compact layout after resizing the app window](ipad/property-compact.png).

## Identity

[Floor Plan mark](identity/floor-plan.png) · [AsKept lockup](identity/lockup.png) · [Graphite icon](identity/primary.png) · [Limestone icon](identity/inverse.png) · [Compiled iPhone icon](identity/iphone-app-icon-120px.png) · [Compiled macOS icon](identity/macos-app-icon.png) · [16 px](identity/macos-app-icon-16px.png) · [32 px](identity/macos-app-icon-32px.png) · [Compiled `.askept` icon](identity/record-icon.png)

Xcode compiled the shared Icon Composer asset for both SDKs. The screenshots of the artwork above include exports from the compiled resources. The built plists retain the existing document type identifier and extension and register the document icon. The OS supplies the icon mask and appearance effects. The compact iPad capture also shows the app icon in the simulator Dock.

## Refinement capture provenance

| Captures | Device or window | Appearance | Source | Method |
| --- | --- | --- | --- | --- |
| iPhone gallery | iPhone 18 Pro, iOS 27, 1206 × 2622 px | Light, plus Now Dark | `7d36f74` | XCTest screenshot of the running Simulator app |
| iPad portrait and resized window | 13-inch iPad Pro (M5), iPadOS 27, 2064 × 2752 px | Light | `6beadcd` app presentation | XCTest screenshot of the running Simulator app. The compact capture includes the resized app and Simulator desktop. |
| iPad landscape | Same iPad, 2752 × 2064 px | Light | `6beadcd` app presentation | XCTest screenshot of the running Simulator app. The exported images were rotated upright. |
| Mac ordinary Light gallery | macOS 27.0.1, 1040 × 740 pt | Light | `7d36f74` | XCTest window screenshots after native navigation |
| Mac Now and Property Dark | macOS 27.0.1, 1040 × 740 pt | Dark | `7d36f74` visible presentation, before the final accessibility identifier adjustment | XCTest window screenshots of the sample property |
| Mac wide dossier and Now | macOS 27.0.1, 1440 × 912 pt | Light | `7d36f74` | AppKit window snapshots from a temporary review build. The harness loaded the sample, selected the existing view and sized the native window. The window was inactive. |
| Baseline active picker evidence | macOS 27.0.1, 1040 × 740 pt | Dark | `2fdd470` | XCTest window screenshot of the reviewed baseline |

The temporary capture build used a separate local app container. The Mac wide snapshots illustrate layout and hierarchy. The XCTest captures provide the evidence for window activation, native vibrancy, focus, and picker behavior.

## Branding branch validation

These results record the original visual refinement review. See the V1 status for the integrated candidate’s validation. [V1 status](../../docs/V1_STATUS.md)

| Check | Result |
| --- | --- |
| Swift package build | Passed |
| Swift package tests | 102 passed in the isolated serial rerun. The earlier concurrent runs encountered SQLite disk I/O errors, and one archive fixture run reused a populated export directory. The successful run used fresh temporary and export directories. |
| Mac and iOS Simulator app builds | Passed |
| Mac and iPhone app tests | 27 unit and integration tests passed on each platform |
| iPhone UI | All eight iPhone cases passed. The final capture, Dark Mode and held-record checks also passed after correcting the dossier accessibility identifiers. |
| iPad UI | Portrait and landscape navigation passed. Resizing the native window exposed the compact tab layout and the dossier remained reachable. |
| Core purity, no-network and copy language | Passed |
| Archive validator | Sample and 11 validator tests passed. Swift/Python parity accepted 6 cases and rejected 27. |
| Frozen artifacts and packages | The package and format trees and approved artwork are unchanged from the baseline. The runtime mark, file badge and Icon Composer layer match the master path. |

The iPhone first-run test reached the native form at the largest accessibility text size. Now’s warning state uses wording and a symbol alongside color. Sampled warning text against the rendered row surfaces measured 6.64:1 in Light Mode and 7.57:1 in Dark Mode. Sampled primary text measured 14.57:1 and 12.29:1. A physical-device VoiceOver pass and an exhaustive Light and Dark sheet and popover review remain open.

## macOS UI regression results

The reviewed baseline passed 3 of 7 cases. Both search cases failed after text entry, the create workflow did not reach the sidebar, and the unavailable-record test reported an overlapping window and no hit point for the picker. The baseline also exposed the native library window as a dialog on some launches.

The refinement checks the actual library-window identifier, foreground state, hit points, and entered text. This made the search failure concrete: the previous field’s value was empty after typing. With the native search field, the test entered the query, opened the component and opened and closed Quick Look. Separate Mac windows also retained independent destinations after the native New Window command.

| Case | Passing run |
| --- | --- |
| Brand review through Search | Isolated three-case run |
| Create property, component, event, rule and maintenance log | Isolated three-case run |
| Held-record dossier, history and write restrictions | Isolated three-case run |
| Dark Mode sample window and dossier | Full refinement run |
| First-launch choices | Full refinement run |
| Two library windows with independent destinations | Full refinement run |
| Search, component navigation and document preview | Full refinement run |
| Unavailable record recovery and mounted native property picker | Full refinement run |

All eight cases passed across the two runs. The full refinement run had three interruptions. Two setup clicks stopped before reaching the expected views, and `testmanagerd` crashed during the held-record case. Those three cases passed in the isolated rerun. Keep desktop test sessions separate when rerunning the entire suite. The engineering and design worktrees remained separate. Their verification sessions shared the Mac host.
