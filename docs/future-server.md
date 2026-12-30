# If an assistant should reach the app directly one day

Nothing here is built. The app has no server, and needs none: files already do all of this by hand. These are the places where a server or an MCP tool would connect, so that nobody has to take the app apart for it.

Each tool is a thin layer over code in `Kit` that already works without a screen.

| Tool | Reads or writes through |
| --- | --- |
| `list_coffees`, `get_coffee`, `get_recipe`, `get_equipment_profiles` | `Store.all`, `Store.item` |
| `search_brews` | `Store.all(Brew.self)`, then a filter |
| `get_brew_session` | `Store.item`, with `Analysis` for the calculated numbers |
| `get_brew_time_series` | `Store.recording`, or `Exporter.json(_, readings: .summary)` for one reading a second |
| `compare_brews` | `Comparison.rows` |
| `create_coffee`, `create_recipe`, `propose_recipe_revision` | `Importer.plan`, shown to the person, then `ImportPlan.changes` and `Store.apply` |
| `add_tasting_notes` | the same, as a change to one brew |

What has to stay true:

- An assistant never gets the database. It gets these tools, and only the items the person chose.
- Every write is a proposal. It goes through the same checks and the same preview as an imported file, and can be undone.
- A tool that writes never deletes, and never changes the readings, the recipe copy or the equipment copy of a finished brew.
- Answers keep the difference between measured, calculated and interpreted numbers, and say when a brew was simulated.
- Sign-in belongs to the server. The app keeps working completely without it.

Before building it, check which assistants accept such a server for the account in question. That wasn't checked here.
