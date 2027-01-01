# Choices that aren't obvious

**Everything is drawn anew at every update.** A lasting background is copied,
then the sea, then what runs. Nothing has to be cleaned up behind a moving
figure.

**A frame is worked out once.** The first time a frame is shown, its cues are
turned into a list of strokes with their pictures, clipping and position already
looked up. While the frame stays on, that list is drawn again. Loading, sounds
and random times therefore happen exactly once.

**Copies into the background take only the section's own strokes.** The script
instruction names a rectangle. Copying all that's visible in it would also
freeze waves and other figures that happen to be there. Waves, the raft and the
decoration stay behind what scripts have added, such as the side of the tanker.

**How long frames last.** `SectionPlayer` counts a frame's time from the moment
the last frame gave way, or from its own first showing if it sets a new pace.
BUILDING 1 as a whole takes as long as in a recording of the original on Windows
3.1, to within about 1%. On Windows XP the original ran slower, with updates of
62.5 ms, and that isn't imitated. To change the speed of everything, change
`Timebase`. To change only how frames count, change `countedFrom` in
`SectionPlayer`.

**No gap between acts.** When a scene is over, the next act begins in the same
update. While a new scene is still loading, the last picture of Johnny stays.
After the last scene the wipe begins at once, over that picture.

**All files are checked at the start.** `GameFiles` unpacks and reads everything
once. Damaged files are found before the show begins, and nothing can fail later.

**Limits for bad data.** Unpacked size, picture size and nesting have a cap, the
number of rounds per update is fixed, and a scene is ended after 15 minutes or
when nothing has moved for 90 seconds.

**A date that jumps far back.** The story waits when the date goes back a day or
two. If it goes back further, the clock had been wrong, and the story carries on
from the new date instead of waiting for the old one to come round again.

**Blending the dithering.** The artwork mixes shades from checkerboards of two of
its 16 colors. Blending works on the finished picture, so it needs to know
nothing about sprites. It takes at least two by three alternating pixels, because
two by two also occur where a thin diagonal line crosses a plain area. The colors
are averaged as light, which is what the eye does with the checkerboard.

**Random numbers are our own.** Swift doesn't promise the same results from
version to version, and tests need the same show for the same seed. The sea has
its own series, so it doesn't influence what scenes do.

**Which scenes keep the raft.** Only MARY 5 draws a whole raft, so only there the
standing one goes. MARY 4 and WALKSTUF 2 draw loose boards next to it and need
it. WALKSTUF 2 isn't chosen on days without a raft. This follows from what the
scripts draw. For MARY 4 and MARY 5 two recordings of the story show the same.

**How long a session is.** Three to fifteen scenes and a closing one, about five
minutes on average. In recordings of the original, sessions lasted from about
one to ten minutes, and two that were timed on Windows 3.1 took 5:15 and 5:28.
The chance of a chapter is set per session. To change the length, change
`openers` in `SessionPlanner` and the chance in `chapterToPlay`.

**Tide and place are settled first.** With so many scenes, one would nearly
always need high tide, and one the usual place. The scenes are therefore chosen
to suit them. If all that fit were on lately, one of them comes again.

**No decoration in the session with the big ship.** VISITOR 3 passes in front of
the island, and the decoration is drawn last. A recording at Christmas shows two
sessions with the tree and then the ship's session without it, from its start.
A recording at Halloween shows the same: no pumpkin in the ship's session from
its start, and one in every other session of the eight hours.

**The open sea stays still.** The description lists whitecaps that swell and
drift and white dots near the horizon, and up to 0.4.0 the engine drew them. Four
recordings of the original show neither, on Windows 3.1 and later, by day and by
night, at high and at low tide. Only the waves around the island move, so only
those are drawn. Sprites 18 to 29 of `BACKGRND.BMP` are left unused.

**How many clouds.** In 53 sessions of the original about one in five had none
and more than half had one. The most was about four. All three sizes were as
common, and none was cut off by the edge of the picture.

**Where the island is.** Measured by the top left of the leaves in 84 sessions of
two recordings. In 46 it was in the same place, 20 pixels below the one that the
reference pictures show and scripts are drawn for. In 7 it was 272 pixels to the
left of that and 10 lower, which is where the scenes drawn on the left belong. In
the other 31 it was up to 220 pixels to the left, never to the right, and between
20 above and 102 below the place in the reference pictures. Low tide was seen 7
times, 6 of them in the usual place and once on the left. Other recordings show it
elsewhere too, by day and by night, so it can come with any place.

**Fishing at low tide.** He fishes on both sides at low tide in at least four
sessions of the original, so those scenes don't need high tide. The two where a
shark or a big fish comes ashore still do. He also fishes on the right with the
island in its usual place, where the line runs off the edge of the picture.

**Where the island is in the story.** Two recordings of all eleven days agree
that it is in its usual place on days 1, 2, 6 and 7. On day 4 it was 57 and 73
pixels below the reference place, on day 5 once 72 below, and on day 8 it was 3
and 70 pixels to the left, at different heights. So the date and the invitation
to it change height only, and the farewell can be anywhere but far left.
The pictures of every day, and the size of the raft, are the same as here.

**When a story day begins.** Viewers of the original report on
johnny-castaway.com that a new day of the story began at the "start of day" hour
of its settings, not at midnight, and that a day's scene had to be seen before
the next one came. So a story day begins with daylight here, at 9 unless the
settings say otherwise. Holidays still go by the date.

**A start isn't always the same.** The opening picture always comes first. In
three recordings an ordinary session follows, and in one the chapter of the day.
That fits a chance per session, so the chance stays. On iPhone and iPad people
watch for minutes, so there `playsChapterFirst` puts the chapter of a new day
first, and the date is always by night.

**How a session ends.** The original doesn't fade. Black closes in as a circle or
a rectangle from the middle, from the right, or in steps from a corner. It takes
0.4 seconds for the circle on Windows 3.1, and a tenth or less for the others. It
stays black for 0.3 to 1.8 seconds, mostly around 0.7, and the next session is
there at once. The opening picture stays for 3.6 seconds and ends with the circle.
Files of our own can have a scene called TITLE in its place: part 1 in full, part 2
for people who have seen it. The empty island on iPhone and iPad opens with one.

**How fast he walks.** One picture every 122 ms over 35 pictures on Windows 3.1,
and 126 ms over 62 in a recording from a later Windows. Counted like a script
frame of 7 ticks it comes to 126 ms. It was 110 ms before.

**Which sounds play when.** In a recording with sound, each
sound was told apart by its loudness and pitch over time. The two coconut scenes,
fishing on both sides and the start of the fire play the same sounds in the same
order as here. Where nothing is left to chance, they come mostly within 0.3
seconds of each other, and never more than 0.7 apart.

**The crab's day.** Our own island isn't part of the original, so its scenes don't
go by chance. The day is as long as Johnny's, six hours and two of night by the same
clock, and has a morning, midday, afternoon, evening and night with their own light.
Each of them has many sessions, and what the crab hasn't done for longest comes first.
At night it sleeps, and gets up for a moment in each session. If the next session suits
the place where the island is, it goes on there without a wipe. Between two parts of
the day the light changes within half a minute while the crab is busy. The picture is
then a pattern of the two skies, and the palette goes along with it.

The crab keeps Johnny's pace. Played by themselves, 47 of Johnny's scenes take 28
seconds in the middle, and he walks 45 dots in a second. The crab's were drawn at less
than half of that, so `quicken` in Scripts/make-sample.py leaves out every other frame,
or every third where animals are the show. Only its sleep keeps its time.

At night the palette is darker, which would make a fire dark too. So sprites in
`FIRE.BMP` glow: they and what's near them get steps of a second, warmer palette. The
original has no file by that name, and its pictures stay as they are.

Ships, whales and shooting stars are in `FAR.BMP` and `FARFIRE.BMP`. The engine draws
those only where neither the island nor a decoration is, so a whale goes by behind the
New Year lanterns while the crab stays in front of them.

Decorations are drawn behind the crab, because it spends its day in front of where
they stand. In the original they are drawn last, over Johnny. The crab also keeps
clear of the trunk where it goes from behind the palm to the front, so it has its own
place `d`, 19 dots further right than Johnny's.
