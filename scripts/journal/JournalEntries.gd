class_name JournalEntries
## THE FIELD JOURNAL'S CONTENT. Pure data - edit freely, no other code needs to change.
##
## The Encyclopedia is the survivor's own notebook. Nothing in it is "locked": a page simply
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
	# ------------------------------------------------------------------ the basics (sol 1)
	{"id": "goal", "title": "Day One", "unlock": "start",
		"text": "Rescue lands at the end of day 7. Until then my only job is to stay alive.\n\nEvery day goes the same way. In the morning I send a supply request. The rover drops it outside, I build and wire everything, then I hold the base until sunrise.\n\nThree bars matter: AIR, WARMTH and HEALTH. If air or warmth hits zero, health starts falling. If health hits zero, I wake up at the start of the same day.",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.24, 0.32]}, {"shape": "label", "pos": [0.16, 0.85], "text": "Order"},
			{"shape": "arrow", "from": [0.3, 0.46], "to": [0.38, 0.46]},
			{"shape": "rect", "pos": [0.4, 0.3], "size": [0.24, 0.32]}, {"shape": "label", "pos": [0.52, 0.85], "text": "Build"},
			{"shape": "arrow", "from": [0.66, 0.46], "to": [0.74, 0.46]},
			{"shape": "rect", "pos": [0.76, 0.3], "size": [0.2, 0.32], "fill": true}, {"shape": "label", "pos": [0.86, 0.85], "text": "Survive"}]},
	{"id": "journal", "title": "About This Journal", "unlock": "start",
		"text": "I keep this notebook on the bench inside the base. Walk up to it and press {interact} to read it.\n\nI only write down what I have actually seen. New machines, new disasters and anything I learn the hard way go in here as it happens.\n\nThe commander warned me: the longer I'm out here, the worse it gets. When something new hits the base, I come back here first."},
	{"id": "controls", "title": "Controls", "unlock": "start",
		"text": "Move: {move}\nGrab, plug, drop, fix, read: {interact}\nBuild mode: {build_mode}\nNext machine in build mode: {cycle_module}\nRotate a socket: {rotate_port}\nMed kit: {use_medkit}\nPause: {pause_game}\n\nHold {interact} next to a broken machine to repair it.\n\nTab or RB skips the rover drop-off."},
	{"id": "supply", "title": "Supply Requests", "unlock": "start",
		"text": "Every morning I pick what the rover brings. Everything weighs something and the rover has a limit: 2400 kg on day 1, then 600 kg more each day up to 4800 kg on day 5.\n\nWeights: Solar Panel 350, Oxygen Maker 900, Space Heater 700, Comms Dish 450, Med Kit 150.\n\nLimits per request: 2 Solar Panels, 5 Med Kits.\n\nThe base gets rebuilt from scratch each morning, so I order what I need every single day.",
		"diagram": [{"shape": "rect", "pos": [0.05, 0.35], "size": [0.9, 0.25]}, {"shape": "rect", "pos": [0.05, 0.35], "size": [0.58, 0.25], "fill": true},
			{"shape": "label", "pos": [0.34, 0.85], "text": "Used"}, {"shape": "label", "pos": [0.8, 0.85], "text": "Left"}]},
	{"id": "building", "title": "Building", "unlock": "start",
		"text": "Press {build_mode}, aim, and press {interact} to place a machine. Not too close to the reactor, and never in front of the exit.\n\nA placed machine is only a blueprint. I have to stand inside its ring while it builds. If I walk out, the work pauses.\n\nBuild times: Solar Panel 6 s, Oxygen Maker and Space Heater 7 s, Comms Dish 10 s.",
		"diagram": [{"shape": "circle", "pos": [0.5, 0.5], "r": 0.2}, {"shape": "rect", "pos": [0.42, 0.34], "size": [0.16, 0.32], "fill": true},
			{"shape": "label", "pos": [0.5, 0.97], "text": "Stay in the ring"}]},
	{"id": "cables", "title": "Cables", "unlock": "start",
		"text": "Every power output has one cable. Walk up, press {interact} to grab it, carry it to a socket and press {interact} again.\n\nCables stretch as far as I like, but I slow down the farther I pull.\n\nThe reactor's input only takes Solar Panel cables. Every other socket holds one cable. The reactor has 3 outputs, so it runs at most 3 machines.",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.15, 0.88], "text": "Panel"},
			{"shape": "arrow", "from": [0.28, 0.47], "to": [0.38, 0.47]},
			{"shape": "circle", "pos": [0.5, 0.47], "r": 0.1}, {"shape": "label", "pos": [0.5, 0.88], "text": "Reactor"},
			{"shape": "arrow", "from": [0.62, 0.47], "to": [0.72, 0.47]},
			{"shape": "rect", "pos": [0.74, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.85, 0.88], "text": "Machine"}]},
	{"id": "reactor", "title": "The Reactor", "unlock": "start",
		"text": "The reactor makes no power by itself. It collects it from Solar Panels and shares it out.\n\n1 panel: 50 kW\n2 panels: 100 kW\nEach extra panel doubles the output.\n\nMachines on the reactor get power one at a time until it runs out. A machine that doesn't fit stays off.\n\nThe CORE bar drains faster the more power I use. When it's empty, everything on the reactor shuts down.",
		"diagram": [{"shape": "rect", "pos": [0.05, 0.12], "size": [0.2, 0.3]}, {"shape": "rect", "pos": [0.05, 0.56], "size": [0.2, 0.3]},
			{"shape": "arrow", "from": [0.27, 0.27], "to": [0.47, 0.44]}, {"shape": "arrow", "from": [0.27, 0.71], "to": [0.47, 0.54]},
			{"shape": "circle", "pos": [0.62, 0.49], "r": 0.13}, {"shape": "label", "pos": [0.62, 0.57], "text": "100"},
			{"shape": "label", "pos": [0.88, 0.57], "text": "kW"}],
		"notes": [{"unlock": "hazard:Power Outage", "text": "The whole grid went dark today. The reactor's breaker trips and the reactor goes dark. Nothing inside fixes that: the reset is the breaker pole OUTSIDE, right of the exit. See Power Outage."}]},
	{"id": "air", "title": "Air and Warmth", "unlock": "start",
		"text": "A powered Oxygen Maker refills AIR. A powered Space Heater refills WARMTH.\n\nBefore the first one is built, its bar drains slowly. Once it's built, the bar drains three times faster whenever the machine isn't running.\n\nOn day 1, air lasts about 16 seconds with no working Oxygen Maker. Both bars drain 20% faster each day.\n\nHealth never comes back by itself. A Med Kit restores 45 health ({use_medkit}).",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.12], "size": [0.3, 0.3]}, {"shape": "arrow", "from": [0.36, 0.27], "to": [0.6, 0.27]}, {"shape": "label", "pos": [0.8, 0.32], "text": "Air"},
			{"shape": "rect", "pos": [0.04, 0.58], "size": [0.3, 0.3]}, {"shape": "arrow", "from": [0.36, 0.73], "to": [0.6, 0.73]}, {"shape": "label", "pos": [0.8, 0.78], "text": "Warmth"}]},
	{"id": "breakdowns", "title": "Breakdowns", "unlock": "start",
		"text": "Every few seconds, running machines have a chance to break.\n\nTo repair one, stand close and hold {interact}. Oxygen Maker and heater take 2 s, the others 4 s. If I let go, the progress slowly drains.\n\nThe reactor, solar panels and anything plugged straight into a panel don't break by themselves.",
		"diagram": [{"shape": "rect", "pos": [0.32, 0.18], "size": [0.36, 0.56]}, {"shape": "line", "from": [0.38, 0.26], "to": [0.62, 0.66]}, {"shape": "line", "from": [0.62, 0.26], "to": [0.38, 0.66]},
			{"shape": "label", "pos": [0.5, 0.95], "text": "Hold to fix"}],
		"notes": [{"unlock": "day:3", "text": "It's getting worse. Day 1 was a check every 18 s at an 18% chance. By day 7 it'll be every 5 s at 60%, and up to 3 machines at once. The Oxygen Maker breaks a bit more often than the rest."},
			{"unlock": "hazard:Meteorites", "text": "Meteorites ignore all of that. A direct hit breaks ANY machine, even the reactor and the panels. Same repair as usual: stand close and hold {interact}."}]},
	{"id": "storms", "title": "Dust Storms", "unlock": "start",
		"text": "The most common hazard. When one hits:\n\nEvery cable comes loose, even direct solar links and the one in my hand.\nI take 25 damage.\nSolar output is halved for 20 seconds.\n\nCables stay loose after it passes, so I plug everything back in fast. Air first, always.",
		"diagram": [{"shape": "line", "from": [0.05, 0.2], "to": [0.45, 0.32]}, {"shape": "line", "from": [0.1, 0.5], "to": [0.55, 0.62]}, {"shape": "line", "from": [0.05, 0.8], "to": [0.4, 0.9]},
			{"shape": "rect", "pos": [0.62, 0.3], "size": [0.3, 0.4]}, {"shape": "line", "from": [0.62, 0.5], "to": [0.52, 0.72]}]},
	{"id": "flares", "title": "Solar Flares", "unlock": "start",
		"text": "A flare does 15 damage and breaks every running machine, except the reactor, the panels and anything plugged straight into a panel.\n\nUnplugged machines come through untouched. A powered Comms Dish gives me 8 seconds of warning, which is just enough to pull the cables."},

	# ------------------------------------------------------------------ learned on the job
	{"id": "death", "title": "When I Go Down", "unlock": "death",
		"text": "I blacked out and woke up at the start of the same day.\n\nAnything I was still carrying comes back for free on the retry. Med kits I already used don't.\n\nBefore trying again, I read back through this journal. Whatever got me is probably written down in here."},
	{"id": "budget", "title": "Power Budget", "unlock": "day:2",
		"text": "What each machine uses:\n\nOxygen Maker: 20 kW\nSpace Heater: 20 kW\nComms Dish: 15 kW\n\nOne panel (50 kW) runs the Oxygen Maker and the heater with 10 kW to spare. Two panels (100 kW) run everything at once.\n\nA dust storm halves reactor output, so 100 kW becomes 50 until it passes.",
		"diagram": [{"shape": "rect", "pos": [0.12, 0.5], "size": [0.16, 0.4], "fill": true}, {"shape": "label", "pos": [0.2, 0.4], "text": "O2"},
			{"shape": "rect", "pos": [0.42, 0.5], "size": [0.16, 0.4], "fill": true}, {"shape": "label", "pos": [0.5, 0.4], "text": "Heat"},
			{"shape": "rect", "pos": [0.72, 0.6], "size": [0.16, 0.3], "fill": true}, {"shape": "label", "pos": [0.8, 0.5], "text": "Com"},
			{"shape": "line", "from": [0.04, 0.9], "to": [0.96, 0.9]}]},
	{"id": "rhythm", "title": "The Rhythm Out Here", "unlock": "day:3",
		"text": "I timed the hazards. On day 1 something hit about every 100 seconds. Every day that gap shrinks, down to about 35 seconds near the end.\n\nAfter a storm or a flare there is a short quiet stretch. That's when I fix things and reconnect cables, not when I explore.",
		"diagram": [{"shape": "wave", "from": [0.05, 0.5], "to": [0.95, 0.5], "amp": 0.18, "waves": 6},
			{"shape": "label", "pos": [0.15, 0.95], "text": "Day 1"}, {"shape": "label", "pos": [0.85, 0.95], "text": "Day 7"}]},
	{"id": "tips", "title": "Field Notes", "unlock": "day:3",
		"text": "Order 2 panels whenever I can. Doubling is the best deal out here.\n\nPlug the Oxygen Maker straight into a panel. That protects it from flares and random failures.\n\nBuild the heater next to the reactor so storm reconnects are short.\n\nAlways carry a med kit or two. They weigh almost nothing."},
	{"id": "omens", "title": "Something Is Coming", "unlock": "day:4",
		"text": "The instruments picked up a debris field drifting toward Hellas, and the grid has been humming wrong all day.\n\nFrom tomorrow, expect worse: falling rock, maybe the power giving out completely. The commander says at most one of those per day, but I won't know which, or when.\n\nWhen it happens, I write it down here first thing."},
	{"id": "meteors", "title": "Meteorites", "unlock": "hazard:Meteorites",
		"text": "Rocks fell on the base today. An alarm sounds a few seconds before the first one.\n\nEvery rock is marked by a red target ring on the ground. The inner ring shrinks until impact. Get out of the ring.\n\nA direct hit costs 15 health and slows me down for a few seconds.\n\nIf a rock lands on a machine, that machine breaks, even the reactor and the panels.\n\nTHE FIRE\nEvery crater burns for 4 seconds. Stepping in the flames sets me on fire: 10 damage over 4 seconds, even after I step out.\n\nOnly one shower per day at most, and only from day 5 on.",
		"diagram": [{"shape": "circle", "pos": [0.32, 0.55], "r": 0.26}, {"shape": "circle", "pos": [0.32, 0.55], "r": 0.12},
			{"shape": "arrow", "from": [0.85, 0.05], "to": [0.4, 0.45]}, {"shape": "label", "pos": [0.78, 0.6], "text": "4 s fire"},
			{"shape": "label", "pos": [0.78, 0.8], "text": "-10 HP"}]},
	{"id": "outage", "title": "Power Outage", "unlock": "hazard:Power Outage",
		"text": "Everything went dark. The reactor's breaker tripped and took ALL the power with it, even machines plugged straight into a panel. Air and warmth start falling right away.\n\nTHE FIX\nGo outside through the exit. The breaker pole stands right of the door, with its power line running into the wall and its beacon flashing red. Press {interact} at the box on the pole.\n\nThree switches, about one second each. Press {interact} when the marker is inside the green band to throw each switch. Miss one and I take a shock and start over.\n\nIt can happen once per day at most, from day 5 on, and never on the same day as a meteor shower.",
		"diagram": [{"shape": "rect", "pos": [0.08, 0.25], "size": [0.22, 0.5]}, {"shape": "rect", "pos": [0.39, 0.25], "size": [0.22, 0.5]}, {"shape": "rect", "pos": [0.7, 0.25], "size": [0.22, 0.5]},
			{"shape": "rect", "pos": [0.14, 0.3], "size": [0.1, 0.18], "fill": true}, {"shape": "rect", "pos": [0.45, 0.3], "size": [0.1, 0.18], "fill": true}, {"shape": "rect", "pos": [0.76, 0.52], "size": [0.1, 0.18], "fill": true},
			{"shape": "label", "pos": [0.5, 0.97], "text": "1 s each"}]},
]
