# OnboardingAlertPreview

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/OnboardingAlertPreview.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/OnboardingAlertPreview.swift)

## Purpose
The Alerts step's example: a macOS notification banner built from the real song-change content (`NotificationService.makeSongChangeContent`), so it reads exactly like the banner the app posts: title "Now Playing", the track as the subtitle, and "artist · album" as the body, with the app icon, the time "now", and the album-art thumbnail the real banner attaches.

## API
```swift
OnboardingAlertPreview(title: String, subtitle: String, body: String)
OnboardingAlertPreview(content: UNNotificationContent)  // copies title / subtitle / body
```

| Param | Type | Notes |
|---|---|---|
| `title` | `String` | Banner title. Stored as `title`. |
| `subtitle` | `String` | Banner subtitle. Stored as `subtitle`. |
| `body` | `String` | Banner body. Stored as `bodyText`, because `body` is the view's content. |
| `content` | `UNNotificationContent` | Pass `OnboardingSample.alertContent`, which calls `makeSongChangeContent`. |

| Static | Value | Notes |
|---|---|---|
| `timestamp` | `"now"` | The time label macOS shows on a banner that just arrived. |
| `maxWidth` | 360 | Close to a real banner's width. The caller caps the preview frame at it and centers it. |

## Tokens used
- `DSSpace.s4` (12): padding and icon-to-text-to-art spacing
- `DSSpace.s2` (8): minimum gap between title and time
- `DSSpace.s0` (2): line spacing
- `DSFont.Size.base` (13): title bold, subtitle semibold, body `.secondary`
- `DSFont.Size.sm` (11): time, `.secondary`
- `DSRadius.x2xl` (16): banner corner
- Surface: `Color(nsColor: .controlBackgroundColor)` with a 0.5pt `Color.primary.opacity(0.10)` edge and an offset shadow (`black` 12%, radius 12, y 4). No decorative glass.
- 32pt app icon (`NSApplication.shared.applicationIconImage`), 36pt `AlbumArtView` (wolf-mark placeholder)

## Anatomy
```mermaid
graph LR
  B["HStack top · spacing s4 · padding s4 · maxWidth 360 · controlBackground in RoundedRectangle x2xl + shadow"] --> I["app icon 32"]
  B --> T["VStack leading spacing s0"]
  T --> H["HStack: title bold · Spacer s2 · now"]
  T --> S["subtitle semibold, 1 line"]
  T --> D["body secondary, 1 line"]
  B --> A["AlbumArtView 36"]
```

About 72pt tall.

## Accessibility
- Wrap it in `OnboardingPreviewFrame` with `OnboardingSample.Label.alerts`, which is built from the same content ("Example: a banner reads Now Playing, Evening Signal, Demo Artist · Demo Album.").
- The app icon and album art are hidden from VoiceOver.
- Lines are capped at one, as a real banner truncates them.
- No motion.

## Do / Don't
- ✅ Build it from `OnboardingSample.alertContent` (`init(content:)`), so a change to the real banner wording shows up here too.
- ✅ Give the wrapping `OnboardingPreviewFrame` `.frame(maxWidth: OnboardingAlertPreview.maxWidth)`, then center it with `.frame(maxWidth: .infinity)`, so the Example badge sits on the banner's own edge.
- ❌ Don't add glass or blur to look like Notification Center. The offset shadow gives it depth.
- ❌ Don't show the user's real now-playing song in it.

## Example
```swift
OnboardingPreviewFrame(
    accessibilityLabel: OnboardingSample.Label.alerts,
    accessibilityIdentifier: "onboarding.preview.alerts"
) {
    OnboardingAlertPreview(content: OnboardingSample.alertContent)
}
.frame(maxWidth: OnboardingAlertPreview.maxWidth)
.frame(maxWidth: .infinity)
```
