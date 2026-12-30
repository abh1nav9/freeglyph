# FreeGlyph

A free Mac app that puts your MacBook's notch to work. Move the pointer to the camera and it opens.

![FreeGlyph: your whole day fits in the notch](website/img/share.jpg)

**[Download the latest version](https://github.com/abh1nav9/freeglyph/releases/latest/download/FreeGlyph.dmg)** or see the [website](https://abh1nav9.github.io/freeglyph/).

Needs macOS 14 or later, on Apple silicon or Intel. Macs without a notch get one at the top centre of the screen.

## Install

1. Open the disk image and drag FreeGlyph to Applications. If an older version is running, quit it first: right-click the notch and choose Quit FreeGlyph.
2. Open it. macOS says it can't check the app, because it isn't signed with a paid Apple certificate.
3. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway**.

## What it does

- **Music:** controls and lyrics for whatever is playing. When several apps play, pick one from the list.
- **Calls:** the app, the time and a mute button that works in every call app, shown while you're on one.
- **Assistant:** say its name, ask a question and hear the answer, from a face with expressions you can customise. It uses the models built into macOS 26 on Macs with Apple Intelligence, and can look things up.
- **Clipboard:** the last 50 things you copied, with search, pins and snippets.
- **Shelf:** drop files, links and text there and drag them out somewhere else. Screenshots and downloads can arrive by themselves.
- **Agents:** alerts when Claude Code or Codex finishes or needs approval, and tokens used per day.
- **Servers:** what is listening on this Mac, with buttons to open or stop it.
- **Text from the screen:** select an area and its text is copied.
- **Also:** calendar and reminders, timer, stopwatch, focus sessions, weather, system use, a mirror, and volume, brightness, battery and headphone alerts.

| Shortcut | Does |
| --- | --- |
| ⌃⌥G | Opens or closes the notch |
| ⌃⌥V | Searches the clipboard |
| ⌃⌥T | Copies text from the screen |
| ⌃⌥M | Mutes the microphone in a call |
| ⌃⌥A | Talks to the assistant, or stops it |

![The open notch, showing music beside the weather](website/img/music.webp)

Screenshots, downloads and agent alerts are off until you turn them on in Settings > Alerts. The assistant is off until you turn it on in Settings > Assistant.

## Permissions and privacy

macOS asks for each permission when a feature first needs it. Everything else works without them.

| Permission | Used for |
| --- | --- |
| Accessibility | Pasting for you, and hiding the macOS volume and brightness overlay |
| Screen Recording | Copying text from the screen |
| Desktop and Downloads folders | Putting screenshots and downloads on the shelf |
| Microphone | Hearing your question, only if you turn on the assistant |
| Calendars, Reminders, Camera | The calendar and the mirror |
| Automation | Pausing Spotify or Apple Music while another app plays |

Calls need no permission: macOS says which app is using the microphone, and FreeGlyph never listens to them. The assistant turns its microphone off during a call and while the screen is locked.

The assistant turns speech into text and thinks of the answer on your Mac, and saves neither. With lookups on, it sends search words from your question to Wikipedia, Google News or open-meteo.com. To answer to its name it keeps the microphone on, so macOS shows its orange dot. Its answers can be wrong.

There is no account and no tracking. The app goes online for lyrics (song details to lrclib.net), weather (the city you search for to open-meteo.com), the assistant's lookups and a daily check for a new version on GitHub. Clipboard history is kept in memory and gone when you quit. Pinned items and snippets are saved unencrypted on your Mac.

Agent alerts add hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`. A copy of the file is kept beside it, and turning alerts off removes only those hooks. In Codex, type `/hooks` to approve them.

## Build it

You need the Xcode Command Line Tools with the macOS 26 SDK or later.

```sh
./build.sh
```

This runs the self-tests and writes `dist/FreeGlyph.dmg`. The website is plain files in `website/`; open it with `python3 -m http.server -d website`.

## Release a new version

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Info.plist`.
2. Add a `## <version>` section to `CHANGELOG.md`.
3. Push to `main`.

GitHub Actions builds the app and publishes the release. The website's download button and notes, and the update check inside the app, all follow the latest release, so nothing else needs changing.

## Credits

Reading what's playing uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause), with changes marked "added by FreeGlyph". The website uses Onest and Hedvig Letters Serif, both under the SIL Open Font License. The pictures and the icon were made for this project.

FreeGlyph is an independent project and isn't affiliated with Apple.
