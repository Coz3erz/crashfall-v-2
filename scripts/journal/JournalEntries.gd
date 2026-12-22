class_name JournalEntries
## THE FIELD JOURNAL'S CONTENT. Pure data - edit freely, no other code needs to change.
##
## The Journal is the survivor's own notebook. Nothing in it is "locked": a page simply
## has not been written yet. When its `unlock` trigger fires, the page is written into the
## book (dated with the current sol) and the player is told about it at the next quiet moment
## (death screen, day-clear card, next morning). Pages appear in the order they were written.
##
## ENTRY FIELDS
##   id       stable key, used by the save file. Never rename after release.
##   title    page heading.
##   unlock   when it gets written (see TRIGGERS).
##   text     body. "\n" breaks lines, a blank line starts a paragraph. A line in ALL CAPS
##            without a ":" is drawn as a red heading. Input tags such as {interact},
##            {use_medkit}, {build_mode}, {move}, {pause_game} become the player's real keys.
##   diagram  optional pencil sketch (same shape format as Diagram.draw, coords 0..1).
##   notes    optional later additions: [{"unlock": trigger, "text": "..."}]. Each one is
##            appended to the page under a "LATER, SOL N" heading when its trigger fires.
##   lesson   optional {"id", "name", "effect"}: reading the page to its last line teaches it, a
##            small permanent edge for the run. Gameplay code checks Journal.lesson("id").
##
## TRIGGERS (fired by Journal.gd - add new ones anywhere with Journal.trigger("event:name"))
##   "start"            written from the very first page (the basics).
##   "day:N"            written when the player reaches day N.
##   "hazard:<Name>"    first time that hazard starts ("Dust Storm", "Solar Flare",
##                      "Meteorites", "Power Outage").
##   "item:<id>"        first time a shop item is delivered or built (ShopItem.id).
##                      Every shop item ALSO gets an automatic page on this trigger.
##   "death"            the first time the player dies.
##   "event:<name>"     anything else you trigger from code.

const ENTRIES: Array = [
	# ---- written before the first day (keep this short: 4 pages)
	{"id": "goal", "title": "Day 1", "unlock": "start",
		"text": "Okay. Writing this down so I don't lose my head.\n\nThe lander comes for me at the end of day 7. Seven sunrises. That's the whole job now: be breathing when it touches down.\n\nMornings I radio for supplies, the rover drops a crate outside, I build, I wire, and then I hold on until the sun comes back up.\n\nI walk with {move}. Everything hands-on (grabbing, plugging, fixing, reading this book) is {interact}.\n\nThree bars. AIR, WARMTH, HEALTH. If air or warmth runs out, health goes next. If health goes... I'd rather not find out twice.",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.24, 0.32]}, {"shape": "label", "pos": [0.16, 0.85], "text": "Order"}, {"shape": "arrow", "from": [0.3, 0.46], "to": [0.38, 0.46]}, {"shape": "rect", "pos": [0.4, 0.3], "size": [0.24, 0.32]}, {"shape": "label", "pos": [0.52, 0.85], "text": "Build"}, {"shape": "arrow", "from": [0.66, 0.46], "to": [0.74, 0.46]}, {"shape": "rect", "pos": [0.76, 0.3], "size": [0.2, 0.32], "fill": true}, {"shape": "label", "pos": [0.86, 0.85], "text": "Survive"}]},
	{"id": "journal", "title": "This Notebook", "unlock": "start",
		"text": "Mom gave me this notebook as a joke before launch. \"For your feelings.\" Well. Here we are.\n\nIt lives on the workbench in the base. I'll come back here whenever something new happens, write down what I saw, what hurt, what worked.\n\nIf something tries to kill me, the answer is probably on one of these pages. Or it will be, after.\n\nPause is {pause_game}, if I ever need a breath."},
	{"id": "building", "title": "Putting Things Together", "unlock": "start",
		"text": "Press {build_mode} to pull up the plans, {cycle_module} flips to the next machine, {interact} drops the blueprint down.\n\nA blueprint is just a promise. I have to stand inside the ring around it while it builds. Step out and the work just... stops. Waits for me.\n\nNot too close to the reactor. Never in front of the exit door, I learned that one in training.",
		"diagram": [{"shape": "circle", "pos": [0.5, 0.5], "r": 0.2}, {"shape": "rect", "pos": [0.42, 0.34], "size": [0.16, 0.32], "fill": true}, {"shape": "label", "pos": [0.5, 0.97], "text": "stay in the ring"}]},
	{"id": "cables", "title": "Cables", "unlock": "start",
		"text": "Every output has one cable. Walk up, {interact} to grab it, carry it over, {interact} on a socket. {rotate_port} turns a socket if it's facing the wrong way.\n\nThe cable stretches as far as I want but it drags. The farther I pull, the slower I walk.\n\nPanels feed the reactor. The reactor feeds the machines. Three outputs on the reactor, so three machines, max.\n\nHm. Do the panels HAVE to go through the reactor though?",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.15, 0.88], "text": "Panel"}, {"shape": "arrow", "from": [0.28, 0.47], "to": [0.38, 0.47]}, {"shape": "circle", "pos": [0.5, 0.47], "r": 0.1}, {"shape": "label", "pos": [0.5, 0.88], "text": "Reactor"}, {"shape": "arrow", "from": [0.62, 0.47], "to": [0.72, 0.47]}, {"shape": "rect", "pos": [0.74, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.85, 0.88], "text": "Machine"}]},

	# ---- written as things happen
	{"id": "supply", "title": "The Crate", "unlock": "item:Solar Panel",
		"text": "First crate came in. The rover's got a weight limit: 2400 kg today, 600 more each day, tops out at 4800 on day 5.\n\nPanel 350, Oxygen Maker 900, Heater 700, Comms 450, Med Kit 150. Two panels and five kits per order, max.\n\nEverything gets rebuilt from scratch each morning, don't ask me why the dust does that. So I order what I need. Every day."},
	{"id": "panel_idea", "title": "Panels, Thinking Out Loud", "unlock": "item:Solar Panel",
		"text": "One panel gives the reactor 50 kW. Two gives 100. Each extra one doubles it. That's a good deal.\n\nBut... hm. What if I plugged a machine straight into a panel, skip the reactor entirely? Would that even work?"},
	{"id": "reactor", "title": "The Reactor", "unlock": "item:Solar Panel",
		"text": "The reactor doesn't make power. It just collects what the panels give it and shares it out, one machine at a time, until there's none left. Whatever doesn't fit stays dark.\n\nThe CORE bar drains faster the more I pull. Empty core, everything on it dies.",
		"notes": [{"unlock": "hazard:Power Outage", "text": "The breaker tripped today and the reactor went dark with it. Nothing inside fixes that. The pole is OUTSIDE, right of the exit."}]},
	{"id": "air", "title": "Air and Warmth", "unlock": "item:Life Support", "lesson": {"id": "medic", "name": "Read The Leaflet", "effect": "Med kits heal 15 more."},
		"text": "Oxygen Maker running = air coming back. Heater running = warmth coming back.\n\nBefore I build one, its bar drains slow. After I build it, if it stops running, the bar drains three times as fast. Like my body got used to it.\n\nDay 1 I had maybe 16 seconds of air without it. Gets worse every day, about 20%.\n\nHealth doesn't come back on its own. Med kit: {use_medkit}. Gives back 45.\n\nRead the little leaflet in the kit properly this time. Turns out I was doing it wrong."},
	{"id": "breakdowns", "title": "Things Break", "unlock": "event:first_break", "lesson": {"id": "steady_hands", "name": "Steady Hands", "effect": "Repair timing windows are 25% wider."},
		"text": "First breakdown. Stand next to it, {interact} opens the repair kit. Every fix is a different little job: a dial, a valve, a splice. Get the timing right and it goes fast. Botch it and my hands shake for a second.\n\nIt fixes itself slowly if I just stand there with the kit open. Slowly. Oxygen Maker and heater are quick jobs, the rest take twice as long.\n\nTwo broken machines close together? One kit, both get fixed.\n\nThe reactor and panels don't break on their own. Neither does anything plugged straight into a panel. Interesting...",
		"notes": [{"unlock": "day:3", "text": "It's getting worse. More checks, higher odds, sometimes three at once. The Oxygen Maker hates me specifically."}, {"unlock": "hazard:Meteorites", "text": "Rocks don't care about any of that. A direct hit breaks anything. Same fix though."}]},
	{"id": "storms", "title": "Dust Storm", "unlock": "hazard:Dust Storm", "lesson": {"id": "storm_brace", "name": "Brace For It", "effect": "Dust storms hurt 40% less."},
		"text": "The wind took everything. Every cable ripped loose, even the one in my hand. Hit me for 25. Panels at half power for 20 seconds after.\n\nThe cables don't plug themselves back in. Air first. Always air first.\n\nNext time I'm bracing against a wall the second the sky goes brown.\n\nTab or RB skips the rover drop-off, by the way, if I'm in a hurry.",
		"diagram": [{"shape": "line", "from": [0.05, 0.2], "to": [0.45, 0.32]}, {"shape": "line", "from": [0.1, 0.5], "to": [0.55, 0.62]}, {"shape": "line", "from": [0.05, 0.8], "to": [0.4, 0.9]}, {"shape": "rect", "pos": [0.62, 0.3], "size": [0.3, 0.4]}]},
	{"id": "flares", "title": "Solar Flare", "unlock": "hazard:Solar Flare", "lesson": {"id": "flare_shield", "name": "Back To The Light", "effect": "Solar flares hurt half as much."},
		"text": "Sky went white. 15 damage, and every running machine fried. Except the reactor, the panels, and whatever was plugged straight into a panel.\n\nUnplugged machines were fine. If I had a Comms Dish running, it would've warned me 8 seconds early. Enough to yank the cables.\n\nNote to self: get the dish. And turn my back to the light."},
	{"id": "death", "title": "Again", "unlock": "death", "lesson": {"id": "deep_breath", "name": "Slow Breaths", "effect": "Air runs out 10% slower."},
		"text": "I don't remember the end. Just the cold, and then the morning light through the hatch, the same morning, like none of it happened.\n\nMy hands are shaking writing this.\n\nWhatever I was carrying is still here. The med kits I used aren't. Whatever got me, I'm writing it down. Not letting it happen twice.\n\nSlow breaths. In for four, out for four. Training stuff. It helps."},
	{"id": "budget", "title": "Power Math", "unlock": "day:2",
		"text": "Did the math on the back of a ration wrapper.\n\nOxygen Maker 20 kW. Heater 20. Comms 15.\n\nOne panel runs air and heat with 10 to spare. Two panels run everything. A storm halves that, so plan for it."},
	{"id": "rhythm", "title": "The Rhythm", "unlock": "day:3",
		"text": "I started timing them. Day 1, something hit about every 100 seconds. It's tightening. By the end it'll be every 35 or so.\n\nAfter a storm there's a quiet stretch. That's for fixing, not wandering."},
	{"id": "omens", "title": "Something Is Coming", "unlock": "day:4",
		"text": "Instruments picked up a debris field drifting our way. The grid hums wrong all day, a low buzz in the walls.\n\nCommander says from tomorrow: rocks, or the power giving out. Maybe both. Maybe more than once. Won't know which, won't know when.\n\nI'll write it down when it happens. If I can."},
	{"id": "meteors", "title": "Rocks From The Sky", "unlock": "hazard:Meteorites", "lesson": {"id": "fire_walk", "name": "Stop, Drop, Roll", "effect": "Burning hurts half as much."},
		"text": "An alarm, then the sky started falling. Red ring on the floor = where it lands. Inner ring shrinks, then impact. GET OUT OF THE RING.\n\nTook one to the head. 15 damage and I could barely walk for a bit. They go for the machines, and they go for ME.\n\nThe craters burn. Walked through one and caught fire: 10 damage over 4 seconds, even after I got out. The wreck outside burns the same way, stay clear of it.\n\nIf one ever hits the reactor... I think the sky goes quiet after that. Hope I never check.",
		"diagram": [{"shape": "circle", "pos": [0.32, 0.55], "r": 0.26}, {"shape": "circle", "pos": [0.32, 0.55], "r": 0.12}, {"shape": "arrow", "from": [0.85, 0.05], "to": [0.4, 0.45]}, {"shape": "label", "pos": [0.78, 0.6], "text": "get out"}]},
	{"id": "outage", "title": "Lights Out", "unlock": "hazard:Power Outage", "lesson": {"id": "breaker_feel", "name": "Feel The Click", "effect": "The breaker's green band is wider."},
		"text": "Everything went dark. Even the stuff wired straight to panels. Air and warmth started dropping immediately.\n\nThe fix is outside. Breaker pole, right of the exit, red beacon flashing. {interact} at the box.\n\nThree switches. Hit {interact} when the marker's in the green. Miss and it bites me and I start over.\n\nAnd it can happen again. Same day, even.",
		"diagram": [{"shape": "rect", "pos": [0.08, 0.25], "size": [0.22, 0.5]}, {"shape": "rect", "pos": [0.39, 0.25], "size": [0.22, 0.5]}, {"shape": "rect", "pos": [0.7, 0.25], "size": [0.22, 0.5]}, {"shape": "label", "pos": [0.5, 0.97], "text": "green = flip"}]},
	{"id": "zone", "title": "In The Zone", "unlock": "event:streak5", "lesson": {"id": "in_the_zone", "name": "In The Zone", "effect": "Repair streaks keep speeding up twice as long."},
		"text": "Five clean hits in a row on a repair today. Didn't even think about it. Click, click, click, and the machine just hummed back to life.\n\nThe trick is to stop rushing. Watch it once, then trust my hands.\n\nThe more I land in a row, the faster it goes. I think there's more speed in there than I've been getting."},
	{"id": "almost", "title": "Almost", "unlock": "day:6",
		"text": "Day six. My suit smells like burnt wiring and old coffee.\n\nI caught myself talking to the Oxygen Maker this morning. Told it good job. It wheezed back. We're friends now.\n\nOne more night after this. Whatever the sky throws, I've seen it before. It's all in here.\n\nOkay. Okay. Let's go."},
	{"id": "last", "title": "Last Night", "unlock": "day:7",
		"text": "If you're reading this and I'm not here: the lander is due at sunrise. Everything I learned is in these pages.\n\nIf I AM here, hi. We made it to the last night.\n\nKeep the air running. Fix things fast. Don't stand in the red."},
	# ---- Prompt 8 disasters
	{"id": "quake", "title": "Marsquake", "unlock": "hazard:Marsquake",
		"text": "The floor jumped. Then again. Then AGAIN. Three shocks, not one.\n\nThe first one shook a machine apart and knocked me off my feet. The others popped cables out of their sockets. Magnetic-locked ones held.\n\nGood news: the ground outside is loose for a while afterwards. I can till hard soil by hand. There's scrap and iron lying around too."},
	{"id": "devil", "title": "The Dust Devil", "unlock": "event:devil",
		"text": "There's a dust devil out there. A huge one. It doesn't go away.\n\nIt PULLS. Get too close and I'm walking against the wind. Closer and it drags me in, shreds the suit and rips things off my belt.\n\nA Grapple Line keeps my feet on the ground. During a dust storm it's even stronger.\n\nStuff it steals isn't gone forever. It drops it somewhere out on the plain."},
	{"id": "frost", "title": "Frost Front", "unlock": "hazard:Frost Front",
		"text": "Everything went pale blue and ice crept across my visor. Warmth fell like a stone. A heat pack or anything WARM in my blood holds it off.\n\nThe frost set the crops back, except WARM strains and anything under a cover.\n\nIt leaves ice shards on the ground. Water, if I melt them."},
	{"id": "surge", "title": "Power Surge", "unlock": "hazard:Power Surge",
		"text": "Three seconds of crackling at the edges of everything, then BANG. The reactor lost a third of its charge and one or two running machines fried.\n\nNever hold a cable when the lights start flickering. Magnetic-locked machines, Reinforced Plates and a Surge Arrestor save me."},
	{"id": "haze", "title": "Perchlorate Haze", "unlock": "hazard:Perchlorate Haze",
		"text": "Yellow, toxic dust. The air goes bad faster than Life Support can scrub it. BREATH or a Filter Mask helps.\n\nIt soured some crops: they picked up BITTER. STEADY plants and covered plots didn't."},
	{"id": "breach", "title": "Hull Breach", "unlock": "hazard:Hull Breach",
		"text": "A crack opened in the floor and started hissing. My air went with it.\n\nFind the glowing crack, stand on it and hold {interact} (or SPACE) until the weld bar fills. It seals itself eventually, but by then I've lost a lot of air."},
	{"id": "static", "title": "Ion Static", "unlock": "hazard:Ion Static",
		"text": "Blue sparks everywhere. Every cable I picked up bit me.\n\nWhile it lasts: hands off the cables. Loose plugs jump out of their sockets every few seconds, so I wait for it to end and then reconnect everything at once."},
	{"id": "stack", "title": "When It Rains", "unlock": "event:stack",
		"text": "There are two kinds of bad days. The BIG ones: dust storms, flares, meteors, blackouts. And the smaller ones: quakes, surges, frost, haze, breaches, static.\n\nToday they came together. A big one and a small one on top.\n\nFrom day three on, that can happen. Deal with whatever kills me fastest first. Usually air."},
	# ---- Field Kit, garden, stations, endless (keep in sync with scripts/autoloads/Field.gd)
	{"id": "kit", "title": "The Field Kit", "unlock": "start",
		"text": "My belt has SIX slots. That's it. Items of the same kind stack in one slot.\n\n1-6, the scroll wheel or {field_next} picks a slot. {field_use} uses it. {field_drop} twice throws one away.\n\nIf the belt is full, the rover won't load new kinds of gear and I can't pick anything up. Use it, combine it at the workbench, or drop it.\n\nWhatever is on the belt at sunset stays with me tomorrow. Machines don't. Machines get rebuilt every morning.\n\nMed kits are separate, on {use_medkit}."},
	{"id": "status", "title": "Status Effects", "unlock": "start",
		"text": "Brews, pods and some gear put effects on me. They show as little tags above the belt with a countdown.\n\nSWIFT faster. WARM, BREATH, MEND top up warmth, air, health. STEADY cuts hazard damage. SPARK recharges the reactor. SIGHT shows when the next hazard hits.\n\nBITTER hurts. DROWSY slows. CHILL steals warmth. VOLATILE doubles everything in a brew and sets me on fire."},
	{"id": "garden", "title": "The Garden", "unlock": "start",
		"text": "Six soil plots outside, right of the airlock past the breaker pole. The crash left me a pouch of two seeds.\n\nStand at a plot with a seed selected: {interact} plants. Three stages to ripe: one every night, or about 100 seconds of daylight. {interact} on a ripe plant: 2 pods + 1 seed.\n\nEvery plant has 2-3 genes. The leaf colours tell me which. A mature neighbour cross-pollinates the seed I harvest.\n\nThe garden is the ONLY thing besides my belt that survives the night. If I die, it goes back to how it was that morning.\n\nThe green book on the shelf is the Garden Log.",
		"diagram": [{"shape": "rect", "pos": [0.05, 0.3], "size": [0.25, 0.4]}, {"shape": "label", "pos": [0.17, 0.85], "text": "SEED"}, {"shape": "arrow", "from": [0.32, 0.5], "to": [0.42, 0.5]}, {"shape": "rect", "pos": [0.44, 0.3], "size": [0.2, 0.4]}, {"shape": "label", "pos": [0.54, 0.85], "text": "3 NIGHTS"}, {"shape": "arrow", "from": [0.66, 0.5], "to": [0.76, 0.5]}, {"shape": "label", "pos": [0.88, 0.5], "text": "2 POD+SEED"}]},
	{"id": "mutation", "title": "Mutations", "unlock": "hazard:Solar Flare",
		"text": "The flare MUTATED some crops. Mutated plants glow.\n\nSeeds I harvest on a flare day mutate far more often. Fertilizer on a ripe plant forces a mutation too.\n\nDust storms knock crops back a stage, unless they're STEADY. Frost spares WARM plants. Haze spares STEADY ones."},
	{"id": "stations", "title": "Back Of The Base", "unlock": "start",
		"text": "Along the back wall: a bookshelf, a workbench and a cauldron.\n\nWORKBENCH\nSelect a slot, {interact} puts it on the bench. Two things, then {field_brew} to craft. It frees a slot, but every craft is taken off TOMORROW's rover (20-120 kg).\n\nCAULDRON\n2-4 ingredients, at least one pod or brew, then {field_brew}. The more times a gene appears, the stronger it gets. Opposites cancel. Water, Meteor Shards, Ice and Regolith change the mix.\n\nBOOKSHELF\nRed: Crafting Manual. Green: Garden Log. Blue: Item Catalogue. Walk along it to pick a book."},
	{"id": "brewing", "title": "Brewing Notes", "unlock": "start",
		"text": "Raw pods give good genes at HALF strength and bad genes at full. Always brew if I can.\n\nA gene once: x1. Twice: x1.5. Three times: x2. Four or more: x2.5.\nWARM cancels CHILL. SWIFT cancels DROWSY. MEND cancels BITTER.\n\nWater Flask: lasts 50% longer.\nMeteor Shard: +0.5 strength, 30% chance it goes VOLATILE.\nIce Shard: removes VOLATILE.\nRegolith: strips bad genes, -25% strength.\n\nA strong brew put back in the pot counts double."},
	{"id": "salvage", "title": "Salvage", "unlock": "start",
		"text": "Mars breaks things, then throws the pieces at my door.\n\nAfter a dust storm, marsquake or dust devil there's scrap, regolith and sometimes loose seeds lying outside. Frost leaves ice shards. Meteor craters leave glowing shards.\n\n{interact} picks things up. It all blows away at dusk.\n\nMost rover gear has a salvage or workbench alternative. The blue book lists where each item comes from."},
	{"id": "shop_rot", "title": "The Supply Sheet", "unlock": "day:2",
		"text": "The core machines are always on the sheet: Solar Panel, Oxygen Maker, Space Heater, Med Kit. Everything else rotates. Seven slots, different every morning.\n\nREROLL redraws the rotating slots. It costs rover weight: 150 kg, then 100 kg more each time that day. Dying doesn't reshuffle anything."},
	{"id": "endless", "title": "Still Here", "unlock": "day:8",
		"text": "Nobody is coming. Or they came and I stayed. Either way, Endless.\n\nEvery morning the radio gives a FORECAST: dust season, cold snap, thin air, solar max, supply shortage, calm sol, growth surge. Plan around it.\n\nIt only gets harder. Machines fail more, hazards come faster, rare gear turns up less. The garden and the workbench are what keep me alive out here."},
	{"id": "splitter", "title": "Splitting Power", "unlock": "item:Solar Splitter",
		"text": "The splitter takes ONE reactor cable and feeds TWO machines with full power each. It only draws the bigger machine's share.\n\nThe catch: if it breaks, both machines go dark, and storms rip its cables out like any other. Magnetic Cables on the machines help."},
]
