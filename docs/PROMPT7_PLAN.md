# Prompt 7: Endless Mode, Field Kit, Martian Garden

Each step is committed on its own, so a crash never loses finished work.

## 1. Endless Mode
- **Scope:** the run keeps going past day 7. Menu has "Endless Mode" (skips the campaign, starts on day 8). Difficulty keeps climbing with caps. The shop rotates every day: core items are always there, the other slots are random and weighted by rarity, and the number of random slots shrinks as days pass. A reroll costs rover weight (150 kg, then +100 kg each time).
- **Files:** GameManager, BaseManager (apply_day), DayLoop (end of day, HUD label), SupplyShop (dynamic list + reroll button), ShopItem (category/rarity/core/unlock_day), RunSnapshot (day cap 9999), SaveManager (extensions), main_menu.
- **Order:** data fields, then GameManager rules, then shop UI, then save/menu.
- **Don't touch:** campaign win flow, the save file format version, the tutorial.
- **Acceptance:** endless never shows the rescue card; Continue resumes endless; core items always listed; reroll changes the non-core rows and costs weight.
- **Edge cases:** an item already in the cart stays listed after a reroll (it gets refunded first). Saves from before this change load as campaign runs.

## 2. Breakage nerf
- `failure_chance` is halved (requested, so time spent outside gardening pays off).

## 3. Field Kit (status effects + carried items)
- **Scope:** new autoload `Field`. It runs the hotbar ([Q] cycle, [F] use, [B] brew) and the timed status effects: SWIFT, WARM, BREATH, MEND, STEADY, SPARK, SIGHT, plus the negatives BITTER, DROWSY, CHILL, plus the VOLATILE amplifier.
- **Item categories (5):** POWER, TOOL, VITAL, BREW, GARDEN.
- **New items:** Solar Splitter, Magnetic Cables, Speed Potion, Seed Pack, Fertilizer, Heat Pack, O2 Canister, Overclock Chip, Hazard Scanner, Spare Parts.
- Every item has a real downside or a way to be wasted:
  - Overclock leaves the reactor drained afterwards.
  - Heat Pack burns air.
  - Spare Parts make the repaired machine fragile.
  - Drinking a Speed Potion while one is already running stacks the boost, then crashes you into DROWSY.
  - Magnetic Cables make that machine draw 1.5x power.
  - The Splitter can break, and when it does both its outputs go dark.
- **Files:** autoloads/Field.gd, data/shop_items/*.tres, Player (speed), BaseManager (drain/power multipliers), Hazards (damage multiplier, scanner pre-roll).
- **Don't touch:** the Med Kit keeps its [H] key.

## 4. Martian Garden (persistent, genetic crops)
- **Scope:** 6 soil plots outside, next to the airlock. Every seed carries 2 or 3 genes, which are the status effects above. The plant's name and pixel colours come from its genes, so you can read what a plant does by looking at it.
- **Breeding:** harvesting a ripe plant gives 2 pods and 1 seed. If a mature plant is next to it, the seed is a cross (one gene from each parent). There's a mutation chance, which is much higher on a day a solar flare hit. Fertilizer on a ripe plant forces a mutation.
- **Storms:** a dust storm can set non-STEADY plants back one growth stage.
- **Eating vs brewing:** a raw pod gives its good effects at half strength and its bad ones in full. Brewing 2 pods inside the base merges their genes: opposite genes cancel (WARM/CHILL, SWIFT/DROWSY, MEND/BITTER), duplicates concentrate (x1.5), and VOLATILE doubles everything but sets you on fire.
- **Persistence:** crops, seeds, pods and brews are the only things that survive the night. They're saved in `extensions.garden` as two states, "morning" and "now". Failing a day reverts to the morning state.
- **Edge cases:** plots far from the spawn could overlap scenery. They have no collision, so they can never trap the player.

## 5. My own additions
1. **Mars Forecast (endless):** 1 or 2 daily conditions (Dust Season, Cold Snap, Solar Max, Thin Air, Supply Shortage, Calm Sol), shown on the day card and the shop sheet so you can plan around them.
2. **Endless record:** your best endless day is saved and shown in the menu.
3. Flare days double as mutation days, so a hazard becomes an opportunity.
4. Storms set crops back, so hardy (STEADY) strains are worth breeding.
5. Shop reroll and rarity tiers.
6. Raw-vs-brewed potency and gene interactions.
7. Crops as the only persistent resource, which fits the isolation and scarcity theme.

## Prompt 8 additions (built)
- **Field Kit hotbar:** 6 pixel slots (1-6 / scroll / Q), F use, G twice to drop, B craft/brew at a station. Stacks by type. Kit contents survive the night.
- **Back wall of the base:** a bookshelf (Crafting Manual, Garden Log, Item Catalogue, using the page-turning journal book), a workbench (2 items -> 1; the cost is taken from TOMORROW's rover), and a glowing cauldron (2-4 ingredients; gene counts set the strength; additives).
- **10 new items:** Scrap Metal, Ice Shard, Meteor Shard and Regolith (gathered only), Patch Kit and Water Flask (shop or craft), Meteor Battery, Rich Compost, Signal Flare and Storm Shroud (craft only).
- **5 disasters** (scripts/hazards/Disasters.gd): Marsquake, Dust Devil, Frost Front, Power Surge, Perchlorate Haze. Each leaves salvage to gather outside.
- **Salvage pickups** appear after storms, quakes, dust devils and frost; there are loose seeds too.
- **Glow:** brews, mutated crops, meteor/ice pickups and the cauldron liquid.
- **Shop:** 7 rotating slots.
- **Codex** (recipes, strains, brews) persists across runs in user://codex.cfg.
- **Multiplayer:** NOT built. See the README.
