# Resumely 1.6.3 (42) simulator QA

Run on December 2, 2026, Israel time. The Debug app reported version 1.6.3 and build 42. Both simulators ran iOS 26.5.

The iPhone 17 build succeeded. XCTest and Swift Testing reported 759 passed, zero failed, and 11 skipped. Xcode reported success and ran out of space while writing the result bundle.

| Check | Result | Evidence |
| --- | --- | --- |
| Fresh install as guest. Home fits and both actions are visible. | Pass | Reinstalled on iPhone 17 and iPhone SE (3rd generation). Choose a file and Try a sample CV are visible in English and Hebrew at default and maximum Dynamic Type. See the eight Home captures in [screenshots](screenshots/). |
| Tab labels read Résumé and Tools in English and קורות חיים and כלים in Hebrew. | Pass | Labels are visible in the same eight Home captures. |
| Guest can browse layouts, preview one, and choose it to return Home. | Pass | Selected Card Modern on iPhone SE in English. The app returned to Home with instructions. [Gallery](screenshots/iphone-se3-en-default-design-gallery.png) · [Preview](screenshots/iphone-se3-en-default-design-preview.png) · [Home notice](screenshots/iphone-se3-en-default-design-handoff.png) |
| First Optimize preselects the guest’s layout. | Pass | Ran a live Match Score using a fictional résumé and accepted the first optimization on iPhone SE in English. Design opened with Modern selected and a rendered preview. The existing first-design-load unit test verifies the Card Modern slug is preferred over the default assignment. [Match result](screenshots/iphone-se3-en-default-match-result.png) · [Accepted result](screenshots/iphone-se3-en-default-optimization-accepted.png) · [First Design preview](screenshots/iphone-se3-en-default-design-first-optimize.png) |
| Exhausted-download copy appears. Continue is disabled until an offer is selected. | Pass | The Debug paywall fixture showed the copy on both devices in both languages. On iPhone 17 in English, selecting the first offer enabled Continue. The automated export tests cover the 402 response. [Before selection](screenshots/iphone17-en-default-paywall.png) · [After selection](screenshots/iphone17-en-default-paywall-offer-selected.png) |
| Paywall fits on iPhone SE. | Pass at default size. Scroll required at maximum size. | The offers and footer fit on the SE in [English](screenshots/iphone-se3-en-default-paywall.png) and [Hebrew](screenshots/iphone-se3-he-default-paywall.png) at default size. At maximum size the copy and options extend below the first screen. Scrolling reached the offers and footer in [English](screenshots/iphone-se3-en-ax5-paywall-scroll.png). The [Hebrew maximum-size capture](screenshots/iphone-se3-he-ax5-paywall.png) shows the initial view. The subscription text wraps across several short lines at maximum size. |
| App Store screenshot 5 says “Six expert tools.” | Pass | Counted six cards in Tools with a simulator optimization fixture. [Top](screenshots/iphone17-he-default-tools-top.png) · [Bottom](screenshots/iphone17-he-default-tools-bottom.png) |

The layout selection path was exercised end to end in English at default text size on iPhone SE. The Home and paywall screenshots cover both devices, both languages, and both text sizes. StoreKit purchases, signed-in PDF export, device auth refresh, and account deletion are pending on a phone.
