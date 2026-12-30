# ladera

A free iPhone and iPad app for brewing coffee with a scale. It guides a pour-over or an espresso while you make it, keeps what really happened, and helps you make the next cup a little different. By [little commons](https://littlecommons.org). Ladera is Spanish for hillside, where coffee grows.

No accounts, no ads, no tracking, no third-party code. It works offline and everything stays on your phone.

## What it does

- **Brewing.** The whole screen is the water. It climbs to the line where you stop, and the stream is as wide as you pour, between two posts that show what's right. Large numbers, sounds and taps, so you can follow it from an arm away without touching anything. The brew starts with your first water and ends when you lift the brewer.
- **Espresso.** Your pressure is a block that meets the recipe's line as it arrives from the right. The cup fills below.
- **Swirling and stirring.** Nothing is measured or judged while you hold the brewer. The graph has a gap there, and the readings are still kept.
- **Coffees and bags,** filled in from a photo of the bag if you like, with pictures, single doses, and time in the freezer counted apart.
- **Recipes** with versions, **tasting**, and **comparison** of up to four brews on one graph.
- **Files.** One, some or all of your things as files that you, this app and AI assistants can read. Imports are checked and shown before anything is saved. The format is in [docs/file-format.md](docs/file-format.md).
- **Without a scale** it runs by the clock. Simulated brews let you try everything, and are marked as simulated everywhere.

## Devices

| Device | State |
| --- | --- |
| Timemore Dot | The decoding comes from [dot remote](https://github.com/littlecommons/dot-remote), where it was checked against a real scale. Not yet tried in this app. |
| BOOKOO Themis Mini and Ultra | Written from BOOKOO's [published protocol](https://github.com/BooKooCode/OpenSource). Not yet tried with a real scale. |
| BOOKOO Espresso Monitor | The same. |

A new device is only listened to. The app sends it commands after you have confirmed that its numbers match its own display.

This is an independent app, not affiliated with or endorsed by TIMEMORE or BOOKOO.

## Build it

You need Xcode 27 and a phone or iPad with iOS 26 or later.

1. Open `Project.xcodeproj`.
2. In **Signing & Capabilities** choose your team, and set your own bundle id in `Brand.xcconfig`.
3. Choose your phone and run. Bluetooth doesn't work in the simulator, simulated brews do.

Tests without a phone: `tools/test.sh`. More about the code is in [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE).
