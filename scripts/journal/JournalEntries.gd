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
##            {field_use}, {move}, {pause_game} become the player's real keys.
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
		"text": "The hammer is in slot 1 and it never leaves my side. I take it out with {interact}, {cycle_module} flips to the next machine, and {interact} again puts it down.\n\nA new machine is only a frame at first. I have to stay inside the ring while it goes up. If I walk off, the work stops and waits for me.\n\nIf I put something in a stupid place I aim the hammer at it and hold {interact}. Three seconds of swinging and it is back in my hands.\n\nNot too close to the reactor, and never in front of the exit door. I learned that one in training.",
		"diagram": [{"shape": "circle", "pos": [0.5, 0.5], "r": 0.2}, {"shape": "rect", "pos": [0.42, 0.34], "size": [0.16, 0.32], "fill": true}, {"shape": "label", "pos": [0.5, 0.97], "text": "stay in the ring"}]},
	{"id": "cables", "title": "Cables", "unlock": "start",
		"text": "Every output has one cable. Walk up, {interact} to grab it, carry it over, {interact} on a socket. {rotate_port} turns a socket if it's facing the wrong way.\n\nThe cable stretches as far as I want but it drags. The farther I pull, the slower I walk.\n\nPanels feed the reactor. The reactor feeds the machines. Three outputs on the reactor, so three machines, max.\n\nHm. Do the panels HAVE to go through the reactor though?",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.15, 0.88], "text": "Panel"}, {"shape": "arrow", "from": [0.28, 0.47], "to": [0.38, 0.47]}, {"shape": "circle", "pos": [0.5, 0.47], "r": 0.1}, {"shape": "label", "pos": [0.5, 0.88], "text": "Reactor"}, {"shape": "arrow", "from": [0.62, 0.47], "to": [0.72, 0.47]}, {"shape": "rect", "pos": [0.74, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.85, 0.88], "text": "Machine"}]},

	# ---- written as things happen
	{"id": "supply", "title": "The Crate", "unlock": "item:Solar Panel",
		"text": "First crate came in. The rover's got a weight limit: 2400 kg today, 600 more each day, tops out at 4800 on day 5.\n\nPanel 350, Oxygen Maker 900, Heater 700, Comms 450, Med Kit 150. Five kits per order, max. Panels I can take as many as the rover can carry.\n\nEverything gets rebuilt from scratch each morning, don't ask me why the dust does that. So I order what I need. Every day."},
	{"id": "panel_idea", "title": "Panels, Thinking Out Loud", "unlock": "item:Solar Panel",
		"text": "One panel gives the reactor 50 kW. Two gives 100. Each extra one doubles it. That's a good deal.\n\nBut... hm. What if I plugged a machine straight into a panel, skip the reactor entirely? Would that even work?"},
	{"id": "reactor", "title": "The Reactor", "unlock": "item:Solar Panel",
		"text": "The reactor does not make power. It takes what the panels give it and shares it out, one machine at a time, until there is none left. Whatever doesn't fit stays dark.\n\nThere is nothing stored in there. If a panel is plugged in, it runs. If not, it is just a big cold barrel in the middle of my room.",
		"notes": [{"unlock": "hazard:Power Outage", "text": "The breaker tripped today and the reactor went dark with it. Nothing inside fixes that. The pole is OUTSIDE, right of the exit."}]},
	{"id": "air", "title": "Air and Warmth", "unlock": "item:Life Support", "lesson": {"id": "medic", "name": "Read The Leaflet", "effect": "Med kits heal 15 more."},
		"text": "Oxygen Maker running = air coming back. Heater running = warmth coming back.\n\nBefore I build one, its bar drains slow. After I build it, if it stops running, the bar drains three times as fast. Like my body got used to it.\n\nDay 1 I had maybe 16 seconds of air without it. Gets worse every day, about 20%.\n\nHealth doesn't come back on its own. A med kit gives back 45. I keep one on the hotbar.\n\nRead the little leaflet in the kit properly this time. Turns out I was doing it wrong."},
	{"id": "breakdowns", "title": "Things Break", "unlock": "event:first_break", "lesson": {"id": "steady_hands", "name": "Steady Hands", "effect": "Repair timing windows are 25% wider."},
		"text": "First breakdown. Stand next to it, {interact} opens the repair kit. Every fix is a different little job: a dial, a valve, a splice. Get the timing right and it goes fast. Botch it and my hands shake for a second.\n\nIt fixes itself slowly if I just stand there with the kit open. Slowly. Oxygen Maker and heater are quick jobs, the rest take twice as long.\n\nTwo broken machines close together? One kit, both get fixed.\n\nThe reactor and panels don't break on their own. Neither does anything plugged straight into a panel. Interesting...",
		"notes": [{"unlock": "day:3", "text": "It's getting worse. More checks, higher odds, sometimes three at once. The Oxygen Maker hates me specifically."}, {"unlock": "hazard:Meteorites", "text": "Rocks don't care about any of that. A direct hit breaks anything. Same fix though."}]},
	{"id": "storms", "title": "Dust Storm", "unlock": "hazard:Dust Storm", "lesson": {"id": "storm_brace", "name": "Brace For It", "effect": "Dust storms hurt 40% less."},
		"text": "The wind took everything. Every cable ripped loose, even the one in my hand. Hit me for 25. Panels at half power for 20 seconds after.\n\nThe cables don't plug themselves back in. Air first. Always air first.\n\nNext time I'm bracing against a wall the second the sky goes brown.\n\nTab or RB skips the rover drop-off, by the way, if I'm in a hurry.",
		"diagram": [{"shape": "line", "from": [0.05, 0.2], "to": [0.45, 0.32]}, {"shape": "line", "from": [0.1, 0.5], "to": [0.55, 0.62]}, {"shape": "line", "from": [0.05, 0.8], "to": [0.4, 0.9]}, {"shape": "rect", "pos": [0.62, 0.3], "size": [0.3, 0.4]}]},
	{"id": "flares", "title": "Solar Flare", "unlock": "hazard:Solar Flare", "lesson": {"id": "flare_shield", "name": "Back To The Light", "effect": "Solar flares hurt half as much."},
		"text": "Sky went white. It took more than a quarter of my health through the hull, and every running machine fried. Outside it would have been twice that. Except the reactor, the panels, and whatever was plugged straight into a panel.\n\nUnplugged machines were fine. If I had a Comms Dish running, it would've warned me 8 seconds early. Enough to yank the cables.\n\nNote to self: get the dish. And turn my back to the light."},
	{"id": "death", "title": "Again", "unlock": "death", "lesson": {"id": "deep_breath", "name": "Slow Breaths", "effect": "Air runs out 10% slower."},
		"text": "I don't remember the end. Just the cold, and then the morning light through the hatch, the same morning, like none of it happened.\n\nMy hands are shaking writing this.\n\nWhatever I was carrying is still here. The med kits I used aren't. Whatever got me, I'm writing it down. Not letting it happen twice.\n\nSlow breaths. In for four, out for four. Training stuff. It helps."},
	{"id": "budget", "title": "Power Math", "unlock": "day:2",
		"text": "Did the math on the back of a ration wrapper.\n\nOxygen Maker 20 kW. Heater 20. Comms 15.\n\nOne panel runs air and heat with 10 to spare. Two panels run everything. A storm halves that, so plan for it."},
	{"id": "rhythm", "title": "The Rhythm", "unlock": "day:3",
		"text": "I started timing them. Day 1, something hit about every 100 seconds. It's tightening. By the end it'll be every 35 or so.\n\nAfter a storm there's a quiet stretch. That's for fixing, not wandering."},
	{"id": "omens", "title": "Something Is Coming", "unlock": "day:4",
		"text": "Instruments picked up a debris field drifting our way. The grid hums wrong all day, a low buzz in the walls.\n\nCommander says from tomorrow: rocks, or the power giving out. Maybe both. Maybe more than once. Won't know which, won't know when.\n\nI'll write it down when it happens. If I can."},
	{"id": "meteors", "title": "Rocks From The Sky", "unlock": "hazard:Meteorites", "lesson": {"id": "fire_walk", "name": "Stop, Drop, Roll", "effect": "Burning hurts half as much."},
		"text": "An alarm, then the sky started falling. Red ring on the floor = where it lands. Inner ring shrinks, then impact. GET OUT OF THE RING.\n\nTook one to the head. Nearly half my health, and I could barely walk for a bit. They go for the machines, and they go for ME.\n\nThe craters burn. Walked through one and caught fire: four seconds of it, a quarter of my health, even after I got out. The wreck outside burns the same way, stay clear of it.\n\nIf one ever hits the reactor... I think the sky goes quiet after that. Hope I never check.",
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
		"text": "The floor jumped. Then again. Then AGAIN. Three shocks, not one.\n\nEvery one of them shook a machine apart and popped cables out of their sockets. Magnetic-locked ones held. I was running when the second one hit and it threw me across the room. When I stood still for the third it only rattled my teeth.\n\nGood news: the ground outside is loose for a while afterwards. I can till hard soil by hand. There's scrap and iron lying around too."},
	{"id": "devil", "title": "The Dust Devil", "unlock": "event:devil",
		"text": "There's a dust devil out there. A huge one. It doesn't go away.\n\nIt PULLS. Get too close and I'm walking against the wind. Closer and it drags me in, shreds the suit and rips things off my belt.\n\nA Grapple Line keeps my feet on the ground. During a dust storm it's even stronger.\n\nStuff it steals isn't gone forever. It drops it somewhere out on the plain."},
	{"id": "frost", "title": "Frost Front", "unlock": "hazard:Frost Front",
		"text": "Everything went pale blue and ice crept across my visor. Ten seconds and I couldn't feel my hands. The only warm place left was right next to the running heater, so that is where I stood. A heat pack or anything WARM in my blood holds it off too.\n\nThe frost set the crops back, except WARM strains and anything under a cover.\n\nIt leaves ice shards on the ground. Water, if I melt them."},
	{"id": "surge", "title": "Power Surge", "unlock": "hazard:Power Surge",
		"text": "Five seconds of crackling at the edges of everything, then BANG. Every machine that was running fried at once, and I was leaning on one of them. I woke up on the floor.\n\nWhen the lights flicker: drop the cable, pull whatever plugs I can reach, get away from the machines. What isn't running doesn't fry. Magnetic-locked machines, Reinforced Plates and a Surge Arrestor save me."},
	{"id": "haze", "title": "Perchlorate Haze", "unlock": "hazard:Perchlorate Haze",
		"text": "Yellow clouds rolled in today, and the air went bad faster than the Oxygen Maker could clean it. Right next to it I could still breathe, two steps away I couldn't. A Filter Mask helps. So does eating a Puffleaf."},
	{"id": "breach", "title": "Hull Breach", "unlock": "hazard:Hull Breach",
		"text": "A hole tore open in the back wall and my air went straight out of it. I had maybe ten seconds.\n\nThe suit points me at the leak. Get to the wall, hold {interact} (or SPACE) until the plate is welded on. It does not close by itself. Nobody is coming to do it for me."},
	{"id": "static", "title": "Ion Static", "unlock": "hazard:Ion Static",
		"text": "Lightning everywhere I looked, inside the base. Every cable I picked up bit me, and so did every machine I walked too close to.\n\nWhile it lasts: hands off the cables, stay in the middle of the floor. Plugs jump out of their sockets one after the other, so I wait for it to end and then reconnect everything at once. Fast."},
	{"id": "stack", "title": "When It Rains", "unlock": "event:stack",
		"text": "There are two kinds of bad days. The BIG ones: dust storms, flares, meteors, blackouts. And the smaller ones: quakes, surges, frost, haze, breaches, static.\n\nToday they came together. A big one and a small one on top.\n\nFrom day three on, that can happen. Deal with whatever kills me fastest first. Usually air."},
	# ---- Field Kit, garden, stations, endless (keep in sync with scripts/autoloads/Field.gd)
	{"id": "kit", "title": "The Field Kit", "unlock": "start",
		"text": "I keep the things I need most on my hotbar. Six slots, that is all I get. Keys 1-6 or the scroll wheel pick one, {field_use} uses it, and {field_drop} twice throws one away.\n\nEverything else goes in the bag. Press TAB or click INV next to the hotbar, then click things to move them. If the hotbar is full, new stuff goes in the bag by itself.\n\nI get to keep both overnight. The machines I have to put up again every morning."},
	{"id": "status", "title": "Status Effects", "unlock": "event:effect",
		"text": "Some of the things I eat, drink or use keep working for a while. A little tag above the hotbar tells me what it is and how many seconds are left."},
	{"id": "garden", "title": "The Garden", "unlock": "event:garden",
		"text": "I am growing food on Mars. My mother would not believe it.\n\nFirst I need a HOE: Sticks and an Iron Nodule at the workshop. Then I go outside, take it out with {interact}, pick a spot and hold {interact} until the bed is dug. Three beds is all I can look after. If I want one somewhere else I fill an empty one in the same way.\n\nI stand by the dirt and press {interact} to plant a seed, and that is all it needs. If I plant in the morning it is ready before dark.\n\nPicking it gives me two plants and the seed back. I can eat them as they are, but they work better as a brew.",
		"diagram": [{"shape": "rect", "pos": [0.05, 0.3], "size": [0.25, 0.4]}, {"shape": "label", "pos": [0.17, 0.85], "text": "SEED"}, {"shape": "arrow", "from": [0.32, 0.5], "to": [0.42, 0.5]}, {"shape": "rect", "pos": [0.44, 0.3], "size": [0.2, 0.4]}, {"shape": "label", "pos": [0.54, 0.85], "text": "GROWS"}, {"shape": "arrow", "from": [0.66, 0.5], "to": [0.76, 0.5]}, {"shape": "label", "pos": [0.88, 0.5], "text": "2 PLANTS + SEED"}]},
	{"id": "mutation", "title": "Bad Weather, Bad Garden", "unlock": "hazard:Solar Flare",
		"text": "Bad weather is hard on the garden. Storms, frost and meteors all knock the plants back a bit.\n\nA Crop Cover takes the first two hits. Iron Caps do not mind storms and Ember Peppers do not mind the cold."},
	{"id": "stations", "title": "Workshop & Lab", "unlock": "item:Workshop",
		"text": "Two tables and a chest I can order from the rover. None of them need a cable, so I just put them down and use them.\n\nI walk up, press {interact}, and everything I own is on the left. Two things go on the table and something new comes out. The recipes are on the right as pictures. If I click one I have the parts for, it lays itself out.\n\nThe WORKSHOP makes tools and parts. The LAB makes drinks out of my plants. The CHEST holds whatever I can't carry, and it is all still in there the next day."},
	{"id": "brewing", "title": "Brewing Notes", "unlock": "event:lab",
		"text": "I have been trying things out in the lab.\n\nTwo of the same plant make a stronger drink. Three or four are stronger again. Different plants together do a bit of both.\n\nWater, ice and brine make it last longer. A Meteor Shard or Sulfur Crust makes it hit harder."},
	{"id": "salvage", "title": "Salvage", "unlock": "event:salvage",
		"text": "Mars breaks things, then leaves the pieces outside my door.\n\nAfter a dust storm, marsquake or dust devil there's scrap and regolith lying around outside, sometimes seeds. Frost leaves ice shards, meteors leave glowing shards.\n\nWalk over and press {interact} to pick things up. Whatever I leave out there blows away at dusk.\n\nEvery item's page in this book says where it comes from."},
	{"id": "shop_rot", "title": "The Supply Sheet", "unlock": "day:2",
		"text": "The supply sheet grows as the week goes on.\n\nThe basics are always there: Solar Panel, Oxygen Maker, Space Heater, Med Kit. Every morning one or two new things get added and stay: the Workshop and Sticks on day 2, Comms on day 3, the Lab on day 4, and so on.\n\nA NEW tag marks what showed up today. The weight limit goes up every day, so I can afford a bit more each morning."},
	{"id": "endless", "title": "Still Here", "unlock": "day:8",
		"text": "Nobody is coming this time. I just have to see how long I last.\n\nEvery morning the radio gives a FORECAST: dust season, cold snap, thin air, solar max, supply shortage, calm day, growth surge. Plan around it.\n\nIt only gets harder. Machines fail more, hazards come faster, rare gear turns up less. The garden and the workbench are what keep me alive out here."},
	{"id": "splitter", "title": "Splitting Power", "unlock": "item:Solar Splitter",
		"text": "The splitter takes ONE reactor cable and feeds TWO machines with full power each. It only draws the bigger machine's share.\n\nThe catch: if it breaks, both machines go dark, and storms rip its cables out like any other. Magnetic Cables on the machines help."},
]
