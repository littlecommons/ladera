# File format, version 1

Everything the app keeps can leave it and come back: coffees, recipes, brews, grinders, brewers, waters, collections and devices, one at a time, several, or all of it. This page is made from the same description the app checks files with (`Kit/Sources/Exchange/Schema.swift`). The JSON Schema is in [`file-format.schema.json`](file-format.schema.json).

## The two kinds of file

- **`.json`**: everything but the pictures. Easy to paste into an assistant. If items had pictures, `picturesLeftOut` says how many.
- **`.zip`**: the same JSON as `export.json`, and each picture as `pictures/<id>.jpg`. An item's `pictures` list names its files. Pictures are JPEG, at most 2048 pixels on the long side, and carry no place or camera data.

When importing, a picture may also be inside the JSON, as base64 in `data`.

## The outside

```json
{ "format": "little-commons-coffee", "version": 1, "exported": "2026-12-29T18:30:00Z", "conventions": { }, "recipes": [ ] }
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

Version 1 is the first. A later version will always be able to read files from this one.

## Rules

1. Answer with one JSON code block holding one object. No comments inside it, no “...”, nothing left for me to fill in.
2. It starts with "format": "little-commons-coffee" and "version": 1. Then come lists: coffees, recipes, grinders, brewers, waters, collections. Use only the ones you need.
3. Numbers are plain numbers without units: 15, not "15 g". Units are always grams, seconds, °C, bar, g/s, cm, rpm, mg/L.
4. A step's "target" is the TOTAL on the scale when the step is done, not what that step adds. In a 240 g pour-over with three pours it could be 50, 150, 240.
5. In pour-over, weight is water poured. In espresso, weight is beverage in the cup.
6. Swirls and stirs are steps of their own, kind "handsOn", with a "duration" of 5 to 10 seconds, placed after a pour. Nobody can pour during them.
7. Leave out what you don't know. Never invent tasting notes, dates, minerals, grind settings or results.
8. Set "source": {"kind": "ai", "credit": "your name"}. Leave out "validated": only the person can say a recipe works.
9. "id" can be any short text you make up, such as "recipe-1". To point to something I already have, copy its id and name exactly.
10. A grind setting only means something for one grinder with one burr set. Always name both.

## Example

```json
{
  "format": "little-commons-coffee",
  "version": 1,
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
  "steps": [
    { "kind": "stage", "name": "fill", "duration": 8, "pressure": { "along": "time", "points": [{ "at": 0, "value": 2 }] } },
    { "kind": "stage", "name": "press", "duration": 6, "pressure": { "along": "time", "points": [{ "at": 0, "value": 2 }, { "at": 6, "value": 8 }], "tolerance": 0.5 } },
    { "kind": "stage", "name": "ease off", "target": 45, "advance": "weight", "pressure": { "along": "yield", "points": [{ "at": 10, "value": 8 }, { "at": 45, "value": 4 }] } }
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
- `bags`: list of groups. one for each purchase
  - `id`: id
  - `roasted`: day, 2026-12-29
  - `opened`: day, 2026-12-29
  - `purchased`: day, 2026-12-29
  - `grams`: number in g, 0 to 100000. when new
  - `price`: number, 0 to 1000000
  - `currency`: text. three letters, such as USD
  - `storage`: text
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
- `water`: number in g, 0 to 5000. all water poured. required for pourOver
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
  - `style`: text. how to move the kettle, and how much of the bed to cover
  - `height`: group. spout above the slurry { low*: number in cm, 0 to 100, high*: number in cm, 0 to 100 }
  - `action`: one of `swirl`, `stir`, `tap`, `other`. for handsOn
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
  - `advance`: one of `time`, `weight`, `pressure`, `firstDrip`, `manual`. what ends the step. usual: weight for pour, time for wait and handsOn, manual for drawdown
  - `advancePressure`: number in bar, 0 to 20. with advance: pressure
  - `note`: text
- `source`: group
  - `kind`*: one of `roaster`, `community`, `personal`, `ai`, `adaptation`. ai when you made it, adaptation when it changes someone else's recipe
  - `credit`: text
  - `link`: text
- `version`: whole number. goes up by one with each revision
- `parent`: group. the recipe this one changes { id: id, name*: text }
- `changes`: text. what changed and why
- `intent`: text. what it should taste like
- `instructions`: text. general guidance, including drawdown
- `validated`: true or false. only the person can say so. always false in what an assistant writes
- `validationNote`: text
- `tags`: list of text
- `favorite`: true or false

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
- `recipe`: group. the whole recipe as it was that day
  - `id`: id
  - `name`*: text
  - `method`*: one of `pourOver`, `espresso`, `lowPressure`, `soup`, `turbo`, `lever`, `custom`
  - `methodName`: text. the person's own name for the kind of brew. its method is custom when water is weighed, espresso when the cup is
  - `coffee`: group. only if made for one coffee { id: id, name*: text }
  - `dose`*: number in g, 0 to 500. dry coffee
  - `water`: number in g, 0 to 5000. all water poured. required for pourOver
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
    - `style`: text. how to move the kettle, and how much of the bed to cover
    - `height`: group. spout above the slurry { low*: number in cm, 0 to 100, high*: number in cm, 0 to 100 }
    - `action`: one of `swirl`, `stir`, `tap`, `other`. for handsOn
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
    - `advance`: one of `time`, `weight`, `pressure`, `firstDrip`, `manual`. what ends the step. usual: weight for pour, time for wait and handsOn, manual for drawdown
    - `advancePressure`: number in bar, 0 to 20. with advance: pressure
    - `note`: text
  - `source`: group
    - `kind`*: one of `roaster`, `community`, `personal`, `ai`, `adaptation`. ai when you made it, adaptation when it changes someone else's recipe
    - `credit`: text
    - `link`: text
  - `version`: whole number. goes up by one with each revision
  - `parent`: group. the recipe this one changes { id: id, name*: text }
  - `changes`: text. what changed and why
  - `intent`: text. what it should taste like
  - `instructions`: text. general guidance, including drawdown
  - `validated`: true or false. only the person can say so. always false in what an assistant writes
  - `validationNote`: text
  - `tags`: list of text
  - `favorite`: true or false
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
  - `slowFeeder`: text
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
  - `accessories`: list of text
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
- `dose`: number in g, 0 to 500
- `temperature`: number in °C, 0 to 100
- `started`*: moment, 2026-12-29T18:30:00Z
- `duration`*: number in s, 0 to 86400
- `simulated`: true or false. true when readings came from the simulator. never treat it as a real brew
- `devices`: list of groups { name*: text, model*: text, firmware: text }
- `finalWeight`: number in g, -1000 to 10000. pour-over: water poured. espresso: beverage in the cup
- `beverage`: number in g, 0 to 10000. beverage weighed by hand
- `tds`: number in %, 0 to 40. measured with a refractometer
- `events`: list of groups
  - `id`: id
  - `at`*: number in s, -10 to 86400
  - `kind`*: one of `step`, `tare`, `skipped`, `handsOnStart`, `handsOnEnd`, `lifted`, `returned`, `scaleLost`, `scaleBack`, `pressureLost`, `pressureBack`, `firstDrip`, `drawdownEnd`, `note`, `recovered`, `finished`
  - `step`: whole number. counted from 0
  - `text`: text
  - `value`: number
- `excluded`: list of groups. stretches that don't count, because someone was holding the dripper { from*: number in s, -10 to 86400, to*: number in s, -10 to 86400, reason*: one of `handsOn`, `settling`, `lifted`, `bump` }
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
- `slowFeeder`: text
- `notes`: text

### brewers

- `id`: id
- `name`*: text
- `use`*: one of `filter`, `espresso`, `other`
- `model`: text
- `material`: text
- `size`: text
- `filter`: text
- `basket`: text
- `accessories`: list of text
- `notes`: text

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
- `model`*: one of `timemoreDot`, `bookooUltra`, `bookooMini`, `bookooEspressoMonitor`
- `firmware`: text
- `lastSeen`: moment, 2026-12-29T18:30:00Z
- `notes`: text
