# working on this app

The app is called ladera, Spanish for hillside. The owner chose the name on 29 December 2026. The folder and the test bundle id still say coffee lab, the working name before that. The name, bundle id, icon, contact address and web page are set in `Brand.xcconfig`; colors are in `App/Shared/Theme.swift`; the icon is drawn by `tools/make-icon.swift`. Nothing else knows them.

## what it is

A free iPhone and iPad app for brewing coffee with a scale, from little commons. No accounts, no server, no tracking, no third-party packages. It works offline.

## where things are

- `Kit/`: a Swift package without any screens. It is tested on the Mac.
  - `Model`: coffees, bags, recipes, brews, equipment, and how they are written as JSON.
  - `Devices`: turns bytes from scales and sensors into readings. The Timemore part comes from dot remote (MIT).
  - `Brewing`: the brew engine (`BrewRun`), weight and flow, analysis, comparison.
  - `Storage`: one SQLite file with one JSON document for each item, undo for every change, the journal of the running brew.
  - `Exchange`: files in and out, checking, reading another app's export (`Beanconqueror.swift`, its graphs and photos in `BeanconquerorFolder.swift`), the guide for assistants, what a deletion affects, the copy that is made by itself (`Backup.swift`). Sharing a recipe with a link: what may go online (`Online.swift`), the small copy (`SmallCopy.swift`), reading what comes back and what keeping it brings (`SharedRecipe.swift`), the talk with the server (`LinkClient.swift`). It never uses the network itself either.
  - `Glance`: the small copy the widgets read, the links they open, what the lock screen is told during a brew and how often.
  - `Simulation`: a pretend person with a pretend scale and sensor.
  - `Assistant`: builds requests to an AI service and reads the answers. It never uses the network itself; `App/Share/Ask.swift` does that and keeps the key in the Keychain.
- `App/`: the screens. `Brew/LiveView.swift` is the brew screen. `Share/Links.swift` has the switch for links, the one place that sends, and Apple's proof; `MakeLink.swift`, `OpenLink.swift` and `SharedRecipeView.swift` are their pages. `Things/Radio.swift` is Bluetooth. `Shared/Blocks.swift` is the look of the pages where things are filled in. `Shared/Drawing.swift` is the style of the equipment drawings (line, colors, sizes), `Shared/Drawings.swift` the outlines and which thing gets which.
- `Widgets/`: the widgets and the live activity, a second target. `Both/` is compiled into the app and the widgets: colors, fonts, the live activity's data and its button. `App/Brew/LockScreen.swift` feeds it, `App/Shared/Glancing.swift` writes the copy and follows the taps.
- `Both/es.lproj/Localizable.strings`: every Spanish text, for the app, the widgets and Kit. `Kit/Sources/Model/Said.swift` looks them up. `App/en.lproj` and `App/es.lproj` hold only the questions iOS asks.
- `docs/file-format.md` and `docs/file-format.schema.json` are written by the code. Don't edit them by hand.
- `docs/future-server.md`: where a server or MCP tool would connect. Nothing of it is built.
- `docs/first-brews.md`: what to try with a real scale, sensor and phone.
- `design/`: the program that drew the first design directions.

## commands

- `tools/test.sh`: every Kit test.
- `cd Kit && UPDATE_DOCS=1 swift test --filter Documents`: writes the file format documents again.
- `python3 tools/words.py`: says which texts have no Spanish, which Spanish is no longer used and where the gaps don't match. Run it after changing any text.
- `tools/build.sh`: builds for the simulator. `tools/build.sh device release` makes the version to install on a phone.
- `tools/store.sh`: makes the signed file for TestFlight and the App Store in `build/store`, with the id and version from `Store.xcconfig`. It uploads nothing. `tools/store.sh simulator` makes the same version for a simulator.
- `tools/shoot.sh <simulator> <folder> "name|arguments" ...`: takes pictures of the app in a chosen state. The arguments are in `App/Shared/Rehearsals.swift`; they work in debug builds only and use their own storage.
- `python3 generate_project.py`: makes `Project.xcodeproj` again. New files in `App/` are picked up without it.

## rules

- All words in the app are lowercase, except names that others write differently (V60, BOOKOO) and units.
- Every text someone can see or hear goes through `tr("…")` and gets its Spanish in the same change. Names of things people wrote, and fields and choices of the file format, never do.
- Flow always shows one decimal. Stored readings keep every digit.
- Never show an old reading as if it were new, and never fill in a missing one.
- For pour-over, the scale sees water going in. It can't see coffee leaving the bed, so nothing may claim it does. For espresso, flow in the cup is not flow into the puck.
- Every number of a brew says whether it is measured, calculated or interpreted.
- While someone holds the brewer (swirl, stir, lift) nothing is judged and the readings don't count. They are still stored.
- Simulated brews are marked everywhere, also in files.
- A replay only looks at a recording. It makes no brew, takes no coffee, changes nothing in the library and talks to no device (2 January 2027).
- Weights are shown to a tenth of a gram (the owner, 29 December 2026). An amount the recipe only wants, such as the pace without a scale, is a whole number and never looks like a reading.
- A device only gets commands after the person has confirmed that its readings match.
- A finished brew keeps its own copy of the recipe and equipment. Editing or deleting those never changes it.
- An import never changes anything before the person has seen it, and never replaces something without being told to. The one exception is a starting recipe nobody has touched, see the decisions.
- The app says nothing about how fresh a coffee is. It counts days, and days in the freezer apart.

## decisions

- iOS 26 is the oldest version. It has only been run on iOS 27.2, because that is the simulator here.
- The scale's own flow number is stored but not used. Flow is the slope of the weight over one second, the same for every scale.
- All times come from one clock in the phone that never jumps, so the scale and the sensor line up.
- Swirls in the two built-in recipes last 5 seconds. The recipes don't say how long, so that is this app's assumption.
- Use comes before looks. Where they pull apart, the brew screen is judged by how well someone follows it with a kettle in one hand, and nothing is hidden to keep a page clean.
- Pages below the main screens speak the same language as those (the owner asked for this on 29 December 2026). One clear thing first, large serif numbers for what changes most, color that means something (water, coffee), and empty fields as chips instead of rows of dashes. Never at the price of a feature or an extra touch. The owner likes the direction, and every page below the main ones has it now. New ones are built from the parts in `App/Shared/Blocks.swift`: dials, `FactFields`, `FactSheet`, `ChipChoice`, `SwitchBlock`.
- SwiftUI draws on other threads too. Colors, shapes and layouts must be `nonisolated`, or the app closes while something animates.
- Bag words are read with Apple's Vision on the device. Only sure things are filled in, never over something written. A date like 03/04 that could be two days is left out.
- The kinds of brew to choose from are the person's own list, kept in settings. It starts with pour-over, espresso, SOUP shot and turbo shot, as the owner asked. "other" asks for a name right there and adds it. Taking a kind out never changes a recipe or brew. A new recipe starts with steps that fit its kind (`Kit/Sources/Model/Kinds.swift`); those numbers are ordinary starting points, not anyone's recipe.
- A new install starts with the two recipes and nothing else. The made-up coffees and the equipment in `Kit/Sources/Model/Seeds.swift` are for tests and never in a release version.
- The store version is `com.may.ladera`, the test version `com.may.coffeelab.dev`. They sit side by side, and coffees move between them with "share everything" and import. Settings, devices and the assistant's key don't move.
- A Claude key that works in several workspaces needs a workspace ID with each question. It is kept in the keychain beside the key and goes with it. The field shows up on the ask page when the provider asks for it.
- A jump that comes straight back is a touch (`Kit/Sources/Brewing/Touch.swift`). What doesn't come back is real, however fast. Older recordings are cleaned the same way when they are read; what is stored never changes.
- Before the start the brew screen shows what the scale says, not a zero of the app's own. The brew finds its own empty weight at the first water. Tare asks the scale when its readings were confirmed, and believes only the readings; otherwise the app counts from there and says so.
- The scale's timer is started without its tare. A scale that zeroes itself while water is poured looks like a lifted server.
- An extra touch or two is fine for rare things (the owner, 29 December 2026). Choosing a coffee and starting a brew stay as short as they are.
- The two starting recipes are "three clear pours" (98 °C) and "sweet and slow" (92 °C). They name no company, coffee or grower (the owner, 29 December 2026). The first is the only built-in recipe marked as approved. The second says it was adapted with AI.
- The starting recipes keep their ids for good. When a file brings someone's own version of one that nobody has touched in the app, theirs is chosen to take its place, so there aren't two. The import page says so before anything is saved. A starting recipe in a file never replaces or renames someone's own.
- Steps always go on by themselves, in espresso and pour-over (the owner, 30 December 2026). There is no switch for it. The brew screen says what comes next and when before it happens, the new step is marked, heard and felt, and two small arrows go on early or back, without anyone having to use them.
- A stage of a shot ends at whatever comes first of up to three things (`Kit/Sources/Model/Ending.swift`): a time, a weight, over or under a pressure, the first drops, over or under a flow into the cup. The older fields still say it when they can, so an older ladera follows the recipe. `until` is written only for what they can't say, and where it is there it alone counts.
- One reading never ends a stage. A pressure has to hold for 0.4 s and three readings, and "under" counts only after it was above. A stage that is over before it begins passes without a sound, but not after going back to it.
- The last stage goes on to its weight however long it takes. Past the planned time the app says so once and doesn't say stop. The time ends it only where neither the stage nor the recipe names a weight, or without a scale.
- Why a step ended is a field of the next step's event (`BrewEvent.ended`) and no new kind of event. What it waited for in vain is worked out from the readings.
- Flow counts from two seconds after the first drops and has to hold for a second, because the first drops come as a gush. "Under" needs a value that was clearly above before (0.2 more), or a slow rise would count as a fall. The rule was also run over the readings of one real shot.
- A wait goes by the recipe's clock and makes up for a slow pour. With `until` it counts from the end of the pour instead, for coffee that has to soak, and later steps move along. "When you pour again" means the person watches the bed and the scale notices the pour. Nothing says that the bed has drained.
- The note of a wait is shown while waiting. A stage that doesn't say how long it usually lasts leaves the starts after it unknown, and then no time is shown for them (`PlannedStep.knowsStart`).
- The soak of the built-in soup recipe waits up to 20 seconds for the first drops. That number is a guess of this app.
- The coffee's page shows the brew that got the highest number, pour-overs and shots apart, the latest of equals. Under 5 of 10 nothing is shown, and simulated brews never count. It says "you liked this most" and gives no reason.
- How dark a roast is "as the bag says" (`Coffee.roast`) and a measured color (`Bag.color`) are two things. "filter" or "espresso" alone on a bag isn't read as what it is meant for, because it could be anything.
- An export from Beanconqueror is read into this app's own format first and then goes through the same checks and preview. Beanconqueror is GPL: only the names of its fields are known here, and none of its code, words, lists or presets. Its settings can hold keys, so only the highest rating is read from them, and the places of brews never are.
- In such an export a zero means that nobody filled it in. It becomes unknown. What has no field here goes into the notes in plain words, and what is left out is counted and said on the import page. A shot whose only amount could be water or coffee gets no weight.
- Brews from another app say so (`Brew.recordedIn`), and their numbers say "as it was written down in" it. They are the person's real brews, so they count for "you liked this most" and "last time". Importing again only brings what is new and leaves alone what was changed here.
- Beanconqueror's graphs and photos aren't in its export, only in its folder in the Files app. Compressed, that folder holds the export as a zip inside the zip. The import page says how when only the export was chosen. The zip is read piece by piece, and a photo is opened only when it is saved.
- From a graph only the weights and the pressure are taken, never the flow in it. The time of day beside each reading is exact and the timer isn't, so the readings keep their distance by the first and the start is found from both. A graph that can't be read is left out and counted. A brew without a time gets the length of its graph.
- Bringing the folder in later adds a graph to a brew that has none, and pictures to things that have none. Everything else of them stays.
- Frozen portions of one purchase become containers of its bag. Purchases of the same coffee stay apart unless the person puts them together with the switch on the import page.
- A copy by itself is one switch under "your data", off at first. It goes into a folder the person chooses, which can be in iCloud Drive; ladera itself still uses no network. It is made when they leave the app after a change, and when they open it if that didn't work. Over 50 MB once a day is enough, because each copy is sent to the cloud whole.
- One copy for each day is kept, the last three. ladera only takes away or writes over files it wrote itself. When less than half of the things are left all at once, no older copy is touched. While something in the library can't be read, no new one is made.
- A copy that fails is said once, then stands in the settings beside "your data" until one works again.
- A copy is the same file as "share everything", and getting it back is the import that already exists. It is written piece by piece, and a large one is read that way too.
- A link to something that isn't there loses its id when a file is read. That alone doesn't make an item different from the one in the library.
- More than ten items to import are shown as one line for each kind, which opens.
- Replay plays on the brew's own graph (`Kit/Sources/Brewing/Playback.swift`, `App/Brews/Replay.swift`). Until build 11 it ran through the brew screen and kept a brew marked as simulated each time. Such a copy is recognized by its readings, all of which are the readings of an older brew (`Replays.isSame`). The app offers to remove it and never does so by itself. Copies with a taste, notes or pictures are only named on their own page. They never took coffee from a bag, and if one did, deleting gives it back.
- A brew's page has one large button at a time: writing down the taste, and after that brewing it again. Everything that makes a recipe of it is behind "keep as a recipe" (`KeepSheet`), each way with a line about what it does and the one that fits best first. Replay and the beginning and end are small, right under the graph. Sharing is at the top. The line of an earlier brew is offered on the page before brewing, only when coming from that brew.
- A graph shows each thing measured in a lane of its own with its own scale, name, color and highest value: pressure, flow, then the cup for a shot; water, then flow for a pour-over. With three lanes, chips leave one out, and that isn't remembered. While brewing the scale grows in steps from 3 bar, so a shot at 2 bar isn't a flat line. In a comparison the lines tell brews apart, so there the colors are those of the brews.
- "Made with" is grouped by beans, grind, brewer and what measured (`MadeWith.swift`). It leaves out what says nothing (no days in the freezer, burrs that are already in the grinder's name, a device's version) and says the model instead of a device's radio name. Everything is still in the files.
- An earlier brew can be followed: its line stands behind the graph, dashed and named by its day. It is only something to look at. No step, cue or judgement comes from it, and with a recipe the steps are still the recipe's. Shots line up at the first pressure, and until there is any the old line waits. The graph is on for such a brew whatever its switch says. The new brew keeps which one it followed (`Brew.followed`), and its page shows both lines.
- The filters for brews are behind one button and there are five: kind, coffee, grinder, 7 or more, favorites. They aren't remembered, so nobody wonders later where their brews went. Every word of a search may be found somewhere else: in the coffee, its origin, the recipe, equipment, water, notes or taste. There is no sorting.
- Every step has a way on (`Step.limit`). One that waits for a pressure, a weight or the first drip goes on after `longest`, or after a usual time when the recipe names none. Without the device it needs, the recipe's time leads. A stage without its device goes on after its time, or the usual one. Only where nothing can say it (a pour without a scale and without a time, a valve, a hand on the brewer, the last stage of a shot without a scale and a time) the person is asked. A pour is never cut short because its time is over: later times move along, and a wait takes up at most half of its own length.
- Starting and ending by itself are two switches, off on a new install and remembered apart for pour-over and espresso (the owner, 29 December 2026). Off means one big button. Cues that only inform stay on. Someone who brewed before the switches existed is asked once.
- The result of a brew is the weight when the flow ended, before the cup was lifted. What the scale says after that never counts, whether the cup comes back heavier, lighter or not at all. A brew saved with a wrong weight by build 6 or older is never changed silently: its page offers the right one.
- A brew has a beginning and an end that can be moved (`Marks`, `Kit/Sources/Brewing/Marks.swift`). The readings stay whole, everything calculated follows, and what was measured can be put back. The marks are fields of a brew and not a new kind of event, because older versions can't read a brew with an event they don't know.
- The shot time runs from the first pressure to the end of the flow when a sensor gave them. The whole time stands beside it. Without a sensor there is only the whole time. For a pour-over the last drawdown belongs to the brew, because the scale can't see when the coffee has left the bed.
- Deleting a brew asks whether its coffee goes back, with the grams in the button. A finished bag stays finished. When the coffee was weighed again after the brew nothing goes back, because that weight already says what is there.
- Questions that explain something are never grey words on a see-through panel. Deleting uses the sheet in `App/Shared/Deleting.swift`.
- A target ratio without a recipe counts as a recipe for the graph: it is off then. It makes no recipe, and reaching it doesn't end the brew.
- Small changes to a recipe are called variations. They hold only what differs, belong to their recipe, and never show up as a recipe of their own. A brew made with one keeps the whole recipe as it was followed.
- What an espresso machine can do decides what the app asks and shows. Hiding never deletes anything from older brews. A machine nobody described can do everything.
- The list of equipment (`Kit/Sources/Model/Presets.swift`) holds what the makers say, and nothing where they say nothing. The Flair 58 Plus 2 makes up to about 120 ml, and BOOKOO's pressure sensor doesn't fit a Breville (both from the owner). Classic recipes are added one by one, never on their own. Soup says it was popularized by the Espresso Aficionados Discord and Lance Hedrick, as the owner asked.
- One ratio rule (30 December 2026). "Water" is only what is poured over the coffee. Ice in the server and water added after the brew are kept apart from it. The ratio counts all three, and "through the coffee" counts only what was poured. Extraction is strength times the weighed drink over the dose, so strength and weight have to be of the same finished drink: ice melted, water in, stirred.
- Ice is weighed before the start and never starts a brew. What the scale can't have weighed right isn't taken: the recipe's amount is written down as not weighed. Water for afterwards counts only once someone says it went in.
- A valve, a plunger and standing a brewer on its cup are steps for the hands. They are offered only when the brewer has one or the recipe already does. Without a valve step nothing about a valve is shown. Going on after one follows the same switch as every other step.
- A brewer says how it lets the coffee out, and how much it holds while closed. A recipe that would run over is said to, beside a button that makes it fit.
- A pour can have its own temperature. The brew screen says it one pour early, because water cools slowly.
- The pour-overs under "good to start with" and "other ways to pour" are the middle of several published ones and say so. Nobody here has brewed them yet. "Soak and press" stays in the list but is not suggested until someone has tried it on a real scale.
- Credits for pour-overs follow the research, as the owner approved: "sweet or bright" names its inventor in the source and not in the title, "hot start, cool finish" names nobody. A slow and thick one and a small cup in two pours were left out.
- Equipment is drawn, not photographed: no logos, nothing traced. A model gets its own outline when its shape was clear from the maker's own pages, otherwise a plain one of its kind. The scale, the kettle, meters, tampers and other small things are plain.
- A person's own photo takes the place of the drawing: one for each grinder, brewer, machine, accessory and vessel, without place or camera data. Water and devices have none. The photo stays with the real thing: the copy in a finished brew never has one (`Brew.grinder` and `Brew.brewer` drop it). It isn't shown while brewing. It leaves the phone only in a zip with pictures, and never goes to the assistant by itself.
- Every picture someone adds can be framed: moved, zoomed and turned behind a square window (the owner, 30 December 2026). One screen does it everywhere, `App/Shared/Framing.swift`. The picture is kept whole, at most 2048 pixels long (4096 for a panorama), and the frame is only numbers beside it (`Picture.Frame`), so it can be changed any time. A place of another shape shows more or less around the frame and never an empty edge. Photos of equipment from build 4 were cut for good and can only be framed inside what is left.
- The words of a bag are read from the whole picture, not from the frame. A file with pictures holds them whole, and the share page says so. A picture added to a question isn't framed first; if someone frames it, only what is in the frame is sent.
- A picture with a see-through background keeps it. It is kept as a PNG, everything else as a JPEG. Pictures added before build 6 lost it for good and have to be added again. An older ladera opens a new backup and shows them on a solid color.
- A recipe can be made for a machine (the owner, 30 December 2026): basket, what goes under and on top of the coffee, and things to do there. It stays folded away until someone wants it (`Kit/Sources/Model/Machine.swift`, `App/Recipes/Machine.swift`). Baskets, papers and screens are accessories with a size, and only one basket is in at a time.
- What to do on a machine holds only there. On another machine it isn't shown while brewing, but it can still be read. A change of machine in the recipe keeps it with the old one (`Recipe.madeFor`) until someone says it holds on the new one.
- A machine with fixed steps is told the nearest one in its own words, and that it's the nearest. A machine that can't set its temperature is never asked to. With a kettle, the kettle's water has the recipe's temperature and the machine's steps are only its own heat. The Flair 58 Plus 2 lights are from Flair's manual: about 85, 90 and 95 °C.
- Fitting a recipe to another machine makes a variation, and the recipe stays as it is. Every line says whether it is known, calculated or a guess. A smaller basket makes the coffee deeper by the area alone; what that does to grind and flow is called a guess.
- ladera before build 6 doesn't know baskets and papers. It leaves out a recipe or accessory that has one and says why.
- The DiFluid R2 is only listened to. Writing to it is the owner's decision. No code comes from GPL projects.
- Coffee in the cup is the full server less its saved empty weight. A weight that can't be right is refused with a reason, an unlikely one is asked about.
- The brew is on the lock screen and in the Dynamic Island, with a switch in settings that is on at first. It begins and ends with the brew, is taken away when a brew is thrown away, and one that was left behind goes when the app opens again. The only button there is the one the brew is waiting for.
- iOS calls a live activity old after two minutes at the earliest, whatever `staleDate` says (seen on iOS 27.2). So nothing relies on `isStale`. Every message says until when it may be believed (`BrewNow.good`), and `Fresh` in `Widgets/LiveBrew.swift` hides the numbers at that moment without the app, with a system timer as a mask. That gives 8 seconds with the phone elsewhere and 12 with ladera in front.
- Without a device the system may put the app to sleep in the background. Then the lock screen says to touch it to go on, and shows no step it can't know.
- Three widgets: "brew" because it saves the most touches, "coffees" because what is left is the question asked away from the app, "last brew" because it asks for the taste. None says how fresh a coffee is. Names of coffees and ratings are hidden by the phone while it is locked, when the person wants that.
- The widgets read a small copy (`glance.json` in the app group), never the library, which stays where it was. The copy can be lost without losing anything.
- A touch on a widget goes where it says, also when the page before a brew is open. Only a brew that has begun stays.
- The assistant is optional and off. Its answers go through the same checks and preview as an imported file.
- Sharing a recipe with a link is built and switched off (`Links.isReleased`, 31 December 2026). While it is off, a release shows nothing about it and contacts no server. The server is a project of its own, `ladera-links`; its README is the agreement and its `src/format.js` the list of fields.
- What goes online is built from a list of allowed fields, never the full export with things taken out. Every id is new each time. No dates, bags, prices, favorites or ratings, and no notes on coffee or equipment. A new field of the model stays off the internet until someone adds it to `Online.swift` and to the server.
- The page before shows exactly that small copy, made by the same code that sends it. Pictures are only what is in the frame.
- The key of a link is a fact in the library and no field of anything, so no recipe, coffee, brew or question can carry it. It goes along only in a complete copy of everything. The key is kept before the first request, so a link whose answer got lost is found again with the next try.
- A link is never said to be deleted unless the server said so. When nobody knows, the entry stays and says so.
- What comes back is treated as a stranger's file: limits on size, the same checks and preview as an import, pictures made anew. Nothing of the person's is replaced. Coffee and equipment of theirs are suggested when the names fit, and otherwise only the name is kept.
- A brew can be shared with a link too (31 December 2026). The part of a brew that goes online is `HowItWent` (`Kit/Sources/Model/HowItWent.swift`, filled in `Brewing/Went.swift`): the figures and thinned lines the app shows, in seconds from the start, never the readings. There is no place in it for a date, a bag, a device, a vessel or the brew it followed. Notes on a brew stay unless asked for. A simulated brew can't be shared in a release.
- A shared brew never becomes a brew of the person who opens it. They can keep the recipe as it was followed, or copy the brew as a recipe: real dose, pours or stages, rounded to what someone can follow (1 g, 1 s, 0.1 g/s, half a bar, a tenth of a gram for a shot). What nothing measures, such as swirls and notes, comes from the recipe. A swirl there was no time for is left out, a valve never.
- Such a copy is an adaptation with the link as its source. When the person has the recipe unchanged it is saved as a variation of it, otherwise as a recipe of its own. One copy for each link; it can be changed before it's saved.
- The same function makes a recipe of the person's own brew ("make a recipe from this brew").
- A gap in a shared line says only "not measured", because nobody knows why.
- A grind setting on another grinder says whose it is ("21 clicks on the Test Mill"), because the number means nothing there.
- The app looks for a newer version only when someone touches the button. It becomes the next version of the kept recipe.
- In debug builds links are on and go to `http://localhost:4400` (`npm run try` in `ladera-links`), or to `-server`. `-no-links` shows the app as a release has it. The stand-in for Apple isn't in a release build, and no exception for http was needed.
- ladera speaks English and Spanish (31 December 2026). It follows the phone, or what is chosen for ladera in the Settings app; there is no switch of its own. Spanish is Latin American, with "tú", and uses the same words as the website.
- In `tr`, the key is the English text with `%@` for each gap. A second word keeps two meanings of one English word apart: `tr("brew", "verb")`. `tr(choice:)` is for the choices of the file format, which are stored in English.
- Files are the same in every language, byte for byte, and so is the library. A grinder setting that is only a number is stored with a point and shown with the phone's own mark. Tables (CSV) always have points.
- A starting recipe nobody has touched changes its language with the app. One that somebody changed stays as it is. Equipment from the list and classic recipes keep the language they were added in, because from then on they are the person's own.
- The guide for assistants keeps its rules and field names in English and asks for the answer in the person's language.
- The app's own words are shown for a server's error, never the server's. The changes of a shared brew are text, so they stay in the language of whoever shared it.
- Before the switch is turned on: Associated Domains (`applinks:littlecommons.org`) and App Attest (production) for `com.may.ladera` with their entitlements, the privacy answers and manifest, the privacy page, the running server, and a try on a real phone. Each needs the owner's yes.

## features asked for, and their state

Every item of the original request. "Done" means built and seen working in the simulator or in a test. "Untried" means built, but it needs a real device. When something here changes, change this list too, and never drop an item without asking the owner.

### bluetooth

| Feature | State |
| --- | --- |
| Timemore Dot: weight, flow, timer, battery, tare, timer commands | Weight and flow worked in the owner's shot on build 4. Tare and timer commands are untried |
| BOOKOO Ultra (and Mini): weight, flow, timer, battery, tare, automatic mode events, differences between firmware | Untried. Tested with the published bytes |
| BOOKOO Espresso Monitor: pressure, battery, start and stop | Pressure worked in the owner's shot on build 4. The rest is untried |
| A scale and a sensor at once, choosing the scale | Both at once worked in the owner's shot. Choosing is untried |
| Finding, remembering, state, reconnecting, permission | Untried |
| Checking packets, old readings marked, nothing invented when a device is gone | Done, tested |
| Raw messages for finding faults, measured packet rate | Built, on the device page. Untried |
| One clock for all devices, the device's own times kept, raw apart from calculated | Done, tested |
| Listening only, until the person confirms the readings | Built. Untried |

### coffees

| Feature | State |
| --- | --- |
| All fields: origin, variety, process, altitude, harvest, dates, amounts, price, notes, link, storage, tags, favorite | Done |
| Decaf, roast as the bag says, meant for filter or espresso, the parts of a blend, also read from a picture when clear | Done, tested |
| The brew you liked most with a coffee, to brew again, and all its brews | Done, tested |
| Pictures of coffees and brews, also in the coffees tab | Done. The camera is untried |
| Pictures with a see-through background, everywhere and in files | Done, tested |
| Framing a picture: zoom, move, turn, start over, also later and without gestures | Done, tested. Untried on a phone, and with VoiceOver by ear |
| Adding a coffee from a picture of its bag, read on the device | Done with a made-up bag. Real, crumpled bags are untried |
| Several bags of one coffee, coffee taken off after a brew, correcting it | Done |
| Freezing: whole bags, containers, single doses, days counted apart | Done |
| Collections, with numbers when wanted | Done |
| Unknown stays unknown | Done |

### equipment and water

| Feature | State |
| --- | --- |
| Grinders with burrs, size, shape, what the numbers mean, speed, slow feeder | Done |
| Grind setting, speed, slow feeding and its rate, measured or estimated | Done, on recipes and brews, because they change |
| Brewers and espresso machines apart, with material, size, filter, basket | Done |
| What a machine can do, editable, and the brew page and screen that follow it | Done, tested |
| Accessories by kind: slow feeder with speed, strength meter, roast color meter and others. Brews say which were used | Done |
| A list of common machines, brewers and grinders to pick from, all editable | Done, tested |
| A drawing for each thing, in lists, on its page and where it is chosen for a brew | Done. The owner has not judged them yet |
| An own photo instead of the drawing, and back again | Done in the simulator with the photo library. The camera is untried |
| Baskets (also step-down), paper filters and top screens, with sizes, doses, common ones to pick, drawings and own photos | Done, tested |
| A machine's own steps of heat, and whether its water comes from a kettle | Done, tested. Other machines than the Flair 58 Plus 2 have none yet |
| Empty weights of servers and cups, and the coffee in the cup from them | Done in the simulator. Untried with a real scale |
| Strength from a DiFluid R2 | Untried. Tested with the published bytes |
| Roast color, with the meter and scale it was measured on | Done |
| Water with minerals, units, basis, recipe. Incomplete is fine | Done |

### recipes

| Feature | State |
| --- | --- |
| Pour-over, espresso, low pressure, SOUP, turbo, lever, custom | Done |
| A short list of kinds that can be changed in settings, own kinds typed right where one is chosen | Done |
| A new recipe that fits its kind | Done, tested |
| All fields, five kinds of source, versions, parent, what changed and why | Done |
| Pours: total or added water, flow and range, style, height, swirl or stir and how strong, waits, how a step ends, notes | Done |
| Espresso stages: pressure and flow, ranges, curves over time or weight, lever words | Done |
| How a stage ends: up to three things, whichever is first, as one sentence in the editor, the recipe, the brew and the files | Done, tested. Untried with a real shot |
| Waits that count from the end of the pour, or end when you pour again | Done, tested. Untried with a real scale |
| Why a step went on when what it waited for didn't come, said during the brew and afterwards | Done, tested |
| Fitting a recipe to another dose | Done |
| Made for a machine: basket, paper, screen, things to do there, also at one step | Done, tested. Untried on a real machine |
| "get ready" before the brew, in the machine's own words | Done, tested |
| Another machine: what differs, a version that fits, the recipe unchanged | Done, tested. Nobody has brewed a fitted version yet |
| A new version from what a brew really used | Done |
| Variations of a recipe, for a coffee or a day, listed under it, made by hand, from a brew or by an assistant | Done, tested |
| A recipe lists the coffees made with it and what was changed. A coffee says what its recipe is based on | Done |
| Classic recipes to add, with pour-overs that work differently: soaked, on ice, pressed, for dark roasts, a big pot. They say which brewer they need | Done, tested |
| Opening and closing a valve, pressing, setting a brewer on its cup, as steps | Done, tested. Untried with a real brewer |
| Ice in the server, water added after the brew, and the ratio that counts them | Done, tested. Untried with real ice |
| A temperature for a single pour | Done, tested |
| A brewer that would run over says so, and the recipe can be made to fit | Done, tested |
| A target ratio without a recipe | Done |
| A coffee without a recipe starts with its last settings | Done |
| The two first recipes, the first approved and the second not | Done, tested word for word |

### while brewing

| Feature | State |
| --- | --- |
| Weight, flow, time, step, target, what's left, flow target, too fast or slow, what's next, technique, swirl, countdown | Done. All on the brew screen at once |
| Live graphs of weight, flow and pressure over the recipe, told apart without color | Done. Off at first with a recipe, on without one, as the owner wants. One button on the brew screen shows them, and the choice is remembered for each of the two |
| Following an earlier brew: its line behind the live graph, and behind the finished one | Done, tested. Untried with a real shot |
| A touched cup or a broken packet doesn't stretch a graph, move a step, end the brew or change a figure. It is stored and gets a small mark | Done, tested. Untried with real devices |
| The scale's weight and a tare button before the start | Done in the simulator. Telling a real scale to tare is untried |
| Sounds, taps and voice for each cue, each can be turned off | Built. Untried on a phone |
| Screen stays on | Built. Untried on a phone |
| Steps go on by themselves, with what's next said before, and going on early or back by hand | Done, tested. Untried with a real scale since the change |
| Start and end by hand or by itself, two switches, off at first | Done, tested. Untried with a real scale |
| The valve's place, ice weighed first, the next pour's temperature, water added after up to a line | Done in the simulator. Untried with a real scale |
| Skip, swirl now, end early, brew without a recipe or without a scale | Done |
| Nothing measured while swirling or stirring | Done, tested |
| Notes while brewing, with better words afterwards | Done |
| The brew on the lock screen and in the Dynamic Island, with the result and a way to "how was it?" | Done in the simulator, also when the scale goes silent, the app sleeps or is killed. Untried on a phone |
| Widgets: next brew, open coffees, last brew, on the home and lock screen | Done in the simulator, iPhone and iPad. Untried on a phone |

### brews

| Feature | State |
| --- | --- |
| Everything recorded, with copies of recipe and equipment | Done |
| Saved after a crash or interruption | Done, tested |
| Water in and coffee out never mixed up | Done |
| Strength (TDS) by hand and extraction from it, never guessed | Done |
| Every pour-over and espresso number asked for, and how each is worked out | Done, tested |
| Correcting found pours, and what was used | Done |
| Ten qualities, enjoyment apart from extraction, words, hot, warm, cool. All optional | Done |
| Comparing two to four: curves, settings, pours or stages, taste, lined up by start, first drip, second pour or end | Done |
| Finding a brew again: filters, and a search that also looks at brewer, water and origin | Done, tested |
| Archive, delete and undo for everything | Done |
| Deleting a brew and giving its coffee back, or not | Done, tested |
| Where a brew began and ended: found, shown on the graph, moved by hand or with exact numbers, and put back | Done, tested, also with a real shot |
| Shot time beside the whole time | Done, tested |
| Putting right a brew that was saved with a wrong weight | Done, tested, also with a real shot |

### files and assistants

| Feature | State |
| --- | --- |
| A documented format with versions, for every kind of item | Done |
| Import by pasting, from files and by sharing a file to the app, checked and shown first | Done. Sharing from another app is untried |
| Sharing selected text (not a file) from another app | Not built. It needs a share extension. Pasting covers it |
| Bringing coffees, equipment, water and brews over from Beanconqueror's exported zip, and graphs and photos from its whole folder, also later | Done with a made-up export and folder. Real ones are untried |
| A copy by itself in a chosen folder, also in iCloud Drive | Done in the simulator with a folder on the phone, also when that folder is gone. iCloud Drive is untried |
| Export as JSON, CSV, text to read, graph picture, or everything in a zip | Done |
| Sharing a recipe with a link, with a page that shows what goes online, updating and deleting it, a list of them | Done, tested with the server on this Mac. Switched off in release builds |
| Sharing a brew with a link: how it went, tasted, its coffee and recipe, each with a switch | Done, tested the same way. Switched off in release builds |
| Copying a shared brew as a recipe or a variation, changed first when wanted, or keeping only its recipe | Done, tested. Nobody has brewed such a copy yet |
| A recipe from one of your own brews, as it really went | Done, tested |
| Opening a link or pasting one, a preview first, matched to your own things, a newer version when asked for | Done, tested the same way. Switched off in release builds |
| Share a brew with an assistant, with earlier brews when wanted, thinning said out loud | Done |
| The names of the equipment go along with a question, and a recipe named in it is found | Built |
| Optional assistant with your own key: recipes, revisions, questions, coffees from pictures | Built, off. Untried with a real service |
| Direct access for assistants (server or MCP) | Described in `docs/future-server.md`, not built, as asked |

### the rest

| Feature | State |
| --- | --- |
| Light, dark, large text, iPad, both ways up | Done |
| Spanish: screens, widgets, lock screen, voice, questions from iOS, exported text, starting recipes | Done, tested. A Spanish speaker has not read it through yet, the voice is unheard, and real Spanish bags are untried |
| Simulated brews, marked everywhere | Done |
| Replaying a brew on its own graph, with pause, dragging and speed, and without leaving anything behind | Done, tested |
| Finding what the old replay left in the library and offering to remove it | Done, tested |
| Flow with one decimal | Done |
| Working offline | Built without any network use outside the assistant and links, which are switched off. Not tried in airplane mode |
| Battery use, and staying quick with two real devices | Untried |

## how many touches the common things take

Counted by hand on an iPhone 17. The first three are done every day and shouldn't get longer. The others may, by a touch or two, when that makes a page clearer.

| Task | Touches |
| --- | --- |
| Brew the last thing again, from opening the app | 2, and one each on “start” and “end” when those switches are off |
| The same with the grind one finer | 3 |
| From a coffee's page to a filled brew page with a frozen dose | 1 |
| Save a new version with the change a brew used | 2 |
| Freeze a bag in doses, from its coffee | 2 |
| Coffee from an assistant's answer | 4 |
| Coffee from a photo, from the new coffee page | 5, one of them “done” after framing |
| Compare a brew with the one before | 1 |
| Copy a brew for an assistant | 2 |

## state, 30 December 2026

Everything in the README is written. The icon is the hillside that was drawn with the name; the owner has not confirmed it yet. The final bundle id is com.may.ladera. The App Store texts are still open.

The first brew with a real scale and sensor was a shot by the owner on build 4 (30 December). It showed the wrong weight after lifting the cup and the button between steps, both fixed in build 7.

The brew screen, the page for a brew's beginning and end, the delete question and the page after a brew were looked at for build 7 on an iPhone 17, an iPhone 18 Pro Max and an iPad Air, in light and dark, sideways and with very large text.

For build 8 the live activity was watched on an iPhone 17 (lock screen, island compact and open, very large text, the button, the result) and an iPad Pro 13-inch. The island's smallest form, which shows beside another app's activity, was only built. The home screen widgets were seen in light, dark, clear, tinted and with very large text. Libraries from builds 3, 6 and 7 were opened with it: nothing was missing. Build 8 was never uploaded. Its parts came out with build 9, which was installed over the store version of build 7 in a simulator: every item, graph and picture was the same, byte for byte. The library doesn't move into the app group.

Tested on the Mac: the engine, analysis, storage, undo, broken and AI-written files, pictures in files, decoding of recorded and made-up device bytes, crash recovery, reading the words of a bag.

Done by hand in the simulator: adding a coffee from an assistant's text and from a photo, freezing it in doses, brewing one by the clock, saving a new version with another grind.

The new pages of 30 December (equipment, variations, classic recipes, coffee in the cup, switches, target ratio, ice, valve, water added after) were looked at on an iPhone in light and dark, sideways and with very large text, and on an iPad. Not on the iPhone Duo.

Drawings and photos were looked at in light and dark, sideways, with very large text and on an iPad. A photo was chosen, moved, enlarged, saved and still there after a restart. Framing was tried with a tall, a wide, a very large, a tiny and a sideways picture and two panoramas, in the same ways, with one and with several pictures at once. A library filled by build 3 was opened with this version: every coffee, brew, graph and picture was still there.

Recipes made for a machine were tried on 30 December: the Flair recipe made by hand in an empty app, the page before a brew on the Flair and on a Bambino Plus, fitting and saving, and the brew screen both ways up. The new pages were looked at in light and dark, with very large text and on an iPad.

Looked at in the simulator on iOS 27.2: whole simulated brews from start to saved result (pour-over at three times the speed, espresso at normal speed), saving an interrupted brew, deleting with undo, light and dark, very large text, iPhone 18 Pro both ways up, iPhone 18 Pro Max, iPhone Duo closed and open, iPad Pro 13-inch both ways up. VoiceOver labels were read on the live screen, today, brews and one brew.

For Spanish every main page and its subpages were looked at on an iPhone 17 and an iPad Pro 13-inch, most also in dark and with very large text, the brew screen sideways too, and the lock screen, the island and the widgets on the iPhone. The same library was then opened in English.

Not tested:

- Any scale or sensor other than the owner's, a strength meter, tare and timers told by the app, and reconnecting.
- On a phone: how quickly the lock screen follows with a real scale, whether the system keeps the app awake through a whole brew with Bluetooth, the always-on display, StandBy, and the first question for permission.
- Any real iPhone or iPad: sound, vibration, camera, the screen staying on, brewing while the app is in the background, battery use.
- iOS 26.
- VoiceOver by ear, and reduced motion by eye.
- The assistant with a real service. Its errors about workspaces were tried with made-up answers in the words of Anthropic's documentation.
- Links with the real server, Apple's App Attest (it only works on a real device) and links that open the app from a browser or a message.
