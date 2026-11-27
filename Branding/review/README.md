# AsKept design verification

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

## Design decisions

- The app follows the board’s placement and hierarchy using native navigation, lists, controls, and Quick Look. The Mac and iPad sidebars retain the existing destinations, systems, spaces, and property picker. The iPhone retains the five existing tabs.
- The sample overview uses property metadata and recent history as its visual anchor. Its existing photos describe individual spaces and components. The layout uses no property cover photo or stock photography.
- Now shows the sample’s actual maintenance dates and recorded state. The example on the board illustrates a different property. The held-record warning appears before the property heading and derived guidance stays suppressed for held records.
- Editorial titles use system typography. The portable lockup uses fixed outlines. Sage and Bronze are reserved for accent and detail. Small body and metadata text use contrast-adjusted colors.
- Document metadata shows filenames and linked subjects alongside real thumbnails. Timeline thumbnails come from files already linked to the event. Both routes open the existing local records.

## Engineering and accessibility

| Check | Result |
| --- | --- |
| Swift package build and tests | Passed, 102 tests |
| macOS app build and app tests | Build passed, 27 unit and integration tests passed |
| macOS UI tests | Executed. Some cases failed to receive clicks or keyboard input while other macOS windows covered the test app. A separate fresh-container run could not reliably open the test window. The desktop screenshots were captured separately and do not count as passing UI tests. |
| iOS Simulator build and app tests | Build passed, 27 unit and integration tests passed |
| iPhone UI tests | All eight iPhone cases passed across the suite and the focused rerun of the held-record case after moving its warning above the heading |
| iPad Simulator UI | Multi-column and compact property checks passed |
| Core purity, no-network, copy language | Passed |
| Archive validation | Sample validated, 11 validator tests passed, Swift/Python parity passed with 6 accepted and 27 rejected cases |

The iPhone test opened the property form at the largest accessibility text size. The UI tests also exercise the held and unavailable records, navigation, search, Quick Look, and the create and maintenance workflows. The minimum foreground contrast of the custom text, accent and status roles against the intended application backgrounds was 4.87:1 in Light Mode and 6.61:1 in Dark Mode. The Floor Plan artwork is hidden from accessibility when paired with the text name.

Physical-device testing, a manual VoiceOver pass, and Finder and Files icon presentation across user appearance choices remain unverified.
