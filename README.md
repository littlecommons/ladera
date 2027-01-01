# ladera

A free iPhone and iPad app for brewing coffee with a scale. It guides a pour-over or an espresso while you make it, keeps what really happened, and helps you make the next cup a little different. By [little commons](https://littlecommons.org). Ladera is Spanish for hillside, where coffee grows.

No accounts, no ads, no tracking, no third-party code. It works offline and everything stays on your phone.

It speaks English and Spanish, and follows the language of your phone.

## What it does

- **Brewing.** The whole screen is the water. It climbs to the line where you stop, and the stream is as wide as you pour, between two posts that show what's right. Large numbers, sounds and taps, so you can follow it from an arm away. The steps go on by themselves, at their weight, their time, a pressure or the first drops, whichever comes first, and you can always go on early or back. You start and end with one big button, or let the app do that too.
- **Espresso.** Your pressure is a block that meets the recipe's line as it arrives from the right. The cup fills below.
- **Without a recipe** the app watches and draws the graph. Give it a target ratio and it shows the weight to stop at. A coffee starts with the settings it was made with last.
- **On the lock screen** and in the Dynamic Island while you brew: time, weight, the step and what comes next. When nothing new arrives, the numbers go away instead of getting old.
- **Widgets** for your next brew, your open coffees and your last brew.
- **Swirling and stirring.** Nothing is measured or judged while you hold the brewer. The graph has a gap there, and the readings are still kept.
- **Your equipment,** drawn in the app's own style, or with your own photos.
- **Coffees and bags,** filled in from a photo of the bag if you like, with pictures, single doses, and time in the freezer counted apart.
- **Equipment.** Espresso machines and brewers apart. What a machine can do decides what the app asks. Grinders, slow feeders, strength and roast color meters, and a list of common ones to pick from.
- **Coffee in the cup.** Save what your server or cup weighs empty, and weigh it full after a pour-over. With the strength (TDS) you get the extraction.
- **Variations.** Small changes to a recipe for one coffee or one day of a calendar, kept under the recipe and not as another one. Classic recipes to add: espresso, pour-over, soaked, pressed and on ice. Steps can open a valve, press a plunger or change the water's temperature.
- **Made for a machine.** A recipe can name its basket, paper and top screen, and what to do on that machine. You see it as a short list before the brew. On another machine the app says what differs and offers a version that fits.
- **Recipes** with versions, **tasting**, and **comparison** of up to four brews on one graph.
- **Files.** One, some or all of your things as files that you, this app and AI assistants can read. Imports are checked and shown before anything is saved, also the zip you can export from Beanconqueror, or its whole folder with graphs and photos. If you want, a fresh copy goes into a folder of yours by itself. The format is in [docs/file-format.md](docs/file-format.md).
- **Without a scale** it runs by the clock. Simulated brews let you try everything, and are marked as simulated everywhere.

## Devices

| Device | State |
| --- | --- |
| Timemore Dot | The decoding comes from [dot remote](https://github.com/littlecommons/dot-remote), where it was checked against a real scale. Weight and flow worked in a real shot with this app. |
| BOOKOO Themis Mini and Ultra | Written from BOOKOO's [published protocol](https://github.com/BooKooCode/OpenSource). Not yet tried with a real scale. |
| BOOKOO Espresso Monitor | Written from the same protocol. Pressure worked in a real shot. |
| DiFluid R2 (strength meter) | Written from DiFluid's published protocol. The app only listens. Not yet tried with a real one. |

A new device is only listened to. The app sends it commands after you have confirmed that its numbers match its own display.

This is an independent app, not affiliated with or endorsed by TIMEMORE, BOOKOO, DiFluid or any maker of the equipment in its list.

## Build it

You need Xcode 27 and a phone or iPad with iOS 26 or later.

1. Open `Project.xcodeproj`.
2. In **Signing & Capabilities** choose your team, and set your own bundle id in `Brand.xcconfig`.
3. Choose your phone and run. Bluetooth doesn't work in the simulator, simulated brews do.

Tests without a phone: `tools/test.sh`. More about the code is in [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE).
