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
The tanker itself also passes in front of the decoration, which otherwise is in
front of everything on the island.

**How long frames last.** `SectionPlayer` counts a frame's time from the moment
the last frame gave way, or from its own first showing if it sets a new pace.
The original's real speed hasn't been measured. To change the speed of
everything, change `Timebase`. To change only how frames count, change
`countedFrom` in `SectionPlayer`.

**No gap between acts.** When a scene is over, the next act begins in the same
update. While a new scene is still loading, the last picture of Johnny stays.
The same is done during the pause after the last scene.

**All files are checked at the start.** `GameFiles` unpacks and reads everything
once. Damaged files are found before the show begins, and nothing can fail later.

**Limits for bad data.** Unpacked size, picture size and nesting have a cap, the
number of rounds per update is fixed, and a scene is ended after 15 minutes or
when nothing has moved for 90 seconds.

**A date that jumps far back.** The story waits when the date goes back a day or
two. If it goes back further, the clock had been wrong, and the story carries on
from the new date instead of waiting for the old one to come round again.

**Random numbers are our own.** Swift doesn't promise the same results from
version to version, and tests need the same show for the same seed. The sea has
its own series, so it doesn't influence what scenes do.

**Which scenes keep the raft.** Only MARY 5 draws a whole raft, so only there the
standing one goes. MARY 4 and WALKSTUF 2 draw loose boards next to it and need
it. WALKSTUF 2 isn't chosen on days without a raft. This follows from what the
scripts draw. Nobody has compared it with the original on screen.

**How long a session is.** Three to six scenes and a closing one, about three
minutes. People who watched the original remember a special event about every
five minutes, which is a memory and not a measurement. Longer sessions have a
price: the island stays put for a session, and the more scenes there are, the
less often a place other than the usual one suits them all. The chance of a
chapter is set per session, so that the story keeps its pace. To change this,
change `openers` in `SessionPlanner` and the chance in `chapterToPlay`.
