# File format, version 2

Everything the app keeps can leave it and come back: coffees, recipes, variations of recipes, brews, grinders, brewers and espresso machines, accessories, vessels, waters, collections and devices, one at a time, several, or all of it. This page is made from the same description the app checks files with (`Kit/Sources/Exchange/Schema.swift`). The JSON Schema is in [`file-format.schema.json`](file-format.schema.json).

## The two kinds of file

- **`.json`**: everything but the pictures. Easy to paste into an assistant. If items had pictures, `picturesLeftOut` says how many.
- **`.zip`**: the same JSON as `export.json`, and each picture as `pictures/<id>.jpg`, or `.png` when its background is see-through. An item's `pictures` list names its files. Pictures are at most 2048 pixels on the long side (4096 for a panorama), and carry no place or camera data. They are whole: `frame` says which square of one is shown, and nothing outside it is cut away.

When importing, a picture may also be inside the JSON, as base64 in `data`.

## The outside

```json
{ "format": "little-commons-coffee", "version": 2, "exported": "2026-12-29T18:30:00Z", "conventions": { }, "recipes": [ ] }
```

`format` and `version` are required in a file others will read. `conventions` explains the units and how numbers were made, and is ignored when importing.

## How the app reads a file

- Text around the JSON, code fences, curly quotes, comments and commas too many are tolerated, and the app says so.
- `"15 g"` is read as 15 when the unit is the right one. `"200 °F"` is refused, never converted in silence.
- `roaster_notes` is read as `roasterNotes`. Fields it doesn't know are left out and listed.
- A missing or misspelled value is never guessed. An item with a problem isn't imported, and the others still can be.
- `id` may be any text. Links between items by `id` or by exact `name` are joined up.
- A preview always comes first. An item that is already there and differs is kept twice unless you choose to replace yours or skip it. The whole import can be undone.
- A file from a newer version of the format is refused with a message.
- `validated` is turned off for recipes written by an assistant.

## Brews and measurements

- `recording.weight` holds grams exactly as the scale sent them. `offsets` turn them into water or beverage: from time `at` on, subtract `value`.
- `excluded` are stretches when someone held the dripper. The readings are there, and no calculation uses them.
- `analysis` is only for reading. Each figure says whether it is measured, calculated or interpreted, and how.
- An export made for an assistant has one point a second in `analysis.curve` instead of `recording`, and says so in `conventions.readings`. Importing it doesn't touch a recording you already have.
- `simulated: true` means no coffee was made.

## Changes between versions

Version 1 was the first. The app still reads its files, and a later version always will.

Version 2 added variations, accessories, vessels with their empty weight, what an espresso machine can do, roast color, the target ratio of a brew without a recipe, and how the coffee in the cup and its strength were measured. A grinder's `slowFeeder` and a brewer's `accessories` from version 1 become accessories when they are read. An app that only knows version 1 refuses these files with a message and changes nothing.

## Variations

- A variation belongs to a recipe, its `base`, and holds only what differs. The recipe's other values hold for it too, also when the recipe is corrected later.
- `water` or `yield` alone change every pour in proportion. `steps` then changes single steps on top of that.
- A step whose `duration` changes moves the steps after it, unless they say their own `start`.
- When `base` names no recipe, or several, the app asks which one it is before anything can be saved.
- A brew made with one holds the whole recipe as it was followed, so later changes never reach it.

## Rules

1. Answer with one JSON code block holding one object. No comments inside it, no “...”, nothing left for me to fill in.
2. It starts with "format": "little-commons-coffee" and "version": 2. Then come lists: coffees, recipes, variations, grinders, brewers, accessories, vessels, waters, collections. Use only the ones you need.
3. Numbers are plain numbers without units: 15, not "15 g". Units are always grams, seconds, °C, bar, g/s, cm, rpm, mg/L.
4. A step's "target" is the TOTAL on the scale when the step is done, not what that step adds. In a 240 g pour-over with three pours it could be 50, 150, 240.
5. In pour-over, weight is water poured. In espresso, weight is beverage in the cup.
6. Swirls and stirs are steps of their own, kind "handsOn", with a "duration" of 5 to 10 seconds, placed after a pour. Nobody can pour during them. The app goes from step to step by itself, so every step needs something that ends it: a "target", a "duration", or "advance". A stage that waits for a pressure, a weight or the first drip can say in "longest" after how many seconds it goes on all the same. When a stage needs more than that, such as “until it falls under 4 bar, or at 30 g”, give it "until": one to three endings, the main one first, and the first that comes true ends the stage. Always add a "time" when the main one is a pressure or the first drops. Flow is flow into the cup; flow into the puck and volume don't exist here. A wait between pours goes by the recipe's clock. When its length has to count from the end of the pour, as when coffee soaks, give it "until": [{"when": "time", "value": 40}]. When the person should watch the bed and pour when they see it, [{"when": "pour"}, {"when": "time", "value": 32}], with what to look for in the "note". The scale can't see whether the bed has drained, so never promise that.
7. “water” is what is poured over the coffee, and the pours add up to it. Ice in the server goes in “ice”, and water put into the finished coffee in “addedWater”. The ratio counts all three. Opening or closing a valve is a "handsOn" step with "action": "openValve" or "closeValve". A pour with cooler or hotter water than the rest says so in its own "temperature".
8. Leave out what you don't know. Never invent tasting notes, dates, minerals, grind settings or results.
9. Set "source": {"kind": "ai", "credit": "your name"}. Leave out "validated": only the person can say a recipe works.
10. "id" can be any short text you make up, such as "recipe-1". To point to something I already have, copy its id and name exactly.
11. A grind setting only means something for one grinder with one burr set. Always name both.
12. When I want one of my recipes with small changes, for a coffee or a day of a calendar, write a variation and not another recipe. “base” names my recipe. Everything you leave out stays as the recipe has it. If you aren't sure which recipe I mean, ask.
13. What only makes sense on one machine, such as "turn it up to three lights", goes in “machineNotes”, or in the “machineNote” of the step it belongs to. The app hides both on any other machine. “instructions” and “note” are for what holds everywhere. Always write the real temperature in “temperature” too. The basket, a paper under or on top of the coffee and a screen on top go in “setup.accessories”, with their size in mm. Most recipes need none of this.

## Example

```json
{
  "format": "little-commons-coffee",
  "version": 2,
  "recipes": [
    {
      "id": "recipe-1",
      "name": "three pours for a washed Ethiopian",
      "method": "pourOver",
      "dose": 15,
      "water": 240,
      "temperature": 94,
      "time": { "low": 150, "high": 190 },
      "setup": {
        "brewer": { "name": "Hario V60" },
        "grinder": { "name": "DF83V, SSP MP" },
        "burrs": "SSP MP",
        "grind": "58"
      },
      "source": { "kind": "ai", "credit": "the assistant's name" },
      "intent": "clear and floral, with a light body",
      "steps": [
        { "kind": "pour", "name": "bloom", "start": 0, "duration": 10, "target": 50, "flow": { "target": 5 }, "height": { "low": 3, "high": 4 }, "style": "small circles" },
        { "kind": "handsOn", "action": "swirl", "strength": "gentle", "start": 10, "duration": 5 },
        { "kind": "wait", "start": 15, "duration": 25 },
        { "kind": "pour", "name": "second pour", "start": 40, "duration": 20, "target": 150, "flow": { "target": 5, "range": { "low": 4, "high": 6 } } },
        { "kind": "wait", "start": 60, "duration": 10 },
        { "kind": "pour", "name": "last pour", "start": 70, "duration": 18, "target": 240, "flow": { "target": 5 } },
        { "kind": "drawdown", "start": 88 }
      ]
    }
  ]
}
```

An espresso recipe uses "stage" steps:

```json
{
  "name": "slow ramp", "method": "espresso", "dose": 18, "yield": 45, "temperature": 93,
  "setup": {
    "brewer": { "name": "Flair 58 Plus 2" },
    "accessories": [
      { "name": "step-down basket", "use": "basket", "diameter": 58, "innerDiameter": 49 },
      { "name": "49 mm paper filter", "use": "paperFilter", "diameter": 49, "place": "under" },
      { "name": "honeycomb screen", "use": "puckScreen", "diameter": 58, "place": "top" }
    ]
  },
  "machineNotes": ["turn it up to three lights"],
  "steps": [
    { "kind": "stage", "name": "fill", "duration": 8, "pressure": { "along": "time", "points": [{ "at": 0, "value": 2 }] }, "until": [{ "when": "firstDrip" }, { "when": "time", "value": 15 }] },
    { "kind": "stage", "name": "press", "duration": 6, "pressure": { "along": "time", "points": [{ "at": 0, "value": 2 }, { "at": 6, "value": 8 }], "tolerance": 0.5 } },
    { "kind": "stage", "name": "ease off", "target": 45, "advance": "weight", "pressure": { "along": "yield", "points": [{ "at": 10, "value": 8 }, { "at": 45, "value": 4 }] } }
  ]
}
```

A variation keeps only what differs from a recipe I already have:

```json
{
  "format": "little-commons-coffee",
  "version": 2,
  "variations": [
    {
      "base": { "name": "calendar pour" },
      "number": 4,
      "coffee": { "name": "Example Lot 4" },
      "temperature": 96,
      "setup": { "grind": "56" },
      "steps": [ { "step": "3", "duration": 35 } ],
      "source": { "kind": "ai", "credit": "the assistant's name" },
      "notes": "hotter and a longer bloom, because it is a light roast"
    }
  ]
}
```

## Fields

A star means it is required.

### coffees

- `id`: id
- `name`*: text
- `roaster`: text
- `country`: text
- `region`: text
- `farm`: text. farm or washing station
- `producer`: text
- `variety`: text
- `process`: text
- `altitude`: group { low*: number in m, 0 to 9000, high*: number in m, 0 to 9000 }
- `harvest`: text
- `decaf`: true or false. only when the bag says so
- `roast`: one of `light`, `mediumLight`, `medium`, `mediumDark`, `dark`. how dark, as the bag says. a measured color goes in the bag's color
- `meant`: one of `filter`, `espresso`, `both`. what the roaster meant it for
- `parts`: list of groups. for a blend only: the coffees in it. leave country, variety and process above empty then
  - `id`: id
  - `country`: text
  - `region`: text
  - `variety`: text
  - `process`: text
  - `share`: number in %, 0 to 100. percent of the blend
- `roasterNotes`: list of text. tasting notes on the bag, one each
- `notes`: text. the person's own notes
- `link`: text
- `tags`: list of text
- `favorite`: true or false
- `pictures`: list of groups
  - `id`: id
  - `file`: text. name of the picture inside the zip, such as pictures/abc.jpg
  - `data`: text. or the jpeg or png itself, as base64
  - `caption`: text
  - `frame`: group. the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame
    - `x`*: number, -20 to 100
    - `y`*: number, -20 to 100
    - `side`*: number, 0.01 to 50
    - `turns`: whole number. quarter turns to the right, before anything is measured
- `bags`: list of groups. one for each purchase
  - `id`: id
  - `roasted`: day, 2026-12-29
  - `opened`: day, 2026-12-29
  - `purchased`: day, 2026-12-29
  - `grams`: number in g, 0 to 100000. when new
  - `price`: number, 0 to 1000000
  - `currency`: text. three letters, such as USD
  - `storage`: text
  - `color`: group. how dark the roast is, as a color meter showed it
    - `value`*: number, -1000 to 1000
    - `scale`: text. what the number means, such as Agtron Gourmet
    - `isGround`: true or false. true when measured on ground coffee, not on whole beans
    - `meter`: group { id: id, name*: text }
  - `notes`: text
  - `frozen`: list of groups. times the bag itself was in the freezer { from*: day, 2026-12-29, to: day, 2026-12-29 }
  - `containers`: list of groups. coffee taken out of the bag, such as single frozen doses
    - `id`: id
    - `name`: text
    - `style`*: one of `dose`, `tube`, `jar`, `bag`
    - `grams`*: number in g, 0 to 100000. put in it
    - `filled`: day, 2026-12-29
    - `frozen`: list of groups. includes time frozen in the bag before { from*: day, 2026-12-29, to: day, 2026-12-29 }
  - `uses`: list of groups
    - `id`: id
    - `day`*: day, 2026-12-29
    - `grams`*: number in g, -100000 to 100000. taken out. negative means put back
    - `reason`*: one of `brew`, `correction`, `gift`, `waste`, `removed`
    - `container`: id
    - `brew`: id
  - `finished`: day, 2026-12-29

### recipes

- `id`: id
- `name`*: text
- `method`*: one of `pourOver`, `espresso`, `lowPressure`, `soup`, `turbo`, `lever`, `custom`
- `methodName`: text. the person's own name for the kind of brew. its method is custom when water is weighed, espresso when the cup is
- `coffee`: group. only if made for one coffee { id: id, name*: text }
- `dose`*: number in g, 0 to 500. dry coffee
- `water`: number in g, 0 to 5000. water poured over the coffee, without ice and without what is added afterwards. required for pourOver
- `ice`: number in g, 0 to 5000. ice in the server before the brew, when it is made on ice
- `addedWater`: number in g, 0 to 5000. water put into the finished coffee, never through the bed
- `yield`: number in g, 0 to 2000. beverage in the cup. required for espresso methods
- `temperature`: number in °C, 0 to 100
- `setup`: group. equipment and settings, written out in full
  - `brewer`: group { id: id, name*: text }
  - `filter`: text. filter paper
  - `grinder`: group { id: id, name*: text }
  - `burrs`: text. the burr set. a grind setting only means something for one grinder with one burr set
  - `grind`: text. the setting on the dial, as text
  - `speed`: number in rpm, 0 to 5000
  - `slowFeeding`: group. leave out for normal feeding
    - `feeder`: text
    - `setting`: text
    - `rate`: number in g/s, 0 to 100. beans per second
    - `rateIsMeasured`: true or false. true if measured, false if estimated
  - `water`: group. the water profile { id: id, name*: text }
  - `preinfusion`: number in s, 0 to 600. low pressure before the shot, on a machine that can set it. only without steps that say it
  - `pressure`: number in bar, 0 to 20. what the machine is set to. only without steps that say it
  - `accessories`: list of groups. what else is used, also the basket, paper under or on top of the coffee, and screens. a slow feeder goes in slowFeeding instead
    - `id`: id
    - `name`*: text
    - `use`: one of `slowFeeder`, `basket`, `paperFilter`, `puckScreen`, `distributor`, `tamper`, `kettle`, `tdsMeter`, `colorMeter`, `other`
    - `setting`: text
    - `diameter`: number in mm, 0 to 200. of a basket, paper or screen
    - `innerDiameter`: number in mm, 0 to 200. of the narrower lower part of a step-down basket
    - `doses`: group. the coffee a basket is made for { low*: number in g, 0 to 100, high*: number in g, 0 to 100 }
    - `place`: one of `under`, `top`. for a paper or a screen. usual: under for a paper, top for a screen
  - `heatLevel`: text. the step of heat in the machine's own words, when it has fixed steps, such as three lights. the water's temperature goes in temperature
- `time`: group. expected total time { low*: number in s, 0 to 86400, high*: number in s, 0 to 86400 }
- `steps`*: list of groups. every step in order
  - `id`: id
  - `kind`*: one of `pour`, `wait`, `handsOn`, `drawdown`, `stage`. pour, wait, handsOn (swirl or stir: the scale is ignored), drawdown, or stage (part of an espresso shot)
  - `name`: text. short, lowercase
  - `start`: number in s, 0 to 86400. seconds from the start of the brew. without it, the step begins when the one before ends
  - `duration`: number in s, 0 to 86400. required for handsOn
  - `target`: number in g, 0 to 5000. TOTAL on the scale when the step is done, not what this step adds. water for pour-over, beverage for espresso
  - `flow`: group
    - `target`*: number in g/s, 0 to 50
    - `range`: group. accepted range. without it, 20% either way { low*: number in g/s, 0 to 50, high*: number in g/s, 0 to 50 }
  - `temperature`: number in °C, 0 to 100. for a pour, only when it wants other water than the rest of the recipe
  - `style`: text. how to move the kettle, and how much of the bed to cover
  - `height`: group. spout above the slurry { low*: number in cm, 0 to 100, high*: number in cm, 0 to 100 }
  - `action`: one of `swirl`, `stir`, `tap`, `openValve`, `closeValve`, `press`, `other`. for handsOn. openValve and closeValve only for a brewer that can hold water back, press only for one with a plunger
  - `strength`: one of `gentle`, `moderate`, `strong`. for handsOn
  - `pressure`: group. for stage: target pressure
    - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
    - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in bar, 0 to 20 }
    - `tolerance`: number in bar, 0 to 10. how far off still counts as right
  - `flowCurve`: group. for stage: target beverage flow, never flow into the puck
    - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
    - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in g/s, 0 to 20 }
    - `tolerance`: number in g/s, 0 to 10. how far off still counts as right
  - `lever`: text. for stage: what to do with the lever
  - `advance`: one of `time`, `weight`, `pressure`, `firstDrip`, `manual`. what ends the step. the app goes on by itself, manual only where nothing else can say it is done. usual: weight for pour, time for wait and handsOn, manual for drawdown
  - `advancePressure`: number in bar, 0 to 20. with advance: pressure
  - `longest`: number in s, 0 to 86400. for a stage that waits for a pressure, a weight or the first drip: seconds after which it goes on all the same. without it duration is used, and without that 15 s for a pressure, 30 s for the first drip, 45 s for a weight
  - `until`: list of groups. for stage and wait: one to three things that end it, the main one first. the first that comes true ends it. only needed when target, advance, advancePressure and longest can't say it. where it is there, it alone counts
    - `when`*: one of `time`, `weight`, `pressureOver`, `pressureUnder`, `firstDrip`, `flowOver`, `flowUnder`, `pour`. time: seconds in this stage. weight: total grams in the cup. pressureOver, pressureUnder: bar, under only counts after it was above. firstDrip: the first coffee in the cup. flowOver, flowUnder: g/s into the cup, from two seconds after the first drops. a wait between pours can only end by time, counted from the end of the pour, or by pour: somebody pours again
    - `value`: number, 0 to 86400. always, except with firstDrip and pour
  - `note`: text
  - `machineNote`: text. only what holds for the machine the recipe is made for. hidden on any other
- `source`: group
  - `kind`*: one of `roaster`, `community`, `personal`, `ai`, `adaptation`. ai when you made it, adaptation when it changes someone else's recipe
  - `credit`: text
  - `link`: text
- `version`: whole number. goes up by one with each revision
- `parent`: group. the recipe this one changes { id: id, name*: text }
- `changes`: text. what changed and why
- `intent`: text. what it should taste like
- `instructions`: text. general guidance, including drawdown, that holds on every machine
- `machineNotes`: list of text. what to do before the brew on the brewer or machine in setup, and on no other, one thing each: turn it up to three lights
- `madeFor`: group. leave it out. only when machineNotes are for another machine than the one in setup { id: id, name*: text }
- `validated`: true or false. only the person can say so. always false in what an assistant writes
- `validationNote`: text
- `tags`: list of text
- `favorite`: true or false
- `sharedFrom`: group. written by the app: the link it was kept from { id*: text, revision*: whole number }

### variations

- `id`: id
- `name`: text. short. leave out when the day or the coffee says enough
- `base`*: group. the recipe it changes, by its exact name. add the id when you were given it { id: id, name*: text }
- `coffee`: group. the coffee it is for { id: id, name*: text }
- `collection`: group. the calendar it belongs to { id: id, name*: text }
- `number`: whole number. the day in that calendar
- `dose`: number in g, 0 to 500
- `water`: number in g, 0 to 5000. water poured. the pours change along in proportion
- `ice`: number in g, 0 to 5000. 0 for none
- `addedWater`: number in g, 0 to 5000. 0 for none
- `yield`: number in g, 0 to 2000. beverage in the cup
- `temperature`: number in °C, 0 to 100
- `time`: group { low*: number in s, 0 to 86400, high*: number in s, 0 to 86400 }
- `setup`: group. only what is different, such as the grind
  - `brewer`: group { id: id, name*: text }
  - `filter`: text. filter paper
  - `grinder`: group { id: id, name*: text }
  - `burrs`: text. the burr set. a grind setting only means something for one grinder with one burr set
  - `grind`: text. the setting on the dial, as text
  - `speed`: number in rpm, 0 to 5000
  - `slowFeeding`: group. leave out for normal feeding
    - `feeder`: text
    - `setting`: text
    - `rate`: number in g/s, 0 to 100. beans per second
    - `rateIsMeasured`: true or false. true if measured, false if estimated
  - `water`: group. the water profile { id: id, name*: text }
  - `preinfusion`: number in s, 0 to 600. low pressure before the shot, on a machine that can set it. only without steps that say it
  - `pressure`: number in bar, 0 to 20. what the machine is set to. only without steps that say it
  - `accessories`: list of groups. what else is used, also the basket, paper under or on top of the coffee, and screens. a slow feeder goes in slowFeeding instead
    - `id`: id
    - `name`*: text
    - `use`: one of `slowFeeder`, `basket`, `paperFilter`, `puckScreen`, `distributor`, `tamper`, `kettle`, `tdsMeter`, `colorMeter`, `other`
    - `setting`: text
    - `diameter`: number in mm, 0 to 200. of a basket, paper or screen
    - `innerDiameter`: number in mm, 0 to 200. of the narrower lower part of a step-down basket
    - `doses`: group. the coffee a basket is made for { low*: number in g, 0 to 100, high*: number in g, 0 to 100 }
    - `place`: one of `under`, `top`. for a paper or a screen. usual: under for a paper, top for a screen
  - `heatLevel`: text. the step of heat in the machine's own words, when it has fixed steps, such as three lights. the water's temperature goes in temperature
- `steps`: list of groups. only the steps that differ, and only what differs in them. a longer wait moves the steps after it by itself
  - `step`*: text. which step of the recipe: its id, its number counted from 1, or its name
  - `skip`: true or false. true to leave it out
  - `name`: text. short, lowercase
  - `start`: number in s, 0 to 86400. seconds from the start of the brew. without it, the step begins when the one before ends
  - `duration`: number in s, 0 to 86400. required for handsOn
  - `target`: number in g, 0 to 5000. TOTAL on the scale when the step is done, not what this step adds. water for pour-over, beverage for espresso
  - `flow`: group
    - `target`*: number in g/s, 0 to 50
    - `range`: group. accepted range. without it, 20% either way { low*: number in g/s, 0 to 50, high*: number in g/s, 0 to 50 }
  - `temperature`: number in °C, 0 to 100. for a pour, only when it wants other water than the rest of the recipe
  - `style`: text. how to move the kettle, and how much of the bed to cover
  - `height`: group. spout above the slurry { low*: number in cm, 0 to 100, high*: number in cm, 0 to 100 }
  - `action`: one of `swirl`, `stir`, `tap`, `openValve`, `closeValve`, `press`, `other`. for handsOn. openValve and closeValve only for a brewer that can hold water back, press only for one with a plunger
  - `strength`: one of `gentle`, `moderate`, `strong`. for handsOn
  - `pressure`: group. for stage: target pressure
    - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
    - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in bar, 0 to 20 }
    - `tolerance`: number in bar, 0 to 10. how far off still counts as right
  - `flowCurve`: group. for stage: target beverage flow, never flow into the puck
    - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
    - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in g/s, 0 to 20 }
    - `tolerance`: number in g/s, 0 to 10. how far off still counts as right
  - `lever`: text. for stage: what to do with the lever
  - `advance`: one of `time`, `weight`, `pressure`, `firstDrip`, `manual`. what ends the step. the app goes on by itself, manual only where nothing else can say it is done. usual: weight for pour, time for wait and handsOn, manual for drawdown
  - `advancePressure`: number in bar, 0 to 20. with advance: pressure
  - `longest`: number in s, 0 to 86400. for a stage that waits for a pressure, a weight or the first drip: seconds after which it goes on all the same. without it duration is used, and without that 15 s for a pressure, 30 s for the first drip, 45 s for a weight
  - `until`: list of groups. for stage and wait: one to three things that end it, the main one first. the first that comes true ends it. only needed when target, advance, advancePressure and longest can't say it. where it is there, it alone counts
    - `when`*: one of `time`, `weight`, `pressureOver`, `pressureUnder`, `firstDrip`, `flowOver`, `flowUnder`, `pour`. time: seconds in this stage. weight: total grams in the cup. pressureOver, pressureUnder: bar, under only counts after it was above. firstDrip: the first coffee in the cup. flowOver, flowUnder: g/s into the cup, from two seconds after the first drops. a wait between pours can only end by time, counted from the end of the pour, or by pour: somebody pours again
    - `value`: number, 0 to 86400. always, except with firstDrip and pour
  - `note`: text
  - `machineNote`: text. only what holds for the machine the recipe is made for. hidden on any other
- `ownSteps`: list of groups. only when steps are added or moved: all of them, in full. they replace the recipe's
  - `id`: id
  - `kind`*: one of `pour`, `wait`, `handsOn`, `drawdown`, `stage`. pour, wait, handsOn (swirl or stir: the scale is ignored), drawdown, or stage (part of an espresso shot)
  - `name`: text. short, lowercase
  - `start`: number in s, 0 to 86400. seconds from the start of the brew. without it, the step begins when the one before ends
  - `duration`: number in s, 0 to 86400. required for handsOn
  - `target`: number in g, 0 to 5000. TOTAL on the scale when the step is done, not what this step adds. water for pour-over, beverage for espresso
  - `flow`: group
    - `target`*: number in g/s, 0 to 50
    - `range`: group. accepted range. without it, 20% either way { low*: number in g/s, 0 to 50, high*: number in g/s, 0 to 50 }
  - `temperature`: number in °C, 0 to 100. for a pour, only when it wants other water than the rest of the recipe
  - `style`: text. how to move the kettle, and how much of the bed to cover
  - `height`: group. spout above the slurry { low*: number in cm, 0 to 100, high*: number in cm, 0 to 100 }
  - `action`: one of `swirl`, `stir`, `tap`, `openValve`, `closeValve`, `press`, `other`. for handsOn. openValve and closeValve only for a brewer that can hold water back, press only for one with a plunger
  - `strength`: one of `gentle`, `moderate`, `strong`. for handsOn
  - `pressure`: group. for stage: target pressure
    - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
    - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in bar, 0 to 20 }
    - `tolerance`: number in bar, 0 to 10. how far off still counts as right
  - `flowCurve`: group. for stage: target beverage flow, never flow into the puck
    - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
    - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in g/s, 0 to 20 }
    - `tolerance`: number in g/s, 0 to 10. how far off still counts as right
  - `lever`: text. for stage: what to do with the lever
  - `advance`: one of `time`, `weight`, `pressure`, `firstDrip`, `manual`. what ends the step. the app goes on by itself, manual only where nothing else can say it is done. usual: weight for pour, time for wait and handsOn, manual for drawdown
  - `advancePressure`: number in bar, 0 to 20. with advance: pressure
  - `longest`: number in s, 0 to 86400. for a stage that waits for a pressure, a weight or the first drip: seconds after which it goes on all the same. without it duration is used, and without that 15 s for a pressure, 30 s for the first drip, 45 s for a weight
  - `until`: list of groups. for stage and wait: one to three things that end it, the main one first. the first that comes true ends it. only needed when target, advance, advancePressure and longest can't say it. where it is there, it alone counts
    - `when`*: one of `time`, `weight`, `pressureOver`, `pressureUnder`, `firstDrip`, `flowOver`, `flowUnder`, `pour`. time: seconds in this stage. weight: total grams in the cup. pressureOver, pressureUnder: bar, under only counts after it was above. firstDrip: the first coffee in the cup. flowOver, flowUnder: g/s into the cup, from two seconds after the first drops. a wait between pours can only end by time, counted from the end of the pour, or by pour: somebody pours again
    - `value`: number, 0 to 86400. always, except with firstDrip and pour
  - `note`: text
  - `machineNote`: text. only what holds for the machine the recipe is made for. hidden on any other
- `machineNotes`: list of text. what to do on its machine before the brew, when that differs
- `source`: group { kind*: one of `roaster`, `community`, `personal`, `ai`, `adaptation`, credit: text, link: text }
- `notes`: text. why it differs

### brews

- `id`: id
- `coffee`: group
  - `id`: id
  - `name`*: text
  - `roaster`: text
  - `bag`: id
  - `container`: id
  - `roasted`: day, 2026-12-29
  - `daysSinceRoast`: whole number
  - `daysFrozen`: whole number
  - `fromFrozen`: true or false
- `method`*: one of `pourOver`, `espresso`, `lowPressure`, `soup`, `turbo`, `lever`, `custom`
- `methodName`: text. the person's own name for the kind of brew. its method is custom when water is weighed, espresso when the cup is
- `recipe`: group. the whole recipe as it was followed that day, with the changes of a variation in it
  - `id`: id
  - `name`*: text
  - `method`*: one of `pourOver`, `espresso`, `lowPressure`, `soup`, `turbo`, `lever`, `custom`
  - `methodName`: text. the person's own name for the kind of brew. its method is custom when water is weighed, espresso when the cup is
  - `coffee`: group. only if made for one coffee { id: id, name*: text }
  - `dose`*: number in g, 0 to 500. dry coffee
  - `water`: number in g, 0 to 5000. water poured over the coffee, without ice and without what is added afterwards. required for pourOver
  - `ice`: number in g, 0 to 5000. ice in the server before the brew, when it is made on ice
  - `addedWater`: number in g, 0 to 5000. water put into the finished coffee, never through the bed
  - `yield`: number in g, 0 to 2000. beverage in the cup. required for espresso methods
  - `temperature`: number in °C, 0 to 100
  - `setup`: group. equipment and settings, written out in full
    - `brewer`: group { id: id, name*: text }
    - `filter`: text. filter paper
    - `grinder`: group { id: id, name*: text }
    - `burrs`: text. the burr set. a grind setting only means something for one grinder with one burr set
    - `grind`: text. the setting on the dial, as text
    - `speed`: number in rpm, 0 to 5000
    - `slowFeeding`: group. leave out for normal feeding
      - `feeder`: text
      - `setting`: text
      - `rate`: number in g/s, 0 to 100. beans per second
      - `rateIsMeasured`: true or false. true if measured, false if estimated
    - `water`: group. the water profile { id: id, name*: text }
    - `preinfusion`: number in s, 0 to 600. low pressure before the shot, on a machine that can set it. only without steps that say it
    - `pressure`: number in bar, 0 to 20. what the machine is set to. only without steps that say it
    - `accessories`: list of groups. what else is used, also the basket, paper under or on top of the coffee, and screens. a slow feeder goes in slowFeeding instead
      - `id`: id
      - `name`*: text
      - `use`: one of `slowFeeder`, `basket`, `paperFilter`, `puckScreen`, `distributor`, `tamper`, `kettle`, `tdsMeter`, `colorMeter`, `other`
      - `setting`: text
      - `diameter`: number in mm, 0 to 200. of a basket, paper or screen
      - `innerDiameter`: number in mm, 0 to 200. of the narrower lower part of a step-down basket
      - `doses`: group. the coffee a basket is made for { low*: number in g, 0 to 100, high*: number in g, 0 to 100 }
      - `place`: one of `under`, `top`. for a paper or a screen. usual: under for a paper, top for a screen
    - `heatLevel`: text. the step of heat in the machine's own words, when it has fixed steps, such as three lights. the water's temperature goes in temperature
  - `time`: group. expected total time { low*: number in s, 0 to 86400, high*: number in s, 0 to 86400 }
  - `steps`*: list of groups. every step in order
    - `id`: id
    - `kind`*: one of `pour`, `wait`, `handsOn`, `drawdown`, `stage`. pour, wait, handsOn (swirl or stir: the scale is ignored), drawdown, or stage (part of an espresso shot)
    - `name`: text. short, lowercase
    - `start`: number in s, 0 to 86400. seconds from the start of the brew. without it, the step begins when the one before ends
    - `duration`: number in s, 0 to 86400. required for handsOn
    - `target`: number in g, 0 to 5000. TOTAL on the scale when the step is done, not what this step adds. water for pour-over, beverage for espresso
    - `flow`: group
      - `target`*: number in g/s, 0 to 50
      - `range`: group. accepted range. without it, 20% either way { low*: number in g/s, 0 to 50, high*: number in g/s, 0 to 50 }
    - `temperature`: number in °C, 0 to 100. for a pour, only when it wants other water than the rest of the recipe
    - `style`: text. how to move the kettle, and how much of the bed to cover
    - `height`: group. spout above the slurry { low*: number in cm, 0 to 100, high*: number in cm, 0 to 100 }
    - `action`: one of `swirl`, `stir`, `tap`, `openValve`, `closeValve`, `press`, `other`. for handsOn. openValve and closeValve only for a brewer that can hold water back, press only for one with a plunger
    - `strength`: one of `gentle`, `moderate`, `strong`. for handsOn
    - `pressure`: group. for stage: target pressure
      - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
      - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in bar, 0 to 20 }
      - `tolerance`: number in bar, 0 to 10. how far off still counts as right
    - `flowCurve`: group. for stage: target beverage flow, never flow into the puck
      - `along`*: one of `time`, `yield`. time: seconds since the stage began. yield: grams of beverage since the shot began
      - `points`*: list of groups. in order. straight lines between them. one point means a constant { at*: number, 0 to 100000, value*: number in g/s, 0 to 20 }
      - `tolerance`: number in g/s, 0 to 10. how far off still counts as right
    - `lever`: text. for stage: what to do with the lever
    - `advance`: one of `time`, `weight`, `pressure`, `firstDrip`, `manual`. what ends the step. the app goes on by itself, manual only where nothing else can say it is done. usual: weight for pour, time for wait and handsOn, manual for drawdown
    - `advancePressure`: number in bar, 0 to 20. with advance: pressure
    - `longest`: number in s, 0 to 86400. for a stage that waits for a pressure, a weight or the first drip: seconds after which it goes on all the same. without it duration is used, and without that 15 s for a pressure, 30 s for the first drip, 45 s for a weight
    - `until`: list of groups. for stage and wait: one to three things that end it, the main one first. the first that comes true ends it. only needed when target, advance, advancePressure and longest can't say it. where it is there, it alone counts
      - `when`*: one of `time`, `weight`, `pressureOver`, `pressureUnder`, `firstDrip`, `flowOver`, `flowUnder`, `pour`. time: seconds in this stage. weight: total grams in the cup. pressureOver, pressureUnder: bar, under only counts after it was above. firstDrip: the first coffee in the cup. flowOver, flowUnder: g/s into the cup, from two seconds after the first drops. a wait between pours can only end by time, counted from the end of the pour, or by pour: somebody pours again
      - `value`: number, 0 to 86400. always, except with firstDrip and pour
    - `note`: text
    - `machineNote`: text. only what holds for the machine the recipe is made for. hidden on any other
  - `source`: group
    - `kind`*: one of `roaster`, `community`, `personal`, `ai`, `adaptation`. ai when you made it, adaptation when it changes someone else's recipe
    - `credit`: text
    - `link`: text
  - `version`: whole number. goes up by one with each revision
  - `parent`: group. the recipe this one changes { id: id, name*: text }
  - `changes`: text. what changed and why
  - `intent`: text. what it should taste like
  - `instructions`: text. general guidance, including drawdown, that holds on every machine
  - `machineNotes`: list of text. what to do before the brew on the brewer or machine in setup, and on no other, one thing each: turn it up to three lights
  - `madeFor`: group. leave it out. only when machineNotes are for another machine than the one in setup { id: id, name*: text }
  - `validated`: true or false. only the person can say so. always false in what an assistant writes
  - `validationNote`: text
  - `tags`: list of text
  - `favorite`: true or false
  - `sharedFrom`: group. written by the app: the link it was kept from { id*: text, revision*: whole number }
- `variation`: group. the variation that was followed { id: id, name*: text }
- `changes`: list of groups. what the variation, or another amount, changed in the recipe { name*: text, from: text, to: text }
- `targetRatio`: number, 0 to 1000. without a recipe: grams of water, or of beverage for espresso, aimed for with each gram of coffee
- `grinder`: group
  - `id`: id
  - `name`*: text
  - `model`: text
  - `burrs`: text
  - `burrGeometry`: text
  - `burrDiameter`: number in mm, 0 to 300
  - `settingReference`: text. where zero is, and what a step means
  - `adjustableSpeed`: true or false
  - `speedRange`: group { low*: number in rpm, 0 to 5000, high*: number in rpm, 0 to 5000 }
  - `notes`: text
- `brewer`: group
  - `id`: id
  - `name`*: text
  - `use`*: one of `filter`, `espresso`, `other`
  - `model`: text
  - `material`: text
  - `size`: text
  - `filter`: text
  - `basket`: text
  - `holds`: number in g, 0 to 5000. grams of water it takes while nothing runs out, for one that can hold it back
  - `drain`: one of `open`, `valve`, `onCup`, `plunger`. for filter brewers. open: drains by itself. valve: opens and closes. onCup: holds water until it stands on a cup. plunger: pressed
  - `abilities`: group. what an espresso machine can do. leave it out when you don't know
    - `setsTemperature`: true or false
    - `temperature`: group { low*: number in °C, 0 to 150, high*: number in °C, 0 to 150 }
    - `setsPressure`: true or false
    - `pressure`: group { low*: number in bar, 0 to 20, high*: number in bar, 0 to 20 }
    - `isLever`: true or false. the pressure is made by hand
    - `setsFlow`: true or false
    - `setsPreinfusion`: true or false
    - `preinfusion`: group { low*: number in s, 0 to 600, high*: number in s, 0 to 600 }
    - `takesSensor`: true or false. a wireless pressure sensor can be put on it
    - `hasGauge`: true or false
    - `most`: number in ml, 0 to 2000. the most it can make in one shot
    - `levels`: list of groups. its steps of heat, when it can't be set to a number { name*: text, celsius*: number in °C, 0 to 150 }
    - `takesKettle`: true or false. the water comes from a kettle
  - `notes`: text
- `water`: group
  - `id`: id
  - `name`*: text
  - `hardness`: number, 0 to 2000
  - `alkalinity`: number, 0 to 2000
  - `basis`: text. unit of hardness and alkalinity, such as ppm as CaCO3
  - `calcium`: number in mg/L, 0 to 5000
  - `magnesium`: number in mg/L, 0 to 5000
  - `bicarbonate`: number in mg/L, 0 to 5000
  - `sodium`: number in mg/L, 0 to 5000
  - `potassium`: number in mg/L, 0 to 5000
  - `chloride`: number in mg/L, 0 to 5000
  - `sulfate`: number in mg/L, 0 to 5000
  - `dissolvedSolids`: number in mg/L, 0 to 5000
  - `recipe`: text. how to mix it
  - `notes`: text
- `setup`: group. settings really used
  - `brewer`: group { id: id, name*: text }
  - `filter`: text. filter paper
  - `grinder`: group { id: id, name*: text }
  - `burrs`: text. the burr set. a grind setting only means something for one grinder with one burr set
  - `grind`: text. the setting on the dial, as text
  - `speed`: number in rpm, 0 to 5000
  - `slowFeeding`: group. leave out for normal feeding
    - `feeder`: text
    - `setting`: text
    - `rate`: number in g/s, 0 to 100. beans per second
    - `rateIsMeasured`: true or false. true if measured, false if estimated
  - `water`: group. the water profile { id: id, name*: text }
  - `preinfusion`: number in s, 0 to 600. low pressure before the shot, on a machine that can set it. only without steps that say it
  - `pressure`: number in bar, 0 to 20. what the machine is set to. only without steps that say it
  - `accessories`: list of groups. what else is used, also the basket, paper under or on top of the coffee, and screens. a slow feeder goes in slowFeeding instead
    - `id`: id
    - `name`*: text
    - `use`: one of `slowFeeder`, `basket`, `paperFilter`, `puckScreen`, `distributor`, `tamper`, `kettle`, `tdsMeter`, `colorMeter`, `other`
    - `setting`: text
    - `diameter`: number in mm, 0 to 200. of a basket, paper or screen
    - `innerDiameter`: number in mm, 0 to 200. of the narrower lower part of a step-down basket
    - `doses`: group. the coffee a basket is made for { low*: number in g, 0 to 100, high*: number in g, 0 to 100 }
    - `place`: one of `under`, `top`. for a paper or a screen. usual: under for a paper, top for a screen
  - `heatLevel`: text. the step of heat in the machine's own words, when it has fixed steps, such as three lights. the water's temperature goes in temperature
- `dose`: number in g, 0 to 500
- `temperature`: number in °C, 0 to 100
- `started`*: moment, 2026-12-29T18:30:00Z
- `duration`*: number in s, 0 to 86400
- `simulated`: true or false. true when readings came from the simulator. never treat it as a real brew
- `recordedIn`: text. the app it was written down in, when that wasn't this one
- `followed`: group. an earlier brew whose line stood behind the graph, only to look at { id: id, name*: text }
- `devices`: list of groups { name*: text, model*: text, firmware: text }
- `finalWeight`: number in g, -1000 to 10000. pour-over: water poured. espresso: beverage in the cup
- `ice`: group. in the server before the brew
  - `grams`*: number in g, 0 to 5000
  - `isMeasured`: true or false. true when a scale said so, false when it is only the plan
- `addedWater`: group. put into the finished coffee
  - `grams`*: number in g, 0 to 5000
  - `isMeasured`: true or false. true when a scale said so, false when it is only the plan
- `beverage`: number in g, 0 to 10000. beverage weighed by hand
- `cupWeight`: group. how it was weighed
  - `vessel`: group { id: id, name*: text }
  - `full`*: number in g, 0 to 20000
  - `empty`*: number in g, 0 to 20000
- `tds`: number in %, 0 to 40. measured with a refractometer
- `tdsMeter`: group { id: id, name*: text }
- `events`: list of groups
  - `id`: id
  - `at`*: number in s, -10 to 86400
  - `kind`*: one of `step`, `tare`, `skipped`, `handsOnStart`, `handsOnEnd`, `lifted`, `returned`, `scaleLost`, `scaleBack`, `pressureLost`, `pressureBack`, `firstDrip`, `drawdownEnd`, `note`, `recovered`, `finished`
  - `step`: whole number. counted from 0
  - `text`: text
  - `value`: number
  - `ended`: group. for a step: what ended the one before it, when nobody went on by hand
    - `when`*: one of `time`, `weight`, `pressureOver`, `pressureUnder`, `firstDrip`, `flowOver`, `flowUnder`, `pour`. time: seconds in this stage. weight: total grams in the cup. pressureOver, pressureUnder: bar, under only counts after it was above. firstDrip: the first coffee in the cup. flowOver, flowUnder: g/s into the cup, from two seconds after the first drops. a wait between pours can only end by time, counted from the end of the pour, or by pour: somebody pours again
    - `value`: number, 0 to 86400. always, except with firstDrip and pour
- `excluded`: list of groups. stretches that don't count, because someone was holding the dripper { from*: number in s, -10 to 86400, to*: number in s, -10 to 86400, reason*: one of `handsOn`, `settling`, `lifted`, `bump` }
- `marks`: group. seconds of the recording. everything else in a brew counts from the start of the recording too
  - `firstPressure`: number, 0 to 86400. when pressure began to build
  - `flowEnd`: number, 0 to 86400. when coffee stopped running into the cup
  - `begin`: number, 0 to 86400. where the person says it began. duration and finalWeight already follow it
  - `end`: number, 0 to 86400. where the person says it ended
  - `measured`: group. what was measured before the person moved anything { duration*: number in s, 0 to 86400, finalWeight: number in g, -1000 to 10000 }
- `pours`: list of groups. corrected by the person { id: id, from*: number, 0 to 86400, to*: number, 0 to 86400 }
- `tasting`: group
  - `ratings`: list of groups. 0 to 10. leave out what wasn't rated { quality*: one of `sweetness`, `acidity`, `clarity`, `body`, `balance`, `floral`, `fruit`, `ripeness`, `finish`, `astringency`, value*: number, 0 to 10 }
  - `enjoyment`: number, 0 to 10. how much it was liked, apart from how well it seems extracted
  - `extractionQuality`: number, 0 to 10
  - `words`: list of text
  - `hot`: text
  - `warm`: text
  - `cool`: text
  - `notes`: text
- `notes`: text
- `pictures`: list of groups
  - `id`: id
  - `file`: text. name of the picture inside the zip, such as pictures/abc.jpg
  - `data`: text. or the jpeg or png itself, as base64
  - `caption`: text
  - `frame`: group. the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame
    - `x`*: number, -20 to 100
    - `y`*: number, -20 to 100
    - `side`*: number, 0.01 to 50
    - `turns`: whole number. quarter turns to the right, before anything is measured
- `favorite`: true or false
- `recording`: group
  - `weight`: list of groups. raw, as the scale sent it
    - `t`*: number
    - `grams`*: number
    - `flow`: number
    - `deviceTime`: number
  - `pressure`: list of groups { t*: number, bar*: number }
  - `offsets`: list of groups. from time `at`, subtract `value` from the raw grams { at*: number, value*: number }

### grinders

- `id`: id
- `name`*: text
- `model`: text
- `burrs`: text
- `burrGeometry`: text
- `burrDiameter`: number in mm, 0 to 300
- `settingReference`: text. where zero is, and what a step means
- `adjustableSpeed`: true or false
- `speedRange`: group { low*: number in rpm, 0 to 5000, high*: number in rpm, 0 to 5000 }
- `notes`: text
- `pictures`: list of groups. the person's own photo of it. the app shows the first one instead of a drawing
  - `id`: id
  - `file`: text. name of the picture inside the zip, such as pictures/abc.jpg
  - `data`: text. or the jpeg or png itself, as base64
  - `caption`: text
  - `frame`: group. the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame
    - `x`*: number, -20 to 100
    - `y`*: number, -20 to 100
    - `side`*: number, 0.01 to 50
    - `turns`: whole number. quarter turns to the right, before anything is measured

### brewers

- `id`: id
- `name`*: text
- `use`*: one of `filter`, `espresso`, `other`
- `model`: text
- `material`: text
- `size`: text
- `filter`: text
- `basket`: text
- `holds`: number in g, 0 to 5000. grams of water it takes while nothing runs out, for one that can hold it back
- `drain`: one of `open`, `valve`, `onCup`, `plunger`. for filter brewers. open: drains by itself. valve: opens and closes. onCup: holds water until it stands on a cup. plunger: pressed
- `abilities`: group. what an espresso machine can do. leave it out when you don't know
  - `setsTemperature`: true or false
  - `temperature`: group { low*: number in °C, 0 to 150, high*: number in °C, 0 to 150 }
  - `setsPressure`: true or false
  - `pressure`: group { low*: number in bar, 0 to 20, high*: number in bar, 0 to 20 }
  - `isLever`: true or false. the pressure is made by hand
  - `setsFlow`: true or false
  - `setsPreinfusion`: true or false
  - `preinfusion`: group { low*: number in s, 0 to 600, high*: number in s, 0 to 600 }
  - `takesSensor`: true or false. a wireless pressure sensor can be put on it
  - `hasGauge`: true or false
  - `most`: number in ml, 0 to 2000. the most it can make in one shot
  - `levels`: list of groups. its steps of heat, when it can't be set to a number { name*: text, celsius*: number in °C, 0 to 150 }
  - `takesKettle`: true or false. the water comes from a kettle
- `notes`: text
- `pictures`: list of groups. the person's own photo of it. the app shows the first one instead of a drawing
  - `id`: id
  - `file`: text. name of the picture inside the zip, such as pictures/abc.jpg
  - `data`: text. or the jpeg or png itself, as base64
  - `caption`: text
  - `frame`: group. the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame
    - `x`*: number, -20 to 100
    - `y`*: number, -20 to 100
    - `side`*: number, 0.01 to 50
    - `turns`: whole number. quarter turns to the right, before anything is measured

### accessories

- `id`: id
- `name`*: text
- `use`: one of `slowFeeder`, `basket`, `paperFilter`, `puckScreen`, `distributor`, `tamper`, `kettle`, `tdsMeter`, `colorMeter`, `other`
- `model`: text
- `setting`: text. what its dial is usually set to
- `rate`: number in g/s, 0 to 100. beans per second, for a slow feeder
- `rateIsMeasured`: true or false
- `scale`: text. what a color meter's numbers mean, such as Agtron Gourmet
- `goesWith`: list of groups. the grinder or brewer it belongs to { id: id, name*: text }
- `isUsual`: true or false. used for every brew with those
- `notes`: text
- `diameter`: number in mm, 0 to 200. of a basket, paper or screen
- `innerDiameter`: number in mm, 0 to 200. of the narrower lower part of a step-down basket
- `doses`: group. the coffee a basket is made for { low*: number in g, 0 to 100, high*: number in g, 0 to 100 }
- `place`: one of `under`, `top`. for a paper or a screen. usual: under for a paper, top for a screen
- `pictures`: list of groups. the person's own photo of it. the app shows the first one instead of a drawing
  - `id`: id
  - `file`: text. name of the picture inside the zip, such as pictures/abc.jpg
  - `data`: text. or the jpeg or png itself, as base64
  - `caption`: text
  - `frame`: group. the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame
    - `x`*: number, -20 to 100
    - `y`*: number, -20 to 100
    - `side`*: number, 0.01 to 50
    - `turns`: whole number. quarter turns to the right, before anything is measured

### vessels

- `id`: id
- `name`*: text
- `use`: one of `server`, `cup`, `brewer`, `portafilter`, `other`
- `grams`*: number in g, 0 to 10000. empty and dry
- `isWeighed`: true or false. read from a scale by the app
- `notes`: text
- `pictures`: list of groups. the person's own photo of it. the app shows the first one instead of a drawing
  - `id`: id
  - `file`: text. name of the picture inside the zip, such as pictures/abc.jpg
  - `data`: text. or the jpeg or png itself, as base64
  - `caption`: text
  - `frame`: group. the square of it the app shows. the picture itself is always whole. x and y are its top left corner and side its length, all as parts of the picture's short side. without a frame it's the middle. only a picture with a see-through background can be smaller than its frame
    - `x`*: number, -20 to 100
    - `y`*: number, -20 to 100
    - `side`*: number, 0.01 to 50
    - `turns`: whole number. quarter turns to the right, before anything is measured

### waters

- `id`: id
- `name`*: text
- `hardness`: number, 0 to 2000
- `alkalinity`: number, 0 to 2000
- `basis`: text. unit of hardness and alkalinity, such as ppm as CaCO3
- `calcium`: number in mg/L, 0 to 5000
- `magnesium`: number in mg/L, 0 to 5000
- `bicarbonate`: number in mg/L, 0 to 5000
- `sodium`: number in mg/L, 0 to 5000
- `potassium`: number in mg/L, 0 to 5000
- `chloride`: number in mg/L, 0 to 5000
- `sulfate`: number in mg/L, 0 to 5000
- `dissolvedSolids`: number in mg/L, 0 to 5000
- `recipe`: text. how to mix it
- `notes`: text

### collections

- `id`: id
- `name`*: text
- `numbered`: true or false. for calendars
- `notes`: text
- `entries`: list of groups
  - `id`: id
  - `number`: whole number
  - `coffee`: group { id: id, name*: text }
  - `note`: text
  - `opened`: day, 2026-12-29

### devices

- `id`: id
- `name`*: text
- `model`*: one of `timemoreDot`, `bookooUltra`, `bookooMini`, `bookooEspressoMonitor`, `difluidR2`
- `firmware`: text
- `lastSeen`: moment, 2026-12-29T18:30:00Z
- `notes`: text
