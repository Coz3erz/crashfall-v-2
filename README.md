# Crashfall V2
You're stranded. Survive.

## Endless Mode & Field Kit (Prompt 7)
- **Endless Mode**: from the main menu, or by continuing after the rescue. Difficulty keeps rising (with caps), each day brings a Mars Forecast, and the shop rotates daily. Core survival items are always on it, and REROLL costs rover weight.
- **Field Kit**: [Q] next item, [F] use, [B] brew two pods (inside the base).
- **Martian Garden**: 6 plots outside the airlock. Seeds carry genes, ripe crops cross-pollinate with mature neighbours, flares cause mutations, and storms set crops back. Crops and brews survive the night.
- Design notes: `docs/PROMPT7_PLAN.md`.

## Field Kit controls (Prompt 8)
1-6 / scroll / Q select a slot, F use, G twice drop, E place on a station or pick up, B craft or brew at a station. The belt has 6 slots.
Back wall of the base: bookshelf (Crafting Manual / Garden Log / Item Catalogue), workbench, cauldron.
Disasters: Marsquake, Dust Devil, Frost Front, Power Surge, Perchlorate Haze (from day 3).

## Round 10 systems (summary)
- **Disasters**: primary (Dust Storm, Solar Flare, Meteorites, Power Outage) + secondary (Marsquake, Power Surge, Frost Front, Perchlorate Haze, Hull Breach, Ion Static). From day 3 a secondary can stack on a primary.
- **Outside world**: infinite seeded plain (`scripts/world/Outside.gd`) with hold-E resource nodes and a permanent dust devil (pull, steal; Grapple Line anchors).
- **Farming**: till (only after storm/quake/meteors or with a Hand Tiller), plant, water. Normal crops ripen about 1 minute before sunset; strong crops ripen the next day. Crop Covers absorb hits.
- **Benches**: woodworking workshop + chemistry lab with menus (`scripts/ui/StationMenu.gd`); item catalogue lectern beside the journal.
- **Shop**: scrolling sheet with 4 core, 4 rotating, 2 brewing and 1 special order (TAB cycles it). After a death, the last order is prefilled.

## Dev console and test runs
- Debug builds (editor or debug export): **F2** or **`** in game and on the main menu. Release builds: unlock it on the pause menu first (up up down down left right left right, or tap the title 7 times).
- **Start test run**: every machine placed and plugged in, infinite items, all journal pages and recipes. Nothing is written to the real save, journal, codex or endless record.
- Buttons and commands are in `scripts/ui/DevMenu.gd`, the logic is in `scripts/autoloads/TestMode.gd`.
