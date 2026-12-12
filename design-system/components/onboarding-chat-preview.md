# OnboardingChatPreview

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/OnboardingChatPreview.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/OnboardingChatPreview.swift)

## Purpose
The Twitch step's example: a viewer types `!song` and the account the streamer connects replies with the exact text the app sends. The reply is drawn as a threaded reply ("Replying to @night_owl: !song" above it) because the bot answers with `replyTo:` and Twitch renders it that way. The default reply comes from `StringFormatting.songReply` (through `OnboardingSample.songReply`), the same function `getCurrentSongInfo()` uses, so the example can never drift from what chat receives.

## API
```swift
OnboardingChatPreview(
    viewerName: String = OnboardingSample.viewerName,   // "night_owl"
    command: String = "!song",
    channelName: String = OnboardingSample.channelName, // "yourchannel"
    reply: String = OnboardingSample.songReply          // "🐺 ▶️ Playing: Evening Signal by Demo Artist"
)
```

| Param | Type | Notes |
|---|---|---|
| `viewerName` | `String` | The viewer who sends the command. |
| `command` | `String` | What the viewer types. |
| `channelName` | `String` | The account that replies. A placeholder that matches the Twitch channel field, never the user's real channel. |
| `reply` | `String` | The reply text exactly as chat receives it. The song.link suffix is left off because that option is off by default. |

## Tokens used
- `DSSpace.s4` (12): padding
- `DSSpace.s2` (8): command-to-reply gap
- `DSSpace.s0` (2): "Replying to" line to the reply
- `DSSpace.s1` (4): reply arrow to "Replying to" text
- `DSFont.Size.base` (13): messages, name bold
- `DSFont.Size.sm` (11): "Replying to" line, `.secondary`; `DSFont.Size.xs` (10) its `arrowshape.turn.up.left` glyph
- `DSRadius.lg2` (12): surface corner
- Surface: `Color(nsColor: .textBackgroundColor)` (white in Light, near-black in Dark, like Twitch chat's own themes) with a 1pt `Color.primary.opacity(0.10)` edge

## Anatomy
```mermaid
graph TD
  V["VStack leading · spacing s2 · padding s4 · textBackgroundColor in RoundedRectangle lg2"] --> M1["night_owl: !song"]
  V --> T["VStack spacing s0"]
  T --> R["arrow + Replying to @night_owl: !song · sm secondary"]
  T --> M2["yourchannel: 🐺 ▶️ Playing: Evening Signal by Demo Artist"]
```

About 79pt tall at the 440 content width.

## Accessibility
- Wrap it in `OnboardingPreviewFrame` with `OnboardingSample.Label.twitch`. That label leaves the emoji out ("Playing: Evening Signal by Demo Artist"), which VoiceOver would otherwise read by name.
- Usernames stay `.primary`. Twitch purple falls under 4.5:1 on the dark surface.
- Messages allow two lines and wrap at larger text sizes instead of truncating.
- No motion.

## Do / Don't
- ✅ Keep the reply on `StringFormatting.songReply`. If the `!song` wording changes, the example changes with it.
- ✅ When the `!song` switch is off, the Twitch step dims the exchange, overlays "Turn on !song below to reply", and swaps the label for `OnboardingSample.Label.twitchCommandOff`, so the example never shows a reply chat will not get. It keeps its height, so the switch below never moves.
- ✅ Hide it while the user is signing in, signed in, or seeing an error, so that UI gets the room.
- ❌ Don't put the user's real channel name or a real viewer in it.
- ❌ Don't color the names Twitch purple. It fails contrast in Dark.
- ❌ Don't add the song.link suffix unless the default for that option changes to on.

## Example
```swift
OnboardingPreviewFrame(
    accessibilityLabel: OnboardingSample.Label.twitch,
    accessibilityIdentifier: "onboarding.preview.twitch"
) {
    OnboardingChatPreview()
}
```
