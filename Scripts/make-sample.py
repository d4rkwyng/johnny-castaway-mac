#!/usr/bin/env python3
"""Draws the crab's island that the iPhone and iPad app shows until someone adds the game files.

    python3 Scripts/make-sample.py [output folder]      (needs Pillow and NumPy)

Writes SAMPLE.MAP and SAMPLE.001, in the layout that the engine reads, and a few sounds. By
default they go to ios/JohnnyCastaway/Sample. Everything in them is drawn and computed here.
Nothing is copied or traced from the 1992 screensaver, and its castaway isn't in it.

The engine decides where the island, the waves and the decorations go and when each scene plays.
So the pictures below are drawn at their place in the full 640 x 480 picture and cut out there.
"""
import functools
import math
import pathlib
import random
import struct
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 640, 480
HERE = pathlib.Path(__file__).resolve().parent
OUT = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent / "ios/JohnnyCastaway/Sample"

# 16 plain colors, as pictures had them in 1992. 0 is see-through, and the engine wants black at 5.
NAVY, GREEN, TEAL, RED, BLACK, BROWN, SILVER, GRAY = range(1, 9)
BLUE, LIME, CYAN, ROSE, PINK, YELLOW, WHITE = range(9, 16)
PALETTE = ["FF00FF", "0000A8", "00A800", "00A8A8", "A80000", "000000", "A8A800", "D4D4D4", "808080",
           "0000FF", "00FF00", "00FFFF", "FF0000", "A800A8", "FFFF00", "FFFFFF"]

YY, XX = np.mgrid[0:H, 0:W]


# --- Drawing -------------------------------------------------------------------------------------

def layer():
    return np.zeros((H, W), np.uint8)


def mix(first, second):
    """Every other dot in another color, the way 16-color pictures made more colors."""
    return np.where((XX + YY) % 2, first, second).astype(np.uint8)


def ramp(value, colors):
    """Shades 0 to 1 along a row of colors, with a step of alternating dots between each two."""
    level = np.clip(np.round(np.broadcast_to(value, (H, W)) * (len(colors) - 1) * 2), 0, (len(colors) - 1) * 2).astype(int)
    index = level // 2 + (level % 2) * ((XX + YY) % 2)
    return np.array(colors, np.uint8)[index]


@functools.lru_cache(maxsize=None)
def noise(seed, wide, tall):
    """Soft random hills, 0 to 1, about so wide and tall."""
    grid = np.random.default_rng(seed).random((int(H / tall) + 3, int(W / wide) + 3))
    sides = []
    for length, size, count in ((H, tall, grid.shape[0]), (W, wide, grid.shape[1])):
        place = np.arange(length) / size
        cell = place.astype(int)
        part = place - cell
        part = part * part * (3 - 2 * part)
        side = np.zeros((length, count))
        side[np.arange(length), cell], side[np.arange(length), cell + 1] = 1 - part, part
        sides.append(side)
    return sides[0] @ grid @ sides[1].T


def rough(seed, wide, tall):
    return noise(seed, wide, tall) * 0.6 + noise(seed + 1, wide / 3, tall / 2) * 0.28 + noise(seed + 2, wide / 9, tall / 4) * 0.12


def shape(kind, points, **options):
    picture = Image.new("L", (W, H))
    getattr(ImageDraw.Draw(picture), kind)(points, fill=1, **options)
    return np.array(picture, bool)


def blob(points):
    """A closed shape with round corners through the points."""
    points = [np.array(p, float) for p in points]
    outline = []
    for index in range(len(points)):
        before, here, after = points[index - 1], points[index], points[(index + 1) % len(points)]
        outline += [tuple(p) for p in curve((before + here) / 2, here, (here + after) / 2, 8)]
    return shape("polygon", outline)


def paint(target, mask, color, outline=None):
    if outline is not None:
        wide = mask.copy()
        wide[1:] |= mask[:-1]
        wide[:-1] |= mask[1:]
        wide[:, 1:] |= mask[:, :-1]
        wide[:, :-1] |= mask[:, 1:]
        target[wide] = outline[wide] if isinstance(outline, np.ndarray) else outline
    target[mask] = color[mask] if isinstance(color, np.ndarray) else color


def curve(p0, p1, p2, count=40):
    t = np.linspace(0, 1, count)[:, None]
    p0, p1, p2 = map(np.array, (p0, p1, p2))
    return (1 - t) ** 2 * p0 + 2 * t * (1 - t) * p1 + t ** 2 * p2


def cut(picture, x, y, right=W, bottom=H):
    """The part of a picture from a corner on, as small as it can be."""
    part = picture[y:bottom, x:right]
    rows, columns = np.nonzero(part)
    return part[:rows.max() + 1, :columns.max() + 1] if len(rows) else np.zeros((1, 1), np.uint8)


def trim(picture):
    rows, columns = np.nonzero(picture)
    return picture[rows.min():rows.max() + 1, columns.min():columns.max() + 1]


# --- Sky and sea ---------------------------------------------------------------------------------

HORIZON = 190


def backdrop(seed, haze, far, patches, front):
    """A flat sky, mist on the horizon, and a sea of large flat patches with torn edges.

    `far` are the bands under the horizon. `patches` are (color, seed, width, height, from, to).
    """
    picture = np.full((H, W), CYAN, np.uint8)
    top = HORIZON - 4 - 15 * rough(seed, 90, 30)[0]
    picture[(YY > top) & (YY < HORIZON)] = mix(haze, CYAN)[(YY > top) & (YY < HORIZON)]
    top = HORIZON - 1 - 6 * rough(seed + 5, 60, 30)[0]
    picture[(YY > top) & (YY < HORIZON)] = haze
    picture[HORIZON:] = BLUE
    edge = np.full(W, HORIZON, float)
    for number, (color, depth) in enumerate(far):
        after = edge + depth * (0.45 + 1.1 * rough(seed + 10 + number, 110, 40)[number * 40])
        band = (YY >= edge) & (YY < after)
        paint(picture, band, color)
        # Pieces of each band float loose below it.
        loose = (YY >= after) & (YY < after + depth * 1.3) & (rough(seed + 20 + number, 80, 9) > 0.57)
        paint(picture, loose, color)
        edge = after
    for color, number, wide, tall, start, end in patches:
        # Bending the pattern makes the patches curl like currents.
        bend = ((noise(number + 50, 150, 60) - 0.5) * 46).astype(int)
        value = rough(number, wide, tall)[np.clip(YY + bend, 0, H - 1), XX]
        middle, half = (start + end) / 2, (end - start) / 2
        fade = np.clip(1 - ((YY - middle) / half) ** 2, 0, 1) ** 0.4
        paint(picture, (YY > edge) & (value * fade > 0.54), color)
    for color, y, depth in front:
        paint(picture, YY > y + depth * (rough(seed + 40 + y, 100, 40)[y] - 0.5) * 2, color)
        paint(picture, (YY > y - depth) & (rough(seed + 41 + y, 70, 10) > 0.6), color)
    return picture


def sunrise(picture):
    """The first light: a low sun with a glow around it."""
    away = np.hypot(XX - 118, (YY - HORIZON + 14) * 1.5)
    clear = (YY < HORIZON) & (picture == CYAN)
    paint(picture, clear & (away + rough(71, 60, 14) * 30 < 120), mix(CYAN, WHITE))
    paint(picture, clear & (away + rough(72, 50, 12) * 24 < 74), mix(WHITE, YELLOW))
    paint(picture, (away < 24) & (YY < HORIZON), WHITE, YELLOW)
    picture[HORIZON:][(away < 25)[HORIZON:]] = picture[HORIZON + 1, 300]
    return sunlit(picture, 118, WHITE, YELLOW)


def sunset(picture):
    """The sky in bands of red and gold, and half a sun."""
    height = (HORIZON - YY + (rough(75, 130, 16) - 0.5) * 26) / HORIZON
    for limit, color in ((2, mix(CYAN, BLUE)), (0.86, CYAN), (0.66, mix(CYAN, SILVER)), (0.5, mix(SILVER, YELLOW)), (0.36, YELLOW),
                         (0.24, mix(YELLOW, ROSE)), (0.1, ROSE)):
        area = (YY < HORIZON) & (height < limit)
        paint(picture, area, color)
    streaks = (YY < HORIZON - 12) & (YY > 60) & (rough(78, 150, 7) > 0.62)
    paint(picture, streaks, mix(PINK, SILVER))
    paint(picture, streaks & (YY > 110), mix(PINK, ROSE))
    away = np.hypot(XX - 150, YY - HORIZON + 2)
    paint(picture, (away < 46) & (YY < HORIZON), YELLOW)
    paint(picture, (away < 34) & (YY < HORIZON), mix(WHITE, YELLOW), WHITE)
    return sunlit(picture, 150, YELLOW, ROSE)


def late(picture):
    """Afternoon: the sun is on its way down, and the sky below it has gone yellow."""
    height = (HORIZON - YY + (rough(75, 130, 16) - 0.5) * 26) / HORIZON
    for limit, color in ((0.62, mix(CYAN, WHITE)), (0.42, mix(SILVER, WHITE)), (0.24, mix(WHITE, YELLOW)), (0.08, YELLOW)):
        paint(picture, (YY < HORIZON) & (height < limit), color)
    away = np.hypot(XX - 150, YY - HORIZON + 40)
    paint(picture, (away < 46) & (YY < HORIZON), YELLOW)
    paint(picture, away < 34, mix(WHITE, YELLOW), WHITE)
    return sunlit(picture, 146, WHITE, YELLOW)


def dusk(picture):
    """The sun is gone. Some red is left, and the first stars are out."""
    return darkened(picture, ((2, NAVY), (0.84, mix(NAVY, BLUE)), (0.62, mix(NAVY, PINK)), (0.42, PINK), (0.26, mix(PINK, ROSE)), (0.1, mix(ROSE, YELLOW))), 0.62)


def dawn(picture):
    """Before the sun: the stars go out from below."""
    return darkened(picture, ((2, NAVY), (0.86, mix(NAVY, BLUE)), (0.66, BLUE), (0.48, mix(BLUE, SILVER)), (0.3, mix(CYAN, SILVER)), (0.12, mix(WHITE, YELLOW))), 0.72)


def darkened(picture, bands, stars):
    height = (HORIZON - YY + (rough(75, 130, 16) - 0.5) * 26) / HORIZON
    for limit, color in bands:
        paint(picture, (YY < HORIZON) & (height < limit), color)
    dark = night()
    paint(picture, (YY < HORIZON) & (height > stars) & (dark == WHITE), WHITE)
    sea = YY >= HORIZON
    paint(picture, sea & (picture == NAVY), BLACK)
    paint(picture, sea & (picture != BLACK), mix(NAVY, BLUE))
    paint(picture, sea & (rough(31, 130, 16) > 0.5), NAVY)
    return picture


def sunlit(picture, middle, bright, dim):
    """The sun's way on the water."""
    dice, y = random.Random(middle), HORIZON + 2
    while y < 330:
        near = (y - HORIZON) / (H - HORIZON)
        for _ in range(3):
            x, wide = middle + dice.gauss(0, 7 + 26 * near), 5 + dice.random() * (8 + 34 * near)
            tall = 1 + 3 * near
            paint(picture, shape("polygon", [(x - wide, y), (x, y - tall), (x + wide, y), (x, y + tall)]) & (YY > HORIZON), dice.choice([bright, bright, dim]))
        y += 4 + int(near * 12)
    return picture


def night():
    dice = random.Random(9)
    picture = np.full((H, W), NAVY, np.uint8)
    for number in range(75):
        x, y = dice.randrange(W), int(dice.random() ** 1.3 * (HORIZON - 8))
        picture[y, x] = dice.choice([WHITE, SILVER, SILVER, CYAN])
        if number % 9 == 0:
            picture[y, max(0, x - 1):x + 2] = WHITE
            picture[max(0, y - 1):y + 2, x] = WHITE
    moon = shape("ellipse", (84, 30, 136, 82)) & ~shape("ellipse", (100, 24, 148, 72))
    paint(picture, moon, mix(WHITE, YELLOW))  # Not the color of a cloud, or it grows on one that's in front of it.
    paint(picture, moon & (rough(4, 14, 12) > 0.52), mix(SILVER, YELLOW))
    picture[HORIZON:] = mix(BLACK, NAVY)[HORIZON:]
    paint(picture, (YY > HORIZON + 8) & (rough(31, 130, 16) > 0.47), BLACK)
    paint(picture, YY > 330 + 60 * rough(33, 90, 30)[0], BLACK)
    # Moonlight, broken up by the swell.
    y = HORIZON + 1
    while y < H:
        near = (y - HORIZON) / (H - HORIZON)
        for _ in range(3 + int(near * 3)):
            wide = int(5 + dice.random() * (9 + 42 * near))
            x = 110 + dice.gauss(0, 5 + 30 * near)
            tall = 1.5 + 4.5 * near
            points = [(x - wide, y), (x - wide * 0.3, y - tall * dice.random()), (x + wide * 0.2, y - tall),
                      (x + wide, y), (x + wide * 0.4, y + tall * 0.5), (x - wide * 0.4, y + tall * 0.4)]
            paint(picture, shape("polygon", points) & (YY > HORIZON), dice.choice([WHITE, WHITE, SILVER, BLUE]))
        y += 3 + int(near * 7)
    return picture


# --- Clouds --------------------------------------------------------------------------------------

def cloud(width, height, seed, tail):
    """A heap of round puffs with a flat, torn underside and streaks trailing off to one side."""
    dice = random.Random(seed)
    picture = layer()
    left, base = 150, 100 + height
    wobble = rough(seed, 22, 16)
    puffs = []
    for row, (count, size) in enumerate([(5, 0.62), (6, 0.5), (7, 0.36)]):
        for index in range(count):
            share = (index + 0.5) / count
            hill = math.sin(math.pi * (share * 0.86 + 0.07)) ** 0.8
            radius = height * size * (0.75 + 0.4 * dice.random()) * (0.55 + 0.45 * hill)
            y = base - height * [0.62, 0.36, 0.14][row] * hill
            puffs.append((row, left + share * width, y, radius * max(1.15, width / height / 3.1), radius * 0.8))
    for row, x, y, wide, tall in sorted(puffs, key=lambda p: (p[0], dice.random())):
        reach = np.hypot((XX - x) / wide, (YY - y) / tall) + (wobble - 0.5) * 0.55
        puff = (reach < 1) & (YY < base)
        paint(picture, puff, WHITE, SILVER)
        side = -1 if tail == "right" else 1
        dark = (YY - y) / tall * 0.75 + side * (XX - x) / wide * 0.45 + (rough(seed + 7, 16, 7) - 0.5) * 1.1
        paint(picture, puff & (dark > 0.5), mix(SILVER, WHITE))
        paint(picture, puff & (dark > 0.86), SILVER)
    # The underside, torn by the wind.
    under = rough(seed + 9, 46, 30)[60]
    picture[YY > base - 1 - height * 0.2 * under] = 0
    lower = (picture > 0) & ~np.roll(picture > 0, -2, 0)
    paint(picture, lower, mix(SILVER, WHITE))
    for number in range(5):
        y = base - height * (0.1 + 0.13 * number + 0.05 * dice.random())
        start, end = left + width * 0.66, left + width * (1.32 - 0.09 * number + 0.1 * dice.random())
        if tail == "left":
            start, end = left + width - (start - left), left + width - (end - left)
        share = (XX - start) / (end - start)
        thick = height * 0.085 * np.clip(1 - share, 0, 1) * np.clip(share * 3.5, 0, 1) * (0.4 + 1.3 * rough(seed + 20 + number, 26, 30)[number * 30])
        streak = (share > 0) & (share < 1) & (np.abs(YY - y - 3 * np.sin(XX / 31 + number)) < thick)
        paint(picture, streak, WHITE)
        paint(picture, streak & ~np.roll(streak, -1, 0), SILVER)
        thin = streak & (share > 0.7)
        picture[thin & ((XX + YY) % 2 == 0)] = 0
    return trim(picture)


# --- The island ----------------------------------------------------------------------------------

def dune(points, seed, crest):
    """Pale sand with sunny patches, darker and wet toward the front."""
    picture = layer()
    mound = blob(points)
    rows = np.where(mound.any(0), mound.argmax(0), H)
    ends = H - np.where(mound.any(0), mound[::-1].argmax(0), 0)
    depth = (YY - rows) / np.maximum(1, ends - rows)
    waves = rough(seed, 95, 13)
    paint(picture, mound, mix(SILVER, YELLOW))
    paint(picture, mound & (waves + depth * 0.4 > 0.66), mix(WHITE, YELLOW))
    paint(picture, mound & (np.abs(depth - crest - (waves - 0.5) * 0.5) < 0.13), mix(WHITE, YELLOW))
    paint(picture, mound & (depth + (rough(seed + 4, 70, 9) - 0.5) * 0.7 > 0.74), mix(SILVER, BROWN))
    paint(picture, mound & (YY > ends - 3), BROWN)
    paint(picture, mound & (YY > ends - 2), mix(BROWN, BLACK))
    paint(picture, mound & (YY < rows + 1), mix(WHITE, YELLOW))
    return picture


# A dune with the palm, and at its left a smaller, lower patch of sand.
DUNE = [(338, 312), (370, 295), (408, 283), (460, 279), (514, 280), (558, 290), (589, 304), (594, 318), (574, 331), (524, 340),
        (464, 343), (410, 340), (366, 332)]
PATCH = [(283, 318), (298, 309), (326, 303), (362, 300), (398, 304), (408, 318), (388, 330), (346, 333), (306, 329)]


@functools.lru_cache(maxsize=None)
def land():
    return blob(DUNE) | blob(PATCH)


def sand():
    picture, dune_, patch = layer(), blob(DUNE), blob(PATCH)
    cream, pale, olive, edge = mix(WHITE, YELLOW), mix(SILVER, YELLOW), mix(SILVER, BROWN), mix(YELLOW, BROWN)
    wobble = (noise(31, 46, 10) - 0.5) * 9

    def spot(x, y, wide, tall, lean=0.0, uneven=0.02):
        return np.hypot((XX - x) / wide, (YY - y - (XX - x) * lean) / tall) + wobble * uneven < 1

    # The patch is sunny on top and shaded toward the dune and the water.
    paint(picture, patch, edge)
    paint(picture, patch & spot(330, 314, 46, 10, -0.02), pale)
    paint(picture, patch & spot(322, 312, 27, 5, -0.04), cream)
    # The dune begins behind it and comes down in front of it. The side toward the patch is in the shade.
    front = dune_ & ~(patch & (XX < 352 + (YY - 303) * 1.5 + wobble))
    paint(picture, front, olive)
    paint(picture, front & spot(500, 304, 142, 36, 0.07), edge)
    paint(picture, front & spot(506, 303, 132, 34, 0.07), pale)
    paint(picture, front & spot(512, 304, 108, 27, 0.05), cream)
    paint(picture, front & spot(546, 312, 26, 5, 0.03), WHITE)
    # Wet along the water.
    ground = land()
    paint(picture, ground & ~moved(ground, 0, -3) & (YY > 318), olive)
    paint(picture, ground & ~moved(ground, 0, -2) & (YY > 318), BROWN)
    paint(picture, ground & ~moved(ground, 0, 1), edge)
    return picture


def shore():
    """The sand that low tide lays bare. It has the same two parts."""
    picture = dune([(330, 312), (440, 302), (584, 302), (620, 318), (631, 336), (606, 354), (540, 364), (450, 368), (380, 364), (336, 350)], 21, 0.5)
    lower = dune([(248, 335), (262, 319), (296, 306), (350, 304), (396, 320), (392, 344), (350, 356), (296, 353), (262, 346)], 23, 0.5)
    picture = np.where(lower > 0, lower, picture)
    picture[YY < 303] = 0
    picture[land()] = 0
    return picture


def low_rock():
    picture = layer()
    rock = blob([(150, 353), (156, 337), (170, 329), (186, 332), (200, 330), (213, 343), (217, 355), (184, 360)])
    light = (XX - 152) / 80 + (YY - 330) / 44 + (rough(8, 14, 9) - 0.5)
    paint(picture, rock, ramp(light * 0.6 + 0.1, [SILVER, GRAY, GRAY, BLACK]), mix(BLACK, GRAY))
    paint(picture, rock & (YY > 349) & (rough(9, 12, 8) > 0.45), mix(GREEN, BLACK))
    return picture


def away_from(ground):
    """How far every dot is from some ground. Up and down counts almost double, because the sea is seen from the side."""
    inside = ground & np.roll(ground, 1, 0) & np.roll(ground, -1, 0) & np.roll(ground, 1, 1) & np.roll(ground, -1, 1)
    rows, columns = np.nonzero(ground & ~inside)
    result = np.full((H, W), 99.0)
    for y, x in zip(rows, columns):
        part = slice(max(0, y - 24), y + 24), slice(max(0, x - 44), x + 44)
        result[part] = np.minimum(result[part], np.hypot((XX[part] - x) / 1.9, YY[part] - y))
    return np.where(ground, 0, result)


def ring(ground, phase, top):
    """Thin lines of surf around the front of an island, in one of three stages."""
    picture = layer()
    rows, columns = np.nonzero(ground)
    x0, y0, x1, y1 = columns.min(), rows.min(), columns.max(), rows.max()
    angle = np.arctan2((YY - (y0 + y1) / 2) / (y1 - y0), (XX - (x0 + x1) / 2) / (x1 - x0))
    uneven = (noise(60 + phase, 70, 60) - 0.5) * 3
    far = away_from(ground)
    for number, (grow, color) in enumerate([(1, NAVY), (3, WHITE), (6, NAVY), (9, WHITE), (13, NAVY)]):
        near = far < grow + [0, 1.5, 3][phase] + uneven
        line = near & ~(np.roll(near, -1, 0) & np.roll(near, 1, 0) & np.roll(near, 2, 1) & np.roll(near, -2, 1))
        gap = np.sin(angle * (5 + number * 2) + number * 1.9 + phase * 0.8) > -0.95 + number * 0.27
        paint(picture, line & gap & (YY >= top) & ~ground, color)
    return picture


TRUNK = curve((467, 300), (474, 232), (464, 154))


def trunk():
    """Thick, almost straight, and in rings, each a little wider at its top than the next one's foot."""
    picture = layer()

    def half(index):
        return 11.5 - index * 0.1 + (1.5 if index < 2 else 0)

    bark = [RED, mix(RED, ROSE), mix(ROSE, SILVER), mix(ROSE, SILVER), SILVER, mix(SILVER, GRAY)]
    for first in range(0, len(TRUNK) - 1, 4):
        last = min(first + 4, len(TRUNK) - 1)
        (x0, y0), (x1, y1) = TRUNK[first], TRUNK[last]
        low, high = half(first) - 1, half(last) + 1
        ring_ = shape("polygon", [(x0 - low, y0), (x0, y0 + 2), (x0 + low, y0), (x1 + high, y1), (x1 - high, y1)])
        paint(picture, ring_, BLACK, BLACK)
        part = np.clip((XX - x0 + low) / (2 * low) * len(bark), 0, len(bark) - 1).astype(int)
        for number, color in enumerate(bark):
            paint(picture, ring_ & (part == number), color)
        # A few cracks in the bark, on the shaded side.
        y = (y0 + y1) / 2
        paint(picture, shape("line", [(x0 - low * 0.5, y + 2), (x0 - low * 0.5 + 2, y - 2)]), BLACK)
    return picture


FRONDS = [  # tip, bend, width, upper half, lower half, rib. The ones at the back come first.
    ((438, 204), (436, 154), 13, (GREEN, BLACK), (GREEN, BLACK), GREEN),
    ((496, 202), (498, 154), 13, (GREEN, BLACK), (GREEN, BLACK), GREEN),
    ((398, 198), (410, 152), 16, (GREEN, GRAY), (GREEN, BLACK), GRAY),
    ((536, 196), (524, 152), 16, (GREEN, GRAY), (GREEN, BLACK), GRAY),
    ((379, 180), (404, 130), 21, (GREEN, GRAY), (GREEN, GREEN), BROWN),
    ((553, 178), (528, 128), 21, (LIME, LIME), (GREEN, LIME), YELLOW),
    ((476, 186), (492, 144), 15, (GREEN, GREEN), (GREEN, BLACK), LIME),
    ((416, 202), (424, 134), 20, (GREEN, LIME), (GREEN, GRAY), RED),
    ((516, 200), (512, 132), 20, (LIME, LIME), (GREEN, LIME), YELLOW),
    ((446, 184), (442, 140), 15, (GREEN, LIME), (GREEN, GREEN), YELLOW),
    ((488, 174), (487, 142), 10, (GREEN, LIME), (GREEN, GREEN), YELLOW),
    ((465, 176), (471, 146), 9, (LIME, LIME), (GREEN, LIME), YELLOW),
]


NUTS = [(455, 178), (486, 175), (471, 181)]


def crown():
    """A round roof of broad leaves, with teeth along their lower edges."""
    picture = layer()
    heart_ = (465, 139)
    paint(picture, shape("ellipse", (428, 130, 504, 168)), mix(GREEN, BLACK))  # The dark inside.
    for number, (tip, bend, full, upper, lower, rib) in enumerate(FRONDS):
        if number == 7:  # The nuts hang behind the leaves in front.
            for x, y in NUTS:
                paint(picture, shape("ellipse", (x - 8, y - 8, x + 8, y + 8)), ramp((XX - x + YY - y + 14) / 26, [ROSE, RED, RED, BLACK]), BLACK)
                picture[y - 4:y - 2, x - 4:x - 1] = YELLOW
        spine = curve(heart_, bend, tip, 61)
        way = np.gradient(spine, axis=0)
        across = np.stack([-way[:, 1], way[:, 0]], 1) / np.hypot(*way.T)[:, None]
        if tip[0] > heart_[0]:
            across = -across
        # across now points to the outside, away from the trunk.
        for side, color in ((-1, lower), (1, upper)):
            edge = []
            for index in range(0, 61, 2):
                share = index / 60
                wide = full * min(1, share * 2.6 + 0.3) * (1 - share ** 4)
                tooth = (index % 12) / 12
                if side < 0:
                    wide *= 1.25 - 0.7 * tooth
                    ahead = min(60, index + 7 - index % 12 // 2)
                else:
                    wide *= 0.62 - (0.16 * tooth if share > 0.35 else 0)
                    ahead = index
                edge.append(tuple(spine[ahead] - across[index] * side * -1 * wide))
            half = shape("polygon", [tuple(p) for p in spine] + edge[::-1])
            paint(picture, half, mix(*color), mix(NAVY, GREEN))
        for (x0, y0), (x1, y1) in zip(spine[2:-3], spine[3:-2]):
            paint(picture, shape("line", [(x0, y0), (x1, y1)]), rib)
    return picture


def shadow():
    """Where the crown keeps the sun off the sand. Every other dot stays sand."""
    picture = layer()
    dark = np.zeros((H, W), bool)
    for x, y in [(406, 303), (418, 312), (440, 317), (452, 311), (478, 318), (494, 312), (518, 309), (520, 299), (492, 293), (444, 293), (420, 296)]:
        way, reach = np.array((x - 466, y - 304)), math.hypot(x - 466, (y - 304) * 2)
        side = np.array((-way[1] * 2, way[0] / 2)) / max(1, reach) * 11
        middle = np.array((466, 304)) + way * 0.6
        dark |= shape("polygon", [(466, 304), tuple(middle + side), (x, y), tuple(middle - side)])
    dark |= shape("ellipse", (438, 296, 494, 312))
    picture[dark & ((XX + YY) % 2 == 0)] = GRAY
    return picture


def driftwood(stage):
    """A pile of driftwood on the shore. It grows as the days go by."""
    picture = layer()
    logs = [((566, 324), (634, 319), 5), ((574, 330), (624, 333), 4), ((578, 316), (638, 309), 4), ((588, 309), (622, 303), 4), ((584, 325), (606, 296), 3)]
    for (x0, y0), (x1, y1), thick in logs[:stage]:
        log = shape("polygon", [(x0, y0 - thick), (x1, y1 - thick + 1), (x1 + 2, y1), (x1, y1 + thick - 1), (x0, y0 + thick)])
        middle = y0 + (y1 - y0) * (XX - x0) / (x1 - x0)
        paint(picture, log, ramp((YY - middle + thick) / (2 * thick) + (rough(stage, 18, 3) - 0.5) * 0.5, [SILVER, BROWN, RED, BLACK]), BLACK)
        paint(picture, shape("ellipse", (x0 - 3, y0 - thick, x0 + 3, y0 + thick)), BROWN, BLACK)
        paint(picture, shape("ellipse", (x0 - 1, y0 - thick + 2, x0 + 1, y0 + thick - 2)), YELLOW)
    branch = shape("line", [(600, 318), (609, 306), (615, 304)], width=2)
    paint(picture, branch, RED, BLACK)
    return picture


# --- Decorations ---------------------------------------------------------------------------------

# The engine puts these in front of the island and the crab passes in front of them, so they stand well back on the sand.

def pumpkin():
    picture = layer()
    for x0, x1 in [(414, 434), (436, 456), (423, 447)]:
        paint(picture, shape("ellipse", (x0, 304, x1, 325)), ramp((XX - 412) / 48, [YELLOW, ROSE, ROSE, RED]), BLACK)
    paint(picture, shape("polygon", [(432, 304), (438, 304), (442, 298), (437, 298)]), GREEN, BLACK)
    for points in [[(424, 313), (431, 313), (428, 308)], [(439, 313), (446, 313), (442, 308)],
                   [(423, 316), (447, 316), (441, 322), (435, 319), (429, 322)]]:
        paint(picture, shape("polygon", points), YELLOW, BLACK)
    return picture


def clovers():
    picture = layer()
    for x, y in [(392, 300), (408, 296), (424, 304), (380, 307)]:
        paint(picture, shape("line", [(x, y), (x + 2, y + 10)], width=2), GREEN)
        for dx, dy in [(-4, 0), (4, 0), (0, -5)]:
            paint(picture, shape("ellipse", (x + dx - 4, y + dy - 4, x + dx + 3, y + dy + 3)),
                  ramp((dx + 5) / 12, [LIME, GREEN]), BLACK)
    return picture


def fir():
    picture = layer()
    paint(picture, shape("rectangle", (422, 305, 428, 312)), BROWN, BLACK)
    for y, half in [(306, 19), (297, 15), (288, 11)]:
        tier = shape("polygon", [(425 - half, y), (425 + half, y), (425, y - 15)])
        paint(picture, tier, ramp((XX - 425 + half) / (2.4 * half), [LIME, GREEN, GREEN, TEAL]), BLACK)
    for x, y, color in [(415, 303, ROSE), (426, 301, YELLOW), (435, 303, CYAN), (420, 293, CYAN), (430, 292, ROSE), (424, 284, YELLOW)]:
        paint(picture, shape("ellipse", (x - 2, y - 2, x + 2, y + 2)), color, BLACK)
    paint(picture, shape("polygon", [(425, 267), (428, 272), (434, 272), (429, 276), (431, 281), (425, 278), (419, 281), (421, 276), (416, 272), (422, 272)]), YELLOW, BLACK)
    return picture


def lanterns():
    """Paper lanterns between the palm and a pole, for New Year."""
    picture = layer()
    paint(picture, shape("rectangle", (380, 206, 383, 296)), ramp(0.5, [BROWN, RED]), BLACK)
    line = curve((382, 208), (424, 262), (468, 226), 60)
    for (x0, y0), (x1, y1) in zip(line, line[1:]):
        paint(picture, shape("line", [(x0, y0), (x1, y1)]), BLACK)
    for index, color in zip((9, 22, 35, 48), (ROSE, YELLOW, LIME, CYAN)):
        x, y = line[index]
        paint(picture, shape("ellipse", (x - 8, y + 3, x + 8, y + 20)), ramp((XX - x + 8) / 20, [WHITE, color, color]), BLACK)
        paint(picture, shape("rectangle", (x - 3, y + 1, x + 3, y + 3)), BROWN, BLACK)
    return picture


# --- Who comes by --------------------------------------------------------------------------------

SPRITES = [np.zeros((1, 1), np.uint8)]  # 0 is empty
ANCHORS = [(0, 0)]


def add(picture, x, y):
    """Keeps a picture. The point it is placed by, such as its feet or its waterline, is at x, y."""
    rows, columns = np.nonzero(picture)
    SPRITES.append(trim(picture))
    ANCHORS.append((x - columns.min(), y - rows.min()))
    return len(SPRITES) - 1


def at(number, x, y, mirrored=False):
    left, top = ANCHORS[number]
    if mirrored:
        left = SPRITES[number].shape[1] - left
    return number, round(x - left), round(y - top), mirrored


def bottle(tilt, dry=False):
    glass = Image.new("L", (80, 80))
    draw = ImageDraw.Draw(glass)
    draw.rounded_rectangle((8, 31, 46, 49), radius=6, fill=1)
    draw.polygon([(44, 32), (54, 37), (54, 43), (44, 48)], fill=1)
    draw.rectangle((53, 36, 62, 44), fill=1)
    draw.rounded_rectangle((15, 36, 38, 44), radius=2, fill=2)
    draw.line((22, 36, 22, 44), fill=4)
    draw.rectangle((62, 37, 67, 43), fill=3)
    draw.line((12, 33, 42, 33), fill=5)
    glass = np.array(glass.rotate(tilt, Image.Resampling.NEAREST))
    area = np.zeros((H, W), np.uint8)
    area[100:180, 100:180] = glass
    picture = layer()
    paint(picture, area > 0, ramp((YY - 128) / 26, [LIME, GREEN, TEAL]), BLACK)
    paint(picture, area == 2, mix(WHITE, YELLOW))
    paint(picture, area == 4, RED)
    paint(picture, area == 5, WHITE)
    paint(picture, area == 3, mix(BROWN, RED))
    if dry:
        return add(picture, 138, 148)
    picture[146:] = 0
    for y, first, last, gap in ((146, 104, 172, 11), (149, 112, 164, 9)):
        paint(picture, shape("line", [(first, y), (last, y)]) & ((XX + tilt) % gap < gap - 4), WHITE)
    return add(picture, 138, 146)


def gull_flying(wing):
    picture = layer()
    far = [(212, 168), (222, 180), (224, 204), (216, 216)][wing]
    near = [(188, 160), (176, 178), (178, 208), (190, 222)][wing]
    paint(picture, blob([(196, 193), (212, 192), (far[0] + 4, far[1]), (far[0] - 5, far[1] - 1)]), mix(SILVER, GRAY), BLACK)
    paint(picture, shape("polygon", [(180, 194), (166, 190), (164, 194), (168, 199), (182, 199)]), mix(SILVER, WHITE), BLACK)
    paint(picture, blob([(176, 196), (186, 190), (206, 189), (221, 192), (218, 200), (200, 205), (184, 202)]), WHITE, BLACK)
    paint(picture, shape("ellipse", (212, 184, 225, 196)), WHITE, BLACK)
    paint(picture, shape("polygon", [(225, 189), (235, 192), (225, 194)]), YELLOW, BLACK)
    picture[196:197, 208:220] = WHITE
    picture[188:190, 219:221] = BLACK
    lower = blob([(184, 202), (200, 204), (214, 197), (208, 202), (190, 204)])
    paint(picture, lower, mix(SILVER, WHITE))
    middle = (near[0] * 0.45 + 200 * 0.55 - 3, near[1] * 0.5 + 97)
    feather = shape("polygon", [(191, 195), (210, 195), (middle[0] + 14, middle[1]), (near[0] + 2, near[1]), (near[0] - 4, near[1] + 1), (middle[0] - 5, middle[1])])
    paint(picture, feather, mix(SILVER, WHITE), BLACK)
    reach = np.hypot(XX - 200, YY - 195)
    paint(picture, feather & (reach > 24), GRAY)
    paint(picture, feather & (reach > 30), BLACK)
    return add(picture, 200, 200)


def gull_standing(pose):
    """Feet at 200, 200. Poses: ahead, back, down, preen, call, left foot, right foot."""
    picture = layer()
    feet = {"left foot": (-5, 3), "right foot": (3, -4)}.get(pose, (-1, 2))
    for number, foot in enumerate(feet):
        knee = (199 + number * 4, 190)
        paint(picture, shape("line", [knee, (199 + foot + number * 3, 199)]), BROWN)
        paint(picture, shape("line", [(199 + foot + number * 3, 199), (203 + foot + number * 3, 199)]), BROWN)
    paint(picture, shape("polygon", [(186, 182), (174, 187), (175, 190), (190, 190)]), BLACK)
    paint(picture, blob([(180, 184), (188, 176), (202, 173), (213, 177), (212, 186), (202, 191), (188, 190)]), WHITE, BLACK)
    paint(picture, blob([(180, 184), (190, 176), (205, 177), (206, 183), (194, 188), (182, 188)]), mix(SILVER, GRAY))
    paint(picture, shape("line", [(182, 188), (195, 188), (206, 182)]), GRAY)
    if pose == "down":
        neck, head, beak = [(206, 178), (214, 180), (220, 190), (213, 190)], (218, 191), [(221, 194), (224, 201), (217, 196)]
    elif pose == "preen":
        neck, head, beak = [(202, 175), (212, 176), (210, 167), (202, 168)], (203, 170), [(198, 171), (190, 177), (199, 175)]
    elif pose == "back":
        neck, head, beak = [(204, 176), (213, 178), (213, 165), (206, 165)], (209, 163), [(203, 161), (193, 164), (203, 166)]
    elif pose == "reach":
        neck, head, beak = [(205, 177), (213, 180), (222, 180), (213, 171)], (220, 176), [(225, 175), (235, 180), (224, 180)]
    elif pose == "peek":  # Over an edge, and back at it.
        neck, head, beak = [(206, 174), (212, 184), (224, 192), (226, 182)], (227, 187), [(228, 191), (234, 199), (224, 193)]
    elif pose == "gulp":
        neck, head, beak = [(203, 176), (213, 178), (213, 163), (205, 163)], (209, 160), [(212, 154), (219, 146), (216, 158)]
    elif pose == "call":
        neck, head, beak = [(204, 176), (213, 178), (215, 165), (208, 165)], (212, 162), [(217, 158), (227, 151), (220, 161), (229, 160), (217, 165)]
    else:
        neck, head, beak = [(204, 176), (213, 178), (215, 165), (208, 165)], (212, 163), [(218, 161), (228, 164), (218, 166)]
    paint(picture, shape("polygon", beak), YELLOW, BLACK)
    paint(picture, shape("ellipse", (head[0] - 6, head[1] - 6, head[0] + 6, head[1] + 5)), WHITE, BLACK)
    paint(picture, shape("polygon", neck), WHITE)
    for x0, y0, x1, y1 in ((*neck[1], *neck[2]), (*neck[0], *neck[3])):
        paint(picture, shape("line", [(x0, y0), (x1, y1)]), SILVER)
    eye = {"back": -2, "preen": -2, "peek": -3}.get(pose, 2)
    picture[head[1] - 2:head[1], head[0] + eye:head[0] + eye + 2] = BLACK
    return add(picture, 200, 200)


def claw_at(picture, hand, side, tilt=0, colors=(YELLOW, ROSE, RED)):
    """An open claw at the end of an arm. tilt: how far its tips lean to the right, in degrees."""
    pale, full, deep = colors
    sine, cosine = math.sin(math.radians(tilt)), math.cos(math.radians(tilt))
    put = lambda *points: [(hand[0] + x * cosine - y * sine, hand[1] + x * sine + y * cosine) for x, y in points]
    claw = blob(put((-6, -1), (-5, -8), (1, -11), (6, -7), (6, 0)))
    paint(picture, claw, ramp((XX - hand[0] + YY - hand[1] + 14) / 20, [pale, full, full, deep]), BLACK)
    # The gap between its pincers. One can see through it.
    wide = -side * 2
    paint(picture, shape("polygon", put((-side, -3), (wide - 4, -13), (wide + 4, -13))) & claw, deep)
    picture[shape("polygon", put((-side, -5), (wide - 3, -13), (wide + 3, -13)))] = 0


def claw_over(side, tilt):
    """Only the claw, to lay over what it holds."""
    picture = layer()
    claw_at(picture, (200, 199), side, tilt)
    return add(picture, 200, 199)


def arm_to(side, x, y, low=0):
    """His arm to a place from his feet, without the claw. low: how far he is in the sand."""
    picture = layer()
    bent = max(3, 15 - math.hypot(x - side * 12, y + 13) * 0.35)  # An arm has a length, so it bends less the farther it goes.
    elbow = (200 + (side * 12 + x) / 2 + side * bent, 199 + (y - 13) / 2 + bent * 0.35)
    paint(picture, shape("line", [(200 + side * 12, 186), elbow, (200 + x, 199 + y)], width=3), RED, BLACK)
    picture[200 - low:] = 0
    return add(picture, 200, 199)


def crab_picture(step, claws=0, look=(0, 0), stalk=0, lids=0, lady=False, hands=(False, False)):
    """step: 0 stands, 1 and 2 walk. claws: 0 low, 1 one up, 2 the other up, 3 both, or how high the left and the right one are,
    less than 0 in the sand. look: where its eyes are turned. stalk: how far they're put out.
    lids: 1 half down, 2 down, 3 in anger. hands: whether his left and his right claw hold something. Then those arms aren't here."""
    picture, eyes = layer(), 168 - stalk
    pale, full, deep = (WHITE, PINK, PINK) if lady else (YELLOW, ROSE, RED)
    ups = claws if isinstance(claws, tuple) else tuple(11 if claws & bit else 0 for bit in (2, 1))
    for side in (-1, 1):
        for leg in (2, 1, 0):  # The hind ones first. Each goes up to its knee, and down to a dark tip.
            lifted = step and (leg + step + (side > 0)) % 2
            lift, swing = (4, 2) if lifted else (0, -1 if step else 0)
            knee = (200 + side * (17 + leg * 5), 190 - leg * 2 - lift)
            foot = (knee[0] + side * (3 + leg + swing), 199 - leg - lift)
            limb = shape("line", [(200 + side * 10, 191 - leg), knee], width=2) | shape("line", [knee, foot], width=2)
            paint(picture, limb, full if leg == 0 else deep, BLACK)
            paint(picture, shape("line", [(foot[0] + (knee[0] - foot[0]) * 0.35, foot[1] + (knee[1] - foot[1]) * 0.35), foot], width=2), deep if leg == 0 else BLACK)
            paint(picture, shape("line", [foot, foot]), BLACK)
        up, grip = ups[side > 0], hands[side > 0]
        elbow, hand = (200 + side * 20, 183 - up * 0.4), (200 + side * 22, 176 - up)
        hangs = not grip and (up < 0 or lady and not up)  # Hers hang down when she doesn't need them, and so do his in the sand.
        if hangs:
            elbow, hand = (200 + side * 22, 184), (200 + side * 27, 188 - max(up, -5))
        if not grip:
            paint(picture, shape("line", [(200 + side * 12, 186), elbow, hand], width=3), deep, BLACK)
        if grip:
            pass  # It has a picture of its own.
        elif hangs:
            claw = blob([(hand[0] - 5, hand[1]), (hand[0] - 5, hand[1] + 6), (hand[0], hand[1] + 10), (hand[0] + 5, hand[1] + 6), (hand[0] + 5, hand[1])])
            paint(picture, claw, ramp((XX - hand[0] + YY - hand[1] + 14) / 20, [pale, full, full, deep]), BLACK)
            paint(picture, shape("line", [(hand[0], hand[1] + 5), (hand[0] - side, hand[1] + 10)]), BLACK)
        else:
            claw_at(picture, hand, side, 0, (pale, full, deep))
        paint(picture, shape("line", [(200 + side * 4, 183), (200 + side * 5, eyes + 6)], width=2), deep)
    paint(picture, blob([(181, 188), (187, 180), (200, 177), (213, 180), (219, 188), (211, 195), (200, 197), (189, 195)]),
          ramp((YY - 178) / 19 + (XX - 200) / 90, [full, full, full, deep]), BLACK)
    paint(picture, shape("line", [(190, 183), (199, 180)]), pale)
    mouth = [(197, 191), (206, 189)] if lady else [(194, 193), (197, 190), (203, 190), (206, 193)] if lids == 3 else [(195, 192), (205, 192)]
    paint(picture, shape("line", mouth), BLACK)
    for x, y in ((188, 187), (212, 187), (200, 185)):
        picture[y:y + 2, x:x + 2] = RED
    for side in (-1, 1):
        x = 200 + side * 5
        paint(picture, shape("ellipse", (x - 3, eyes, x + 3, eyes + 7)), full if lids == 2 else WHITE, BLACK)
        if lids == 2:
            paint(picture, shape("line", [(x - 2, eyes + 5), (x + 2, eyes + 5)]), BLACK)
        else:
            picture[eyes + 3 + look[1]:eyes + 5 + look[1], x + look[0]:x + 2 + look[0]] = BLACK
        if lids == 1:
            paint(picture, shape("ellipse", (x - 2, eyes + 1, x + 2, eyes + 6)) & (YY < eyes + 4), full)
        if lids == 3:
            paint(picture, shape("polygon", [(x + side * 4, eyes - 2), (x - side * 4, eyes - 2), (x - side * 4, eyes + 4)]), full)
            paint(picture, shape("line", [(x + side * 5, eyes - 2), (x - side * 4, eyes + 4)], width=2), BLACK)
        if lady:
            paint(picture, shape("line", [(x + side * 3, eyes + 1), (x + side * 6, eyes - 2)]) | shape("line", [(x + side, eyes), (x + side * 2, eyes - 4)]), BLACK)
    if lady:  # A flower beside her eyes.
        for turn in range(5):
            x, y = 215 + 3.4 * math.cos(turn * 1.257), 179 + 3 * math.sin(turn * 1.257)
            paint(picture, shape("ellipse", (x - 1.6, y - 1.6, x + 1.6, y + 1.6)), WHITE)
        paint(picture, shape("rectangle", (214, 178, 216, 180)), YELLOW)
    return picture


def crab_sprite(step, claws, look, stalk, lids, low, lady, sandy=True, hands=(False, False)):
    """On the sand. low: how far it has let itself down into it."""
    picture = np.roll(crab_picture(step, claws, look, stalk, lids, lady, hands), low, 0)
    picture[200:] = 0
    if low:
        picture[200:] = 0
        dice = random.Random(low)
        for _ in range(low * 4 if sandy else 0):
            x, y = 200 + dice.gauss(0, 15), 200 - abs(dice.gauss(0, 1.6))
            paint(picture, shape("rectangle", (x, y, x + 1, y)), dice.choice([YELLOW, WHITE, BROWN]))
    return add(picture, 200, 199)


def crab_in(deep, claws, look, stroke, lady=False, lids=0, hands=(False, False)):
    """In the water, down to where its eyes just show."""
    picture = np.roll(crab_picture(stroke % 2, claws, look, 2, lids or int(lady), lady, hands), deep, 0)
    picture[199:] = 0
    if deep:
        wet = np.nonzero(picture[196:199].any(0))[0]
        first, last = (wet.min() - 6, wet.max() + 6) if len(wet) else (190, 210)
        paint(picture, shape("line", [(first, 199), (last, 199)]) & ((XX + stroke * 4) % 11 < 7), WHITE)
        paint(picture, shape("line", [(first + 7, 202), (last - 7, 202)]) & ((XX + stroke * 3) % 9 < 5), CYAN)
    return add(picture, 200, 199)


def crab_turned(step, claws, angle, falling):
    """Turned about its feet, as on the palm, or about its middle in the air."""
    picture = crab_picture(step, claws, (0, 0) if falling else (1, 0))
    y = 184 if falling else 199
    part = Image.fromarray(picture[y - 60:y + 61, 140:261]).rotate(angle, Image.Resampling.NEAREST)
    picture = layer()
    picture[y - 60:y + 61, 140:261] = np.array(part)
    return add(picture, 200, y)


def cut_off(number, rows):
    """A sprite without what is below some row."""
    SPRITES.append(SPRITES[number][:rows])
    ANCHORS.append(ANCHORS[number])
    return len(SPRITES) - 1


def turned(draw_it, angle, colors, size=120):
    """Draws in numbered areas, turns them, and colors them in."""
    small = Image.new("L", (size, size))
    draw_it(ImageDraw.Draw(small))
    area = np.zeros((H, W), np.uint8)
    area[100:100 + size, 100:100 + size] = np.array(small.rotate(angle, Image.Resampling.NEAREST))
    picture = layer()
    paint(picture, area > 0, colors[0], BLACK)
    for number, color in enumerate(colors[1:], 2):
        paint(picture, area == number, color)
    return add(picture, 100 + size / 2, 100 + size / 2)


def fallen_leaf(tilt):
    """A palm leaf that came down by itself. Its middle is the place."""
    picture = layer()
    turn = math.radians(tilt)
    place = lambda x, y: (200 + x * math.cos(turn) - y * math.sin(turn), 200 + x * math.sin(turn) + y * math.cos(turn))
    roof = shape("polygon", [place(*point) for point in [
        (-46, 6), (-36, -4), (-20, -10), (0, -12), (20, -10), (36, -3), (47, 7), (38, 5), (32, 12), (24, 6), (16, 13), (6, 7),
        (-4, 14), (-12, 7), (-22, 13), (-28, 6), (-38, 11)]])
    paint(picture, roof, np.where(YY < 197, mix(GREEN, LIME), GREEN), mix(NAVY, GREEN))
    paint(picture, shape("line", [place(*point) for point in [(-44, 5), (-20, -5), (0, -7), (20, -5), (45, 6)]]), YELLOW)
    return add(picture, 200, 200)


def dolphin(angle):
    def body(draw):
        back = [tuple(p) for p in curve((14, 64), (54, 32), (98, 58), 24)]
        belly = [tuple(p) for p in curve((98, 66), (58, 66), (14, 67), 24)]
        # The fin leans back, away from the snout.
        draw.polygon([(49, 50), (70, 48), (63, 38), (54, 31), (43, 28), (48, 37)], fill=1)
        draw.polygon([(18, 65), (2, 53), (9, 66), (1, 77)], fill=1)
        draw.polygon(back + [(112, 63), (112, 67)] + belly, fill=1)
        draw.polygon([tuple(p) for p in curve((104, 66), (66, 57), (26, 66), 20)] + [(60, 70)], fill=2)
        draw.polygon([(70, 62), (80, 61), (60, 77)], fill=3)
        draw.line([tuple(p) for p in curve((24, 60), (56, 38), (90, 55), 20)], fill=4)
        draw.line([(96, 63), (110, 65)], fill=5)
        draw.ellipse((90, 57, 93, 60), fill=5)
    return turned(body, angle, [mix(GRAY, NAVY), WHITE, GRAY, SILVER, BLACK])


def fish(angle):
    def body(draw):
        draw.ellipse((22, 23, 44, 35), fill=1)
        draw.polygon([(24, 29), (13, 21), (16, 29), (13, 37)], fill=2)
        draw.polygon([(30, 24), (38, 24), (30, 18)], fill=2)
        draw.line([(27, 31), (40, 31)], fill=3)
        draw.point([(39, 27), (40, 27), (39, 28)], fill=4)
    return turned(body, angle, [mix(CYAN, SILVER), ROSE, WHITE, BLACK], 60)


def fin(stage):
    """The back of a dolphin that comes up for air, in three heights. It swims to the right, so its fin leans left."""
    picture, low = layer(), [13, 6, 0][stage]
    paint(picture, shape("polygon", [(210, 192 + low), (206, 184 + low), (199, 177 + low), (189, 174 + low), (193, 181 + low), (194, 192 + low)]),
          mix(GRAY, NAVY), BLACK)
    paint(picture, blob([(162, 206 + low), (180, 191 + low), (202, 187 + low), (222, 191 + low), (240, 206 + low)]), mix(GRAY, NAVY), BLACK)
    shine = [tuple(p) for p in curve((184, 193 + low), (204, 186 + low), (222, 194 + low), 12)]
    paint(picture, shape("line", shine), SILVER)
    picture[199:] = 0
    for y, first, last in ((199, 166, 236), (202, 178, 224)):
        paint(picture, shape("line", [(first, y), (last, y)]) & ((XX + stage * 4) % 11 < 7), WHITE)
    return add(picture, 200, 199)


def splash(stage, size=1.0, jets=11):
    """Water thrown up in a ring. It rises, curls over, falls and leaves foam and ripples. Seven stages."""
    picture, dice = layer(), random.Random(jets)
    high = [9, 24, 34, 31, 19, 0, 0][stage] * size
    wide = [9, 14, 18, 22, 25, 28, 32][stage] * size
    # Ripples, flat on the water.
    for grow in (1.0, 1.5) if stage > 2 else (1.0,):
        across, down = wide * grow, max(2.0, wide * grow * 0.2)
        reach = np.hypot((XX - 200) / across, (YY - 200) / down)
        inner = np.hypot((XX - 200) / max(1, across - 3), (YY - 200) / max(1, down - 1.2))
        paint(picture, (reach < 1) & (inner >= 1) & ((XX // 5 + stage) % 4 > (0 if grow == 1 else 1)), WHITE if grow == 1 else mix(CYAN, WHITE))
    # The jets. The ones at the back are in the shade.
    leans = [(index + 0.5) / jets * 2 - 1 + dice.uniform(-0.08, 0.08) for index in range(jets)]
    talls = [(1 - 0.45 * lean ** 2) * dice.uniform(0.72, 1.08) for lean in leans]
    for front in (False, True):
        for index, (lean, tall) in enumerate(zip(leans, talls)):
            if (index % 2 == 1) != front or high == 0:
                continue
            root = np.array((200 + lean * wide * 0.62, 199 + (2 if front else -2) * size))
            curl = [0, 0, 0.12, 0.38, 0.75][stage]  # How far the tip has come down again.
            tip = np.array((root[0] + lean * wide * (0.55 + 0.25 * stage), 199 - high * tall * (1 - curl)))
            top = np.array((root[0] + lean * wide * 0.4, 199 - high * tall * 1.25))
            line = curve(root, top, tip, 14)
            for part, (x, y) in enumerate(line):
                thick = (3.4 if front else 2.8) * size * (1 - part / 15) + 0.5
                spot = np.hypot(XX - x, YY - y) < thick
                paint(picture, spot, WHITE if front else mix(CYAN, WHITE))
                if front:
                    paint(picture, spot & (XX > x + thick * 0.35) & (part < 9), mix(CYAN, SILVER))
            if stage in (2, 3, 4):  # Drops that have left the jet.
                x, y = tip + (lean * 5 * size, (stage - 3) * 5 * size - 3 * size)
                paint(picture, shape("rectangle", (x, y, x + 1 + size, y + 1 + size)), WHITE)
    # Foam where it all comes from and where it lands.
    for _ in range(int([5, 8, 10, 12, 14, 9, 4][stage] * size ** 0.5)):
        x, y = 200 + dice.gauss(0, wide * 0.42), 200 + dice.gauss(0, 1.6 * size)
        round_ = dice.uniform(1.4, 3.6) * size * (1 if stage < 5 else 0.7)
        puff = np.hypot((XX - x) / 1.5, YY - y) < round_
        paint(picture, puff, WHITE)
        paint(picture, puff & (YY > y + round_ * 0.3), mix(CYAN, WHITE))
    return add(picture, 200, 200)


def sailboat(rock):
    picture = layer()
    paint(picture, shape("line", [(200 + rock, 134), (200, 184)], width=3), BROWN, BLACK)
    sail = blob([(204 + rock, 136), (206 + rock, 138), (228, 160), (238, 179), (204, 180), (203, 158)])
    paint(picture, sail, WHITE, BLACK)
    paint(picture, sail & ((XX - 204) * 1.2 + (YY - 136) * 0.3 < 16), mix(SILVER, WHITE))
    for y in (150, 163):
        paint(picture, sail & shape("line", [(200, y), (240, y + 5)]), SILVER)
    jib = blob([(197 + rock, 140), (195, 160), (196, 180), (172, 179), (180, 164)])
    paint(picture, jib, ramp((XX - 172) / 26, [ROSE, ROSE, RED]), BLACK)
    hull = shape("polygon", [(164, 185), (204, 187), (246, 183), (236, 199), (176, 199)])
    paint(picture, hull, ramp((YY - 184) / 15, [YELLOW, BROWN, RED, RED]), BLACK)
    paint(picture, shape("line", [(168, 189), (204, 190), (242, 187)]), WHITE)
    paint(picture, shape("polygon", [(200 + rock, 133), (188 + rock, 129), (200 + rock, 126)]), YELLOW, BLACK)
    paint(picture, shape("line", [(156, 200), (252, 200)]) & ((XX + rock * 5) % 12 < 8), WHITE)
    paint(picture, shape("line", [(166, 203), (240, 203)]) & ((XX + rock * 3) % 10 < 5), CYAN)
    return add(picture, 204, 200)


def coconut(turn, deep=0):
    """In eighths of a turn. deep: how much of it is under water."""
    picture = layer()
    paint(picture, shape("ellipse", (193, 186, 207, 200)), ramp((XX + YY - 380) / 25, [BROWN, RED, RED, BLACK]), BLACK)
    angle = turn * math.pi / 4
    for number in range(3):
        x, y = int(200 + 4.4 * math.cos(angle + number * 0.75)), int(193 + 4.4 * math.sin(angle + number * 0.75))
        picture[y:y + 2, x:x + 2] = BLACK
    x, y = 200 - 4 * math.cos(angle), 193 - 4 * math.sin(angle)
    paint(picture, shape("line", [(x - 2 * math.sin(angle), y + 2 * math.cos(angle)), (x + 2 * math.sin(angle), y - 2 * math.cos(angle))]), BROWN)
    picture[188:190, 196:199] = YELLOW
    if not deep:
        return add(picture, 200, 200)
    line = 200 - deep
    picture[line:] = 0
    paint(picture, shape("line", [(187, line), (214, line)]) & ((XX + turn * 3) % 10 < 7), WHITE)
    paint(picture, shape("line", [(191, line + 3), (210, line + 3)]) & ((XX + turn * 4) % 8 < 4), CYAN)
    return add(picture, 200, line)


def turtle(stroke, land, deep=0, tucked=False):
    """deep: how much of it is under water."""
    picture = layer()
    if land:
        for x, side in ((180, 0), (216, 1)):
            step = [(-5, 0), (3, -3)][(stroke + side) % 2]
            paint(picture, blob([(x - 5, 186), (x + 6, 186), (x + 6 + step[0], 199 + step[1]), (x - 6 + step[0], 200 + step[1])]), mix(GREEN, LIME), BLACK)
    if not tucked:
        lift = 2 if stroke % 2 else 0
        paint(picture, blob([(216, 190), (220, 180), (230, 172 - lift), (242, 172 - lift), (246, 179 - lift), (238, 186 - lift), (226, 193)]), ramp((YY - 170) / 22, [LIME, GREEN, GREEN]), BLACK)
        picture[176 - lift:178 - lift, 236:238] = BLACK
        paint(picture, shape("line", [(238, 182 - lift), (244, 180 - lift)]), BLACK)
    paint(picture, shape("polygon", [(172, 190), (162, 194), (174, 195)]), GREEN, BLACK)
    shell = blob([(168, 194), (172, 178), (186, 167), (204, 165), (220, 175), (227, 194), (200, 197)])
    paint(picture, shell, ramp((XX - 168) / 90 + (YY - 165) / 48, [YELLOW, BROWN, BROWN, GREEN, BLACK]), BLACK)
    for points in ([(181, 172), (187, 181), (183, 193)], [(187, 181), (207, 180)], [(210, 169), (207, 180), (212, 193)], [(170, 186), (187, 181)], [(207, 180), (223, 184)], [(196, 181), (198, 194)]):
        paint(picture, shell & shape("line", points), BLACK)
    paint(picture, shape("line", [(170, 193), (200, 196), (226, 193)]), YELLOW)
    if deep:
        head = picture.copy()
        head[shell | (XX < 214)] = 0
        picture[head > 0] = 0
        picture = np.roll(picture, deep, 0)
        # It keeps its head up when it swims.
        paint(picture, np.roll(head, max(0, deep - 6), 0) > 0, np.roll(head, max(0, deep - 6), 0))
        if deep > 9:  # And its neck comes out of the water.
            low = 199 - 6
            paint(picture, blob([(212, low - 3), (222, low - 7), (232, low - 9), (236, low + 8), (212, low + 8)]) & (picture == 0), GREEN)
        if not land and stroke == 2:  # The tip of a flipper.
            paint(picture, blob([(206, 201), (212, 192), (219, 190), (217, 201)]), mix(GREEN, LIME), BLACK)
        picture[199:] = 0
        paint(picture, shape("line", [(160, 199), (252, 199)]) & ((XX + stroke * 5) % 12 < 8), WHITE)
        paint(picture, shape("line", [(172, 202), (240, 202)]) & ((XX + stroke * 4) % 10 < 5), CYAN)
        if not land:
            paint(picture, shape("line", [(144, 201), (158, 200)]) | shape("line", [(138, 204), (156, 203)]), mix(WHITE, CYAN))
    return add(picture, 200, 199)


def whale(spout, deep):
    picture = layer()
    back = blob([(110, 212), (116, 186), (150, 168), (200, 160), (252, 164), (284, 182), (292, 212)])
    back = np.roll(back, deep, 0)
    paint(picture, back, ramp((YY - 160 - deep) / 46 + (rough(3, 40, 10) - 0.5) * 0.4, [SILVER, GRAY, NAVY]), BLACK)
    paint(picture, back & (YY > 176 + deep), mix(GRAY, NAVY))
    paint(picture, back & (YY > 194 + deep), NAVY)
    paint(picture, back & (YY < 166 + deep), mix(SILVER, GRAY))
    paint(picture, shape("polygon", [(146, 170 + deep), (152, 156 + deep), (164, 166 + deep)]), GRAY, BLACK)
    paint(picture, shape("ellipse", (268, 187 + deep, 273, 192 + deep)), WHITE, BLACK)
    paint(picture, back & shape("line", [(252, 202 + deep), (272, 198 + deep), (290, 201 + deep)]), WHITE)
    picture[200:] = 0
    for y, first, last, gap in ((200, 96, 306, 15), (203, 116, 284, 12)):
        paint(picture, shape("line", [(first, y), (last, y)], width=2 if y == 200 else 1) & ((XX + deep) % gap < gap - 5), WHITE)
    dice = random.Random(spout)
    for number in range(spout * 34):
        high = dice.random() * (8 + spout * 18)
        side = dice.uniform(-1, 1) * (2 + high * 0.33)
        y = 160 - high + abs(side) ** 1.5 * 0.35
        paint(picture, shape("rectangle", (238 + side - 1, y - 2, 238 + side + 1, y + 1)), dice.choice([WHITE, WHITE, CYAN, SILVER]))
    return add(picture, 200, 200)


def fluke(stage):
    """The tail, as the whale goes down."""
    picture = layer()
    high = [18, 38, 48, 34, 14][stage]
    spread = [22, 26, 30, 30, 26][stage]
    top = 200 - high
    paint(picture, shape("polygon", [(191, 206), (197, top + 8), (203, top + 8), (210, 206)]), mix(GRAY, NAVY), BLACK)
    for side in (-1, 1):
        lobe = blob([(200, top + 12), (200 + side * 8, top - 2), (200 + side * spread, top - 9 + (stage > 2) * 8), (200 + side * (spread + 2), top - 4 + (stage > 2) * 9), (200 + side * 14, top + 11)])
        paint(picture, lobe, ramp((YY - top + 10) / 22, [GRAY, GRAY, NAVY]), BLACK)
    paint(picture, shape("line", [(199, top + 9), (199, 199)]), GRAY)
    picture[200:] = 0
    paint(picture, shape("line", [(168, 200), (234, 200)], width=2) & ((XX + stage * 5) % 13 < 9), WHITE)
    return add(picture, 200, 200)


def butterfly(open_):
    picture = layer()
    for side in (-1, 1):
        wide = 10 if open_ else 4
        paint(picture, blob([(200, 201), (200 + side * wide, 190), (200 + side * (wide + 2), 197), (200 + side * wide * 0.6, 201),
                             (200 + side * wide, 208), (200 + side * 2, 206)]), YELLOW, BLACK)
        paint(picture, shape("rectangle", (200 + side * wide * 0.7 - 1, 195, 200 + side * wide * 0.7 + 1, 197)), ROSE)
    paint(picture, shape("line", [(200, 194), (200, 206)], width=2), BLACK)
    return add(picture, 200, 200)


def letter_z(size):
    picture = layer()
    lines = [(200, 200), (200 + size, 200), (200, 200 + size), (200 + size, 200 + size)]
    for grow, color in ((1, NAVY), (0, WHITE)):
        for right, down in [(0, 0)] if not grow else [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1)]:
            paint(picture, shape("line", [(x + right, y + down) for x, y in lines]), color)
    return add(picture, 200, 200)


def bubble(size):
    picture = layer()
    paint(picture, shape("ellipse", (200 - size, 200 - size, 200 + size, 200 + size)), CYAN, WHITE)
    return add(picture, 200, 200)


def spray(seed):
    picture, dice = layer(), random.Random(seed)
    for _ in range(12):
        x, y = 200 + dice.choice([-1, 1]) * dice.uniform(18, 38), 200 - dice.uniform(-6, 20)
        paint(picture, shape("line", [(x, y), (x, y + 2)]), dice.choice([WHITE, CYAN]))
    return add(picture, 200, 200)


def heart():
    picture = layer()
    paint(picture, blob([(200, 194), (204, 190), (208, 193), (206, 199), (200, 205), (194, 199), (192, 193), (196, 190)]), ROSE, RED)
    return add(picture, 200, 200)


def shell():
    """A big sea shell, the best there is."""
    picture = layer()
    paint(picture, blob([(184, 192), (190, 184), (202, 182), (212, 187), (217, 194), (206, 199), (192, 199)]), ramp((YY - 182) / 18, [WHITE, YELLOW, ROSE]), BLACK)
    for x in (191, 197, 204):
        paint(picture, shape("line", [(x, 184), (x + 3, 191), (x + 1, 197)]), BROWN)
    paint(picture, blob([(203, 193), (212, 190), (216, 194), (207, 198)]), ROSE, RED)
    return add(picture, 200, 199)


def castle(stage):
    """A heap, then a tower, then more of them, and a leaf for a flag."""
    picture = layer()

    def tower(x, wide, tall):
        body = shape("polygon", [(x - wide, 198), (x - wide + 2, 199 - tall), (x + wide - 2, 199 - tall), (x + wide, 198)])
        paint(picture, body, ramp((XX - x + wide) / (2 * wide), [WHITE, YELLOW, YELLOW, BROWN]), mix(BROWN, BLACK))
        for step in range(-1, 2):
            paint(picture, shape("rectangle", (x + step * (wide - 3) - 1, 196 - tall, x + step * (wide - 3) + 1, 199 - tall)), YELLOW, BROWN)

    if stage > 1:
        tower(184, 8, 24)
    if stage > 2:
        tower(217, 8, 21)
    if stage > 0:
        tower(200, 11, 32 if stage > 1 else 22)
        paint(picture, shape("ellipse", (197, 188, 203, 202)) & (YY < 199), BLACK)
    if stage > 3:
        paint(picture, shape("line", [(200, 166), (200, 150)]), BROWN)
        paint(picture, shape("polygon", [(201, 150), (213, 153), (201, 158)]), LIME, GREEN)
    paint(picture, blob([(172, 199), (180, 193 - (stage == 0) * 4), (200, 196 - (stage == 0) * 8), (220, 193 - (stage == 0) * 3), (229, 199)]) & (YY < 200),
          mix(YELLOW, BROWN), BROWN)
    if stage:
        paint(picture, shape("ellipse", (197, 189, 203, 202)) & (YY < 199), BLACK)
    return add(picture, 200, 199)


def far_raft(size, rock):
    """A raft a long way off. All there is to see is the sail."""
    picture = layer()
    paint(picture, shape("line", [(200, 199), (200 + rock, 199 - size * 1.5)]), BROWN)
    sail = shape("polygon", [(201 + rock, 199 - size * 1.45), (201 + size * 0.75 + rock, 199 - size * 1.2), (201 + size * 0.85, 199 - size * 0.45), (201, 199 - size * 0.3)])
    paint(picture, sail, np.where(XX < 201 + size * 0.45, WHITE, mix(SILVER, WHITE)), BLACK if size > 14 else GRAY)
    paint(picture, shape("rectangle", (200 - size * 0.8, 198, 200 + size, 199 + size // 8)), mix(BROWN, RED), BLACK)
    paint(picture, shape("line", [(200 - size, 201 + size // 8), (200 + size * 1.2, 201 + size // 8)]) & ((XX + rock * 3) % 9 < 6), WHITE)
    return add(picture, 200, 199)


def heap(size):
    """Where somebody has dug itself in."""
    picture = layer()
    mound = shape("ellipse", (182, 199 - size, 218, 199 + size)) & (YY < 200)
    paint(picture, mound, mix(SILVER, YELLOW), mix(YELLOW, BROWN))
    paint(picture, mound & (XX + YY < 396), mix(WHITE, YELLOW))
    picture[200:] = 0
    return add(picture, 200, 199)


def starfish(angle, awake=False, flat=1.0):
    """flat: how tall it is, less when it lies on the sand."""
    picture = layer()
    point = lambda turn, far: (200 + far * math.cos(turn), 188 + far * flat * math.sin(turn))
    turns = [math.radians(angle - 90 + index * 36) for index in range(10)]
    ends = [point(turn, 5.5 if index % 2 else 13.5) for index, turn in enumerate(turns)]
    if not awake:
        paint(picture, shape("polygon", [(x + 2, y + 2) for x, y in ends]), mix(BROWN, GRAY))
    paint(picture, shape("polygon", ends), mix(ROSE, YELLOW), BLACK)
    for turn in turns[::2]:
        paint(picture, shape("line", [point(turn, 2), point(turn, 8)]), YELLOW)
        x, y = point(turn, 9.5)
        paint(picture, shape("rectangle", (round(x), round(y), round(x), round(y))), WHITE)
    if awake:
        for side in (-3, 2):
            paint(picture, shape("rectangle", (199 + side, 183, 201 + side, 187)), WHITE)
            paint(picture, shape("rectangle", (200 + side, 185, 200 + side, 187)), BLACK)
    return add(picture, 200, 200)


def lies(picture, outline, color, shadow):
    """Something on the sand, with its shadow to the right."""
    mask = blob(outline)
    if shadow:
        paint(picture, np.roll(mask, (1, 3), (0, 1)), mix(BROWN, GRAY))
    paint(picture, mask, color, BLACK)
    return mask


def scallop(shadow=True):
    picture = layer()
    mask = lies(picture, [(188, 189), (190, 181), (196, 176), (204, 176), (210, 181), (212, 189), (206, 195), (203, 199), (197, 199), (194, 195)], ROSE, shadow)
    paint(picture, mask & (YY < 181), PINK)
    for x in (190, 195, 200, 205, 210):
        paint(picture, shape("line", [(200, 197), (x, 180 if x in (190, 210) else 177)]), WHITE)
    for x in (192, 197, 203, 208):
        paint(picture, shape("line", [(200, 196), (x, 179)]), RED)
    paint(picture, shape("polygon", [(194, 196), (206, 196), (205, 199), (195, 199)]), WHITE, BLACK)
    return add(picture, 200, 199)


def horn_shell(shadow=True):
    """A big one: its tip to the left, steps along the top, and the pink mouth to the front."""
    picture = layer()
    mask = lies(picture, [(179, 193), (186, 190), (188, 185), (192, 186), (194, 180), (199, 182), (202, 175), (207, 179), (213, 177), (216, 184), (220, 189), (215, 195),
                          (206, 199), (196, 198), (187, 196)], mix(ROSE, YELLOW), shadow)
    paint(picture, mask & (YY < 186 - (XX - 200) * 0.2) & (picture != BLACK), mix(WHITE, YELLOW))
    for top, foot in (((190, 185), (190, 196)), ((197, 181), (196, 197)), ((205, 178), (202, 189))):
        paint(picture, shape("line", [top, foot]) & mask, mix(RED, BROWN))
    paint(picture, blob([(200, 196), (204, 190), (211, 185), (216, 186), (216, 191), (210, 196), (204, 198)]), PINK, RED)
    paint(picture, shape("line", [(205, 194), (212, 188)]), ROSE)
    return add(picture, 200, 199)


def nautilus(shadow=True):
    picture = layer()
    mask = lies(picture, [(188, 188), (191, 180), (198, 176), (206, 178), (211, 184), (211, 192), (206, 198), (199, 199), (196, 195), (190, 194)], WHITE, shadow)
    for turn in range(-160, 60, 38):
        angle = math.radians(turn)
        stripe = shape("line", [(201 + 5 * math.cos(angle), 188 + 5 * math.sin(angle)), (201 + 12 * math.cos(angle + 0.25), 188 + 12 * math.sin(angle + 0.25))], width=2)
        paint(picture, stripe & mask & (picture != BLACK), mix(RED, BROWN))
    swirl = [(201 + far * math.cos(far * 1.5), 188 + far * math.sin(far * 1.5)) for far in np.linspace(0.5, 5.5, 30)]
    paint(picture, shape("line", swirl), BLACK)
    paint(picture, blob([(189, 189), (195, 189), (199, 196), (195, 196), (190, 194)]), mix(BROWN, BLACK), BLACK)
    return add(picture, 200, 199)


def nautilus_open(front=False):
    """Seen with its mouth up. front: only what is before somebody who is in it."""
    picture = layer()
    mask = blob([(188, 180), (185, 186), (187, 194), (194, 199), (206, 199), (214, 194), (216, 186), (213, 180), (207, 177), (194, 177)])
    paint(picture, mask, WHITE, BLACK)
    for turn in range(-10, 200, 34):
        angle = math.radians(turn)
        stripe = shape("line", [(201 + 6 * math.cos(angle), 187 + 5 * math.sin(angle)), (201 + 16 * math.cos(angle + 0.2), 187 + 13 * math.sin(angle + 0.2))], width=2)
        paint(picture, stripe & mask & (picture != BLACK), mix(RED, BROWN))
    swirl = [(201 + far * math.cos(far * 1.5), 190 + far * 0.8 * math.sin(far * 1.5)) for far in np.linspace(0.5, 5, 30)]
    paint(picture, shape("line", swirl), BLACK)
    paint(picture, shape("ellipse", (188, 173, 213, 182)), WHITE, BLACK)
    inside = shape("ellipse", (190, 175, 211, 180))
    paint(picture, inside, mix(BROWN, BLACK), BLACK)
    if front:
        picture[inside | (YY < 178)] = 0
    return add(picture, 200, 199)


def seaweed():
    picture = layer()
    strands = [[(184, 198), (188, 191), (186, 184), (190, 178)], [(190, 199), (196, 190), (194, 182), (199, 175)], [(200, 199), (203, 190), (209, 184), (207, 178)],
               [(206, 199), (212, 193), (218, 191), (220, 185)], [(182, 199), (200, 196), (218, 199)]]
    for points in strands:
        paint(picture, shape("line", points, width=4), GREEN, BLACK)
    for points in strands:
        paint(picture, shape("line", points), LIME)
    for x, y in ((189, 187), (197, 186), (206, 187), (214, 192)):
        paint(picture, shape("ellipse", (x - 2, y - 2, x + 2, y + 2)), YELLOW, BLACK)
    return add(picture, 200, 199)


def branch_ashore(shadow=True):
    picture = layer()
    wood = [(180, 195), (186, 190), (194, 189), (197, 180), (201, 179), (202, 187), (212, 184), (221, 180), (223, 185), (213, 191), (203, 195), (190, 198), (182, 199)]
    mask = shape("polygon", wood)
    if shadow:
        paint(picture, np.roll(mask, (1, 2), (0, 1)), mix(BROWN, GRAY))
    paint(picture, mask, mix(BROWN, ROSE), BLACK)
    paint(picture, mask & (picture != BLACK) & (YY > 193 - (XX - 185) * 0.24), mix(BROWN, RED))
    paint(picture, shape("line", [(187, 193), (199, 191), (214, 187)]), BLACK)
    paint(picture, shape("ellipse", (181, 194, 185, 198)), YELLOW, BLACK)
    return add(picture, 200, 199)


def sand_dollar(shadow=True):
    picture = layer()
    lies(picture, [(188, 190), (193, 183), (200, 181), (207, 183), (212, 190), (207, 197), (200, 199), (193, 197)], WHITE, shadow)
    for turn in range(5):
        angle = math.radians(turn * 72 - 90)
        place = lambda side, far: (200 + far * math.cos(angle + side), 190 + far * 0.75 * math.sin(angle + side))
        paint(picture, shape("polygon", [place(0, 2), place(0.35, 6), place(0, 9), place(-0.35, 6)]), mix(BROWN, SILVER), GRAY)
    return add(picture, 200, 199)


def glass_float(shadow=True):
    """From a fishing net."""
    picture = layer()
    if shadow:
        paint(picture, shape("ellipse", (193, 192, 213, 200)), mix(BROWN, GRAY))
    ball = shape("ellipse", (189, 178, 210, 199))
    paint(picture, ball, mix(GREEN, CYAN), BLACK)
    paint(picture, ball & shape("ellipse", (191, 180, 205, 193)) & (picture != BLACK), LIME)
    for points in ([(190, 185), (199, 190), (209, 186)], [(193, 196), (200, 189), (201, 179)], [(200, 189), (207, 196)]):
        paint(picture, shape("line", points) & ball, BROWN)
    paint(picture, shape("ellipse", (193, 181, 196, 184)), WHITE)
    return add(picture, 200, 199)


def caption(text):
    font = ImageFont.load_default(30)
    card = Image.new("1", (W, H))
    ImageDraw.Draw(card).text((W / 2, 440), text, fill=1, font=font, anchor="mm")
    picture, letters = layer(), np.array(card)
    around = np.zeros((H, W), bool)
    for right in range(-2, 3):
        for down in range(-2, 3):
            around |= moved(letters, right, down)
    paint(picture, around, BLACK)
    paint(picture, letters, ramp((YY - 426) / 28, [WHITE, YELLOW, YELLOW]))
    return add(picture, 0, 0), picture


def fire(stage):
    """Sticks, then a small flame, then two shapes of a bigger one, then embers."""
    picture = layer()
    for a, b in (((182, 199), (212, 190)), ((188, 190), (218, 199)), ((186, 196), (214, 196))):
        paint(picture, shape("line", [a, b], width=4), BROWN, BLACK)
    if 0 < stage < 4:
        tall, lean = [0, 14, 27, 25][stage], [0, 1, 4, -4][stage]
        wide = 7 + stage * 2 if stage < 3 else 11
        for share, color in ((1, RED), (0.72, ROSE), (0.45, YELLOW)):
            flame = blob([(200 - wide * share, 192), (200 - wide * share * 0.8, 192 - tall * share * 0.5), (200 + lean, 192 - tall * share),
                          (200 + wide * share * 0.8, 192 - tall * share * 0.4), (200 + wide * share, 192), (200, 196)])
            paint(picture, flame, color)
    if stage == 4:
        paint(picture, shape("ellipse", (192, 190, 208, 197)) & (rough(41, 8, 6) > 0.5), ROSE)
    return add(picture, 200, 199)


def smoke(size):
    picture = layer()
    paint(picture, shape("ellipse", (200 - size, 200 - size * 0.8, 200 + size, 200 + size * 0.8)), mix(GRAY, SILVER))
    picture[(XX + YY) % 2 == 0] = 0
    return add(picture, 200, 200)


def sticks():
    picture = layer()
    for number in range(4):
        paint(picture, shape("line", [(176, 196 - number * 3), (224, 193 - number * 3 + number % 2 * 4)], width=3), BROWN, BLACK)
    return add(picture, 200, 199)


def roast(stage):
    """A fish in the middle of a stick: raw, done, and after one, two and three bites. Placed by the middle of the stick."""
    picture = layer()
    x, y = 200, 180
    paint(picture, shape("line", [(x - 27, y), (x + 27, y)], width=2), BROWN, BLACK)
    color, tail = (mix(CYAN, SILVER), ROSE) if stage == 0 else (BROWN, RED)
    body = shape("ellipse", (x - 14, y - 8, x + 10, y + 8))
    for bite in range(stage - 1):  # Along its back, and then down to the bones.
        middle = ((x + 3, y - 9), (x - 6, y - 9), (x - 1, y - 3))[bite]
        body = body & (np.hypot(XX - middle[0], YY - middle[1]) > 6)
    paint(picture, shape("polygon", [(x + 8, y), (x + 18, y - 8), (x + 15, y), (x + 18, y + 8)]), tail, BLACK)
    paint(picture, body, color, BLACK)
    if stage > 1:  # What it has inside.
        for number in range(min(stage, 3)):
            paint(picture, shape("line", [(x + 4 - number * 5, y - 5), (x + 4 - number * 5, y)]), WHITE)
        paint(picture, shape("line", [(x - 7, y), (x + 6, y)]), WHITE)
    picture[y - 3:y - 1, x - 10:x - 8] = BLACK
    if stage:
        for number in range(3):
            paint(picture, shape("line", [(x - 3 + number * 4, y + 2), (x - 4 + number * 4, y + 6)]), BLACK)
    return add(picture, x, y)


def squeezed(number, share):
    """The same thing, seen while it turns round."""
    sprite = SPRITES[number]
    wide = max(3, round(sprite.shape[1] * share))
    SPRITES.append(sprite[:, [int((column + 0.5) * sprite.shape[1] / wide) for column in range(wide)]])
    ANCHORS.append((round(ANCHORS[number][0] * share), ANCHORS[number][1]))
    return len(SPRITES) - 1


def small_crab(step, claws=0, look=0, lids=0):
    """A very small one. claws: 0 low, 1 and 2 one up, 3 both."""
    picture = layer()
    for side in (-1, 1):
        for leg in range(3):
            lift = 2 if step and (leg + step + (side > 0)) % 2 else 0
            paint(picture, shape("line", [(200 + side * 5, 195), (200 + side * (8 + leg), 194 - lift), (200 + side * (9 + leg * 2), 199 - lift)]), RED)
        up = 9 if claws & (2 if side < 0 else 1) else 0
        paint(picture, shape("line", [(200 + side * 6, 193), (200 + side * 11, 191 - up)]), RED)
        paint(picture, shape("ellipse", (200 + side * 12 - 2, 186 - up, 200 + side * 12 + 2, 191 - up)), mix(ROSE, YELLOW), BLACK)
        picture[186 - up:188 - up, 200 + side * 12] = BLACK
        paint(picture, shape("line", [(200 + side * 3, 190), (200 + side * 3, 185)]), RED)
    paint(picture, shape("ellipse", (193, 189, 207, 197)), mix(ROSE, YELLOW), BLACK)
    paint(picture, shape("line", [(198, 194), (202, 194)]), BLACK)
    for side in (-1, 1):
        x = 200 + side * 3
        paint(picture, shape("ellipse", (x - 2, 181, x + 2, 186)), ROSE if lids else WHITE, BLACK)
        if not lids:
            picture[183:185, x + look:x + look + 1] = BLACK
    return add(picture, 200, 199)


def diving_mask():
    """A frame round his eyes, with a pipe for the air. One sees his eyes through it."""
    picture = layer()
    pipe = shape("line", [(207, 190), (215, 186), (216, 180), (216, 150)], width=3)
    paint(picture, pipe, YELLOW, BLACK)
    paint(picture, pipe & (YY < 156), ROSE)
    outer = blob([(185, 166), (200, 163), (215, 166), (215, 178), (205, 179), (200, 177), (195, 179), (185, 178)])
    inner = shape("rectangle", (189, 167, 198, 175)) | shape("rectangle", (202, 167, 211, 175))
    paint(picture, outer & ~inner, YELLOW, BLACK)
    for x in (189, 202):
        paint(picture, shape("rectangle", (x - 1, 166, x + 10, 176)) & ~shape("rectangle", (x, 167, x + 9, 175)), BLACK)
    picture[inner] = 0
    return add(picture, 200, 180)


def barbell(bend=0):
    """A pole with a coconut at each end."""
    picture = layer()
    paint(picture, shape("line", [(164, 190 + bend), (200, 190), (236, 190 + bend)], width=3), BROWN, BLACK)
    for side in (-1, 1):
        x, y = 200 + side * 37, 190 + bend
        paint(picture, shape("ellipse", (x - 9, y - 9, x + 9, y + 9)), ramp((XX - x + YY - y + 12) / 26, [BROWN, RED, RED, BLACK]), BLACK)
        picture[y - 5:y - 3, x - 5:x - 2] = YELLOW
        for dx, dy in ((2, -3), (5, 0), (1, 1)):
            picture[y + dy:y + dy + 2, x + dx:x + dx + 2] = BLACK
    return add(picture, 200, 199)


def airplane(turn):
    """An old one with two wings. Its tail is at 200, 200. turn: of the propeller."""
    picture = layer()
    paint(picture, shape("polygon", [(200, 190), (212, 194), (236, 192), (248, 194), (250, 202), (240, 207), (216, 205), (200, 199)]), ramp((YY - 190) / 16, [YELLOW, YELLOW, BROWN]), BLACK)
    paint(picture, shape("polygon", [(198, 184), (206, 184), (212, 194), (200, 196)]), ROSE, BLACK)
    paint(picture, shape("rectangle", (218, 206, 242, 209)), ROSE, BLACK)
    for x in (222, 238):
        paint(picture, shape("line", [(x, 186), (x, 206)]), BLACK)
    paint(picture, shape("rectangle", (216, 182, 244, 185)), ROSE, BLACK)
    paint(picture, shape("ellipse", (224, 187, 231, 194)), SILVER, BLACK)
    paint(picture, shape("line", [(232, 207), (234, 213)]), BLACK)
    paint(picture, shape("ellipse", (231, 211, 237, 217)), GRAY, BLACK)
    tall = (11, 4, 8)[turn]
    paint(picture, shape("ellipse", (251, 198 - tall, 253, 198 + tall)), SILVER, BLACK)
    return add(picture, 200, 197)


def streamer(text, phase, tall=17):
    """Cloth with words on it, pulled along. Its front end is at 400, 200."""
    words_ = Image.new("1", (W, H))
    draw = ImageDraw.Draw(words_)
    font = ImageFont.load_default(tall - 4)
    wide = round(draw.textlength(text, font=font)) + 12
    draw.text((388 - wide / 2, 200), text, fill=1, font=font, anchor="mm")
    words_ = np.array(words_)
    flat = layer()
    paint(flat, shape("rectangle", (388 - wide, 200 - tall // 2 - 1, 388, 200 + tall // 2 + 1)), WHITE, BLACK)
    paint(flat, words_, ROSE)
    picture = layer()
    for x in range(380 - wide, 392):
        picture[:, x] = np.roll(flat[:, x], round(2 * math.sin(x / 15 + phase * math.pi * 2 / 3) * min(1, (392 - x) / 40)))
    for y in (-6, 6):
        paint(picture, shape("line", [(389, 200 + y), (400, 200)]), BLACK)
    return add(picture, 400, 200)


def mat(tilt):
    """Woven from palm leaves. Its near end is at 200, 200."""
    picture = layer()
    top = shape("polygon", [(198, 198), (248, 198 - tilt), (252, 203 - tilt), (250, 208 - tilt), (202, 207)])
    paint(picture, top, np.where((XX // 4 + YY // 3) % 2, GREEN, LIME), BLACK)
    return add(picture, 200, 202)


def smoke_sign(kind, size):
    """A puff that says something: a ball, a heart, and half of one."""
    picture = layer()
    if kind == "ball":
        mask = np.zeros((H, W), bool)
        for turn in range(6):
            x, y = 200 + size * 0.5 * math.cos(turn * 1.05), 200 + size * 0.4 * math.sin(turn * 1.05)
            mask |= shape("ellipse", (x - size * 0.6, y - size * 0.5, x + size * 0.6, y + size * 0.5))
    else:
        mask = blob([(200 + x * size / 10, 200 + y * size / 10) for x, y in ((0, -4), (4, -10), (11, -7), (9, 3), (0, 12), (-9, 3), (-11, -7), (-4, -10))])
        if kind != "heart":
            mask = mask & ((XX + YY * 0.3 < 260 - size / 9) if kind == "left" else (XX + YY * 0.3 > 260 + size / 9))
    paint(picture, mask, np.where(XX + YY < 398, WHITE, mix(SILVER, WHITE)), mix(GRAY, SILVER))
    return add(picture, 200, 200)


def telescope():
    """On three legs, looking up to the left. One looks in at its right end."""
    picture = layer()
    for foot in (188, 200, 211):
        paint(picture, shape("line", [(199, 170), (foot, 199)], width=2), BROWN, BLACK)
    tube = shape("polygon", [(170, 144), (164, 153), (206, 178), (211, 171)])
    paint(picture, tube, ramp((YY - 160 - (XX - 188) * 0.6 + 8) / 14, [WHITE, YELLOW, BROWN]), BLACK)
    paint(picture, shape("polygon", [(171, 141), (161, 153), (166, 157), (176, 144)]), ROSE, BLACK)
    paint(picture, shape("polygon", [(209, 173), (206, 178), (213, 182), (216, 177)]), ROSE, BLACK)
    return add(picture, 200, 199)


def reply(stage):
    """An answer from a gull. stage: rolled up, half open, and so that one can read it."""
    picture = layer()
    if stage == 0:
        paint(picture, shape("rectangle", (190, 192, 210, 199)), WHITE, BLACK)
        paint(picture, shape("line", [(194, 194), (194, 197)]), GRAY)
        paint(picture, shape("rectangle", (199, 192, 201, 199)), ROSE)
        return add(picture, 200, 199)
    wide, tall = ((15, 24), (38, 54))[stage - 1]
    paint(picture, shape("rectangle", (200 - wide, 199 - tall, 200 + wide, 199)), WHITE, BLACK)
    for y in (199 - tall, 195):
        paint(picture, shape("rectangle", (199 - wide, y, 201 + wide, y + 4)), mix(WHITE, SILVER), BLACK)
    if stage == 2:
        card = Image.new("1", (W, H))
        draw = ImageDraw.Draw(card)
        draw.text((200, 162), "NO.", fill=1, font=ImageFont.load_default(20), anchor="mm")
        draw.text((196, 180), "SEND FISH", fill=1, font=ImageFont.load_default(10), anchor="mm")
        paint(picture, np.array(card), NAVY)
        for dx, dy in ((-4, -7), (0, -9), (4, -7), (0, 3)):  # Signed with a foot.
            paint(picture, shape("line", [(231, 184), (231 + dx, 184 + dy)]), ROSE)
    return add(picture, 200, 199)


def comes_out(number, columns):
    """The right part of a sprite, as it comes out of something at its left."""
    part = SPRITES[number][:, -columns:]
    SPRITES.append(part)
    ANCHORS.append((ANCHORS[number][0] - SPRITES[number].shape[1] + part.shape[1], ANCHORS[number][1]))
    return len(SPRITES) - 1


def paper_ball(turn):
    """What one thinks of it."""
    picture = layer()
    paint(picture, blob([(193, 194), (195, 188), (201, 186), (207, 189), (207, 196), (201, 200), (195, 199)]), WHITE, BLACK)
    for angle in (turn, turn + 2.2, turn + 4):
        paint(picture, shape("line", [(200, 193), (200 + 5 * math.cos(angle), 193 + 5 * math.sin(angle))]), GRAY)
    return add(picture, 200, 199)


def big_castle(stage):
    """The one he always wanted. stage: 0 a heap, 1 a wall, 2 to 4 more and more towers. 5 and 6 after the first and the second wave."""
    picture = layer()

    def tower(x, wide, tall, worn=0):
        top = 199 - tall
        points = [(x - wide, 199), (x - wide + 1, top + worn), (x, top), (x + wide - 1, top + worn), (x + wide, 199)]
        paint(picture, shape("polygon", points), ramp((XX - x + wide) / (2 * wide), [WHITE, YELLOW, YELLOW, BROWN]), mix(BROWN, BLACK))
        if not worn:
            for step in range(-1, 2):
                paint(picture, shape("rectangle", (x + step * (wide - 2) - 2, top - 4, x + step * (wide - 2) + 2, top)), YELLOW, mix(BROWN, BLACK))
            if tall > 24:
                paint(picture, shape("ellipse", (x - 2, top + 5, x + 2, top + 12)), BLACK)

    if stage in (1, 2, 3, 4):
        paint(picture, shape("rectangle", (166, 183, 234, 199)), ramp((YY - 183) / 16, [YELLOW, YELLOW, BROWN]), mix(BROWN, BLACK))
        for x in range(169, 234, 9):
            paint(picture, shape("rectangle", (x, 180, x + 4, 183)), YELLOW, mix(BROWN, BLACK))
    if stage in (2, 3, 4):
        for x in (167, 233):
            tower(x, 8, 30)
    if stage in (3, 4):
        tower(200, 17, 46)
        if stage == 4:
            for x in (184, 216):
                tower(x, 6, 36)
    if stage == 5:
        for x, tall in ((168, 15), (232, 12), (200, 31)):
            tower(x, 9 if x != 200 else 17, tall, 5)
    if stage == 6:
        tower(200, 20, 16, 6)
    if 0 < stage < 6:
        paint(picture, shape("ellipse", (187, 176, 213, 216)) & (YY < 199), BLACK)
    low = stage in (0, 6)
    paint(picture, blob([(158, 199), (172, 194), (200, 191 if low else 197), (228, 194), (243, 199)]) & (YY < 200) & ~((abs(XX - 200) < 12) & (0 < stage < 6)),
          mix(YELLOW, BROWN), BROWN)
    return add(picture, 200, 199)


def in_door(number, deep):
    """Somebody small in the door of the big castle, or already on the way down."""
    picture = layer()
    part, (left, top) = SPRITES[number], ANCHORS[number]
    picture[199 - top + deep:199 - top + deep + part.shape[0], 200 - left:200 - left + part.shape[1]] = part
    picture[~(shape("ellipse", (188, 177, 212, 216)) & (YY < 199))] = 0
    return add(picture, 200, 199) if picture.any() else add(layer() + (BLACK * ((XX == 200) & (YY == 198))).astype(np.uint8), 200, 199)


def small_flag(phase):
    picture = layer()
    paint(picture, shape("line", [(200, 200), (200, 181)], width=2), BROWN, BLACK)
    paint(picture, shape("polygon", [(201, 180), (215, 184 + phase * 2), (201, 189)]), ROSE, BLACK)
    return add(picture, 200, 199)


def washes_in(reach):
    """The sea on the sand, as far as it comes this time. All of it is at its own place."""
    picture = layer()
    wide, tall = 42 + reach * 1.2, 15 + reach * 0.36
    far = np.hypot((XX - 628) / wide, (YY - 354) / tall) + (rough(77, 14, 8) - 0.5) * 0.08
    water = (far < 1) & (np.hypot((XX - 470) / 129, (YY - 312) / 35) < 1)  # No farther than the sand.
    paint(picture, water, np.where(far > 0.86, mix(CYAN, BLUE), BLUE))
    paint(picture, water & (far > 0.95), WHITE)
    paint(picture, water & (abs(far - 0.8) < 0.015) & ((XX + YY) % 17 < 11), WHITE)
    return add(picture, 0, 0) if picture.any() else None


def net_pole():
    """Something to tie a thing to."""
    picture = layer()
    paint(picture, shape("line", [(200, 199), (201, 108)], width=4), ramp((XX - 198) / 5, [YELLOW, BROWN, RED]), BLACK)
    paint(picture, shape("line", [(201, 120), (207, 113)], width=3), BROWN, BLACK)
    return add(picture, 200, 199)


def net_bundle():
    picture = layer()
    paint(picture, shape("ellipse", (186, 188, 214, 199)), np.where((XX // 3 + YY // 3) % 2, WHITE, CYAN), BLACK)
    for x in (194, 206):
        paint(picture, shape("line", [(x, 188), (x, 199)], width=2), BROWN)
    return add(picture, 200, 199)


def hammock(across, down, sag, front=False):
    """From its one end at 200, 200 to the other. front: only its near edge, to lay over whoever is in it."""
    picture = layer()
    curve = lambda share, more: (200 + across * share, 200 + down * share + 4 * sag * share * (1 - share) + more)
    shares = np.linspace(0.13, 0.87, 15)
    if not front:
        for start, end in (((200, 200), curve(0.13, 0)), ((200 + across, 200 + down), curve(0.87, 0))):
            paint(picture, shape("line", [start, end], width=2), BROWN, BLACK)
    body = shape("polygon", [curve(share, -1 if front else -3 - 9 * math.sin(math.pi * (share - 0.13) / 0.74)) for share in shares] + [curve(share, 6) for share in shares[::-1]])
    paint(picture, body, np.where((XX // 3 + YY // 3) % 2, WHITE, CYAN), BLACK)
    return add(picture, 200, 200)


STARRY_GULL = [(-29, -6), (-15, -14), (-6, -19), (3, -12), (5, -2), (20, 2), (35, 0), (19, 13), (4, 14), (-5, 5), (-15, -14)]


def through_glass(what, stage=0):
    """What he sees in it, in a round picture over him."""
    picture = layer()
    dots = shape("ellipse", (224, 246, 230, 252)) | shape("ellipse", (232, 258, 236, 262))
    paint(picture, dots, WHITE, BLACK)
    glass = shape("ellipse", (154, 154, 246, 246))
    paint(picture, glass, WHITE, BLACK)
    inside = shape("ellipse", (158, 158, 242, 242))
    dice = random.Random(5)
    if what == "stars":
        paint(picture, inside, NAVY, BLACK)
        for _ in range(26):
            x, y = dice.randint(162, 238), dice.randint(162, 238)
            if math.hypot(x - 200, y - 200) < 39:
                picture[y, x] = SILVER
        points = [(200 + x, 200 + y) for x, y in STARRY_GULL]
        lines = [*zip(points, points[1:]), ((206, 214), (206, 227)), ((213, 213), (214, 226)), ((206, 227), (200, 228)), ((214, 226), (208, 228))]
        for start, end in lines[:max(0, stage - 3) * 2]:
            paint(picture, shape("line", [start, end]), SILVER)
        for x, y in points[:-1] + [(206, 227), (214, 226), (193, 189)]:
            if stage > 0:
                big = 1 + (stage > 1)
                picture[y - big:y + 1 + big, x] = WHITE
                picture[y, x - big:x + 1 + big] = WHITE
                picture[y - big + 1:y + big, x - big + 1:x + big] = YELLOW if stage > 1 else WHITE
    else:  # Somebody looks in at the other end.
        paint(picture, inside, WHITE, BLACK)
        paint(picture, shape("polygon", [(158, 206), (186, 212), (190, 224), (176, 238), (160, 226)]) & inside, YELLOW, BLACK)
        if what == "eye":
            paint(picture, shape("ellipse", (186, 174, 226, 214)), YELLOW, BLACK)
            paint(picture, shape("ellipse", (193 + stage, 181, 217 + stage, 206)), BLACK)
            paint(picture, shape("ellipse", (209 + stage, 185, 213 + stage, 190)), WHITE)
        else:
            paint(picture, shape("ellipse", (186, 174, 226, 214)), SILVER, BLACK)
            paint(picture, shape("line", [(187, 198), (225, 198)], width=2), BLACK)
    return add(picture, 200, 200)


def spout(stage):
    """Water out of his air pipe."""
    picture = layer()
    tall = (10, 22, 30, 24, 12)[stage]
    paint(picture, shape("polygon", [(198, 200), (196, 200 - tall), (204, 200 - tall), (202, 200)]), CYAN, mix(WHITE, CYAN))
    for side in (-1, 1):
        paint(picture, shape("line", [tuple(p) for p in curve((200, 200 - tall), (200 + side * 9, 190 - tall), (200 + side * 13, 200 - tall * 0.5), 8)], width=2), WHITE)
    return add(picture, 200, 200)


def fish_bones():
    """What is left of a lunch."""
    picture = layer()
    x, y = 200, 190
    paint(picture, shape("line", [(x - 10, y), (x + 13, y)], width=2), WHITE, BLACK)
    for number in range(4):
        paint(picture, shape("line", [(x - 3 + number * 4, y - 5), (x - 3 + number * 4, y + 5)]), WHITE, BLACK)
    paint(picture, shape("ellipse", (x - 17, y - 5, x - 7, y + 5)), WHITE, BLACK)
    picture[y - 2:y, x - 13:x - 11] = BLACK
    paint(picture, shape("polygon", [(x + 12, y), (x + 19, y - 6), (x + 19, y + 6)]), WHITE, BLACK)
    return add(picture, x, 199)


def boot(tilt):
    """Somebody threw it away a long time ago."""
    def body(draw):
        draw.polygon([(24, 12), (37, 12), (37, 32), (50, 36), (53, 43), (52, 47), (24, 47)], fill=1)
        draw.rectangle((23, 45, 53, 48), fill=2)
        draw.rectangle((22, 10, 39, 15), fill=3)
        draw.line([(37, 22), (32, 22)], fill=4)
        draw.line([(37, 27), (32, 27)], fill=4)
        draw.polygon([(46, 37), (51, 41), (45, 41)], fill=2)
    return turned(body, tilt, [BROWN, BLACK, RED, WHITE], 60)


def headband():
    picture = layer()
    paint(picture, shape("line", [(185, 182), (193, 178), (207, 178), (215, 182)], width=3), WHITE, BLACK)
    paint(picture, shape("polygon", [(215, 181), (224, 178), (222, 183)]), WHITE, BLACK)
    paint(picture, shape("polygon", [(215, 182), (223, 187), (218, 188)]), WHITE, BLACK)
    paint(picture, shape("line", [(188, 180), (194, 178), (206, 178), (212, 180)]), ROSE)
    return add(picture, 200, 199)


def paper(lines):
    picture = layer()
    paint(picture, shape("polygon", [(186, 199), (190, 188), (212, 188), (210, 199)]), WHITE, BLACK)
    for number in range(lines):
        paint(picture, shape("line", [(191 - number, 191 + number * 2), (207, 191 + number * 2)]), NAVY)
    return add(picture, 200, 199)


def half_nut(straw):
    """A coconut, open."""
    picture = layer()
    if straw:
        paint(picture, shape("line", [(203, 190), (209, 178), (214, 177)], width=2), ROSE, BLACK)
    paint(picture, shape("ellipse", (189, 183, 211, 201)) & (YY > 190), ramp((XX - 189) / 24, [BROWN, RED, RED, BLACK]), BLACK)
    paint(picture, shape("ellipse", (189, 187, 211, 194)), WHITE, BLACK)
    paint(picture, shape("ellipse", (193, 189, 207, 193)), SILVER)
    return add(picture, 200, 199)


def rain_cloud(squeezed):
    """A very small one, with a very bad temper."""
    picture = layer()
    puffs = [(178, 192, 15, 10), (196, 186, 18, 13 - squeezed), (216, 189, 16, 11), (232, 194, 11, 7), (200, 196, 32, 7 + squeezed)]
    for x, y, wide, tall in puffs:
        paint(picture, shape("ellipse", (x - wide, y - tall, x + wide, y + tall)), GRAY, BLACK)
    for x, y, wide, tall in puffs[:4]:
        paint(picture, shape("ellipse", (x - wide + 3, y - tall + 1, x + wide - 5, y + tall - 6)), mix(SILVER, GRAY))
    return add(picture, 204, 199)


def rain(phase, wide, tall):
    picture, dice = layer(), random.Random(wide)
    for _ in range(wide // 2):
        x, y = 200 + dice.uniform(-wide / 2, wide / 2), (dice.random() * tall + phase * tall / 3) % tall
        paint(picture, shape("line", [(x, 100 + y), (x - 1, 105 + y)]), dice.choice([WHITE, CYAN, CYAN]))
    return add(picture, 200, 100)


def parasol():
    """A palm leaf for bad weather, as held in the right claw."""
    picture = layer()
    paint(picture, shape("line", [(222, 172), (206, 146)], width=2), BROWN, BLACK)
    roof = shape("polygon", [(162, 156), (170, 146), (186, 139), (206, 137), (226, 140), (242, 148), (249, 159), (240, 154), (234, 160),
                             (226, 152), (218, 158), (208, 150), (198, 157), (190, 150), (180, 157), (174, 151)])
    paint(picture, roof, np.where(YY < 147, mix(GREEN, LIME), GREEN), mix(NAVY, GREEN))
    paint(picture, shape("line", [(166, 152), (186, 143), (206, 141), (228, 144), (244, 152)]), YELLOW)
    return add(picture, 200, 199)


def book(stage):
    """Held up in front of it, so only the covers show, and the edges of the pages. It turns a page now and then."""
    picture = layer()
    for side in (-1, 1):
        paint(picture, shape("polygon", [(200, 183), (200 + side * 17, 180), (200 + side * 17, 198), (200, 201)]), mix(GREEN, TEAL), BLACK)
    if stage < 3:
        for side in (-1, 1):
            paint(picture, shape("polygon", [(200, 184), (200 + side * 15, 181), (200 + side * 15, 184), (200, 187)]), WHITE)
        paint(picture, shape("line", [(200, 183), (200, 200)]), BLACK)
        picture[190:192, 187:196] = YELLOW
        picture[194, 188:195] = YELLOW
        if stage:  # A page on its way, between the covers.
            x = 209 if stage == 1 else 191
            paint(picture, shape("line", [(200, 187), (x, 182)]), GRAY)
    return add(picture, 200, 199)


def twig():
    """What the sea leaves on the sand."""
    picture = layer()
    paint(picture, shape("line", [(180, 198), (198, 195), (221, 197)], width=3), BROWN, BLACK)
    paint(picture, shape("line", [(205, 195), (214, 188)], width=2), BROWN, BLACK)
    paint(picture, shape("ellipse", (212, 184, 219, 189)), LIME, GREEN)
    return add(picture, 200, 199)


def fishing_pole():
    """Upright, as it is carried."""
    picture = layer()
    paint(picture, shape("line", [(196, 199), (206, 142)], width=2), BROWN, BLACK)
    return add(picture, 200, 199)


def snail(stretched):
    picture = layer()
    long = 5 if stretched else 0
    paint(picture, blob([(184 - long, 199), (188, 194), (204, 193), (213, 187), (217, 190), (214, 199)]), YELLOW, BLACK)
    paint(picture, shape("line", [(214, 189), (217, 182)]) | shape("line", [(212, 189), (212, 182)]), BLACK)
    paint(picture, shape("ellipse", (186, 180, 206, 197)), BROWN, BLACK)
    paint(picture, shape("ellipse", (190, 184, 202, 194)), ROSE)
    paint(picture, shape("ellipse", (194, 186, 199, 191)), BROWN)
    return add(picture, 200, 199)


def doodle(stage, share=1.0):
    """Her, as it remembers her, scratched into the sand, and a heart."""
    picture = layer()
    ring = lambda x, y, wide, tall: [(x + wide * math.cos(t / 8 * math.pi), y + tall * math.sin(t / 8 * math.pi)) for t in range(17)]
    lines = [ring(188, 188, 20, 8), [(181, 180), (179, 172)], [(195, 180), (197, 172)], ring(179, 170, 2, 2), ring(197, 170, 2, 2),
             [(168, 187), (158, 181), (155, 173), (162, 170), (164, 176)], [(208, 187), (218, 181), (221, 173), (214, 170), (212, 176)],
             [(181, 188), (188, 191), (195, 188)],
             [(240, 194), (229, 183), (230, 176), (236, 175), (240, 180), (244, 175), (250, 176), (251, 183), (240, 194)]]
    done, goal = (0, 1, 5, 8)[stage], (1, 5, 8, 9)[stage]
    for number, line in enumerate(lines[:goal]):
        part = min(1, max(0, share * (goal - done) - number + done)) if number >= done else 1
        if part > 0:
            paint(picture, shape("line", line[:max(2, round(len(line) * part))], width=2), mix(BROWN, BLACK))
    return add(picture, 200, 199)


def lantern():
    picture = layer()
    paint(picture, shape("ellipse", (197, 192, 203, 199)), YELLOW, ROSE)
    paint(picture, shape("ellipse", (199, 194, 201, 197)), WHITE)
    return add(picture, 200, 199)


def flower():
    picture = layer()
    paint(picture, shape("line", [(201, 184), (199, 199)], width=2), GREEN, BLACK)
    paint(picture, shape("ellipse", (201, 190, 210, 195)), LIME, GREEN)
    for turn in range(5):
        x, y = 201 + 7 * math.cos(turn * 1.257 - 0.3), 180 + 6 * math.sin(turn * 1.257 - 0.3)
        paint(picture, shape("ellipse", (x - 5, y - 4, x + 5, y + 4)), mix(ROSE, WHITE), RED)
    paint(picture, shape("ellipse", (198, 177, 204, 183)), YELLOW, BROWN)
    return add(picture, 200, 199)


def friend(stage):
    """A coconut. One slap with a chalky claw, two eyes and a mouth in the print, and a leaf for its hair."""
    picture = layer()
    if stage > 2:
        for x, y in ((190, 168), (197, 163), (205, 163), (211, 168)):
            paint(picture, shape("polygon", [(197, 178), (x, y), (204, 178)]), LIME, GREEN)
    ball = shape("ellipse", (187, 175, 213, 200))
    paint(picture, ball, ramp((XX - 187 + YY - 175) / 51, [BROWN, RED, RED, BLACK]), BLACK)
    for x, y in ((189, 192), (208, 195), (200, 176)):
        paint(picture, shape("line", [(x, y), (x + 2, y + 2)]) & ball, BLACK)
    if stage > 0:  # Smudged, as a print is.
        hand = shape("ellipse", (194, 185, 207, 197))
        for root, tip in (((196, 188), (191, 183)), ((198, 187), (195, 179)), ((201, 186), (201, 178)), ((204, 187), (206, 180)), ((205, 191), (210, 187))):
            hand |= shape("line", [root, tip], width=3)
        paint(picture, hand & ball, WHITE)
    if stage > 1:
        for x in (197, 203):
            picture[187:190, x:x + 2] = BLACK
        paint(picture, shape("line", [(196, 192), (198, 194), (203, 194), (205, 192)]), BLACK)
    return add(picture, 200, 199)


def easel(stage):
    """What he sees, as he paints it: the sky and the sea, the sand, the palm, himself, and her. Then the gull leaves its mark
    (6), and he makes the best of it (7)."""
    picture = layer()
    for x0, x1 in ((190, 179), (210, 221), (200, 203)):
        paint(picture, shape("line", [(x0, 146), (x1, 199)], width=2), BROWN, BLACK)
    paint(picture, shape("rectangle", (198, 139, 202, 146)), BROWN, BLACK)
    board = shape("rectangle", (175, 145, 225, 181))
    paint(picture, board, WHITE, BLACK)
    inside = shape("rectangle", (177, 147, 223, 179))
    if stage > 0:
        paint(picture, inside & (YY < 161), CYAN)
        paint(picture, inside & (YY >= 161), BLUE)
    if stage > 1:
        paint(picture, inside & shape("ellipse", (182, 169, 219, 184)), YELLOW)
    if stage > 2:
        paint(picture, shape("line", [(206, 172), (207, 158)], width=3), BROWN)
        for x, y in ((198, 157), (200, 152), (207, 150), (213, 152), (216, 157)):
            paint(picture, shape("line", [(207, 156), (x, y)], width=3), GREEN)
    if stage > 3:
        paint(picture, shape("ellipse", (186, 169, 194, 174)), ROSE)
        picture[166:169, 187] = picture[166:169, 193] = ROSE
        picture[167:169, 189] = picture[167:169, 191] = WHITE
    if stage > 4:
        paint(picture, shape("ellipse", (196, 170, 203, 175)), PINK)
        picture[166:168, 195] = picture[166:168, 198] = RED
        picture[167:169, 195:199] = RED
        picture[169, 196:198] = RED
    if stage > 5:
        paint(picture, blob([(180, 149), (187, 147), (193, 151), (191, 156), (186, 158), (181, 155)]), WHITE, SILVER)
        paint(picture, shape("line", [(187, 156), (187, 163)], width=2), WHITE)
    if stage > 6:
        picture[151:153, 189:191] = BLACK
        paint(picture, shape("polygon", [(192, 151), (198, 153), (192, 155)]), YELLOW, BLACK)
        paint(picture, shape("line", [(178, 148), (196, 160)], width=2) | shape("line", [(196, 148), (178, 160)], width=2), ROSE)
    return add(picture, 200, 199)


def brush(color):
    """In the left claw, its tip up and to the left. The claw is at 200, 200."""
    picture = layer()
    paint(picture, shape("line", [(204, 206), (193, 191)], width=2), BROWN, BLACK)
    paint(picture, shape("polygon", [(195, 190), (191, 194), (187, 185)]), color, BLACK)
    return add(picture, 200, 200)


# The game they play in the sand: where everyone's turns go. The coconut wins.
NOUGHT_LINES = ((1, 0), (1, 3)), ((2, 0), (2, 3)), ((3, 1), (0, 1)), ((3, 2), (0, 2))  # He backs away along the long ones.
TURNS = (("x", 4), ("o", 0), ("x", 2), ("o", 6), ("x", 5), ("o", 3))


def noughts(stage, left=1.0, part=1.0):
    """Scratched into the sand and seen from the side: the lines one by one, the turns, and the line of the winner.
    part: how much of the last line is there. It grows from his claw."""
    picture, dark = layer(), mix(BROWN, BLACK)
    place = lambda across, down: (200 + (across - 1.5) * 24 - (down - 1.5) * 4, 191 + (down - 1.5) * 11)
    lines = [(place(*a), place(*b)) for a, b in NOUGHT_LINES]
    for number, (start, end) in enumerate(lines[:stage], 1):
        share = part if number == stage else 1
        paint(picture, shape("line", [start, tuple(a + (b - a) * share for a, b in zip(start, end))], width=2), dark)
    for kind, cell in TURNS[:max(0, stage - 4)]:
        x, y = place(cell % 3 + 0.5, cell // 3 + 0.5)
        if kind == "x":
            paint(picture, shape("line", [(x - 6, y - 4), (x + 6, y + 3)], width=2) | shape("line", [(x + 6, y - 4), (x - 6, y + 3)], width=2), RED)
        else:
            paint(picture, shape("ellipse", (x - 7, y - 4, x + 7, y + 4)) & ~shape("ellipse", (x - 4, y - 2, x + 4, y + 2)), NAVY)
    if stage > 10:
        paint(picture, shape("line", [place(0.6, 0.1), place(0.4, 2.9)], width=2), WHITE, BLACK)
    picture[noise(61, 7, 4) > left] = 0  # Somebody is wiping it away.
    return add(picture, 200, 199)


def surfboard(tilt):
    """Somebody lost it far away. Its middle is at 200, 200."""
    picture, rise = layer(), 30 * math.sin(math.radians(tilt))
    mask = blob([(166, 200 - rise), (180, 196 - rise * 0.6), (200, 195), (222, 196 + rise * 0.6), (236, 197 + rise), (224, 202 + rise * 0.7), (200, 204), (178, 204 - rise * 0.6)])
    paint(picture, mask, WHITE, BLACK)
    paint(picture, mask & (np.abs(YY - 200 - (XX - 200) * rise / 32) < 1.2) & (picture == WHITE), ROSE)
    return add(picture, 200, 200)


def breaker(size, phase):
    """A wave on its way to the right, from a hump to one that curls over. The water is at 200, 200."""
    picture = layer()
    tall, wide = 9 + size * 11, 44 + size * 8
    curl = size * 5
    mask = blob([(200 - wide, 200), (200 - wide * 0.5, 200 - tall * 0.45), (200 - 4, 200 - tall), (214 + curl, 200 - tall * 0.95), (222 + curl, 200 - tall * 0.66),
                 (210 + curl * 0.3, 200 - tall * 0.5), (212, 200 - tall * 0.25), (226, 200), (200, 202)]) & (YY < 200)
    paint(picture, mask, ramp((200 - YY) / tall, [BLUE, TEAL, TEAL, CYAN]), NAVY)
    for band in range(1, 4):
        paint(picture, mask & (np.abs((200 - YY) - tall * band / 4 - 3 * np.sin((XX + phase * 5) / 9)) < 0.8), CYAN)
    dice = random.Random(phase)
    for _ in range(10 + size * 14):
        x = 200 + dice.uniform(-8, 22 + curl)
        y = 200 - tall + dice.uniform(-3, 4) + max(0, x - 214) * 0.25
        paint(picture, shape("ellipse", (x - 2, y - 1.5, x + 2, y + 1.5)), WHITE)
    for _ in range(8 + size * 5):
        x = 200 + dice.uniform(-wide, 30)
        paint(picture, shape("line", [(x, 200), (x + 6, 200)]), WHITE)
    return add(picture, 200, 200)


def says(what):
    """A bubble with what the crab has on its mind. Its tail is at 200, 200."""
    picture = layer()
    paint(picture, shape("ellipse", (170, 150, 230, 190)), WHITE, BLACK)
    paint(picture, shape("polygon", [(194, 187), (206, 187), (200, 200)]), WHITE, BLACK)
    paint(picture, shape("rectangle", (195, 184, 205, 188)), WHITE)
    if what == "her":
        paint(picture, blob([(200, 180), (189, 170), (190, 161), (196, 159), (200, 164), (204, 159), (210, 161), (211, 170)]), ROSE, RED)
    elif what == "fish":
        paint(picture, shape("polygon", [(207, 170), (218, 162), (215, 170), (218, 178)]), ROSE, BLACK)
        paint(picture, shape("ellipse", (182, 163, 209, 177)), CYAN, BLACK)
        picture[168:170, 187:189] = BLACK
    elif what == "gull":
        paint(picture, shape("ellipse", (189, 158, 207, 175)) | shape("polygon", [(191, 168), (204, 170), (208, 183), (186, 183)]), SILVER, BLACK)
        paint(picture, shape("polygon", [(191, 163), (176, 168), (191, 171)]), YELLOW, BLACK)
        picture[164:167, 194:197] = BLACK
        paint(picture, shape("line", [(182, 155), (218, 185)], width=3), ROSE)
    else:
        for x in (186, 200, 214):
            paint(picture, shape("ellipse", (x - 3, 168, x + 3, 174)), BLACK)
    return add(picture, 200, 200)


POINTS = 2, 3, 4  # The figures a gull knows. It has never needed a higher one.


def score(points):
    """A card on a stick, held at 200, 214."""
    picture = layer()
    paint(picture, shape("line", [(200, 190), (200, 216)], width=2), BROWN, BLACK)
    paint(picture, shape("rectangle", (185, 159, 216, 194)), WHITE, BLACK)
    figure = Image.new("1", (W, H))
    ImageDraw.Draw(figure).text((200.5, 177), str(points), fill=1, font=ImageFont.load_default(36), anchor="mm", stroke_width=1)
    paint(picture, np.array(figure), ROSE)
    return add(picture, 200, 214)


def timber(logs, rock=0, sunk=0):
    """One, two or three logs. Tied together they nearly make a raft."""
    picture = layer()
    for number in range(logs):
        y = 197 - (logs - 1 - number) * 6
        paint(picture, shape("polygon", [(162, y - 3 + rock), (238, y - 3 - rock), (238, y + 3 - rock), (162, y + 3 + rock)]), ramp((YY - y + 4) / 9, [SILVER, BROWN, RED]), BLACK)
        paint(picture, shape("ellipse", (158, y - 3 + rock, 165, y + 3 + rock)), YELLOW, BLACK)
    if logs > 1:
        for x in (176, 222):
            paint(picture, shape("line", [(x, 198 - logs * 6), (x - 3, 200)], width=2), WHITE, None)
    picture = np.roll(picture, sunk, 0)
    if sunk:
        picture[200:] = 0
        paint(picture, shape("line", [(154, 200), (246, 200)]) & ((XX + rock * 5) % 12 < 8), WHITE)
    return add(picture, 200, 199)


def music_note(kind):
    picture = layer()
    lines = [[(204, 200), (204, 188), (209, 192)], [(202, 200), (202, 189), (212, 187), (212, 198)]][kind]
    for grow, color in ((1, NAVY), (0, YELLOW)):
        for right, down in [(0, 0)] if not grow else [(1, 0), (-1, 0), (0, 1), (0, -1)]:
            paint(picture, shape("line", [(x + right, y + down) for x, y in lines]), color)
            for x, y in [lines[0]] + ([lines[-1]] if kind else []):
                paint(picture, shape("ellipse", (x - 5 + right, y - 2 + down, x + right, y + 2 + down)), color)
    return add(picture, 200, 200)


PLACED = {}  # Where a sprite goes that is drawn in its place.


def big_fish(gape):
    """The small one's grandfather, from the front. At 200 is the water when only his eyes and the top of his head are out of it.
    gape: how far his mouth is open, 0 to 2. It's under water, unless he comes up for it."""
    picture, back, side = layer(), mix(GRAY, NAVY), mix(CYAN, SILVER)
    head = blob([(164, 244), (165, 212), (171, 197), (182, 187), (201, 183), (220, 187), (231, 197), (237, 212), (238, 244)])
    paint(picture, head, side, BLACK)
    paint(picture, head & ~np.roll(head, 12, 0) & (YY < 206), back)
    for x, y in ((173, 206), (229, 206), (178, 212), (225, 212)):
        paint(picture, shape("arc", (x - 4, y - 4, x + 4, y + 4), start=-70, end=70) & head, mix(GRAY, CYAN))
    for x in (199, 205):
        paint(picture, shape("line", [(x, 200), (x, 201)]), BLACK)
    # A mouth from one side to the other.
    drop_ = gape * 5
    mouth = blob([(174, 212), (186, 206), (202, 204), (218, 206), (230, 212), (222, 214 + drop_), (202, 215 + drop_), (182, 214 + drop_)])
    paint(picture, mouth, mix(RED, BLACK), BLACK)
    for x in range(181, 226, 7):
        y = 206 + abs(x - 202) * 0.18
        paint(picture, shape("polygon", [(x - 3, y), (x + 3, y), (x, y + 6)]), WHITE)
    for x in (190, 214):
        paint(picture, shape("ellipse", (x - 10, 175, x + 10, 195)), WHITE, BLACK)
        paint(picture, shape("ellipse", (x + 1, 184, x + 5, 189)), BLACK)
    for way in (-1, 1):  # Between them they say it all.
        brow = [(202 + way * 2, 187), (202 + way * 3, 181), (202 + way * 21, 171), (202 + way * 25, 175), (202 + way * 22, 179)]
        paint(picture, shape("polygon", brow), back, BLACK)
    picture[228:] = 0
    return add(picture, 200, 200)


def bitten(stage):
    """What the gull leaves of a fish: 0 all of it, then bite by bite, and 4 only the bones."""
    def body(draw):
        draw.polygon([(24, 29), (13, 21), (16, 29), (13, 37)], fill=2)
        draw.ellipse((22, 23, 44, 35), fill=1)
        draw.polygon([(30, 24), (38, 24), (30, 18)], fill=2)
        draw.line([(27, 31), (40, 31)], fill=3)
        bites = [(31, 15, 41, 26), (23, 16, 33, 28), (30, 30, 40, 41), (22, 29, 33, 42)][:stage]
        for bite in bites:
            draw.ellipse(bite, fill=0)
        if stage:
            draw.line([(20, 29), (38, 29)], fill=3)
            for x in (26, 30, 34)[3 - min(3, stage):]:
                draw.line([(x, 26), (x, 32)], fill=3)
        if stage == 4:
            draw.ellipse((36, 24, 45, 34), fill=1)
        draw.point([(40, 27), (41, 27), (40, 28)], fill=4)
    return turned(body, 0, [mix(CYAN, SILVER), ROSE, WHITE, BLACK], 60)


def foam(phase):
    """Where something large comes out of the water."""
    picture = layer()
    for y, first, last, gap in ((199, 156, 248, 15), (202, 164, 240, 12)):
        paint(picture, shape("line", [(first, y), (last, y)], width=2 if y == 199 else 1) & ((XX + phase * 5) % gap < gap - 5), WHITE)
    return add(picture, 200, 200)


def fishbone(angle):
    def body(draw):
        draw.line([(18, 30), (40, 30)], fill=1, width=2)
        draw.ellipse((37, 24, 49, 36), fill=1)
        draw.polygon([(20, 30), (11, 22), (14, 30), (11, 38)], fill=1)
        for x in (24, 29, 34):
            draw.line([(x, 25), (x, 35)], fill=1, width=2)
        draw.point([(44, 28), (43, 28), (44, 29), (43, 29)], fill=2)
    return turned(body, angle, [WHITE, BLACK], 60)


def morsel():
    picture = layer()
    paint(picture, shape("rectangle", (198, 198, 202, 200)), mix(CYAN, SILVER), BLACK)
    return add(picture, 200, 200)


def rod_sprite(x, y, tip, float_at, way, bent, wet):
    """A rod in the crab's claw, with a line and a float."""
    picture = layer()
    hand = (x + way * 22, y - 32)
    end = (tip[0] + way * bent * 4, tip[1] + bent * 9)
    rod = curve((hand[0] - way * 7, hand[1] + 9), ((hand[0] + end[0]) / 2 - way * 3, (hand[1] + end[1]) / 2 - 5 - bent * 5), end, 20)
    paint(picture, shape("line", [end, (float_at[0], float_at[1] - 5)]), WHITE)
    paint(picture, shape("line", [tuple(p) for p in rod], width=2), BROWN, BLACK)
    if wet:
        paint(picture, shape("ellipse", (float_at[0] - 3, float_at[1] - 6, float_at[0] + 3, float_at[1])), RED, BLACK)
        paint(picture, shape("line", [(float_at[0] - 8, float_at[1] + 1), (float_at[0] + 8, float_at[1] + 1)]) & (XX % 7 < 5), WHITE)
    else:
        paint(picture, shape("ellipse", (float_at[0] - 3, float_at[1] - 6, float_at[0] + 3, float_at[1])), ROSE, BLACK)
    rows, columns = np.nonzero(picture)
    number = add(picture, 0, 0)
    PLACED[number] = (int(columns.min()), int(rows.min()))
    return number


def star(length):
    picture = layer()
    for index in range(length):
        color = WHITE if index < length * 0.3 else CYAN if index < length * 0.6 else BLUE
        paint(picture, shape("rectangle", (300 - index * 3, 200 - index * 0.75, 302 - index * 3, 200 - index * 0.75)), color)
    paint(picture, shape("line", [(297, 200), (304, 200)]) | shape("line", [(300, 197), (300, 203)]), WHITE)
    return add(picture, 300, 200)


def glow(size):
    picture = layer()
    paint(picture, shape("ellipse", (200, 200, 200 + size, 200 + size)), YELLOW if size < 3 else LIME)
    return add(picture, 200, 200)


# --- What they do --------------------------------------------------------------------------------

# Sounds, by the engine's numbers.
SPLASH, CRY, THUD, SPOUT, SCRATCH, CLICK, WASH, PLIP, SWISH, PLUNK, SNORE, CRACKLE, CRUNCH, RAIN, DRUM, TOM, TUNE, HORN, CHIME = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 25

# The spots between which the engine lets whoever lives here walk.
PLACES = {"a": (314, 317), "b": (470, 332), "c": (541, 306), "d": (514, 292), "e": (410, 287), "f": (450, 302)}


BESIDE = 43  # A crab with its middle this far from the trunk's is clear of it.


FARNESS = 100_000  # Added to the number of a sprite that is out at sea or in the sky.
FAR, FAR_GLOWING = [], []  # Those sprites, in files of their own.
NEAR = [0]  # The pictures that are shown anywhere. Many were drawn only on the way to another.
GLOWING = []  # The sprites that light up what is near them. They get a file of their own.


class Event:
    """A row of frames. Each has the sprites to draw and perhaps a sound."""

    def __init__(self, ticks=7):
        self.ticks, self.frames, self.star, self.sleeper = ticks, [], None, None

    def show(self, *sprites, sound=None):
        self.frames.append((list(sprites), sound))

    def lay(self, start, actor, far=False):
        """Adds what one of them does from a frame on, in front of what is there. Whatever is far goes behind the palm
        and the decorations, and the engine sees to that."""
        for index, (sprites, sound) in enumerate(actor.frames, start):
            if far:
                sprites = [(FARNESS + number, *place) for number, *place in sprites]
            while len(self.frames) <= index:
                self.frames.append(([], None))
            before, heard = self.frames[index]
            self.frames[index] = (before + sprites, heard or sound)
        return start + len(actor.frames)

    def hear(self, frame, sound):
        """A sound at a frame, with nothing to see."""
        silent = Actor(0, 0).gone(1)
        silent.frames[0] = ([], sound)
        self.lay(frame, silent)

    def behind(self, *sprites):
        """Draws these over all of it."""
        self.frames = [(shown + list(sprites), sound) for shown, sound in self.frames]


class Actor:
    """Someone who does one thing after another. Everyone is drawn looking to the right."""

    def __init__(self, x, y, left=False):
        self.x, self.y, self.left, self.frames = x, y, left, []

    def show(self, number, sound=None, rise=0.0):
        self.frames.append(([at(number, self.x, self.y - rise, self.left)], sound))

    def wait(self, count, sprites, pace=6, bob=0.0, sound=None):
        for index in range(count):
            self.show(sprites[index // pace % len(sprites)], sound if index == 0 else None, bob * math.sin(len(self.frames) / 3.5))
        return self

    def go(self, x, y, speed, sprites, pace=2, bob=0.0, arc=0.0, turn=True):
        """Moves on, so many dots in each frame."""
        x0, y0 = self.x, self.y
        count = max(1, round(math.hypot(x - x0, y - y0) / speed))
        if turn and x != x0:
            self.left = x < x0
        for index in range(1, count + 1):
            share = index / count
            self.x, self.y = x0 + (x - x0) * share, y0 + (y - y0) * share
            self.show(sprites[index // pace % len(sprites)], None, bob * math.sin(len(self.frames) / 3.5) + arc * math.sin(math.pi * share))
        return self

    def gone(self, count):
        self.frames += [([], None)] * count
        return self


# How the scenes keep up with Johnny. His last about half a minute, and he walks 45 dots in a second.
# So of the frames drawn below every other one is left out. Where animals are the show, it's one in three.
HELD = 42  # How high over his feet the lower edge of a thing is that he holds up with both claws.
CALM = {"dreams", "sleeps", "she looks in", "sleeps on", "arrival", "blanket", "night light", "sleepwalks", "dolphins at night", "snail at night",
        "nut at night", "whale at night", "bubble at night"}
WATCHED = {"dolphins", "whale", "turtle", "turtle at sea", "sailboat", "butterfly", "sunset", "fireflies", "shooting stars", "snail", "ride"}


def quicken(name, event):
    if name in CALM:
        return
    event.ticks = 6
    if name == "music":
        return
    kept, waiting = [], None
    for index, (sprites, sound) in enumerate(event.frames):
        waiting = sound or waiting
        if index % 3 < 2 if name in WATCHED else index % 2 == 0:
            kept.append((sprites, waiting))
            waiting = None
    if waiting:
        kept[-1] = kept[-1][0], waiting
    event.frames = kept


def events():
    found = {}
    floating = [bottle(t) for t in (16, 9, 2, -6, -12, -6, 2, 9)]
    wings = [gull_flying(w) for w in range(4)]
    stand = {pose: gull_standing(pose) for pose in ("ahead", "back", "down", "preen", "call", "reach", "gulp", "peek", "left foot", "right foot")}
    leaps = [dolphin(a) for a in (52, 42, 31, 20, 8, -4, -16, -28, -40, -52)]
    jumps = [fish(a) for a in (55, 30, 0, -30, -55)]
    fins = [fin(s) for s in range(3)]
    fins = [fins[s] for s in (0, 1, 2, 2, 1, 0)]
    tiny = [splash(s, 0.34, 5) for s in range(7)]
    middle = [splash(s, 0.8, 9) for s in range(7)]
    large = [splash(s, 1.15, 13) for s in range(7)]
    boats = [sailboat(r) for r in (-2, -1, 0, 1)]
    boats = [boats[i] for i in (0, 1, 2, 3, 2, 1)]
    nuts = [coconut(t) for t in range(8)]
    afloat = [coconut(t, 7) for t in range(8)]
    risen = {(s, d): whale(s, d) for s, d in ((0, 34), (0, 22), (0, 11), (0, 4), (0, 0), (1, 0), (2, 0), (3, 0))}
    tails = [fluke(s) for s in range(5)]
    flutter = [butterfly(o) for o in (True, False)]
    trails = [star(n) for n in (8, 20, 34, 44)]
    glows = glow(2), glow(4)
    puffs = [add(flying_sand(seed), 200, 199) for seed in range(4)]
    snores = [letter_z(size) for size in (3, 5, 7)]
    bubbles = [bubble(size) for size in (2, 4, 6)]
    drips = [spray(seed) for seed in range(3)]
    conch, castles, love = shell(), [castle(stage) for stage in range(5)], heart()
    flames, puff_, wood, meals = [fire(stage) for stage in range(5)], [smoke(size) for size in (3, 5, 7)], sticks(), [roast(stage) for stage in range(5)]
    twig_, bloom, friends, cards = twig(), flower(), [friend(stage) for stage in range(4)], {points: score(points) for points in POINTS}
    bubble_of = {what: says(what) for what in ("her", "fish", "gull", "...")}
    lamp_ = lantern()
    GLOWING.extend([*flames[1:], *glows, lamp_])
    pole, crawling, doodles = fishing_pole(), [snail(s) for s in (False, True)], [doodle(stage) for stage in range(4)]
    band, letters = headband(), [paper(lines) for lines in range(5)]
    boots, flasks = [boot(tilt) for tilt in (-14, 0, 14, 0)], [bottle(tilt, True) for tilt in range(0, 360, 45)]
    def spins(number):
        """The same thing in four ways, round its middle."""
        turns = []
        for turn in range(4):
            SPRITES.append(np.rot90(SPRITES[number], turn).copy())
            ANCHORS.append((SPRITES[-1].shape[1] // 2, SPRITES[-1].shape[0] // 2))
            turns.append(len(SPRITES) - 1)
        return turns

    # What he has behind the palm.
    hoard = {"boot": boots, "bottle": flasks, "nut": nuts, "twig": spins(twig_), "shell": spins(conch), "fan": spins(scallop(False)), "horn": spins(horn_shell(False)),
             "hat": spins(nautilus(False)), "hair": spins(seaweed()), "weight": spins(branch_ashore(False)), "disc": spins(sand_dollar(False)), "float": spins(glass_float(False))}
    palm = [(len(SPRITES), 442, 148, False), (len(SPRITES) + 1, 365, 122, False)]
    for picture, x, y in ((np.where(crown() > 0, 0, trunk()), 442, 148), (crown(), 365, 122)):
        SPRITES.append(cut(picture, x, y))
        ANCHORS.append((0, 0))

    beds = [heap(size) for size in (9, 10, 12)]
    flap = [wings[i] for i in (0, 1, 2, 3, 2, 1)]
    soar = flap * 3 + [wings[1]] * 16 + flap * 2 + [wings[1]] * 22

    cache = {}

    def once(make, *key):
        """Draws a picture the first time it's needed."""
        if (make, key) not in cache:
            cache[make, key] = make(*key)
        return cache[make, key]

    def dipped(number, y, waterline):
        """The part of a sprite that is above the water, when its point is at y."""
        rows = round(waterline) - round(y - ANCHORS[number][1])
        return once(cut_off, number, rows) if 0 < rows < SPRITES[number].shape[0] else number if rows > 0 else None

    def settles(gull):
        """In the air its wings reach below its feet. So it comes down with them up and its body as high as when it stands, and leaves the same way."""
        flies = [bool(sprites) and sprites[0][0] in wings for sprites, _ in gull.frames]

        def lift(index, share, wing):
            (number, _, _, left), *more = gull.frames[index][0]
            x, y = place_of(gull.frames[index][0][0])
            if share > 0.4:
                number = wings[wing]
            gull.frames[index] = ([at(number, x, y - 15 * share, left)] + more, gull.frames[index][1])

        for index in range(1, len(flies)):
            if flies[index] != flies[index - 1]:
                for step in range(14):
                    near = index - 1 - step if flies[index - 1] else index + step
                    if 0 <= near < len(flies) and flies[near]:
                        lift(near, 1 - step / 14, (0, 1, 1, 0)[step % 4])
        return gull

    def comes_up(actor, thing, count, way=1):
        """Out of the sand, or with way -1 back into it."""
        x, y, tall = actor.x, actor.y, ANCHORS[thing][1]
        for index in range(1, count + 1):
            deep = tall * (1 - index / count if way > 0 else index / count)
            part = dipped(thing, y + deep, y)
            actor.frames.append(([at(part, x, y + deep)] if part else [], None))
        return actor

    def place_of(sprite):
        """The point a sprite was put at."""
        number, x, y, left = sprite
        return x + (SPRITES[number].shape[1] - ANCHORS[number][0] if left else ANCHORS[number][0]), y + ANCHORS[number][1]

    def digs_in(snail_):
        """It lives under the palm: out of the sand at the beginning, and back at the end."""
        count = 16
        for index in range(count):
            for frame, deep in ((index, 20 * (1 - index / count)), (len(snail_.frames) - 1 - index, 20 * (1 - index / count))):
                (number, _, _, left), *_ = snail_.frames[frame][0]
                x, y = place_of(snail_.frames[frame][0][0])
                part = dipped(number, y + deep, y)
                snail_.frames[frame] = ([at(part, x, y + deep, left)] if part else [], None)

    def based(number):
        """The same sprite, placed by the middle of its lower edge."""
        SPRITES.append(SPRITES[number])
        ANCHORS.append((SPRITES[number].shape[1] // 2, SPRITES[number].shape[0]))
        return len(SPRITES) - 1

    rims = {}

    class Crab(Actor):
        """The one who lives here. Its days are what the scenes are about."""

        def __init__(self, x, y, lady=False, shift=0):
            super().__init__(x, y)
            self.lady, self.carries, self.wears, self.breath = lady, None, None, 0
            self.eases = None  # The last frame with a pose, and where his claws and his eyes were.
            self.higher = 0  # How far over its feet those of what it wears are.
            self.has_with_it = None  # What one claw holds at a place of its own: the sprite, which claw, and where the claw is.
            self.sinks = 0  # How far what it carries is down in the hole behind it, from 0 to 1.
            self.posed, self.hands, self.bodies, self.arms = None, [None, None], set(), set()
            self.side = 1  # The claw he has a stick in.
            self.where = []  # For each frame how far right of the trunk, how far down, and whether behind it.
            self.palm = (palm[0][0], palm[0][1] + shift, *palm[0][2:])

        def eased(self, claws, stalk, sharp):
            """His arms and his eyes need a moment to get where they're going. sharp: not now."""
            ups = claws if isinstance(claws, tuple) else tuple(11 if claws & bit else 0 for bit in (2, 1))
            before, self.eases = self.eases, (self.now + 1, ups, stalk)
            if before is None or before[0] != self.now or sharp:
                return claws, stalk
            on_way = lambda old, new: new if abs(new - old) < 4 else round(old + (new - old) * 0.55)
            ups, stalk = tuple(map(on_way, before[1], ups)), on_way(before[2], stalk)
            self.eases = self.now + 1, ups, stalk
            return {(0, 0): 0, (0, 11): 1, (11, 0): 2, (11, 11): 3}.get(ups, ups), stalk

        def pose(self, step=0, claws=0, look=(0, 0), stalk=0, lids=0, low=0, sound=None, rise=0.0, sharp=False):
            high = claws == 3
            claws, stalk = self.eased(claws, stalk, sharp)
            look = tuple(max(-2, min(2, round(v))) for v in look)
            lids = lids or int(self.lady)  # She has seen better.
            self.posed, self.hands = (step, claws, look, stalk, lids, low, rise), [None, None]
            body = once(crab_sprite, step, claws, look, stalk, lids, low, self.lady, self.y > 200)
            self.bodies.add(body)
            self.show(body, sound, rise)
            sprites, _ = self.frames[-1]
            if self.wears is not None:
                sprites.append(at(self.wears, self.x, self.y - rise + low - self.higher))
            things = self.carries if isinstance(self.carries, tuple) else (self.carries,)
            held = []
            for index, thing in enumerate(things):
                if thing is None:
                    continue
                x, y, side = self.where_held(thing, index, len(things), high)
                x, y = self.x + x, self.y - rise + low * (not self.sinks) + y
                if self.sinks:
                    y += (self.y + ANCHORS[thing][1] - y) * self.sinks
                    part = dipped(thing, y, self.y - 2)
                    if part:
                        sprites.insert(0, at(part, x + (self.x - x) * self.sinks, y))
                        held.append((sprites[0], side))
                else:
                    sprites.append(at(thing, x, y))
                    held.append((sprites[-1], side))
            for sprite, side in held[:2]:
                self.grips(sprite, side)
            if self.has_with_it:
                thing, *claw = self.has_with_it
                sprites.append(at(thing, self.x, self.y - rise + low))
                self.claws_at(*claw)
            if self.is_behind(self.x, self.y) and abs(self.x - self.palm[1] - 26) < BESIDE:
                sprites.append(self.palm)
            self.where += [None] * (self.now - 1 - len(self.where))
            self.where.append((self.x - self.palm[1] - 26, self.y, self.is_behind(self.x, self.y)))
            return self

        @staticmethod
        def is_behind(x, y):
            """Whoever has its feet above this line is behind the palm, and the engine sees it the same way."""
            return y < 294

        def leads(self, side):
            self.side = side
            return self

        @staticmethod
        def is_stick(thing):
            """Whether it's long and thin, and goes through one claw."""
            tall, wide = SPRITES[thing].shape
            return tall > 30 and np.count_nonzero(SPRITES[thing][-tall // 3:].any(0)) < 12

        def where_held(self, thing, index, count, high):
            """From his feet, and in which claw: -1, 1, or 0 for both."""
            stick = self.is_stick(thing)
            if count == 2:
                return (-24, 24)[index], (-41 if high else -31) + stick * 16, (-1, 1)[index]
            if stick:
                return 22 * self.side, -25 if high else -17, self.side
            if count == 3:  # One in each claw and one on his head.
                return (-24, 24, 0)[index], (-41, -41, -32)[index] + (0 if high else 10 if index < 2 else 0), (-1, 1, None)[index]
            return 0, -HELD if high else 11 - HELD, 0

        def holds(self, *sprites, side=0):
            """Something in his claws, wherever they can reach it. side: -1 or 1 for only one of them."""
            self.adds(*sprites)
            for sprite in sprites:
                self.grips(sprite, side)
            return self

        def grips(self, sprite, side=0):
            """Bends his arms to a thing that's in this picture already, and lays his claws over its edges."""
            number, left, top, mirrored = sprite
            low, rise = self.posed[-2:]
            mask = SPRITES[number][:, ::-1] > 0 if mirrored else SPRITES[number] > 0
            tall = mask.shape[0]
            if tall < 5:  # There's hardly anything of it yet.
                return self
            x0, y0 = left - self.x, top - (self.y - rise + low)  # From his feet.
            reaches = lambda way, x, y: math.hypot(x - way * 12, y + 13) < 39 and y < -3
            edges = lambda row: (lambda columns: (x0 + columns[0], x0 + columns[-1]))(np.nonzero(mask[max(0, row - 1):row + 2].any(0))[0])
            row = max(0, min(tall - 2, round(min(max(tall - max(3, min(9, tall * 0.35)), -52 - y0), -11 - y0))))
            first, last = edges(row)
            middle = (first + last) / 2
            grips = {}
            if side or last - first < 9:  # In one claw: a stick goes through it, and anything else sits in it.
                way = side or (1 if middle >= 0 else -1)
                if tall > 30 and last - first < 12:
                    row = max(0, min(tall - 4, round(-33 - y0)))
                    first, last = edges(row)
                    grips[way] = (first + last) / 2 + way * 2, y0 + row + 6, 0
                else:
                    first, last = edges(tall - 3)
                    grips[way] = (first + last) / 2 + way * 2, y0 + tall + 2, 0
            elif last - first > 52:  # Too wide for his arms, so from below.
                for way in (-1, 1):
                    column = round(way * 19 - x0)
                    if 0 <= column < mask.shape[1] and mask[:, column].any():
                        grips[way] = way * 19, y0 + np.nonzero(mask[:, column])[0][-1] + 3, 0
            else:
                for way, edge in ((-1, first), (1, last)):
                    grips[way] = edge + way * 4, y0 + row + 5, -way * 38
                if first > 6:  # It's all on one side of him, so he has it by its near end.
                    grips = {1: (first - 1, y0 + row + 5, 38)}
                if last < -6:
                    grips = {-1: (last + 1, y0 + row + 5, -38)}
            if number in rims:
                here = place_of(sprite)
                grips = {way: (here[0] - self.x + x, here[1] - (self.y - rise + low) + y, tilt) for way, x, y, tilt in rims[number]}
            for way, (x, y, tilt) in grips.items():
                if number in rims or reaches(way, x, y):
                    self.hands[way > 0] = round(x), round(y), tilt
            return self.bends([way for way in grips if self.hands[way > 0]])

        def claws_at(self, way, x, y, tilt=0):
            """One claw at a place from his feet, over what it holds there."""
            self.hands[way > 0] = round(x), round(y), tilt
            return self.bends([way])

        def bends(self, ways):
            """Draws him again with his claws where they are now, and those of some of his arms over what they hold."""
            step, claws, look, stalk, lids, low, rise = self.posed
            if ways:
                sprites = self.frames[-1][0]
                body = next(index for index, (old, *_) in enumerate(sprites) if old in self.bodies)
                new = once(crab_sprite, step, claws, look, stalk, lids, low, self.lady, self.y > 200, tuple(hand is not None for hand in self.hands))
                self.bodies.add(new)
                sprites[body] = new, sprites[body][1] + ANCHORS[sprites[body][0]][0] - ANCHORS[new][0], sprites[body][2] + ANCHORS[sprites[body][0]][1] - ANCHORS[new][1], False
                sprites[:] = [sprite for sprite in sprites if sprite[0] not in self.arms]
                body = next(index for index, sprite in enumerate(sprites) if sprite[0] == new)
                for way in (-1, 1):
                    if self.hands[way > 0]:
                        x, y, _ = self.hands[way > 0]
                        arm = once(arm_to, way, x, y, max(0, low))
                        self.arms.add(arm)
                        sprites.insert(body, at(arm, self.x, self.y - rise + low))
                for way in ways:
                    x, y, tilt = self.hands[way > 0]
                    self.adds(at(once(claw_over, way, tilt), self.x + x, self.y - rise + low + y))
            return self

        def sets_down(self, *goals, count=10, look=None):
            """What he holds goes to the sand in his claws. goals: where each thing's place is then."""
            things = self.carries if isinstance(self.carries, tuple) else (self.carries,)
            self.carries = None
            for index in range(1, count + 1):
                self.moves(things, goals, index / count, look)
            return self

        def picks_up(self, thing, *goals, count=10, look=None, other=None):
            """And up again. other: what he has in his left claw already."""
            things, self.carries = thing if isinstance(thing, tuple) else (thing,), None
            for index in range(count):
                self.moves(things, goals, 1 - index / count, look, other)
            self.carries = (other, *things) if other is not None else thing
            return self

        def moves(self, things, goals, share, look=None, other=None):
            """One picture on the way from where he holds them to the sand. share: how far down."""
            share = share * share * (3 - 2 * share)
            side = (goals[0][0] > self.x + 6) - (goals[0][0] < self.x - 6)
            self.pose(0, 3 if share < 0.3 else 0, look or (side * 2 if len(goals) == 1 else 0, round(-1 + 3 * share)), low=round(4 * math.sin(math.pi * share)))
            count = len(things) + (other is not None)
            if other is not None:
                x, y, way = self.where_held(other, 0, 2, True)
                self.holds(at(other, self.x + x, self.y + y), side=way)
            for index, (thing, goal) in enumerate(zip(things, goals), other is not None):
                x, y, way = self.where_held(thing, index, count, True)
                x, y = self.x + x, self.y + y
                self.holds(at(thing, x + (goal[0] - x) * share, y + (goal[1] - y) * share), side=way)

        def frees_a_claw(self, thing, count=8, look=None):
            """What he has in both claws goes into the left one, and it stays there."""
            self.carries = None
            (x0, y0, _), (x1, y1, way) = self.where_held(thing, 0, 1, True), self.where_held(thing, 0, 2, True)
            for index in range(1, count + 1):
                share = index / count
                self.pose(0, 3 if share < 0.5 else 0, look or (1, 1))
                self.holds(at(thing, self.x + x0 + (x1 - x0) * share, self.y + y0 + (y1 - y0) * share), side=way if share > 0.5 else 0)
            return self

        def adds(self, *more):
            """Something it has with it. If the crab is behind the palm, so is that."""
            sprites, _ = self.frames[-1]
            place = sprites.index(self.palm) if self.palm in sprites else len(sprites)
            sprites[place:place] = more
            return self

        def rest(self, count, look=(0, 0), lids=0, **more):
            for _ in range(count):
                self.pose(0, look=look, lids=2 if len(self.frames) % 41 == 40 else lids, **more)
            return self

        def to(self, x, y, speed=3.6, claws=0, look=None):
            x0, y0 = self.x, self.y
            trunk = self.palm[1] + 26
            if self.is_behind(x0, y0) != self.is_behind(x, y):  # From behind the palm to the front: only beside it.
                share = (294 - y0) / (y - y0)
                if abs(x0 + (x - x0) * share - trunk) < BESIDE:
                    near = x0 if abs(x0 - trunk) >= BESIDE else x if abs(x - trunk) >= BESIDE else x0 + (x - x0) * share
                    side = trunk + (BESIDE if near >= trunk else -BESIDE)
                    if self.is_behind(x0, y0):
                        steps = [(side, min(y0, 293)), (side, 296)]
                    else:
                        steps = [(side, 296), (side, min(y, 293))]
                    for goal in steps:
                        if math.hypot(goal[0] - self.x, goal[1] - self.y) > 1:
                            self.walks(*goal, speed, claws, look)
            return self.walks(x, y, speed, claws, look)

        def walks(self, x, y, speed, claws, look):
            x0, y0 = self.x, self.y
            count = max(1, round(math.hypot(x - x0, y - y0) / speed))
            for index in range(1, count + 1):
                self.x, self.y = x0 + (x - x0) * index / count, y0 + (y - y0) * index / count
                foot = index // 2 % 2  # The body goes up and down with the legs, and so does a claw that has nothing to do.
                self.pose(1 + foot, ((3, 0), (0, 3))[foot] if claws == 0 and not self.lady else claws, look or ((x > x0) * 2 - 1, 0), rise=foot)
            return self

        def wave(self, count, look=(0, 0), pace=5, claws=(1, 2), sound=None):
            for index in range(count):
                self.pose(0, claws[index // pace % len(claws)], look, sound=sound if index == 0 else None)
            return self

        def hop(self, times=1, high=12, look=(0, -1), claws=3):
            for _ in range(times):
                for index in range(7):  # He bends his knees before it and after it.
                    self.pose(index % 2, claws, look, 2 if 0 < index < 6 else 0, low=(0, 4)[index in (0, 6)], rise=high * (0, 0.5, 0.9, 1, 0.9, 0.5, 0)[index])
            return self

        def watch(self, count, where, stalk=4, claws=0):
            """Keeps its eyes on something. where gives its place for each frame."""
            for _ in range(count):
                x, y = where(len(self.frames))
                near = max(1, math.hypot(x - self.x, y - self.y + 28)) / 2.4
                blink = len(self.frames) % 47 == 46
                self.pose(0, claws, ((x - self.x) / near, (y - self.y + 28) / near), stalk, 2 if blink else 0)
            return self

        def dig(self, count, look=(0, 2)):
            """One claw reaches into the sand while the other throws some of it over his shoulder. He leans to the side
            that digs, so behind the palm one sees his eye and his arm at one side of the trunk and then at the other."""
            middle, hidden = self.x, self.is_behind(self.x, self.y) and abs(self.x - self.palm[1] - 26) < 20
            for index in range(count):
                turn = index / 12 % 1
                side = -1 if turn < 0.5 else 1
                part = turn * 2 % 1
                down, up = (-5, 3) if part < 0.35 else (-2, 9) if part < 0.6 else (4, 14)
                self.x = middle + side * math.sin(math.pi * part) * (9 if hidden else 3)
                self.pose(1 + index // 3 % 2, (down, up) if side < 0 else (up, down), (side * 2 if hidden else look[0], look[1]), 3 if hidden else 0,
                          sound=SCRATCH if index % 9 == 0 else None)
                self.adds(at(puffs[index // 2 % 4], middle + side * (24 if hidden else 18), self.y))
            self.x = middle
            return self

        def behind_palm(self, digs=10):
            """Where it keeps its things."""
            return self.to(self.palm[1] + 26, 289, 6).rest(4, (0, 1)).dig(digs)

        def takes(self, things):
            """Out of the hole it has dug behind the palm. It may be wider than the trunk, so one sees it come up."""
            self.carries = things
            for index in range(12):
                self.sinks = 1 - index / 12
                self.pose(index // 3 % 2, 3, (0, 1))
            self.sinks = 0
            return self

        def buries(self):
            """Into the hole with it."""
            for index in range(1, 13):
                self.sinks = index / 12
                self.pose(index // 3 % 2, 3 if index < 5 else 0, (0, 2), sound=SCRATCH if index == 1 else None)
            self.sinks, self.carries = 0, None
            return self

        def fetches(self, *things):
            """Nothing comes from nowhere..."""
            return self.behind_palm().takes(things).rest(3, (0, 0), claws=3)

        def stows(self, speed=4.5):
            """...and nothing is gone while one looks. Whatever it holds goes back behind the palm."""
            self.to(self.palm[1] + 26, 289, speed, 3).rest(4, (0, 1), claws=3)
            return self.buries().dig(12).rest(4)

        def puts_on(self, thing, count=8, lower=0):
            """From over its head to where it wears it. lower: how far its feet are from the thing's."""
            self.carries = None
            for index in range(1, count + 1):
                self.pose(0, 3, (0, -2))
                self.holds(at(thing, self.x, self.y - HELD + (HELD - lower) * index / count))
            self.wears = thing
            self.higher = lower
            return self

        def takes_off(self, count=8):
            thing, self.wears = self.wears, None
            for index in range(1, count + 1):
                self.pose(0, 3, (0, -2))
                self.holds(at(thing, self.x, self.y - self.higher - (HELD - self.higher) * index / count))
            self.carries = thing
            return self

        def douses(self, event, x, y):
            """Sand on the fire, and then a dance on the sand until it's flat."""
            side = 2 if x > self.x else -2
            begin = self.now
            self.dig(26, (side, 2))
            heaped = self.now
            self.rest(5, (side, 2)).to(x, y, 3)
            for index in range(24):
                self.pose(index // 2 % 2, 0, (0, 2), low=index // 3 % 2 * 2, sound=SCRATCH if index % 9 == 0 else None)
                self.adds(at(puffs[index // 2 % 4], self.x + (-14, 14)[index // 6 % 2], self.y))
            event.lay(begin, Actor(x, y).wait(12, [flames[4]]).wait(heaped - begin - 12, [flames[0]]))
            event.lay(begin + 8, Actor(x, y).wait(heaped - begin - 8, puffs, 2))
            event.lay(heaped, Actor(x, y).wait(self.now - heaped - 14, [beds[2]]).wait(8, [beds[0]]))
            return self

        def rummages(self, event, *things):
            """What it has there flies out on both sides, and into the sea, until it has found the right thing. Call this before laying the crab."""
            self.behind_palm(4)
            begin = self.now
            for number, name in enumerate(things):
                thing = hoard[name]
                goal, high = (((622, 358), (600, 350), (634, 366), (610, 362)), ((240, 354), (218, 362), (252, 360), (226, 350)))[number % 2][number // 2 % 4], (150, 130, 95, 170, 120)[number % 5]
                flight = Actor(472, 276)
                for index in range(1, 7):  # Up out of the hole.
                    flight.y = 290 + ANCHORS[thing[0]][1] * (1 - index / 7)
                    part = dipped(thing[0], flight.y, 290)
                    flight.show(part) if part is not None else flight.gone(1)
                for index in range(1, 29):
                    share = index / 28
                    flight.x, flight.y = 472 + (goal[0] - 472) * share, 290 + (goal[1] - 290) * share - 4 * high * share * (1 - share)
                    flight.show(thing[index // 2 % len(thing)])
                event.lay(begin + number * 7, flight)
                event.lay(begin + number * 7 + 33, drop(*goal, middle if name == "weight" else tiny, PLUNK if number % 2 or name == "weight" else PLIP))
                if name == "float":  # It was made for this.
                    swims = Actor(*goal)
                    way = 1 if goal[0] > 400 else -1
                    while -40 < swims.x < 680:
                        part = dipped(thing[0], swims.y + math.sin(len(swims.frames) / 4), swims.y + 5)
                        swims.show(part, rise=-math.sin(len(swims.frames) / 4))
                        swims.x += way * 1.6
                    event.lay(begin + number * 7 + 34, swims)
            for index in range(len(things) * 7 + 14):
                self.pose(index // 2 % 2, index // 3 % 2 + 1, ((-1, 2), (1, 2))[index // 8 % 2], sound=SCRATCH if index % 9 == 0 else None)
                self.adds(at(puffs[index // 2 % 4], self.x + (-22, 22)[index // 5 % 2], self.y))
            return self.rest(5, (0, 2), stalk=5)

        def rages(self, count, look=(0, -2)):
            """Not again!"""
            for index in range(count):
                jump = 9 * math.sin(math.pi * (index % 12) / 11) if index % 24 < 12 else 0
                self.pose(index // 2 % 2, (3, 0)[index // 3 % 2] if index % 24 < 12 else (1, 2)[index // 3 % 2], look, 2, 3, sound=CLICK if index % 8 == 0 else None, rise=jump)
                self.adds(at(puff_[index % 12 // 6], self.x + (-9, 9)[index // 12 % 2], self.y - 46 - index % 12 * 1.6))
            return self

        def sink(self, deep):
            self.show(once(crab_in, deep, 0, (0, 0), 0))
            return self

        def swim(self, x, y, speed=2.6, look=None, deep=16):
            x0, y0 = self.x, self.y
            count = max(1, round(math.hypot(x - x0, y - y0) / speed))
            for index in range(1, count + 1):
                self.x, self.y = x0 + (x - x0) * index / count, y0 + (y - y0) * index / count
                stroke = index // 4 % 4
                self.show(once(crab_in, deep + (index // 8 % 2), (0, 1, 0, 2)[stroke], look or ((x > x0) * 2 - 1, 0), stroke, self.lady))
            return self

        def goes_under(self, event, start):
            """Deeper and deeper, until there are only bubbles. start: when it is laid in the event."""
            for deep in (18, 20, 22, 24, 26, 28, 30, 32, 34):
                for _ in range(2):
                    self.show(once(crab_in, deep, 0, (-1, 0), 0, self.lady))
            for index in range(5):
                event.lay(start + self.now - 8 + index * 3, Actor(self.x - 8 + index * 7 % 17, self.y - 3).wait(3, [bubbles[0]]).wait(3, [bubbles[1]]))
            return self

        def wade(self, x, y, out=True):
            """Between the water and the sand."""
            x0, y0 = self.x, self.y
            for index in range(1, 9):
                self.x, self.y = x0 + (x - x0) * index / 8, y0 + (y - y0) * index / 8
                deep = [14, 12, 10, 8, 6, 4, 2, 0][index - 1 if out else 8 - index]
                self.show(once(crab_in, deep, 0, ((x > x0) * 2 - 1, 0), index // 2 % 4, self.lady))
            return self

        def shake(self):
            for index in range(16):
                self.pose(index % 2, 0, (0, 0), lids=2)
                self.x += (-2, 2)[index % 2]
                self.adds(at(drips[index % 3], self.x, self.y - 14))
            return self

        def bobs(self, count, look=(0, 0), claws=0, deep=24, lids=0):
            """In the water, at one place."""
            for index in range(count):
                self.show(once(crab_in, deep + index // 9 % 2, claws, look, index // 6 % 4, False, lids))
            return self

        @property
        def now(self):
            return len(self.frames)

    def look_around(gull, *poses):
        for pose in poses:
            gull.wait({"down": 7, "call": 9, "preen": 22}.get(pose, 16), [stand[pose]], sound=CRY if pose == "call" else None)
        return gull

    def leap(event, start, x, left=False, wide=120, high=88, y=366):
        way = -1 if left else 1
        for index, number in enumerate(leaps):
            share = (index + 0.5) / len(leaps)
            jumper = Actor(x + way * wide * share, y + 14 - (high + 10) * math.sin(math.pi * share), left)
            part = dipped(number, jumper.y, y)
            if part:
                jumper.show(part)
                event.lay(start + index, jumper)
        event.lay(start, drop(x, y, middle, SWISH))
        event.lay(start + len(leaps) - 1, drop(x + way * wide, y, large, SPLASH))
        return start + len(leaps) + 6

    def drop(x, y, rings, sound=None):
        water = Actor(x, y).wait(1, [rings[0]], sound=sound)
        for number, count in enumerate((1, 2, 2, 2, 3, 3), 1):
            water.wait(count, [rings[number]])
        return water

    def hop(event, start, x, y, left=False):
        """A small fish."""
        for index in range(10):
            share = (index + 0.5) / 10
            jumper = Actor(x + (-34 if left else 34) * share, y + 6 - 38 * math.sin(math.pi * share), left)
            part = dipped(jumps[index // 2], jumper.y, y)
            if part:
                jumper.show(part)
                event.lay(start + index, jumper)
        event.lay(start, drop(x, y, tiny))
        return event.lay(start + 9, drop(x + (-34 if left else 34), y, tiny, PLIP))

    def surface(animal, blows, drift=1.2):
        """The whale comes up, blows, and goes down with its tail in the air."""
        for deep in (34, 22, 11, 4):
            animal.wait(4, [risen[0, deep]])
        for _ in range(blows):
            animal.go(animal.x + 16 * drift, animal.y, drift, [risen[0, 0]], turn=False)
            for number, spout in enumerate((1, 2, 3, 3, 3, 2, 3, 2, 1)):
                animal.wait(2, [risen[spout, 0]], sound=SPOUT if number == 0 else None)
            animal.go(animal.x + 26 * drift, animal.y, drift, [risen[0, 0]], turn=False)
        for deep in (4, 11, 22, 34):
            animal.wait(4, [risen[0, deep]])
        animal.gone(10)
        animal.x -= 50
        for number in (0, 1, 2, 2, 2, 3, 4):
            animal.wait(3, [tails[number]], sound=SPLASH if number == 4 else None)
        return animal

    def swimming(turtle_, x, y, speed, count=0):
        """Low in the water: only the top of its shell and its head are out of it."""
        x0, y0 = turtle_.x, turtle_.y
        count = count or max(1, round(math.hypot(x - x0, y - y0) / speed))
        turtle_.left = x < x0 if x != x0 else turtle_.left
        for index in range(1, count + 1):
            turtle_.x, turtle_.y = x0 + (x - x0) * index / count, y0 + (y - y0) * index / count
            turtle_.show(once(turtle, index // 7 % 4, False, 19 + (index // 14 % 2)))
        return turtle_

    def wading(turtle_, x, y, out):
        x0, y0 = turtle_.x, turtle_.y
        deeps = (17, 14, 11, 8, 5, 2)
        for index in range(1, 37):
            turtle_.x, turtle_.y = x0 + (x - x0) * index / 36, y0 + (y - y0) * index / 36
            turtle_.show(once(turtle, index // 7 % 2, True, (deeps if out else deeps[::-1])[(index - 1) // 6]))
        return turtle_

    crawl = [turtle(s, True) for s in (0, 1)]
    tucked = turtle(0, True, 0, True)

    # The engine can move the island 100 dots down, so whatever swims in front of it stays above 380. It can also be
    # far to the left. Every scene begins and ends with the crab at one of the engine's places, see PLACES.
    A, B, C, D, E, F = (PLACES[name] for name in "abcdef")

    def raid(event, frame, x, y, thing, come=(740, 70), back=(-90, 60), hangs=(0, 22)):
        """The gull takes something that lies there. Lay it over the crab."""
        gull = Actor(*come).go(x, y - 26, 9, flap, 1)
        begin = frame - len(gull.frames)
        gull.go(*back, 8, flap, 1)
        for index in range(frame - begin, len(gull.frames)):
            sprites, _ = gull.frames[index]
            gull.frames[index] = ([at(thing, place_of(sprites[0])[0] + hangs[0], place_of(sprites[0])[1] + hangs[1])] + sprites, CRY if index in (frame - begin + 6, frame - begin + 34) else None)
        event.lay(begin, gull)

    # It digs itself a bed in the shade and sleeps, as far as the gull lets it.
    event = found["nap"] = Event()
    crab = Crab(*F).rest(14).to(424, 324).rest(8).wave(16, (0, -1), 8, (3, 0)).dig(28).rest(8, (0, 1))
    crab.pose(lids=1, low=4)
    visits, naps = [], []

    def lies(count, lids=2, low=8, look=(0, 0)):
        for _ in range(count):
            crab.pose(lids=lids, look=look, low=low + (crab.now // 18 % 2) * 2, sound=SNORE if crab.now % 72 == 0 and lids == 2 else None)

    def comes(x, y, *poses):
        gull = Actor(960, 40).go(500, 120, 8, soar, 1, 2).go(x, y, 6, flap, 1)
        lands = len(gull.frames)
        look_around(gull, *poses)
        leaves = len(gull.frames)
        gull.go(260, 120, 7, flap, 1).go(-110, 60, 7, soar, 1)
        settles(gull)
        return gull, lands, leaves

    # On its head.
    naps.append((crab.now + 10, 96))
    lies(120)
    gull, lands, leaves = comes(424, 303, "ahead", "down", "ahead", "down", "ahead", "call")
    visits.append((crab.now - lands, gull))
    begin = crab.now
    lies(40)
    lies(leaves - lands - 14 - (crab.now - begin), 1, look=(0, -2))
    lies(10, 0, look=(0, -2))
    crab.rages(40, (-2, -2)).rest(10, (-2, -1)).dig(12)
    # Beside it.
    naps.append((crab.now + 6, 60))
    lies(80)
    gull, lands, leaves = comes(374, 325, "ahead", "call", "ahead", "call", "ahead")
    visits.append((crab.now - lands, gull))
    lies(18)
    lies(leaves - lands - 18, 1, look=(-2, 0))
    crab.rages(24, (-2, -2)).rest(16, (0, 0), stalk=2)
    # Then where nobody can see it.
    for low in (6, 12, 18, 24):
        for _ in range(3):
            crab.pose(low=low, lids=1, sound=SCRATCH if low == 6 else None)
    hides = crab.now
    crab.wait(70, [beds[0], beds[1], beds[2], beds[1]], 6)
    naps.append((hides + 8, 46))
    gull, lands, leaves = comes(424, 313, "back", "ahead", "down", "call")
    visits.append((crab.now - lands, gull))
    crab.wait(leaves - lands - 3, [beds[0], beds[1]], 6)
    crab.pose(low=10, lids=3, look=(0, -2)).pose(low=4, lids=3, look=(0, -2))
    crab.rages(60, (-2, -2))
    for index in range(30):
        crab.pose(lids=1, low=4 + index // 9 % 2)
    crab.rest(10).to(*F)
    event.lay(0, crab)
    event.star = crab
    for start, count in naps:
        for index in range(0, count, 24):
            for step in range(26):
                event.lay(start + index + step, Actor(438 + step * 0.9 + 4 * math.sin(step / 3), 296 - step * 1.7).wait(1, [snores[min(2, step // 9)]]))
    for start, gull in visits:
        event.lay(start, gull)

    # Up the palm, a look down, and into the sea. There is a judge.
    def dives(style):
        event = Event()
        points = {"straight": 3, "roll": 4, "flat": 2}[style]
        crab = Crab(*E).rest(10).to(428, 304).rest(10, (1, -2), stalk=4).wave(16, (1, -2)).to(446, 306)
        path = [np.array(p) for p in curve((458, 300), (466, 232), (458, 172), 60)]
        for index in range(0, 60):
            x, y = path[index]
            ahead = path[min(59, index + 1)] - path[max(0, index - 1)]
            lean = math.degrees(math.atan2(ahead[0], -ahead[1]))
            crab.x, crab.y = x, y
            turn = round((90 - lean) / 9) * 9
            if index < 5:
                turn = 45
            crab.show(once(crab_turned, index // 2 % 2, 0, turn, False))
            if y < 214:
                crab.adds(palm[1])
            if index in (24, 40):  # It has to hold on for a moment.
                for _ in range(9):
                    crab.frames.append(crab.frames[-1])
        # Out on top, where the leaves carry all of it.
        crab.x, crab.y = 478, 141
        crab.gone(5)
        for low in (14, 6):
            for _ in range(3):
                crab.pose(low=low)
        crab.rest(12, (0, -1)).rest(12, (2, 0), stalk=2).to(462, 141, 3)
        if style == "flat":
            crab.wave(14, (2, 0), 7, (3, 0)).to(446, 141, 2).rest(8, (2, 0), claws=3)
            for index in range(18):  # Nobody has looked at that leaf yet.
                crab.x -= 0.5
                crab.pose(index % 2, (1, 2)[index // 2 % 2], (0, 2), 6)
            crab.pose(low=5, claws=3, look=(0, 2), stalk=7, sound=SWISH)
            water, high, fall = (214, 354), 60, 17
            angle = lambda index: 90 if index > 5 else index * 18
        elif style == "roll":
            crab.rest(12, (-1, 2), stalk=5).wave(24, (0, 0), 4).hop(3, 7, (-1, 1))
            water, high, fall = (196, 352), 230, 21
            angle = lambda index: index * 54 % 360
        else:
            crab.rest(12, (-1, 2), stalk=5).rest(8, (1, 0)).rest(14, (-2, 2), stalk=5).wave(18, (0, 0), 4).hop(2, 7, (-1, 1))
            water, high, fall = (196, 352), 190, 19
            angle = lambda index: max(0, min(180, index * 14 - 60))
        if style != "flat":
            for low in (3, 6, 6):
                crab.pose(low=low, claws=3)
        x0 = crab.x
        for index in range(1, fall + 1):
            share = index / fall
            crab.x = x0 + (water[0] - x0) * share
            crab.y = 141 - high * share + (water[1] + 14 + high - 141) * share ** 2
            number = once(crab_turned, index % 2, 3, angle(index), True)
            part = dipped(number, crab.y, water[1])
            if part:
                crab.show(part)
            else:
                crab.gone(1)
        event.lay(crab.now - 1, drop(*water, large, SPLASH))
        if style == "flat":
            event.hear(crab.now - 2, THUD)
            for side in (-34, 34):
                event.lay(crab.now, drop(water[0] + side, water[1] + 3, large))
        bubbling = crab.now + 12
        perch, comes = (524, 148), crab.now + 6  # Only now does it come. It has seen enough.
        judge = Actor(800, 40).go(*perch, 7, flap, 1)
        crab.gone(28)
        crab.x, crab.y = 214, water[1]
        crab.bobs(4, deep=29)
        for look in ((-2, 0), (0, 0), (2, 0)):
            crab.bobs(7, look)
        crab.bobs(24, (2, -2), 3 if style == "roll" else 0)  # Well?
        shows = crab.now
        crab.bobs(26, (2, -2), deep=20)
        crab.bobs(6, (0, 0), deep=20, lids=2).bobs(12, (2, -2), deep=20)
        if style == "flat":
            for deep in (24, 27, 30, 33):  # It would rather not have been seen.
                crab.bobs(3, (0, 0), deep=deep, lids=1)
            crab.gone(18)
            crab.bobs(6, (2, -2), deep=26)
        crab.bobs(20, (2, -2), 3, 18, 3)
        crab.swim(296, 338, 3.4).wade(312, 324).shake()
        crab.rages(48 if style == "straight" else 72, (2, -2))
        laughs = crab.now - 30
        crab.rest(10, (2, -2), lids=3)
        crab.rest(20, (0, 0), lids=1).to(*A)
        for index in range(10):
            blow = Actor(206 + (index * 7) % 17, 350).wait(3, [bubbles[0]]).wait(3, [bubbles[1]]).wait(2, [bubbles[2]])
            event.lay(bubbling + index * 3, blow)
        judge.left = True
        look_around(judge, "ahead")
        judge.wait(max(1, shows - comes - len(judge.frames) - 14), [stand["ahead"], stand["ahead"], stand["back"], stand["ahead"]], 15)
        judge.wait(7, [stand["down"]]).wait(7, [stand["ahead"]])
        raised = len(judge.frames)
        judge.wait(9, [stand["call"]], sound=CRY)
        while len(judge.frames) + comes < laughs:
            judge.wait(1, [stand["ahead"]])
        judge.wait(8, [stand["call"]], sound=CRY).wait(5, [stand["ahead"]]).wait(8, [stand["call"]], sound=CRY)
        event.lay(0, crab)
        begin = len(judge.frames)
        judge.go(800, 50, 8, flap, 1)
        settles(judge)
        for index in range(raised, len(judge.frames)):
            sprites, sound = judge.frames[index]
            gull_x, gull_y = place_of(sprites[0]) if index >= begin else perch
            side = 26 if index >= begin else -27
            card = at(cards[points], gull_x + side, gull_y - (0 if index >= begin else 32) + max(0, raised + 4 - index) * 5)
            judge.frames[index] = ([card] + sprites, sound)
        event.lay(comes, judge)
        event.star = crab
        return event

    found["dive"], found["dive with a roll"], found["dive flat"] = dives("straight"), dives("roll"), dives("flat")

    # The coconut comes down beside it. It rolls it into the sea.
    event = found["coconut"] = Event()
    crab = Crab(*F).rest(10).to(500, 324).rest(20).wave(20, (0, -1), 10, (3, 0)).rest(20)
    fall = crab.now
    crab.rest(12, (1, -2), stalk=4)
    for index in range(9):
        crab.pose(0, 3, (1, -2 + index // 2), rise=8 * math.sin(index / 2.6))
    crab.to(462, 326, 6, 3, (2, 0)).rest(16, (2, 0), stalk=4).to(498, 324, 2, 0, (2, 1)).rest(16, (2, 1))
    for _ in range(2):
        crab.pose(0, 1, (2, 1), sound=CLICK).wave(5, (2, 1), 5, (1,)).rest(9, (2, 1))
    crab.rest(12, (1, -2), stalk=3).rest(10, (2, 0))
    push = crab.now
    crab.to(538, 325, 1.3, 0, (2, 1))
    crab.rest(3)
    ends = crab.now
    crab.watch(26, lambda frame: (600, 334)).rest(10, (2, 0), stalk=5)
    crab.watch(56, lambda frame: (620 + (frame - ends) * 1.5, 350)).wave(24, (2, 0)).rest(60, (2, 0), stalk=3).rest(14, (2, 0), stalk=5).rest(12).to(*D)
    event.lay(0, crab)
    event.star = crab
    hangs = Actor(484, 164)  # Behind the leaves, until it slips.
    for index in range(1, 21):
        hangs.y = 164 + 32 * index / 20
        hangs.show(nuts[0])
    hangs.wait(28, [nuts[0], nuts[1], nuts[0], nuts[7]], 4)
    nut = Actor(484, 196).gone(fall + 8)
    for index in range(1, 9):
        nut.x, nut.y = 484 + 45 * index / 8, 196 + 124 * (index / 8) ** 2  # Out from under them, and to the side.
        if index < 5:
            hangs.x, hangs.y = nut.x, nut.y
            hangs.show(nuts[index % 8])
            nut.gone(1)
        else:
            nut.show(nuts[index % 8], THUD if index == 8 else None)
    event.lay(fall - 40, hangs, far=True)
    nut.go(533, 322, 0.6, nuts, 3, arc=12).wait(1, nuts, sound=THUD)
    start = nut.x
    roll = lambda: nuts[int((nut.x - start) / 5.5) % 8]
    while len(nut.frames) < push + 4:
        nut.show(nuts[0])
    speed = 1.3
    while nut.x < 586:  # Pushed at first, then down the slope by itself.
        speed = 1.3 if nut.x < 564 else speed + 0.45
        nut.x += speed
        nut.y = 322 + max(0, nut.x - 540) * 0.09 + max(0, nut.x - 566) * 0.35
        nut.show(roll())
    fell = len(nut.frames)
    nut.x, nut.y = nut.x + 4, nut.y + 6
    nut.show(dipped(roll(), nut.y + 3, nut.y))
    nut.show(afloat[3])
    event.lay(fell, drop(nut.x + 2, nut.y, tiny, PLUNK))
    nut.gone(5)
    for index in range(260):
        nut.x += min(1.5, index / 30)
        nut.y += 0.12 if nut.y < 356 else 0
        nut.show(afloat[index // 22 % 8], None, 1.2 * math.sin(index / 6))
    event.lay(0, nut)

    # Dolphins. Whoever lives here comes out to see them, and would like to jump that high.
    event = found["dolphins"] = Event()
    crab = Crab(*D).rest(16).to(556, 322).rest(12, (-2, 0), stalk=5)
    seen = crab.now
    for delay, y in ((0, 362), (22, 372), (40, 366)):
        event.lay(seen - 30 + delay, Actor(-40, y).go(300, y, 3.4, fins, 3).gone(1))
    start, places = seen + 82, []
    for x in (300, 480, 660):
        leap(event, start + 6, x - 60, y=372)
        places.append((start, x))
        start = leap(event, start, x, y=372) + 16

    def dolphin_at(frame):
        begin, x = [p for p in places if p[0] <= frame + 14][-1] if places[0][0] <= frame + 14 else (seen - 30, 0)
        return x + (frame - begin) * (9 if x else 3.4), 330

    crab.watch(places[0][0] - crab.now + 10, dolphin_at)
    for _ in range(3):
        crab.hop(1, 10, (1, 0)).watch(18, dolphin_at)
    crab.wave(18, (2, 0)).rest(14, (2, 0), stalk=6).rest(8)
    back = crab.now
    for delay, y in ((0, 370), (18, 362)):
        event.lay(back - 20 + delay, Actor(940, y).go(560, y, 3.6, fins, 3))
    hop(event, back - 10, 330, 372)
    hop(event, back + 8, 520, 374, True)
    crab.rest(26, (-1, 1), stalk=2).rest(28, (2, 0), stalk=5)
    start, places = crab.now, []
    for x in (560, 390, 220, 50):
        leap(event, start + 9, x + 70, True, 110, 74, 372)
        places.append((start, x))
        start = leap(event, start, x, True, y=372) + 18
    seen = 10 ** 6
    left_at = lambda frame: ([p for p in places if p[0] <= frame + 8] or places[:1])[-1][1] - 50
    for _ in range(3):
        crab.hop(1, 10, (-1, 0)).watch(12, lambda frame: (left_at(frame), 330))
        crab.to(crab.x - 26, 326, 4)
    event.lay(start - 6, Actor(300, 368).go(200, 369, 2, fins, 3).go(-60, 370, 3, fins, 3))
    crab.watch(26, lambda frame: (200, 340)).wave(24, (-2, 0)).rest(12, (-2, 0), stalk=5)
    # Now it tries one itself.
    crab.rest(12).to(516, 326, 6).hop(1, 26, (0, -2))
    crab.pose(low=8, lids=2, sound=THUD)
    for _ in range(10):
        crab.pose(low=8, lids=1)
    crab.rest(14).to(*F)
    event.lay(0, crab)
    event.star = crab

    # A turtle comes ashore for a nap. That makes two.
    event = found["turtle"] = Event(8)
    crab = Crab(*E).rest(8).to(452, 328).rest(24)
    turtle_ = swimming(Actor(900, 368), 632, 348, 2.4)
    wading(turtle_, 578, 334, True).go(524, 328, 0.9, crawl, 7)
    ashore = len(turtle_.frames)
    turtle_.wait(34, [crawl[0]]).wait(160, [tucked]).wait(24, [crawl[0]]).wait(14, [crawl[1]])
    leaves = len(turtle_.frames)
    turtle_.go(572, 334, 0.9, crawl, 7)
    turtle_.left = False
    wading(turtle_, 624, 346, False)
    swimming(turtle_, 940, 366, 2)
    turtle_place = lambda frame: (turtle_.frames[min(frame, len(turtle_.frames) - 1)][0][0][1] + 30, 320)
    crab.watch(ashore - 50 - crab.now, turtle_place)
    crab.wave(20, (2, 0)).to(446, 328, 3, 0, (2, 0)).rest(16, (2, 0)).wave(14, (2, 0), 7, (1, 0))
    crab.watch(ashore + 40 - crab.now, turtle_place)
    crab.to(464, 328, 2, 0, (2, 0)).rest(10, (2, 1))
    for _ in range(2):
        crab.pose(0, 1, (2, 0), sound=CLICK).wave(4, (2, 0), 4, (1,)).rest(14, (2, 0), stalk=4)
    crab.rest(10).pose(lids=1, low=4)
    while crab.now < leaves - 20:
        crab.pose(lids=2, low=8 + (crab.now // 9 % 2) * 2)
    for _ in range(14):
        crab.pose(lids=1, low=6, look=(2, 0))
    crab.rest(14, (2, 0), stalk=3).watch(30, turtle_place).to(520, 326, 2, 0, (2, 0)).watch(30, turtle_place)
    crab.wave(36, (2, 0)).watch(40, turtle_place).to(*A)
    event.lay(0, turtle_)
    event.lay(0, crab)
    event.star = crab

    # A whale, between the horizon and the island.
    event = found["whale"] = Event(8)
    crab = Crab(*D).rest(12).to(424, 322).rest(20).dig(12).rest(12)
    comes = crab.now
    animal = surface(Actor(150, 270), 2).gone(40)
    second_ = len(animal.frames) + comes
    animal.x = 235  # Nearer, but clear of the palm.
    surface(animal, 2)
    crab.watch(26, lambda frame: (170, 280), 3).rest(4, (-2, 0), stalk=6)
    crab.hop(2, 12, (-2, 0)).to(352, 326, 5, 0, (-2, 0)).watch(48, lambda frame: (230, 270), 6).wave(24, (-2, -1))
    crab.watch(max(1, second_ - 64 - crab.now), lambda frame: (240, 260), 6)
    crab.rest(16, (-2, 0), low=6).rest(12, (-2, 0), stalk=6)
    # It has a try at blowing, too.
    crab.rest(12, (0, -1))
    puff = crab.now
    for _ in range(12):
        crab.pose(lids=2, low=6)
    crab.hop(1, 5, (0, -2), 0)
    for index in range(4):
        event.lay(puff + 12 + index * 2, Actor(crab.x - 6 + index * 4, 292 - index * 6).wait(4, [bubbles[0]]).wait(4, [bubbles[1]]))
    crab.watch(max(1, second_ + 70 - crab.now), lambda frame: (330, 250), 6).wave(24, (-1, -1)).watch(60, lambda frame: (290, 250), 6)
    crab.rest(16).to(*E)
    event.lay(comes, animal, far=True)
    event.lay(0, crab)
    event.star = crab

    # It builds a castle, and is very pleased with it.
    event = found["castle"] = Event()
    crab = Crab(*F).rest(10).to(420, 326).rest(14, (1, 1))
    built = []
    for stage in range(5):
        crab.to(446 if stage % 2 else 438, 326, 3, 0, (2, 1)).dig(30, (1, 2) if stage % 2 else (2, 2))
        built.append(crab.now)
        crab.rest(12, (2, 1), stalk=stage)
    crab.wave(18, (1, 1)).to(392, 326).rest(20, (2, 0), stalk=5).to(430, 332, 4).to(560, 326, 4).rest(24, (-2, 0), stalk=5)
    crab.hop(3).rest(8, (-2, 0)).to(536, 326, 5, 3)
    bump = crab.now
    crab.rest(18, (-2, 0), stalk=6).rest(20, (-2, 1), low=5)
    for _ in range(16):
        crab.pose(lids=1, low=7)
    crab.rest(10).wave(12, (0, 0), 12, (3,)).to(*A)
    pile = Actor(498, 330).gone(built[0] - 20)
    comes_up(pile, castles[0], 20)
    for stage, until in enumerate(built[1:] + [bump]):
        pile.wait(until - len(pile.frames), [castles[stage]])
    pile.wait(3, [castles[2]], sound=THUD).wait(3, [castles[1]]).wait(40, [castles[0]])
    comes_up(pile, castles[0], 20, -1)
    event.lay(0, pile)
    for index in range(8):
        event.lay(bump + index, Actor(480 + index * 5, 326).wait(1, [puffs[index % 4]]))
    event.lay(0, crab)
    event.star = crab

    # A visitor! It hurries to fetch the best thing it has, but that takes a while.
    old_boot = based(boots[1])

    def visit(gift):
        event = Event()
        crab = Crab(*D).rest(10).to(500, 326).rest(24, (1, 0))
        her = Crab(150, 352, True)
        arrives = crab.now
        her.swim(286, 340, 2.4).wade(306, 326).rest(16).to(330, 326, 2.4).rest(20, (-1, 0))
        crab.watch(her.now - 40, lambda frame: (300, 330), 2).rest(10, (-2, 0), stalk=7)
        for _ in range(2):  # Can this be true?
            crab.pose(lids=2).pose(lids=2).pose(lids=2).rest(7, (-2, 0), stalk=7)
        love_at = crab.now
        crab.hop(3, 9, (-2, 0)).wave(20, (-2, 0)).to(440, 326, 5, 0, (-2, 0)).rest(10, (-2, 0)).wave(24, (-2, 0))
        her.rest(love_at - arrives + 30 - her.now, (1, 0)).rest(30, (2, 0)).rest(20, (-2, 0))  # Oh. That one.
        while her.now + arrives < crab.now:
            her.rest(1, (0, 1))
        crab.rest(12, (0, -1), stalk=3).wave(12, (-2, 0), 12, (2,))  # Wait here!
        fetches = crab.now
        her.rest(fetches - arrives + 20 - her.now, (2, 0))
        for _ in range(14):
            her.pose(lids=2, look=(0, 0), low=1)
        crab.rummages(event, *{conch: ("boot", "fan", "bottle", "disc", "twig", "hat", "nut"), bloom: ("horn", "bottle", "weight", "boot", "hair", "float", "twig"),
                               old_boot: ("horn", "hat", "disc", "shell", "fan", "nut", "weight")}[gift]).takes(gift)
        crab.wave(12, (0, -1), 12, (3,)).hop(1, 8)
        her.rest(max(1, crab.now - arrives - 34 - her.now), (-2, 0)).to(312, 326, 3).wade(292, 338, False)
        leaves = her.now + arrives
        for deep in (16, 20, 24, 28, 31, 34):  # Before it is round the palm.
            for _ in range(2):
                her.show(once(crab_in, deep, 0, (-1, 0), 0, True))
        crab.to(366, 326, 6, 3, (-2, 0)).rest(14, (-2, 0), claws=3, stalk=2).rest(12, (0, 0), claws=3, stalk=5).rest(14, (2, 0), claws=3, stalk=5)
        crab.to(326, 326, 4, 3, (-2, 0)).rest(20, (-2, 0), claws=3, stalk=7)
        for _ in range(22):
            crab.pose(0, 0, (0, 1), lids=1, low=5)
        crab.sets_down((318, 326))
        lays = crab.now
        crab.to(350, 326, 2, 0, (-1, 1)).rest(18, (-2, 1)).rest(18, (-2, 0), stalk=6).rest(10)
        crab.to(334, 326, 3)
        takes = crab.now
        crab.picks_up(gift, (318, 326))
        crab.rest(12, (0, -2), claws=3).rest(10, (-2, 0), claws=3, stalk=3).stows().to(*A)
        event.lay(arrives, her)
        event.lay(lays, Actor(318, 326).wait(takes - lays, [gift]))
        for index in range(6):
            event.lay(leaves + 12 + index * 3, Actor(286 + (index * 7) % 15, 336).wait(3, [bubbles[0]]).wait(3, [bubbles[1]]))
        for index in range(3):
            event.lay(love_at + index * 9, Actor(500 + index * 8, 288).go(512 + index * 8, 250, 1.8, [love], 1, 2, turn=False))
        event.lay(0, crab)
        event.star = crab
        return event

    found["visitor"], found["visitor and flower"], found["visitor and boot"] = visit(conch), visit(bloom), visit(old_boot)

    # A bottle drifts by. It goes along as far as there's sand.
    event = found["bottle"] = Event()
    raft = Actor(-90, 366).go(326, 360, 2.6, floating, 3, 2.5).wait(90, floating, 5, 1.5).go(476, 364, 1.6, floating, 4, 2).wait(40, floating, 5, 1.5)
    raft.go(970, 368, 2.8, floating, 3, 2.5)
    raft_place = lambda frame: (raft.frames[min(frame, len(raft.frames) - 1)][0][0][1] + 30, 356)
    crab = Crab(*D).rest(10).to(440, 322).rest(20).dig(16).rest(8).rest(16, (-2, 0), stalk=5)
    crab.watch(16, raft_place).to(322, 325, 4, 0, (-1, 0)).watch(24, raft_place).wave(24, (0, 1)).watch(20, raft_place)
    for reach in (330, 316, 330):
        crab.to(reach, 328, 2, 1 + (reach == 330), (0, 2))
    crab.watch(max(1, 250 - crab.now), raft_place)
    while raft_place(crab.now)[0] < 590 and crab.now < len(raft.frames):  # Along the edge of the sand.
        x = min(562, max(crab.x, raft_place(crab.now)[0]))
        moves = x > crab.x + 0.5
        crab.x, crab.y = x, min(330, crab.y + 0.5) if x < 520 else 330 - (x - 520) * 0.12
        crab.pose(crab.now // 2 % 2 if moves else 0, 0, (1 if moves else 0, 2), 2)
    crab.watch(30, raft_place, 6).wave(30, (2, 0)).watch(24, raft_place, 7).rest(14, (0, 1), low=5).rest(8).to(*F)
    event.lay(0, raft)
    event.lay(0, crab)
    event.star = crab

    # A gull lands on its beach.
    event = found["gull"] = Event()
    gull = Actor(-110, 56).go(420, 92, 5, soar, 2, 3).go(690, 60, 5, soar, 2, 3).go(560, 110, 5, soar, 2, 2).go(336, 322, 6, flap, 2)
    lands = len(gull.frames)
    look_around(gull, "ahead", "back", "ahead", "preen", "ahead", "call", "ahead", "back")
    gull.left = False
    look_around(gull, "ahead", "down", "ahead", "down", "ahead")
    feet = [stand["left foot"], stand["ahead"], stand["right foot"], stand["ahead"]]
    gull.go(390, 326, 1.4, feet, 3)
    look_around(gull, "down", "down", "ahead", "back", "down", "ahead", "ahead", "down")
    nip = len(gull.frames)
    gull.wait(6, [stand["call"]], sound=CRY).go(180, 220, 6, flap, 1).go(-110, 60, 5.5, soar, 2, 3)
    settles(gull)
    gull_place = lambda frame: (gull.frames[min(frame, len(gull.frames) - 1)][0][0][1] + 20, gull.frames[min(frame, len(gull.frames) - 1)][0][0][2] + 20)
    crab = Crab(*D).rest(8).to(520, 326).watch(lands - 44, gull_place).watch(20, gull_place, 6).wave(18, (-2, 0)).watch(60, gull_place)
    crab.to(484, 326, 3, 0, (-2, 0)).watch(20, gull_place).pose(0, 3, (-2, 0), sound=CLICK).wave(10, (-2, 0), 3, (3, 0)).watch(24, gull_place)
    crab.watch(max(1, nip - 34 - crab.now), gull_place)
    crab.to(crab.x, crab.y + 1).to(432, 327, 3, 0, (-2, 0)).rest(max(1, nip - 4 - crab.now), (-2, -1)).pose(0, 2, (-2, 0), sound=CLICK).wave(8, (-2, -1), 4, (2, 3))
    crab.watch(36, gull_place, 5).hop(2).wave(16).rest(10).to(*F)
    event.lay(0, gull)
    event.lay(0, crab)
    event.star = crab

    # It would so like to have that butterfly.
    event = found["butterfly"] = Event()
    fly = Actor(-70, 200)
    for x, y in ((300, 250), (350, 268), (410, 250), (460, 270), (440, 252), (500, 262), (548, 262)):
        fly.go(x, y, 2.6, flutter, 1, 5, 8)
    fly.wait(40, flutter, 7, 2).go(520, 246, 2, flutter, 1, 5).go(430, 262, 3.4, flutter, 1, 5, 8).go(340, 272, 3, flutter, 1, 3).wait(30, flutter, 7, 2)
    lands = len(fly.frames)
    fly_place = lambda frame: (fly.frames[min(frame, len(fly.frames) - 1)][0][0][1] + 10, fly.frames[min(frame, len(fly.frames) - 1)][0][0][2] + 10)
    crab = Crab(*D).rest(10).to(420, 324).rest(12).dig(18).rest(10).watch(24, fly_place)
    while crab.now < lands - 40:
        for _ in range(7):
            gap = max(300, min(572, fly_place(crab.now + 5)[0])) - crab.x
            crab.x += max(-5, min(5, gap))
            crab.pose(crab.now // 2 % 2 if abs(gap) > 3 else 0, 3 if abs(gap) < 30 else 0, (gap / 20, -2), 3)
        if abs(crab.x - fly_place(crab.now)[0]) < 24:
            crab.hop(1, 13, (0, -2))
    crab.to(368, 325, 5, 0, (-1, -1))
    crab.rest(max(1, lands + 14 - crab.now), (-1, -2))
    # It has given up, and there it comes.
    sits = crab.now
    for _ in range(90):
        crab.pose(0, 1 if crab.now - sits > 14 else 0, (1, -2), 0)
    flies = crab.now
    fly.go(crab.x + 24, 276, 2.4, flutter, 1, 3)
    fly.wait(max(1, flies - len(fly.frames)), flutter, 9).go(-70, 120, 3.4, flutter, 1, 6)
    crab.watch(44, fly_place).wave(26, (-2, -1)).rest(14).to(*D)
    event.lay(0, crab)
    event.star = crab
    event.lay(0, fly)

    # A sail! It does what it can.
    event = found["sailboat"] = Event(8)
    event.lay(0, Actor(-80, HORIZON + 26).go(960, HORIZON + 26, 2.6, boats, 5), far=True)
    boat_at = lambda frame: (-80 + frame * 2.6, 216)
    crab = Crab(*D).rest(14).to(410, 322).dig(20).rest(12).watch(14, boat_at, 2).watch(12, boat_at, 7)
    crab.hop(3, 14, (-1, -1)).wave(30, (-1, -1), 3, (3, 0)).to(372, 325, 6, 3, (-1, -1)).hop(2, 14, (-1, -1)).wave(30, (0, -2), 3, (1, 2))
    crab.watch(16, boat_at, 6).to(500, 324, 5, 3, (1, -1)).hop(3, 14, (0, -2)).wave(40, (1, -1), 3, (3, 0)).watch(16, boat_at, 6)
    crab.to(566, 322, 6, 3, (2, -1)).hop(2, 14, (2, -1)).wave(30, (2, -1), 4, (1, 2)).watch(40, boat_at, 7)
    crab.rest(26, (2, 0), low=5)
    for _ in range(16):
        crab.pose(lids=1, low=7)
    crab.rest(12).wave(10, (0, 0), 10, (3,)).to(*F)
    event.lay(0, crab)
    event.star = crab

    # A gull takes a ride on a bottle.
    event = found["ride"] = Event()
    raft = Actor(930, 366).go(-70, 370, 2.2, floating, 4, 2)
    event.lay(0, raft)
    gull = Actor(-60, 70).go(360, 96, 5, soar, 2, 3).go(620, 150, 5, soar, 2, 3).go(700, 230, 4.5, soar, 2, 3)
    landing = len(gull.frames) + 44
    gull.go(930 - landing * 2.2, 355, math.hypot(230 - landing * 2.2, 125) / 44, flap, 2)
    pattern = ["ahead"] * 26 + ["back"] * 18 + ["ahead"] * 22 + ["preen"] * 24 + ["ahead"] * 12 + ["down"] * 8 + ["ahead"] * 16 + ["call"] * 10
    for index in range(210):
        share = len(gull.frames)
        gull.x, gull.left = 930 - share * 2.2, True
        gull.y = 366 - 9 + (370 - 366) * share / len(raft.frames)
        pose = pattern[index % len(pattern)]
        gull.show(stand[pose], CRY if pose == "call" and pattern[index % len(pattern) - 1] != "call" else None, 2 * math.sin(share / 3.5))
    start = len(gull.frames)
    gull.go(gull.x - 40, 300, 4, flap, 1).go(-260, 60, 5.5, soar, 2, 3)
    settles(gull)
    event.lay(0, gull)
    hop(event, start - 8, 930 - start * 2.2 - 80, 372)
    bottle_at = lambda frame: (930 - frame * 2.2, 350)
    crab = Crab(*D).rest(16).to(520, 324).rest(30).dig(14).rest(14, (1, -1), stalk=3).watch(max(1, landing + 6 - crab.now), bottle_at, 4)
    crab.rest(8, (1, 1), stalk=7)
    crab.wave(16, (1, 1))
    while crab.now < start - 4:
        x = max(330, min(562, bottle_at(crab.now)[0] - 6))
        moves = abs(x - crab.x) > 0.5
        crab.x += max(-4, min(4, x - crab.x))
        crab.y = 322 + min(6, abs(crab.x - 566) * 0.1)
        crab.pose(crab.now // 2 % 2 if moves else 0, 0, (-1 if moves else 0, 2), 2)
    crab.hop(1, 8, (-1, 0)).watch(40, bottle_at, 6).wave(18, (-2, 0)).rest(20).to(*F)
    event.lay(0, crab)
    event.star = crab

    def casts(event, crab, way, deep_y, hangs=12):
        """Out with the line. Gives what draws the rod, the place of the float, and the claw that's up."""
        water, lift, reeds = (crab.x + way * 74, deep_y), 1 if way > 0 else 2, {}
        crab.carries = None

        def rod(float_at, bent=0, fish_=None):
            key = (round(crab.x), round(float_at[1]), bent)
            if key not in reeds:
                reeds[key] = rod_sprite(crab.x, crab.y, (crab.x + way * 52, crab.y - 62), float_at, way, bent, key[1] >= deep_y - 1)
            crab.adds((reeds[key], *PLACED[reeds[key]], False)).claws_at(way, way * 22, -25, way * 20)
            part = fish_ if fish_ is None else dipped(fish_, float_at[1] + hangs, deep_y)
            if part is not None:
                crab.adds(at(part, float_at[0], float_at[1] + hangs, way > 0))

        for index in range(9):
            crab.pose(0, lift, (way, -1))
            rod((water[0], water[1] - 70 + index * 9 - (index == 8) * 2))
        event.lay(crab.now - 1, drop(*water, tiny, PLIP))
        return rod, water, lift

    # Fishing. Whoever is on the hook gets to go home again.
    def fishing(crab, way, deep_y, there, catch, keeps):
        event = Event()
        rod, water, lift = casts(event, crab, way, deep_y, 22 if catch is boots else 12)
        begun = crab.now
        for index in range(150):
            crab.pose(0, lift, (way, 2) if index % 60 < 44 else (0, 0), lids=2 if index % 37 == 36 else 1 if 96 < index < 124 else 0)
            rod((water[0], water[1] - 1 + (index // 9 % 2)))
        for index in range(26):  # A bite.
            pull = index // 3 % 2
            crab.pose(index // 3 % 2, lift, (way * 2, 2), 5)
            rod((water[0], water[1] + 3 * pull), 1)
            if index % 9 == 0:
                event.lay(crab.now, drop(*water, tiny, PLIP if index == 0 else None))
        for index in range(12):
            crab.pose(index % 2, lift, (way * 2, 1 - index // 5), 3, low=3)
            rod((water[0] - way * index * 1.5, water[1] - index * 5.2), 1, catch[(1, 2, 3, 2)[index // 2 % 4]])
        event.lay(crab.now - 11, drop(*water, tiny))
        high = (water[0] - way * 18, water[1] - 62)
        for index in range(60):
            crab.pose(0, lift, (way * 2, -1 if index % 24 < 12 else 0), 5 if index < 30 else 2, 2 if index % 29 == 28 else 0)
            rod((high[0], high[1]), 0, catch[(2, 1, 2, 3)[index // (3 if index < 20 else 7) % 4]])
        if keeps:  # Dinner!
            goal = crab.where_held(catch[2], 0, 2, True)
            for index in range(1, 15):  # Off the hook, over his head and into the other claw.
                share = index / 14
                crab.pose(0, 3, (way * round(2 - 4 * share), -2), 3)
                rod(high)
                x, y = high[0] + (crab.x + goal[0] - high[0]) * share, high[1] + 12 + (crab.y + goal[1] - high[1] - 12) * share - 44 * math.sin(math.pi * share)
                crab.adds(at(catch[(2, 1, 2, 3)[index // 3 % 4]] if index < 12 else catch[2], x, y, way > 0 and index < 7))
            crab.carries = catch[2], pole
            crab.hop(2, 9, (0, -2)).wave(14, (0, -2), 14, (3,)).stows(4).to(*there)
        else:  # No, thanks.
            for index in range(3):
                crab.pose(0, lift, (0, 0))
                rod(high, 0, catch[1])
            for index in range(20):
                crab.pose(0, lift, (0, 0) if index < 12 else (way * 2, 0), lids=1 if index < 8 else 0)
                rod(high, 0, catch[1])
            for index in range(12):
                crab.pose(0, lift, (way * 2, 1), 2)
                rod((high[0] + way * index * 1.5, high[1] + index * 5.2), 0, catch[3])
            event.lay(crab.now - 3, drop(*water, tiny, PLUNK))
            crab.carries = pole
            crab.rest(20, (way * 2, 1), claws=3).rest(20, (0, 0), claws=3).stows(4).to(*there)
        event.lay(0, crab)
        event.star = crab
        return event

    found["fishing"] = fishing(Crab(*D).leads(-1).rest(10).fetches(pole).to(420, 322, 4, 3).to(330, 326, 4, 3).rest(12, claws=3), -1, 354, D, boots, False)

    # Some things are better left in the sea.
    event = found["big fish"] = Event()
    crab = Crab(*D).leads(-1).rest(8).fetches(pole).to(420, 322, 4, 3).to(330, 326, 4, 3).rest(8, claws=3)
    rod, water, lift = casts(event, crab, -1, 354)
    rods, jaws = spins(pole), [big_fish(gape) for gape in range(3)]
    wakes = [foam(phase) for phase in range(3)]
    for index in range(70):
        crab.pose(0, lift, (-1, 2) if index % 60 < 40 else (0, 0), lids=2 if index % 37 == 36 else 1 if 24 < index < 60 else 0)
        rod((water[0], water[1] - 1 + index // 9 % 2))
    nears = crab.now  # Something comes from out there, and it isn't small.
    sneaks = Actor(-50, 364)
    for index in range(64):  # Two eyes, just out of the water.
        sneaks.x += 4.2 if index < 50 else 2
        rise = -13 + math.sin(index / 4) - max(0, index - 54) * 2 - max(0, 8 - index)
        part = dipped(jaws[0], sneaks.y - rise, sneaks.y)
        sneaks.show(part, rise=rise) if part else sneaks.gone(1)
    event.lay(nears, sneaks)
    for index in range(64):
        crab.pose(0, lift, (0, 0) if index < 24 else (-2, 1), 0 if index < 24 else 5, 1 if index < 24 else 2 if index in (34, 35) else 0)
        rod((water[0], water[1] - 1 + index // 9 % 2))
    for index in range(40):  # Who pulls harder?
        crab.x += -0.7 if index % 10 < 6 else 0.4
        pulls = index // 3 % 2
        crab.pose(1 + pulls, lift, (-2, 2), 4, 3, low=1 + pulls * 2, sound=SCRATCH if index in (4, 20, 32) else None)
        rod((water[0], water[1] + 3 * pulls), 1)
        if index % 10 == 0:
            event.lay(crab.now, drop(*water, tiny, PLIP))
    up, beast, bite = crab.now, Actor(196, 366), (250, 366)
    x0 = crab.x
    for index in range(1, 11):  # He does.
        share = index / 10
        crab.x = x0 + 22 * share
        crab.pose(index % 2, 3, (-2, 1), 6, rise=11 * math.sin(math.pi * share))
        thing = at(rods[0], x0 - 24 + (bite[0] - x0 + 24) * share, 280 + (bite[1] - 16 - 280) * share ** 1.5)
        crab.adds(thing)
    under = Actor(*bite)
    for index in range(1, 12):  # And down it goes.
        deep = -16 + 72 * (index / 11) ** 1.4
        part = dipped(rods[0], under.y + deep, under.y)
        under.show(part, rise=-deep) if part else under.gone(1)
    event.lay(up + 10, under)
    event.lay(up + 8, drop(bite[0] + 4, 366, middle, SPLASH))

    def surfaces(gape, rise=0.0, sound=None):
        part = dipped(jaws[gape], beast.y - rise, beast.y)
        beast.show(part, sound, rise) if part else beast.gone(1)

    beast.gone(26)
    for deep in (46, 42, 36, 30, 24, 17, 10, 4, -2, -4, -4, -3):  # First a look.
        surfaces(1, -deep)
    crab.rest(34, (-2, 1), stalk=8).rest(5, (-2, 1), lids=2, stalk=8).rest(14, (-2, 1), stalk=8)
    for index in range(20):  # Hello?
        crab.pose(0, (0, (5, 10, 12, 10)[index // 3 % 4]), (-2, 1), 8)
    crab.rest(8, (-2, 1), stalk=8)
    while len(beast.frames) < crab.now - up:
        surfaces(0, 2 + math.sin(len(beast.frames) / 4), CRUNCH if len(beast.frames) % 20 == 5 else None)
    spits = crab.now
    for index in range(44):
        beast.x += 1.7 if index < 14 else 0
        surfaces(1 if index < 3 else 2, min(14, 2 + index * 3) - max(0, index - 18) * 0.5 + index // 2 % 2)
    event.hear(spits + 2, THUD)
    event.lay(spits, drop(218, 368, middle, SPLASH))
    lies_at, leaves = (404, 324), (226, 392)
    thrown = Actor(*leaves)
    for index in range(1, 21):  # It comes out of the water where his mouth is.
        share = index / 20
        thrown.x, y = leaves[0] + (lies_at[0] - leaves[0]) * share, leaves[1] + (lies_at[1] - leaves[1]) * share - 104 * math.sin(math.pi * share)
        turn = rods[(0, 1, 2, 3)[max(0, index - 4) // 3 % 4] if index < 19 else 1]
        part = dipped(turn, y, 366) if index < 6 else turn
        thrown.y = y
        thrown.show(part, THUD if index == 19 else None) if part else thrown.gone(1)
    thrown.y -= 3
    thrown.wait(3, [rods[1]])
    thrown.y += 3
    crab.hop(1, 18, (-2, 1))
    for goal in ((400, 326), (440, 326), (468, 289)):  # His eyes stay behind, his legs don't.
        crab.to(*goal, 8.5, 3, (-2, 0))
    while len(beast.frames) < crab.now - up + 4:
        surfaces(2, 2 + math.sin(len(beast.frames) / 4))
    for gape, rise in ((0, 2), (0, 5), (0, 1), (0, 4), (0, 1)):  # And let that be a lesson.
        for _ in range(4):
            surfaces(gape, rise, CRUNCH if rise == 1 and _ == 0 else None)
    for index in range(34):
        surfaces(0, 1.4 * math.sin(index / 4))
    sinks = up + len(beast.frames)
    for deep in range(1, 50, 2):
        surfaces(0, -deep)
    for index in range(up + 30, sinks + 16):
        x = beast.x if index > spits + 14 else 196 + max(0, index - spits) * 1.7
        event.lay(index, Actor(x, 366).wait(1, [wakes[index // 6 % 3]]))
    for index in range(7):
        event.lay(sinks + 30 + index * 4, Actor(210 + index * 17 % 40, 364).wait(3, [bubbles[0]]).wait(3, [bubbles[1]]))

    def peeks(side, count, look):
        for index in range(count):
            share = min(1, index / 7, (count - 1 - index) / 7)
            crab.x = 468 + side * 17 * share * share * (3 - 2 * share)
            crab.pose(0, 0, look, 4)

    while crab.now < sinks + 16:
        peeks(-1, 26, (-2, -1))
        peeks(1, 20, (2, 0))
    peeks(-1, 30, (-2, 0))
    crab.x = 468
    crab.to(440, 326, 4, 0, (-2, 0)).rest(14, (-2, 0), stalk=7)
    for goal in (432, 424, 416):  # On the tips of his toes.
        crab.to(goal, 326, 2, 0, (-2, 0)).rest(5, (-2, 0), stalk=6)
    picks = crab.now
    for index in range(1, 15):  # By its near end, and up with it.
        share = index / 14
        turn = 1 if index < 9 else 0
        crab.pose(0, 0, (-2, 2 - index // 5), low=3 if index < 6 else 0)
        goal_x, goal_y = crab.x - 20, crab.y - 54
        crab.holds(at(rods[turn], lies_at[0] + (goal_x - lies_at[0]) * share, lies_at[1] + (goal_y - lies_at[1]) * share * share), side=-1)
    crab.carries = pole
    crab.rest(8, (-2, 0), claws=3, stalk=6).hop(1, 10, (-2, 0)).stows(8).rest(8, (0, 0), stalk=4).to(*D).rest(12, (-2, 1), lids=1)
    event.lay(up, beast)
    event.lay(spits + 3, thrown.wait(picks - spits - 3 - len(thrown.frames), [rods[1]]))
    event.lay(0, crab)
    event.star = crab

    # He has sat there all day. Somebody else needs a moment.
    plates, crumb = [bitten(stage) for stage in range(5)], morsel()

    def robbed(eats):
        event = Event()
        crab = Crab(*D).leads(-1).rest(8).fetches(pole).to(420, 322, 4, 3).to(330, 326, 4, 3).rest(8, claws=3)
        rod, water, lift = casts(event, crab, -1, 354)
        for index in range(64):
            crab.pose(0, lift, (-1, 2) if index % 60 < 44 else (0, 0), lids=2 if index % 37 == 36 else 1 if 40 < index < 60 else 0)
            rod((water[0], water[1] - 1 + index // 9 % 2))
        for index in range(12):
            crab.pose(0, lift, (-2, 1 - index // 5), 3)
            rod((water[0], water[1] - index * 5.2))
        for index in range(20):  # Nothing.
            crab.pose(0, lift, (-2, -1) if index < 12 else (0, 0), 4, 1 if index > 11 else 0)
            rod((water[0], water[1] - 57))
        for index in range(8):
            crab.pose(0, lift, (-1, 1))
            rod((water[0], water[1] - 57 + index * 7.6))
        event.lay(crab.now - 1, drop(*water, tiny, PLIP))
        dives_, place, perch = crab.now + 30, (206, 356), (524, 148)
        gull = Actor(-110, 50).go(120, 120, 6, soar, 2, 2).go(190, 150, 5, flap, 2)
        comes = dives_ - len(gull.frames)
        x0, y0 = gull.x, gull.y
        for index in range(1, 17):  # It falls faster and faster.
            share = index / 16
            gull.x, gull.y = x0 + (place[0] - x0) * share, y0 + (place[1] + 8 - y0) * share * share
            part = dipped(wings[0], gull.y, place[1])
            gull.show(part) if part else gull.gone(1)
        event.lay(comes, gull)
        wet = comes + len(gull.frames)
        event.lay(wet - 2, drop(*place, large, SPLASH))
        gull_at = lambda frame: place_of(next(sprites[0] for sprites, _ in reversed(gull.frames[:max(1, frame - comes + 1)]) if sprites))
        while crab.now < wet + 12:
            y = gull_at(crab.now)[1]
            crab.pose(0, lift, (-2, -2 if y < 250 else 1), 5 if crab.now > dives_ - 16 else 0, 1 if crab.now < dives_ - 30 else 0)
            rod((water[0], water[1] - 1 + crab.now // 9 % 2))
        # It comes up with a fish in its beak, heavy as it is.
        thief = Actor(place[0], place[1] + 6)
        for index in range(1, 9):
            thief.x, thief.y = place[0] + index * 2, place[1] + 6 - index * 2.5
            thief.show(dipped(wings[index % 4], thief.y, place[1] + 2) or wings[1])
        thief.go(262, 250, 6, flap, 1)
        if eats:
            thief.go(400, 120, 8, flap, 1).go(*perch, 7, flap, 1)
        else:
            thief.go(330, 214, 7, flap, 1).go(470, 176, 6, flap, 1).go(620, 120, 6, flap, 1).go(790, 60, 7, soar, 1, 2)
        rises, lands = wet + 6, len(thief.frames)
        thief.left = eats
        bones = [fishbone(angle) for angle in (0, 90, 180, 270)]
        beaks = {"fly": (38, 2), "ahead": (41, -34), "down": (32, -3), "reach": (47, -18), "gulp": (18, -52), "nip": (36, -19), "call": (28, -46), "back": (-12, -36)}
        serving = [[("fly", plates[0])] for _ in range(lands)]  # For each picture what it has in its beak, and what lies under its foot.
        plate, tosses = None, 0

        def eating(pose, count, beak=None, sound=None, nudge=0):
            for index in range(count):
                thief.x = perch[0] - nudge * (index % 2)
                thief.show(stand["reach" if pose == "nip" else pose], sound if index == 0 else None)
                serving.append([(pose, beak), ("foot", plate)])
            thief.x = perch[0]

        if eats:
            eating("ahead", 12, plates[0])
            eating("reach", 4, plates[0])
            eating("down", 4, plates[0])
            plate = plates[0]
            for stage in range(1, 5):
                eating("reach", 4)
                eating("down", 4, sound=CRUNCH)
                eating("down", 6, nudge=2)  # It holds on, so it pulls.
                plate = plates[stage]
                crumbs_at = rises + len(thief.frames)
                for number in range(2):
                    falls = Actor(perch[0] - 22 - number * 6, perch[1] - 6)
                    for index in range(14):
                        falls.x -= 0.8 + number
                        falls.y += index * 0.9 - 2.5
                        falls.show(crumb)
                    event.lay(crumbs_at + number * 2, falls)
                eating("nip", 4, crumb)
                eating("gulp", 5, crumb)
                eating("gulp", 5)
                eating("ahead", 10 if stage < 4 else 16)
            eating("reach", 4)
            plate = None
            eating("down", 4, bones[0])
            eating("reach", 4, bones[0])
            eating("ahead", 12, bones[0])
            eating("gulp", 5, bones[0])
            tosses = len(thief.frames)
            eating("call", 8, sound=CRY)
            eating("ahead", 14)
            eating("call", 8, sound=CRY)
            eating("ahead", 4)
            eating("call", 8, sound=CRY)
            eating("preen", 22)
            eating("ahead", 30)
            thief.go(790, 50, 8, flap, 1)
        settles(thief)
        bird_at = [place_of(sprites[0]) for sprites, _ in thief.frames]
        for index, things in enumerate(serving):
            sprites, sound = thief.frames[index]
            x, y = place_of(sprites[0])
            way = -1 if sprites[0][3] else 1
            for pose, what in things:
                if what is None:
                    continue
                side, high = (22, -3) if pose == "foot" else beaks[pose]
                sprites = [at(what, x + way * side, y + high, way < 0)] + sprites if pose == "foot" else sprites + [at(what, x + way * side, y + high, way < 0)]
            thief.frames[index] = (sprites, sound)
        thief_at = lambda frame: bird_at[max(0, min(frame - rises, len(bird_at) - 1))]
        for index in range(12):
            crab.pose(index % 2, lift, (-2, -2), 7)
            rod((water[0], water[1] - index * 5.2))
        crab.carries = pole
        if eats:
            crab.to(434, 326, 7, 3, (1, -2)).rages(36, (1, -2))
            while crab.now < rises + tosses - 50:
                crab.watch(30, thief_at, 5)
                crab.wave(14, (1, -2), 4, (1, 0))
            crab.watch(max(1, rises + tosses + 2 - crab.now), thief_at, 5)
            falls, hit = Actor(490, 100), 18
            for index in range(1, hit + 1):
                share = index / hit
                falls.x, falls.y = 500 + (crab.x - 500) * share, 98 + 183 * share * share - 22 * math.sin(math.pi * share)
                falls.show(bones[index // 3 % 4])
            starts = crab.now
            crab.watch(hit, thief_at, 5)
            for index in range(24):  # On his head.
                crab.pose(0, 0, (0, 0) if index > 8 else (0, -2), 0, 2 if index < 5 else 1, low=(4, 7, 8, 6, 4, 2, 1, 0)[min(7, index // 2)], sound=CLICK if index == 0 else None)
                falls.x, falls.y = crab.x, 281 + (4, 7, 8, 6, 4, 2, 1, 0)[min(7, index // 2)]
                falls.show(bones[0])
            rests = crab.now
            for index in range(1, 9):  # He takes it off...
                share = index / 8
                crab.pose(0, 0, (1, -2), lids=1)
                crab.holds(at(bones[0], crab.x + 30 * share, 281 + 7 * share), side=1)
            flung = Actor(crab.x + 30, 288)
            for index in range(1, 15):  # ...and throws it on the sand.
                share = index / 14
                flung.x, flung.y = crab.x + 30 + 30 * share, 288 + 33 * share * share - 26 * math.sin(math.pi * share)
                flung.show(bones[index // 3 % 4 if index < 13 else 0], THUD if index == 13 else None)
            throws_ = crab.now
            crab.wave(6, (2, 0), 6, (1,))
            crab.rages(56, (1, -2)).watch(max(1, rises + len(thief.frames) - 20 - crab.now), thief_at, 5)
            crab.rest(14, (0, 0), lids=1).to(464, 326, 3, 0, (1, 1))
            picks = crab.now
            flung.wait(picks - throws_ - len(flung.frames), [bones[0]])
            crab.picks_up(bones[0], (494, 321), other=pole)
            event.lay(starts, falls)
            event.lay(throws_, flung)
            crab.rest(12, (1, -1), lids=1, claws=3)
        else:
            while crab.now < rises + lands - 60:
                x = thief_at(crab.now)[0]
                crab.x = max(crab.x, min(540, crab.x + 6, x - 20))
                crab.pose(1 + crab.now // 2 % 2, 3, (2 if x > crab.x + 20 else 0, -2), 4)
            crab.to(546, 326, 7, 3, (2, -2)).hop(3, 16, (2, -2)).rages(70, (2, -2)).rest(20, (2, -1), stalk=5)
            for index in range(20):
                crab.pose(lids=1, low=5)
        event.lay(rises, thief)
        crab.stows(6).to(*D).rest(14, (0, 1), lids=1)
        event.lay(0, crab)
        event.star = crab
        return event

    found["fish for the gull"], found["fish to go"] = robbed(True), robbed(False)

    # These have open water at the right, whatever the island does. They are drawn for an island on the left.
    def left(place):
        return place[0] - 272, place[1]

    found["fishing at sea"] = fishing(Crab(*left(E), shift=-272).rest(10).fetches(pole).to(200, 324, 4, 3).to(286, 322, 4, 3).rest(12, claws=3), 1, 350, left(E), jumps, True)
    event = found["bottle at sea"] = Event()
    raft = Actor(700, 408).go(420, 402, 2, floating, 4, 2.5).wait(60, floating, 5, 2).go(720, 410, 1.8, floating, 4, 2.5)
    raft_at = lambda frame: (raft.frames[min(frame, len(raft.frames) - 1)][0][0][1] + 30, 380)
    crab = Crab(*left(E), shift=-272).rest(10).to(200, 324).rest(16).to(284, 322).watch(50, raft_at, 6).wave(24, (2, 0)).watch(30, raft_at)
    for x in (292, 280, 292, 280):
        crab.to(x, 323, 2.4, 1, (2, 1))
    crab.watch(max(1, 210 - crab.now), raft_at).wave(30, (2, 0)).watch(70, raft_at, 6).rest(16, (2, 0), low=5).rest(10).to(*left(E))
    event.lay(0, raft)
    for start, x, side in ((90, 380, False), (150, 520, True), (164, 480, False), (260, 520, True), (302, 440, True)):
        hop(event, start, x, 430, side)
    event.lay(0, crab)
    event.star = crab
    event = found["turtle at sea"] = Event(8)
    turtle_ = swimming(Actor(720, 402), 390, 384, 1.8)
    swimming(turtle_, 390, 384, 1, 50)
    swimming(turtle_, 740, 410, 1.8)
    place = lambda frame: (turtle_.frames[min(frame, len(turtle_.frames) - 1)][0][0][1] + 30, 370)
    crab = Crab(*left(E), shift=-272).rest(10).to(190, 324).rest(14).to(284, 322).watch(70, place, 6).wave(24, (2, 0)).watch(60, place).wave(24, (2, 1)).watch(60, place)
    crab.wave(36, (2, 0)).watch(50, place, 6).rest(16).to(*left(E))
    event.lay(0, turtle_)
    event.lay(150, Actor(-40, 434).go(700, 436, 3, fins, 3))
    event.lay(172, Actor(-40, 446).go(700, 444, 3, fins, 3))
    event.lay(0, crab)
    event.star = crab

    # No island at all.
    event = found["open sea"] = Event(8)
    event.lay(0, Actor(-80, HORIZON + 40).go(740, HORIZON + 40, 1.9, boats, 5))
    event.lay(60, Actor(-90, 110).go(700, 80, 3, soar, 2, 3))
    start = 130
    for x in (60, 220, 380, 540):
        leap(event, start + 8, x - 50, wide=110, high=70, y=404)
        start = leap(event, start, x, y=392) + 20
    event = found["whale at sea"] = Event(8)
    event.lay(10, surface(surface(Actor(210, 330), 2, 1.4).gone(40), 1, 1.4))
    event.lay(60, Actor(740, 90).go(300, 70, 3.4, soar, 2, 3).go(-80, 110, 3.4, soar, 2, 3))

    # Dinner. First the fire, then the fish.
    event = found["cook"] = Event()
    crab = Crab(*D).rest(10).fetches(wood)
    crab.to(452, 326, 4, 3).rest(6, (2, 1), claws=3)
    crab.sets_down((504, 326))
    laid = crab.now
    crab.rest(12, (2, 1))
    for index in range(36):
        crab.pose(index % 2, (3, 0)[index // 2 % 2], (2, 2), low=2, sound=CLICK if index % 6 == 0 else None)
    lit = crab.now
    crab.rest(10, (2, 1), stalk=5).hop(1, 9, (2, 0)).rest(14, (2, 1)).rest(10, (0, -1))
    spit = based(meals[0])
    crab.fetches(spit)  # It has kept one, and it is on its stick already.
    crab.to(452, 326, 5, 3).hop(1, 9, (0, -2))
    crab.carries = None

    def has(stage, x, y, both=False):
        """The stick in his claws: by its near end, or by both ends. x, y: its middle, from his feet."""
        crab.adds(at(meals[stage], crab.x + x, crab.y + y))
        crab.claws_at(1, x + 25 if both else 24, y + 3, 0 if both else 30)  # With one, it slides through his claw.
        if both:
            crab.claws_at(-1, x - 25, y + 3)

    def turns(count, stage, start, end, look, both=False, **more):
        """From one place to another."""
        for index in range(1, count + 1):
            share = index / count
            share = share * share * (3 - 2 * share)
            crab.pose(0, 3 if both else 1, look, **more)
            has(stage, start[0] + (end[0] - start[0]) * share, start[1] + (end[1] - start[1]) * share, both)

    high, fire_, mouth = (0, -HELD - 8), (48, -28), (0, -13)
    turns(12, 0, high, fire_, (2, 0))
    roasting = crab.now

    def roasts(count, stage, look=(2, 0), stalk=0, lids=0):
        for index in range(count):
            crab.pose(0, 1, look, stalk, 2 if index % 37 == 36 else lids)
            has(stage, fire_[0], fire_[1] + index // 7 % 2)

    roasts(66, 0)
    roasts(12, 0, (0, 0))
    roasts(56, 1, (2, 0), 3)
    dines = crab.now
    turns(12, 1, fire_, high, (0, -2))
    crab.carries = based(meals[1])
    crab.to(430, 326, 3, 3, (0, -2)).rest(6, (0, -2), claws=3)
    crab.carries = None
    turns(10, 1, high, mouth, (0, 1), True)
    for stage in (1, 2, 3):  # One bite after another, with his eyes over it.
        for index in range(4):
            crab.pose(0, 0, (0, 1), stalk=2)
            has(stage, 0, mouth[1] + 2 - index, True)
        for index in range(4):
            crab.pose(0, 0, (0, 1), lids=1, stalk=2, sound=CRUNCH if index == 2 else None)
            has(stage + (index > 1), 0, mouth[1] - 1, True)
        for index in range(14):  # He chews.
            crab.pose(0, 0, (0, 0), lids=2 if index > 3 else 1, stalk=2, low=index // 3 % 2)
            has(stage + 1, 0, mouth[1] + 4, True)
    turns(10, 4, (0, mouth[1] + 4), high, (0, -2), True)
    crab.carries = based(meals[4])
    crab.rest(18, (0, -1), lids=2, claws=3)  # And he had kept the best for last.
    crab.carries = None
    taken = crab.now
    crab.rest(4, (1, 0), claws=3).rest(7, (0, 0), claws=3, stalk=6).rest(9, (-2, -2), stalk=6).rages(66, (-2, -2))
    for index in range(56):  # Still hungry.
        crab.pose(0, 0, (0, 1) if index % 40 < 26 else (2, 1), lids=1, low=5 + index // 9 % 2)
    crab.rest(10).to(462, 326)
    out = crab.now
    crab.douses(event, 504, 326).rest(8).to(*D)
    for index in range(laid, lit):
        event.lay(index, Actor(504, 326).wait(1, [flames[0]]))
    blaze = Actor(504, 326).wait(12, [flames[1]], sound=CRACKLE)
    while blaze.frames.__len__() < dines + 70 - lit:
        blaze.wait(20, [flames[2], flames[3]], 3, sound=CRACKLE if len(blaze.frames) % 100 == 12 else None)
    blaze.wait(24, [flames[1]]).wait(max(1, out - lit - len(blaze.frames)), [flames[4]])
    event.lay(lit, blaze)
    event.lay(0, crab)
    event.star = crab
    for index in range(lit - 14, out, 9):
        event.lay(index, Actor(504 + index % 5, 296 if lit < index < dines + 90 else 316).go(516 + index % 7, 236, 2.6, [puff_[0], puff_[1], puff_[2]], 8).wait(3, [puff_[1]]).wait(3, [puff_[0]]))
    raid(event, taken, 430, 326 - HELD - 8 + 4, meals[4])

    # Once round the island, for its health. And again. And...
    event = found["jog"] = Event()
    crab = Crab(*D).rest(8).fetches(band).puts_on(band)
    crab.to(508, 325, 4)
    crab.wave(10, (0, -1), 10, (3,)).wave(36, (0, 0), 6).hop(4, 7, (0, 0), 0)
    around = [(556, 318), (548, 326), (446, 331), (330, 326), (312, 319), (350, 304), (410, 290), (495, 290)]
    for speed, claws in ((7, 0), (5, 0), (2.8, 0)):
        for x, y in around if speed > 3 else around[:3]:
            before = crab.now
            crab.to(x, y, speed, claws)
            if speed < 6:
                for index in range(before, crab.now, 2):
                    crab.frames[index][0].append(at(drips[index // 2 % 3], crab.frames[index][0][0][1] + 35, crab.frames[index][0][0][2] + 12))
    for index in range(40):
        crab.pose(0, 0, (0, 1), lids=1, low=2 + index // 3 % 2 * 2)
        crab.adds(at(drips[index // 4 % 3], crab.x, crab.y - 14))
    for low in (6, 9, 12):
        for _ in range(4):
            crab.pose(lids=2, low=low, sound=THUD if low == 12 and crab.now % 4 == 0 else None)
    for index in range(60):
        crab.pose(lids=2, low=12 + index // 6 % 2)
    crab.rest(14).to(468, 289, 2.4).rest(5, (0, 1)).takes_off().buries().dig(8).to(*E, 2.4)
    event.lay(0, crab)
    event.star = crab

    # It writes for help. The post isn't what it was.
    event = found["message"] = Event()
    crab = Crab(*E).rest(10).fetches(flasks[0], letters[0]).to(344, 325, 5, 3).rest(8, (1, 1), claws=3)
    crab.sets_down((292, 324), (388, 328))
    begins = crab.now
    for index in range(64):
        crab.pose(0, (0, 1)[index // 3 % 2], (2, 2) if index % 32 < 24 else (0, -2), sound=SCRATCH if index % 12 == 0 and index % 32 < 24 else None)
    wrote = crab.now
    crab.rest(14, (2, 2), stalk=3)
    takes = crab.now
    crab.picks_up(letters[4], (388, 328))
    crab.to(310, 325, 3, 3, (-2, 1)).buries()  # Into the bottle with it.
    corked = crab.now
    crab.wave(14, (-1, 2), 3, (2, 0)).rest(4, (-2, 2)).to(334, 325, 3)
    lifted = crab.now
    crab.picks_up(flasks[0], (292, 324))
    crab.wave(14, (0, -2), 14, (3,)).to(326, 325, 2, 3).hop(1, 10, (-2, 0))
    crab.carries = None
    thrown = crab.now
    event.lay(begins, Actor(388, 328).wait(12, [letters[0]]).wait(16, [letters[1]]).wait(16, [letters[2]]).wait(10, [letters[3]]).wait(takes - begins - 54, [letters[4]]))
    event.lay(begins, Actor(292, 324).wait(corked - begins, [flasks[0]]))
    event.lay(corked, Actor(292, 324).wait(lifted - corked, [flasks[0]]))
    post = Actor(326, 325 - HELD)
    for index in range(1, 17):
        share = index / 16
        post.x, post.y = 326 - 166 * share, 325 - HELD + (29 + HELD) * share - 70 * math.sin(math.pi * share)
        post.show(flasks[index // 2 % 8])
    event.lay(thrown + 15, drop(158, 354, tiny, PLUNK))
    post.go(70, 358, 1.6, floating, 4, 2).wait(20, floating, 5, 2).go(288, 344, 1.9, floating, 4, 2).wait(80, floating, 6, 1.5)
    event.lay(thrown, post)
    post_at = lambda frame: (post.frames[max(0, min(frame - thrown, len(post.frames) - 1))][0][0][1] + 30, 340)
    crab.watch(16, post_at).wave(34, (-2, 0)).watch(30, post_at, 5).rest(16, (0, 0)).wave(10, (0, 0), 10, (3,)).to(400, 326, 3).rest(20, (1, 0))
    crab.watch(max(1, thrown + len(post.frames) - 110 - crab.now), lambda frame: (520, 300))
    crab.rest(8, (-1, 0)).rest(14, (-2, 0), stalk=7).to(326, 326, 4, 0, (-2, 0)).watch(26, post_at, 5).rest(12, (0, 0))
    for _ in range(max(16, thrown + len(post.frames) - crab.now)):
        crab.pose(lids=1, low=5)
    event.lay(thrown + len(post.frames), Actor(post.x, post.y).wait(max(0, crab.now - thrown - len(post.frames)), floating, 6, 1.5))
    crab.picks_up(flasks[0], (post.x, post.y))
    crab.rest(12, (0, -2), claws=3).stows().to(*F)
    event.lay(0, crab)
    event.star = crab

    # At night.
    event = found["shooting stars"] = Event()
    starts = ((30, 20, 76), (78, 420, 70), (120, 260, 84), (132, 330, 66), (196, 80, 80), (250, 460, 74), (262, 0, 68), (318, 210, 82), (356, 380, 72), (366, 480, 66))
    for start, x, y in starts:
        streak = Actor(x, y)
        for index in range(16):
            streak.x, streak.y = x + index * 16, y + index * 4
            streak.show(trails[min(3, index // 2, max(0, (15 - index) // 2))])
        event.lay(start + 50, streak, far=True)

    def star_at(frame):
        start, x, y = ([s for s in starts if s[0] + 50 <= frame] or starts[:1])[-1]
        return x + min(16, max(0, frame - start - 50)) * 16, y

    crab = Crab(*D).rest(12).to(402, 324).rest(20, (0, -2)).rest(20, (0, -2), low=5)
    crab.watch(150 - crab.now, star_at, 3).wave(20, (0, -2)).watch(120, star_at, 3).hop(1, 8, (0, -2)).watch(130, star_at, 3)
    for _ in range(3):
        crab.rest(6, (0, -2), lids=0) if False else crab.pose(lids=1, low=4)
    for index in range(80):
        crab.pose(lids=2, low=8 + (index // 9 % 2) * 2)
    crab.rest(12).to(*D)
    event.lay(0, crab)
    event.star = crab

    event = found["fireflies"] = Event()
    crab = Crab(*D).rest(16).to(420, 324).rest(30)
    crab.watch(60, lambda frame: (460 + 60 * math.sin(frame / 17), 260), 3).to(480, 326, 3, 0, (1, -1))
    crab.watch(40, lambda frame: (480 + 60 * math.sin(frame / 15), 260), 3).hop(1, 11, (0, -2)).rest(10, (1, -2)).hop(1, 11, (1, -2)).to(530, 325, 3.6, 0, (1, -2))
    crab.hop(2, 11, (0, -2)).watch(60, lambda frame: (500 + 60 * math.sin(frame / 15), 250), 3).wave(24, (0, -2)).to(452, 326, 3.6, 0, (-1, -2))
    crab.watch(90, lambda frame: (460 + 60 * math.sin(frame / 15), 260), 2)
    crab.rest(20, (0, -2), low=4).rest(12).to(*D)
    for index in range(500):
        flies, count = Actor(0, 0), 9 * min(1, index / 120, (500 - index) / 90)
        for number in range(9):
            pulse = math.sin(index / 9 + number * 2.3)
            if pulse > -0.2 and number < count:
                phase = index / 24 + number * 1.7
                flies.frames.append(([at(glows[pulse > 0.5], 400 + number * 21 + 28 * math.sin(phase), 284 - number * 7 + 18 * math.cos(phase * 1.3))], None))
        shown = Actor(0, 0)
        shown.frames = [([s for sprites, _ in flies.frames for s in sprites], None)]
        event.lay(index, shown)
    event.lay(0, crab)
    event.star = crab

    # For when the game files are there: a raft, far out. The crab would rather not be seen, and the show can begin.
    event = found["arrival"] = Event()
    sails = [[far_raft(size, rock) for rock in (-1, 0, 1, 0)] for size in (9, 13, 18, 24)]
    raft_at = lambda frame: (40 + frame * 2.4, HORIZON + 22 + frame * 0.1)
    crab = Crab(*D).rest(4).watch(9, raft_at, 6).hop(1, 14, (-2, -1)).to(452, 326, 8, 3, (-2, -1)).dig(7, (-2, 0))
    for low in (7, 14, 21):
        crab.pose(look=(-2, 0), low=low, sound=SCRATCH if low == 7 else None).pose(1, look=(-2, 0), low=low)
    hides = crab.now
    for index in range(38):  # From there it sees everything, and nobody sees it.
        crab.pose(look=(-2, -1) if index < 24 else (0, 0), low=29, stalk=9, lids=2 if index in (12, 13, 26) else 0)
    crab.pose(look=(0, 0), low=30, stalk=3)
    mounds = [heap(size) for size in (5, 7)]
    crab.show(mounds[1], PLIP)
    crab.wait(8, [mounds[0]])
    ends = crab.now
    craft = Actor(0, 0)
    for frame in range(ends):
        craft.x, craft.y = raft_at(frame)
        craft.show(sails[min(3, frame * 4 // ends)][frame // 9 % 4])
    event.lay(0, craft, far=True)
    event.lay(0, crab)
    number, picture = caption("THE CASTAWAY HAS ARRIVED")
    rows, columns = np.nonzero(picture)
    text = Actor(0, 0)
    text.frames = [([(number, int(columns.min()), int(rows.min()) - 40, False)], None)] * (ends - hides)
    event.lay(hides, text)

    # These make its day whole, from getting up to going to bed.
    halves, reading, notes = [half_nut(False), half_nut(True)], [book(stage) for stage in range(4)], [music_note(kind) for kind in (0, 1)]
    clouds = [rain_cloud(squeezed) for squeezed in (0, 2)]

    def snoring(event, start, count, x, y):
        for index in range(0, count, 24):
            for step in range(26):
                event.lay(start + index + step, Actor(x + step * 0.9 + 4 * math.sin(step / 3), y - step * 1.7).wait(1, [snores[min(2, step // 9)]]))

    def heaves(crab, count, pace=11):
        """Asleep, half in the sand. It goes up and down as it breathes."""
        for _ in range(count):
            crab.pose(low=(18, 17, 16, 15, 16, 17)[crab.breath // pace % 6], lids=2, stalk=1, sound=SNORE if crab.breath % (36 if pace < 9 else 72) == 0 else None)
            crab.breath += 1

    def yawns(crab):
        crab.wave(18, (0, -2), 18, (3,))
        for _ in range(8):
            crab.pose(0, 3, lids=2, low=3)
        return crab.rest(6)

    # Morning. It isn't easy to get up.
    event = found["wakes"] = Event()
    crab = Crab(424, 325)
    heaves(crab, 72)
    for low, lids, count in ((17, 1, 20), (17, 2, 30), (16, 1, 10), (15, 0, 14)):
        for _ in range(count):
            crab.pose(low=low, lids=lids, look=(-2, 0) if low == 15 else (0, 0), stalk=2)
    for _ in range(4):  # Five more minutes.
        crab.pose(low=19, lids=2)
    again = crab.now
    heaves(crab, 60)
    gull = Actor(-110, 80).go(300, 262, 6, soar, 1, 2).go(372, 325, 5, flap, 1)
    gull = look_around(gull, "ahead", "down", "ahead")
    calls = again + 60 - len(gull.frames)
    gull.wait(9, [stand["call"]], sound=CRY).wait(8, [stand["ahead"]]).wait(9, [stand["call"]], sound=CRY)
    crab.pose(low=16, lids=1)
    for index in range(8):
        crab.pose(low=14 - index * 2, look=(-2, 0), stalk=8, sound=SCRATCH if index == 0 else None)
    crab.hop(1, 14, (-2, 0))
    gull.wait(6, [stand["ahead"]]).go(200, 200, 6, flap, 1).go(-110, 70, 7, soar, 1)
    settles(gull)
    event.lay(calls, gull)
    crab.wave(16, (-2, -1), 4, (2, 0)).rest(14, (-2, -1))
    for _ in range(2):
        yawns(crab)
    for index in range(16):
        crab.pose(index % 2, 0, (0, 0), lids=2)
        crab.x += (-2, 2)[index % 2]
        crab.adds(at(puffs[index % 4], crab.x + (-16, 16)[index // 2 % 2], crab.y))
    crab.rest(12).rest(24, (-2, -1), stalk=5).hop(2, 10).to(*D)
    snoring(event, 4, 60, 430, 300)
    snoring(event, again + 6, 34, 430, 300)
    event.lay(0, crab)
    event.star = crab

    # A wash, behind the ears too.
    event = found["wash"] = Event()
    crab = Crab(*E).rest(10).to(318, 325).rest(12, (-2, 2))
    for low in (0, 3, 0, 3):  # It's cold!
        for _ in range(4):
            crab.pose(1 if low else 0, 0, (-2, 2), 3, low=low)
    crab.wave(10, (0, 0), 2, (3, 0)).to(332, 325, 5).rest(12, (-2, 0)).wade(276, 338, False).swim(236, 348, 3)
    begins = crab.now
    for index in range(110):
        crab.show(once(crab_in, 13 + index // 8 % 2, (0, 1, 3, 2)[index // 4 % 4], ((-2, 0), (2, 0))[index // 16 % 2] if index % 32 < 26 else (0, -2), index // 4 % 4), SCRATCH if index % 22 == 0 else None)
    for deep in (18, 24, 30):
        for _ in range(2):
            crab.show(once(crab_in, deep, 0, (0, 0), 0))
    under = crab.now
    crab.gone(24)
    for deep in (30, 20, 12):
        crab.show(once(crab_in, deep, 3, (0, -2), 0), SWISH if deep == 30 else None)
    for index in range(20):
        crab.show(once(crab_in, 12, 3, (0, -2), index // 4 % 4))
        crab.adds(at(drips[index % 3], crab.x, crab.y - 16))
    crab.swim(286, 340, 3).wade(316, 325).shake().rest(10).hop(1).wave(16, (0, 0), 8, (3, 0)).to(*A)
    for index in range(begins, begins + 128, 4):
        side = (index * 7) % 60 - 30
        event.lay(index, Actor(236 + side, 344).go(236 + side * 1.3, 296 - index % 17, 2, [bubbles[index // 4 % 3]], turn=False))
    for index in range(6):
        event.lay(under + index * 3, Actor(230 + index * 5 % 14, 346).wait(3, [bubbles[0]]).wait(3, [bubbles[1]]))
    event.lay(0, crab)
    event.star = crab

    # Breakfast is in there somewhere.
    event = found["breakfast"] = Event()
    crab = Crab(*D).rest(10).fetches(nuts[0]).to(432, 326, 4.5, 3).wave(10, (0, -2), 10, (3,))
    crab.sets_down((474, 326))
    sits = crab.now
    crab.rest(14, (2, 1))
    knocks = []
    for blow in range(3):
        for index in range(7):
            crab.pose(0, 1, (2, 1), rise=index * (1 + blow))
        knocks.append(crab.now)
        crab.pose(0, 0, (2, 2), low=3, sound=THUD).pose(0, 0, (2, 2), low=3)
        crab.rest(12, (2, 1), stalk=blow * 2)
    crab.wave(16, (0, 0), 2, (3, 0)).rest(10, (2, 1)).rest(12, (0, -2), stalk=5)
    lifts = crab.now  # Up with it, as high as it goes.
    crab.picks_up(nuts[0], (474, 326))
    crab.wave(10, (0, -2), 10, (3,))
    crab.carries = None
    thrown = crab.now
    nut = Actor(crab.x, crab.y - HELD)
    for index in range(1, 29):
        share = index / 28
        nut.y = crab.y - HELD - 480 * share * (1 - share) + 40 * share
        nut.x = 432 + 42 * share
        nut.show(nuts[index % 8])
    crab.watch(26, lambda frame: (450, 200), 4, 3)
    crab.pose(0, 0, (2, 2), low=6, sound=CRUNCH)
    for _ in range(9):
        crab.pose(0, 0, (0, 0), lids=2, low=6)
    crab.rest(14, (2, 1), stalk=6).hop(2, 10, (2, 0)).to(446, 326)
    opened = crab.now
    crab.rest(12, (2, 1)).wave(12, (2, 1), 6, (1, 0))
    straw = crab.now
    crab.to(450, 326, 1)
    for index in range(96):
        crab.pose(0, 0, (2, 1), lids=1 if index % 32 < 22 else 0, low=2 + index // 8 % 2, sound=PLIP if index % 8 == 0 and index % 32 < 22 else None)
    crab.rest(12, (0, -1))
    for index in range(26):
        crab.pose(lids=2, low=4 + index // 6 % 2)
    crab.hop(2).to(478, 326)
    clears = crab.now
    crab.picks_up(halves[1], (474, 327))
    crab.rest(4, claws=3).to(504, 326, 4, 3).frees_a_claw(halves[1])
    cleared = crab.now
    crab.picks_up(halves[0], (500, 328), other=halves[1])
    crab.rest(8, (0, -2), claws=3).stows()
    event.lay(sits, Actor(474, 326).wait(lifts - sits, [nuts[0]]))
    event.lay(thrown, nut)
    event.lay(thrown + 28, Actor(500, 328).wait(cleared - thrown - 28, [halves[0]]))
    event.lay(thrown + 28, Actor(474, 327).wait(straw - thrown - 28, [halves[0]]).wait(clears - straw, [halves[1]]))
    crab.to(*F)
    event.lay(0, crab)
    event.star = crab

    # There's one cloud in the sky, and it has found somebody.
    event = found["rain"] = Event()
    crab = Crab(*D).rest(10).to(520, 325)
    gray = Actor(980, 246)
    spots = []
    crab.rest(20).rest(14, (2, -2), stalk=3)
    gray.go(520, 246, 7, [clouds[0]], bob=1.5, turn=False)
    crab.rest(max(1, len(gray.frames) - crab.now), (0, -2), stalk=4)

    def pours(count):
        begin = crab.now
        spots.append((begin, count, crab.x))
        for index in range(count):
            crab.pose(index % 2, 0, (0, -2) if index % 20 < 9 else (0, 0), lids=2 if index % 20 > 14 else 0, sound=RAIN if index % 22 == 0 else None)
        while len(gray.frames) < crab.now:
            gray.show(clouds[len(gray.frames) // 5 % 2])

    pours(40)
    for goal in (400, 536, 372):
        crab.to(goal, 325, 7, 0, (0, -1)).rest(8, (0, 0)).rest(6, (0, -2), stalk=3)
        gray.go(goal, 246, 6.5, [clouds[0]], bob=1.5, turn=False)
        crab.rest(max(1, len(gray.frames) - crab.now), (0, -2), stalk=3)
        pours(30)
    for _ in range(12):
        crab.pose(lids=1, low=4)
    leaf = parasol()
    crab.behind_palm()

    def shelters(count, look=(0, -1), **more):
        for index in range(count):
            crab.pose(0, 1, look, lids=2 if crab.now % 41 == 40 else 0, **more)
            crab.adds(at(leaf, crab.x, crab.y)).claws_at(1, 21, -22, 20)

    def brings(way):
        for index in range(1, 13):
            crab.pose(0, 1, (1, -1))
            y = crab.y + 62 * (1 - index / 12 if way > 0 else index / 12)
            part = dipped(leaf, y, crab.y - 2)
            if part:
                crab.frames[-1][0].insert(0, at(part, crab.x, y))
                if y - crab.y < 12:
                    crab.claws_at(1, 21, -22 + y - crab.y, 20)

    brings(1)
    gray.wait(18, [clouds[0]], bob=1.5).go(506, 246, 5, [clouds[0]], bob=1.5, turn=False)
    crab.has_with_it = leaf, 1, 21, -22, 20
    crab.to(506, 325, 6, 1, (1, 0))
    crab.has_with_it = None
    shelters(max(1, len(gray.frames) - crab.now))
    begin = crab.now
    spots.append((begin, 90, None))
    for index in range(90):
        shelters(1, (0, -2) if index < 40 else (0, 0), sound=RAIN if index % 22 == 0 else None)
        gray.show(clouds[index // 4 % 2])
    gray.wait(20, [clouds[0]], bob=1.5)
    shelters(20, (0, -2))
    gray.go(-120, 200, 5, [clouds[0]], bob=1.5, turn=False)
    shelters(60, (-1, -2))
    crab.has_with_it = leaf, 1, 21, -22, 20
    crab.to(468, 289, 4, 1)
    crab.has_with_it = None
    brings(-1)
    crab.dig(12).to(506, 325).rest(12, (-2, -1), stalk=4).wave(24, (-2, -1), 4, (2, 0)).hop(2).to(*F)
    falls = [rain(phase, 66, 74) for phase in range(3)], [rain(phase, 88, 22) for phase in range(3)]
    for begin, count, x in spots:
        event.lay(begin, Actor(x or 506, 250).wait(count, falls[x is None], 2))
    event.lay(0, crab)
    event.lay(0, gray)
    event.star = crab

    # Now and then the sea brings something. He tries out what it's good for, and then it all goes behind the palm,
    # because one never knows.
    def ashore(thing, held, sea, sand_, count=110):
        """Drifts in from beyond the edge of the picture, wherever the engine has the island."""
        brought = Actor(*sea)
        for index in range(1, count + 1):
            share = index / count
            brought.x, brought.y = sea[0] + (sand_[0] - sea[0]) * share, sea[1] + (sand_[1] - sea[1]) * share + 1.5 * math.sin(index / 4)
            brought.show(dipped(held, brought.y, brought.y - 4) if share < 0.94 else thing, WASH if index == count - 30 else None)
        brought.x, brought.y = sand_
        return brought

    def finds(things, way, likes, thief=False):
        """things: how it lies there, with a shadow, and how he holds it. way: the side it comes from, -1 or 1."""
        event = Event()
        thing, held = things
        x = 302 if way < 0 else 572
        brought = ashore(thing, held, (-90, 358) if way < 0 else (960, 358), (x, 326))
        lands = len(brought.frames)
        crab = Crab(*D).rest(16).to(452, 326, 3).rest(12, (0, 0)).rest(14, (-way, 0), lids=1)
        crab.watch(lands + 4 - crab.now, lambda frame: (place_of(brought.frames[min(frame, lands - 1)][0][0])[0], 312), 6).hop(1, 9, (2 * way, 0))
        crab.to(x - way * 36, 326, 5).rest(10, (2 * way, 2), stalk=3)
        claw = 1 if way > 0 else 2
        crab.pose(0, claw, (2 * way, 2), sound=CLICK).wave(4, (2 * way, 2), 4, (claw,)).rest(9, (2 * way, 2))
        for _ in range(5):
            crab.pose(low=4, look=(2 * way, 2))
        picks = crab.now
        brought.wait(picks - lands, [thing])
        for index in range(1, 11):  # Up with it.
            crab.pose(0, 3 if index > 4 else claw, (way * (2 - index // 5), 1 - index // 4))
            crab.holds(at(held, x + (crab.x - x) * index / 10, 326 - HELD * math.sin(math.pi * index / 20)))
        crab.carries = held
        crab.wave(14, (0, -2), 14, (3,))
        likes(crab, held, event)
        crab.stows(5)
        if thief:  # Somebody has seen it.
            crab.to(508, 325, 4).rest(8).wave(14, (0, 0), 2, (3, 0)).rest(8, (-2, 0), stalk=4).rest(8, (2, 0), stalk=4)
            gull = Actor(-110, 80).go(300, 130, 8, soar, 1, 2).go(406, 300, 7, flap, 1)
            comes = crab.now - len(gull.frames) + 10
            look_around(gull, "ahead", "down", "down")
            leaves = len(gull.frames)
            gull.go(250, 180, 6, flap, 1).go(-110, 60, 7, soar, 1)
            settles(gull)
            for index in range(leaves - 7, len(gull.frames)):
                sprites, _ = gull.frames[index]
                x, y = place_of(sprites[0])
                gull.frames[index] = ([at(held, x + (24 if index < leaves else -26), y - (2 if index < leaves else 0))] + sprites, CRY if index in (leaves + 4, leaves + 30) else None)
            sprites, _ = gull.frames[leaves - 8]
            x, y = place_of(sprites[0])
            event.lay(comes + leaves - 21, comes_up(Actor(x + 24, y - 2), held, 14))  # Scratched out of the sand.
            event.lay(comes, gull)
            crab.rest(comes + leaves + 6 - crab.now, (1, 0)).rest(8, (-2, 0), stalk=7).to(400, 325, 7, 3, (-2, -1)).rages(60, (-2, -2)).rest(14, (-2, -1), lids=1)
        crab.rest(8).to(*D)
        event.lay(0, brought)
        event.lay(0, crab)
        event.star = crab
        return event

    def moves_to(crab, thing, goal, count=8, claws=3, look=(0, 0)):
        """What he holds goes from over his head to another place beside him, or back again. goal: from his feet."""
        for index in range(1, count + 1):
            share = index / count
            crab.pose(0, claws, look)
            crab.holds(at(thing, crab.x + goal[0] * share, crab.y - HELD + (goal[1] + HELD) * share))

    def returns(crab, thing, start, count=8, look=(0, -1)):
        for index in range(1, count + 1):
            share = 1 - index / count
            crab.pose(0, 3, look)
            crab.holds(at(thing, crab.x + start[0] * share, crab.y - HELD + (start[1] + HELD) * share))
        crab.carries = thing

    def admires(crab, thing, event):
        crab.hop(2, 10)
        for index in range(20):  # One can hear the sea in it.
            crab.pose(0, 3, lids=2, low=2 + index // 6 % 2)
        crab.rest(8, (0, -2), claws=3)

    def twirls(crab, thing, event):
        for turn in range(4):
            crab.wave(6, (0, -2), 6, (3,))
            crab.x += (8, -8)[turn % 2]
            crab.hop(1, 12)
        crab.rest(10, (0, -2), claws=3)

    def fans(crab, thing, event):
        """He practises for her: a look over the fan."""
        crab.to(390, 326, 5, 3)
        crab.carries = None
        moves_to(crab, thing, (0, 2), look=(0, 1))
        for side in (-2, 2):
            for index in range(18):  # Nothing but his eyes.
                crab.pose(0, 0, (side, 0), 4 if index > 5 else 0, 2 if index in (10, 11, 14, 15) else 0)
                crab.holds(at(thing, crab.x, crab.y + 2 - (3 if index > 5 else 0)))
        for index in range(1, 9):
            crab.pose(0, 1 if index > 4 else 0, (1, -1))
            crab.holds(at(thing, crab.x + 26 * index / 8, crab.y - 1 - 31 * index / 8), side=1)
        heart_at = crab.now
        for index in range(40):  # It is hot, too.
            crab.pose(0, 1, (0, 0), lids=1 if index < 30 else 2)
            crab.holds(at(thing, crab.x + 26 + 7 * math.sin(index * 0.8), crab.y - 30 - 2 * math.cos(index * 0.8)), side=1)
        event.lay(heart_at, Actor(crab.x, 284).go(crab.x - 8, 236, 1.4, [love], 1, 2, turn=False))
        for index in range(26):  # Faster!
            crab.pose(index % 2, 1, (2, -1), lids=3)
            crab.holds(at(thing, crab.x + 26 + 11 * math.sin(index * 1.9), crab.y - 30 - 3 * math.cos(index * 1.9)), side=1)
            if index % 3 == 0:
                event.lay(crab.now, Actor(crab.x - 14, crab.y - 2).go(crab.x - 50, crab.y - 8, 5, puffs, 1, turn=False))
        returns(crab, thing, (26, -30))
        crab.rest(8, (0, -1), claws=3)

    def blows(crab, thing, event):
        """First nothing, then everybody hears it."""
        crab.to(352, 326, 5, 3)
        crab.carries = None
        place, sideways = (-27, -2), once(squeezed, thing, 0.4)

        def turned(share):
            """On the way from over his head to his mouth it turns round, so that he has its tip."""
            number, mirrored = (sideways if 0.3 < share < 0.7 else thing), share >= 0.5
            crab.pose(0, 3 if share < 0.5 else 2, (-1, -1))
            crab.holds(at(number, crab.x + place[0] * share, crab.y - HELD + (place[1] + HELD) * share, mirrored))

        for index in range(1, 13):
            turned(index / 12)

        def holds(count, look=(-2, 0), lids=0, shakes=0, **more):
            for index in range(count):
                crab.pose(0, 2, look, lids=lids, **more)
                crab.holds(at(thing, crab.x + place[0] + index % 2 * shakes, crab.y + place[1], True))

        holds(10, lids=2, low=3)
        event.hear(crab.now, PLIP)
        event.lay(crab.now, Actor(crab.x - 44, 290).go(crab.x - 52, 278, 1, [bubbles[0]], turn=False))
        holds(16, (0, 0), stalk=5)
        holds(16, (-2, 1), stalk=2)
        holds(16, (0, -2), stalk=6)  # A deep breath.
        event.hear(crab.now, HORN)
        for index in range(7):
            event.lay(crab.now + index * 5, Actor(crab.x - 46, 288).go(crab.x - 110 + index * 6, 206 + index * 7, 3, [notes[index % 2]], bob=3, turn=False))
        holds(36, lids=2, shakes=1, low=2)
        holds(20, stalk=6)
        answer = crab.now  # Somebody likes it.
        end = leap(event, answer, 190, True, y=372)
        end = max(end, leap(event, answer + 10, 250, True, y=378))
        holds(10, stalk=6)
        for index in range(11, -1, -1):
            turned(index / 12)
        crab.carries = thing
        crab.hop(2, 11, (-2, 0)).rest(max(1, end - crab.now), (-2, 0), claws=3)

    def tries_on(crab, thing, event):
        """A house! Or is it a hat? One can't see much in it."""
        crab.to(390, 326, 5, 3).puts_on(thing, lower=29)
        crab.rest(16, (0, -2)).wave(18, (0, 0), 6, (3, 0))
        # Over the eyes with it.
        for index in range(8):
            crab.higher = 29 - index * 18 / 7
            crab.pose(0, 0, (0, -2))
        crab.rest(12, low=2)
        crab.to(354, 320, 3, 1, (0, 0)).to(372, 297, 3, 2, (0, 0)).to(424, 297, 4, 1, (0, 0))
        crab.pose(low=5, sound=THUD)
        for index in range(18):
            crab.pose(0, 0, (0, 0), lids=2, low=5 - index // 4)
            crab.adds(at(puff_[index // 3 % 2], crab.x + 12 * math.cos(index / 2), crab.y - 46 + 4 * math.sin(index / 2)))
        crab.higher = 29
        crab.rest(16, (2, 0)).rest(10, (0, -2), lids=1)
        crab.takes_off().rest(8, (0, -2), claws=3)

    def dresses_up(crab, thing, event):
        """Long green hair. He knows somebody who walks like that."""
        crab.to(390, 326, 5, 3).puts_on(thing, lower=28)
        crab.rest(14, (0, -2))
        for goal in (350, 410, 372):
            for index in range(20):
                crab.x += (goal - crab.x) / (20 - index)
                crab.pose(index // 3 % 2, (1, 2)[index // 5 % 2], ((goal > crab.x) * 2 - 1, 0), lids=1, low=index // 3 % 2 * 2)
            crab.hop(1, 8, (0, 0), 0)
        event.hear(crab.now, TUNE)
        for index in range(60):
            crab.x += (1.6, -1.6)[index // 6 % 2]
            crab.pose(index // 3 % 2, (1, 2)[index // 6 % 2], (0, -1), lids=2 if index % 20 < 6 else 0, rise=5 * abs(math.sin(index / 3.8)))
            if index % 12 == 0:
                event.lay(crab.now, Actor(crab.x + (-20, 20)[index // 12 % 2], 282).go(crab.x + (-44, 44)[index // 12 % 2], 222, 2.4, [notes[index // 12 % 2]], bob=2, turn=False))
        crab.rest(8, (-2, 0)).rest(12, (2, 0)).rest(8, (0, 0), lids=1)  # Nobody saw that, he hopes.
        crab.takes_off().rest(6, (0, -2), claws=3)

    def lifts(crab, thing, event):
        """He has been training."""
        crab.to(514, 326, 5, 3)
        crab.carries = None
        high = lambda y, count, lids=0, look=(0, 0), claws=0, shake=0, low=0: [
            (crab.pose(0, claws, look, lids=lids, low=low), crab.holds(at(thing, crab.x + index % 2 * shake, crab.y - y))) for index in range(count)]
        for y in range(HELD, -1, -6):
            high(y, 1, claws=3 if y > 20 else 0, look=(0, 1))
        event.hear(crab.now, THUD)
        high(0, 14, look=(0, 2))
        high(0, 10, look=(0, -1), lids=2, low=3)
        for y in range(0, 30, 2):
            high(y, 1, lids=3, shake=1)
        high(30, 18, lids=3, shake=2)
        for y in range(30, -1, -5):
            high(y, 1, lids=2)
        event.hear(crab.now, THUD)
        high(0, 16, lids=1, low=4)
        high(0, 10, look=(0, 2))
        for y in range(0, HELD + 1, 3):
            high(y, 1, lids=3, shake=2, claws=3 if y > 24 else 0)
        high(HELD, 30, lids=3, shake=2, claws=3)
        high(HELD, 20, look=(0, -2), claws=3)  # There!
        for y in (40, 30, 17, 2):
            high(y, 1, look=(0, -2))
        event.hear(crab.now, THUD)
        high(0, 8)
        for index in range(36):  # His foot.
            crab.pose(index // 2 % 2, (3, 0)[index // 3 % 2], (0, 2), 3, 3, sound=CLICK if index % 12 == 0 else None, rise=13 * abs(math.sin(math.pi * index / 9)))
            crab.frames[-1][0].insert(0, at(thing, crab.x, crab.y))
        for index in range(1, 12):
            high(HELD * index / 11, 1, claws=3, lids=1)
        crab.carries = thing

    def throws(crab, thing, event):
        """It comes back. He isn't ready for that."""
        crab.to(480, 326, 5, 3)

        def flies(caught):
            crab.carries = None
            crab.pose(0, 1, (2, -1), sound=SWISH)
            crab.holds(at(thing, crab.x + 20, crab.y - HELD), side=1)
            for index in range(1, 53):
                turn = 2 * math.pi * index / 52
                x = crab.x + 28 + (92 * (1 - math.cos(turn)) - 28 * index / 52)
                y = crab.y - HELD - 62 * math.sin(turn / 2) - 16 * math.sin(turn)
                near = index > 40
                crab.pose(index % 2 if near and caught else 0, 3 if near and caught else 1 if index < 8 else 0, (2, -1) if index > 30 or index < 22 else (2, -2), 5)
                crab.adds(at(thing, x, y + 2 * (index % 2)))

        flies(False)
        for index in range(20):  # On his head, and off it.
            crab.pose(0, 0, (0, 0), lids=2, low=6 if index < 12 else 2, sound=THUD if index in (0, 11) else None)
            share = min(1, index / 11)
            crab.adds(at(thing, crab.x + 40 * share, crab.y - HELD * (1 - share * share) - 24 * math.sin(math.pi * share)))
        for look, count, stalk in (((0, 0), 10, 0), ((2, 1), 14, 5), ((0, -1), 8, 2)):
            for _ in range(count):
                crab.pose(0, 0, look, stalk)
                crab.adds(at(thing, crab.x + 40, crab.y))
        for index in range(1, 11):
            crab.pose(0, 3 if index > 4 else 1, (1, 0))
            crab.holds(at(thing, crab.x + 40 * (1 - index / 10), crab.y - HELD * math.sin(math.pi * index / 20)))
        crab.carries = thing
        crab.wave(14, (2, -1), 14, (3,))
        flies(True)
        crab.carries = thing
        event.hear(crab.now, CLICK)
        crab.hop(3, 12, (0, -2)).rest(8, (0, 0), claws=3)

    def looks_into(crab, thing, event):
        """It shows what will be."""
        crab.to(400, 326, 5, 3)
        crab.carries = None
        place = (-36, 1)
        moves_to(crab, thing, place, look=(-2, 1))

        def asks(count, look=(-2, 1), lids=0, stalk=0, moves=True):
            for index in range(count):
                crab.pose(0, (2, 0)[index // 4 % 2] if moves else 0, look, stalk, lids)
                crab.frames[-1][0].insert(0, at(thing, crab.x + place[0], crab.y + place[1]))

        asks(34, lids=1)
        for what, count in (("fish", 30), ("her", 40), ("gull", 24)):
            event.lay(crab.now, Actor(crab.x + place[0], 302).wait(5, [bubbles[0]]).wait(5, [bubbles[1]]))
            event.lay(crab.now + 10, Actor(crab.x + place[0] + 6, 290).wait(count, [bubble_of[what]]))
            asks(14, stalk=3, moves=False)
            if what == "her":
                event.lay(crab.now, Actor(crab.x + 4, 286).go(crab.x + 12, 240, 1.4, [love], 1, 2, turn=False))
            asks(count - 4, (-2, 0), 3 if what == "gull" else 0, 6 if what != "gull" else 0, moves=what == "her")
            if what != "gull":
                asks(18, lids=1)
        for index in range(30):  # Not that one!
            crab.pose(index // 2 % 2, (3, 0)[index // 3 % 2], (-2, 0), 2, 3, sound=CLICK if index % 8 == 0 else None, rise=9 * abs(math.sin(math.pi * index / 10)))
            crab.frames[-1][0].insert(0, at(thing, crab.x + place[0], crab.y + place[1]))
        returns(crab, thing, place)
        crab.rest(6, (0, 0), claws=3)

    both = lambda make: (make(), make(False))
    found["finds a shell"] = finds((conch, conch), -1, admires)
    found["finds a twig"] = finds((twig_, twig_), 1, twirls, True)
    found["finds a fan"] = finds(both(scallop), -1, fans)
    found["finds a horn"] = finds(both(horn_shell), -1, blows)
    found["finds a hat"] = finds(both(nautilus), -1, tries_on)
    found["finds long hair"] = finds((seaweed(),) * 2, -1, dresses_up)
    found["finds a weight"] = finds(both(branch_ashore), 1, lifts)
    found["finds a disc"] = finds(both(sand_dollar), 1, throws)
    found["finds the future"] = finds(both(glass_float), -1, looks_into)

    # A good book.
    event = found["reads"] = Event()
    based_book = based(reading[0])
    crab = Crab(*D).rest(10).fetches(based_book).to(424, 325, 4, 3)
    lap = lambda: place_of((based_book, *at(reading[0], crab.x, crab.y + 1)[1:3], False))
    crab.sets_down(lap())

    def reads(count, stage=0, look=None, **more):
        for index in range(count):
            crab.pose(0, 0, look or (-2 + crab.now // 5 % 5, 1), more.get("stalk", 1), more.get("lids", 0), more.get("low", 5), more.get("sound"))
            crab.holds(at(reading[stage], crab.x, crab.y + 1))

    def turns():
        reads(3, 1, (1, 1), sound=SWISH)
        reads(3, 2, (-1, 1))

    reads(50)
    turns()
    reads(40)
    turns()
    reads(16)
    reads(16, 0, (0, 0), stalk=6)  # No!
    reads(20, 0, None, stalk=4)
    turns()
    reads(24, 0, None, stalk=4)
    for index in range(24):  # That's a funny one.
        reads(1, 0, (0, -1), lids=1, low=3 + index % 4)
    turns()
    reads(30)
    reads(30, 0, None, lids=1)
    reads(6, 0, (0, 0), lids=2)
    reads(8, 0, (0, 0), stalk=3)
    reads(20, 0, None, lids=1)
    asleep = crab.now
    for index in range(130):
        crab.pose(lids=2, low=9 + index // 18 % 2 * 2, sound=SNORE if index % 72 == 0 else None)
        crab.adds(at(reading[3], crab.x, crab.y - 9 + index // 18 % 2 * 2))
    reads(12, 0, (0, 0), stalk=6)
    turns()
    reads(26)
    crab.picks_up(based_book, lap())
    crab.hop(1, 9).stows().to(*F)
    snoring(event, asleep + 12, 110, 438, 296)
    event.lay(0, crab)
    event.star = crab

    # It is going to sail away. This time it will hold.
    event = found["raft"] = Event()
    crab = Crab(*E).rest(10)
    log = timber(1)
    laid = []
    for number in range(3):
        crab.fetches(log)
        crab.to(348, 326, 6, 3)
        crab.sets_down((318, 326 - 6 * number))  # On top of the others.
        laid.append(crab.now)
        crab.rest(8, (-1, 1))
    for index in range(40):
        crab.pose(index % 2, (3, 0)[index // 3 % 2], (-2, 2), low=2, sound=CLICK if index % 9 == 0 else None)
    crab.rest(14, (-1, 1), stalk=4).hop(1, 9, (-2, 0))
    pushes = crab.now
    craft = Actor(318, 326)
    for index in range(20):
        crab.to(crab.x - 1.7, 326, 2, 0, (-2, 1))
        craft.x -= 2.6
        craft.y += 0.7
        craft.show(once(timber, 3, 0, 0 if index < 14 else 3))
    boards = crab.now
    x0, y0 = crab.x, crab.y
    for index in range(1, 10):
        crab.x, crab.y = x0 + (craft.x - x0) * index / 9, y0 + (craft.y - 9 - y0) * index / 9
        crab.pose(index % 2, 3, (-1, 0), rise=26 * math.sin(math.pi * index / 9))
    craft.wait(9, [once(timber, 3, 0, 3)])
    sinks = 0
    for index in range(150):
        rock = (-1, 0, 1, 0)[index // 6 % 4]
        craft.x -= 0.9
        sinks = max(0, index - 84) * 0.36
        craft.show(once(timber, 3, rock, round(3 + sinks)))
        crab.x, crab.y = craft.x, craft.y - 9
        if index < 84:
            crab.pose(0, (1, 0)[index // 6 % 2] if index < 56 else 0, (2, -1) if index < 56 else (-2, 0), 0 if index < 56 else 4)
        else:
            look = (0, 2) if index < 112 else (0, 0)
            crab.show(once(crab_in, max(1, round(sinks)), 0, look, 0), PLIP if index % 20 == 5 else None)
            crab.frames[-1] = ([at(crab.frames[-1][0][0][0], crab.x, craft.y - 6)], crab.frames[-1][1])
    gone_ = crab.now
    for index in range(24):
        crab.show(once(crab_in, 24, 0, ((0, 0), (-2, 0), (2, 0))[index // 8], 0))
    crab.y = craft.y
    crab.swim(280, 340, 3).wade(316, 325).shake()
    for index in range(24):
        crab.pose(lids=1, low=4)
    crab.rest(14, (-2, 0), stalk=4).wave(16, (-2, 0), 4, (2, 0)).to(*A)
    for number, start in enumerate(laid):
        event.lay(start, Actor(318, 326).wait((laid + [pushes])[number + 1] - start, [once(timber, number + 1, 0, 0)]))
    for index in range(8):
        event.lay(gone_ - 30 + index * 5, Actor(craft.x - 24 + index * 11 % 48, craft.y - 2).wait(3, [bubbles[0]]).wait(3, [bubbles[1]]))
    event.lay(pushes, craft)
    event.lay(0, crab)
    event.star = crab

    # The sun goes down. She has come back, so he tries it with a dinner.
    event = found["sunset"] = Event()
    crab = Crab(*D).rest(10).to(400, 325, 3).rest(30, (-2, -1)).rest(16, (0, 0), low=4)
    dinner = based(jumps[2])
    her = Crab(150, 352, True)
    arrives = crab.now
    her.swim(286, 340, 2.4).wade(306, 326).rest(14, (2, 0))
    while crab.now < arrives + her.now:
        crab.pose(lids=1 if crab.now % 60 < 40 else 0, look=(0, 1), low=5)
    crab.rest(8, (-2, 0), stalk=7)
    for _ in range(6):
        crab.pose(lids=2)
    crab.rest(8, (-2, 0), stalk=7).hop(1, 10, (-2, 0))
    her.rest(20, (2, 0)).to(344, 326, 2.4).rest(20, (-2, 0))
    crab.wave(12, (-2, 0), 4, (2, 0))
    crab.rummages(event, "boot", "disc", "horn", "bottle", "float", "twig").takes(dinner)
    crab.to(396, 326, 5, 3, (-2, 0)).rest(12, (-2, 0), claws=3)
    crab.sets_down((364, 327))
    gives = crab.now
    her.rest(max(1, gives - arrives - her.now), (-2, 0))
    loved = crab.now
    crab.rest(14, (-2, 0)).hop(1, 10, (-2, 0)).rest(20, (-2, 0))
    her.rest(26, (2, 1)).rest(20, (-2, 0))
    for index in range(80):  # The sun is lovely tonight. So are you.
        crab.pose(0, 0, (-2, -1) if index % 60 < 30 else (-2, 0), 1, 2 if index % 53 == 52 else 0, 4)
        her.pose(0, 0, (-2, -1), 0, 2 if index % 47 > 40 else 0)
    crab.to(386, 326, 1, 0, (-2, 0)).rest(20, (-2, 0), stalk=2)
    her.rest(max(1, crab.now - arrives - 14 - her.now), (2, 0)).to(324, 326, 2, 0, (2, 0)).rest(22, (2, 0))
    for _ in range(12):
        her.pose(lids=2)
    her.rest(6, (-2, 0)).wade(286, 340, False).swim(130, 354, 2.4, (-1, 0)).goes_under(event, arrives)
    leaves = arrives + her.now
    crab.rest(40, (-2, 0), stalk=5).wave(30, (-2, 0), 5, (2, 0))
    crab.watch(max(1, leaves - crab.now - 30), lambda frame: (200, 330), 4)
    for index in range(30):
        crab.pose(lids=1, look=(0, 1), low=5 + index // 9 % 2)
    crab.rest(12, (-2, 1), stalk=2)  # At least there's a fish.
    taken = crab.now
    crab.rest(4, (-2, 1), stalk=4).rest(9, (0, 0), stalk=6).rages(54, (-2, -2))
    for index in range(64):
        crab.pose(lids=1, look=(-2, -1), low=5 + index // 9 % 2)
    crab.rest(8).to(*D)
    event.lay(gives, Actor(364, 327).wait(taken - gives, [dinner]))
    for index in range(3):
        event.lay(loved + index * 30, Actor(400 + index % 3 * 6, 288).go(408 + index % 3 * 9, 226, 1.4, [love], 1, 2, turn=False))
    event.hear(loved + 50, TUNE)
    event.lay(arrives, her)
    event.lay(0, crab)
    raid(event, taken, 364, 322, dinner)
    event.star = crab

    # Somebody to talk to. It never says a word, and that is why they get on.
    event = found["friend"] = Event()
    crab = Crab(*D).rest(10).fetches(friends[0])
    crab.to(450, 326, 4.5, 3).rest(8, (2, 0), claws=3)
    crab.sets_down((488, 327))
    sits = crab.now
    pal = Actor(488, 327)
    talks = []

    def talk(what, count, look=(2, 0), lids=0):
        talks.append((crab.now, count + 8, what, crab.x))
        for index in range(count):
            crab.pose(0, (1, 0, 2, 0)[index // 5 % 4], look, 1, lids)
        return crab.rest(8, look)

    crab.rest(12, (2, 0), stalk=3).rest(10, (0, -1))
    stages = []
    for index in range(14):
        crab.pose(0, 1, (2, 0), rise=index * 0.6)
    crab.pose(0, 0, (2, 1), sound=THUD)
    stages.append(crab.now)
    crab.rest(18, (2, 0), stalk=5)
    for dabs in (24,):
        for index in range(dabs):
            crab.pose(0, (1, 0)[index // 3 % 2], (2, 1), sound=SCRATCH if index % 11 == 0 else None)
        stages.append(crab.now)
        crab.rest(14, (2, 0), stalk=4)
    crab.to(468, 326, 4, 1, (2, -1)).rest(5, (2, 0), claws=1)
    stages.append(crab.now)
    crab.to(446, 326, 4).rest(14, (2, 0), stalk=5).hop(2, 10, (2, 0)).wave(20, (2, 0), 5, (1, 0))
    talk("fish", 34)
    crab.rest(22, (2, 0), stalk=5)
    crab.hop(2, 7, (2, 0))
    talk("gull", 40, lids=3)
    crab.rest(18, (2, 0), stalk=5)
    for index in range(10):
        crab.pose(lids=2, low=index // 3 % 2 * 2)  # Quite right.
    talk("her", 40)
    crab.rest(26, (2, 0), stalk=6)
    talk("...", 20)
    crab.rest(30, (2, 0), stalk=7)
    turns_ = crab.now  # Then don't.
    crab.rest(8, (0, 0), lids=1).to(404, 326, 4, 0, (-2, 0)).rest(40, (-2, 0), lids=3)
    crab.rest(10, (2, 0), stalk=4).rest(14, (-2, 0), lids=1).rest(16, (2, 0), stalk=5)
    crab.to(462, 326, 4).rest(6, (2, 0))
    sorry = crab.now
    for index in range(34):
        crab.pose(0, 1, (2, 0), lids=2, low=2 + index // 8 % 2)
    crab.rest(8, (2, 0))
    ends = crab.now
    crab.picks_up(friends[3], (488, 327))
    crab.to(372, 326, 3.6, 3).rest(6, (0, 0), claws=3)
    crab.sets_down((366, 327))
    looks = crab.now
    crab.to(398, 326, 3, 0, (-2, 0))
    for index in range(86):  # What a view.
        crab.pose(0, 0, (-2, -1) if index % 60 < 46 else (-2, 0), 0, 2 if index % 41 == 40 else 0, 4)
    crab.rest(6, (-2, 0)).to(380, 326, 3)
    puts = crab.now
    crab.picks_up(friends[3], (366, 327))
    crab.to(468, 289, 5, 3).rest(4, claws=3).buries().rest(8, (0, 1)).wave(16, (0, 1), 4, (1, 0)).to(*D)
    for until, stage in zip(stages + [ends], range(4)):
        pal.wait(until - sits - len(pal.frames), [friends[stage]])
    event.lay(sits, pal)
    event.lay(looks, Actor(366, 327).wait(puts - looks, [friends[3]]))
    event.lay(0, crab)
    for start, count, what, x in talks:
        event.lay(start, Actor(x - 4, 284).wait(count, [bubble_of[what]]))
    for index in range(2):
        event.lay(sorry + index * 12, Actor(480 + index * 8, 286).go(488 + index * 9, 246, 1.6, [love], 1, 2, turn=False))
    event.star = crab

    # Music. The fish come to hear it.
    event = found["music"] = Event()
    crab = Crab(*D).rest(10).fetches(halves[0], halves[0]).to(420, 325, 4, 3).rest(6, (0, 2), claws=3)
    crab.sets_down((396, 330), (446, 330))
    brings = crab.now
    crab.rest(8, (0, 2))
    begins = crab.now
    beat = 0
    bars = ["x.o.x.o.", "x.oox.o.", "xoo.xoo.", "xoxoxoxo"]
    for bar in range(10):
        for hit in bars[(0, 0, 1, 1, 2, 2, 1, 3, 3, 3)[bar]]:
            for part in range(2):
                strike = part == 0 and hit != "."
                claws = (8, 8) if part or hit == "." else (-1, 10) if hit == "x" else (10, -1)
                look = ((-2, 0), (0, -2), (2, 0), (0, 0))[bar % 4]
                crab.pose(beat % 2, claws, look, 1, 1 if bar % 6 == 5 else 0, 2 + (beat % 4 < 2), DRUM if strike and hit == "x" else TOM if strike else None, sharp=True)
            if hit != "." and beat % 4 == 0:
                event.lay(crab.now, Actor(410 + beat % 5 * 7, 282).go(396 + beat * 13 % 60, 210, 2.6, [notes[beat // 4 % 2]], bob=2, turn=False))
            beat += 1
    ends = crab.now
    crab.wave(8, (0, -2), 8, (3,)).rest(10, (0, 0)).rest(10, (-2, 0))
    for low in (8, 12, 8, 0):  # A bow.
        for _ in range(5):
            crab.pose(lids=2, low=low)
    crab.wave(20, (-2, 0), 5, (2, 0)).rest(8)
    takes = crab.now
    crab.picks_up((halves[0], halves[0]), (396, 330), (446, 330))
    crab.rest(4, claws=3).stows().to(*D)
    for number, start in enumerate(range(begins + 90, ends - 20, 23)):
        hop(event, start, (232, 160, 268, 196)[number % 4], (346, 356, 350, 362)[number % 4], number % 2 == 1)
    for number, x in enumerate((236, 190, 262)):
        hop(event, ends + 24 + number * 5, x, 350 + number * 5)
    event.lay(brings, Actor(396, 330).wait(takes - brings, [halves[0]]))
    event.lay(brings, Actor(446, 330).wait(takes - brings, [halves[0]]))
    event.lay(0, crab)
    for index, (sprites, sound) in enumerate(event.frames):  # The drums stand in front.
        drums = [sprite for sprite in sprites if sprite[0] == halves[0] and brings <= index < takes]
        event.frames[index] = ([sprite for sprite in sprites if sprite not in drums] + drums, sound)
    event.star = crab

    # Round the fire, when nobody's looking.
    event = found["dance"] = Event()
    crab = Crab(*D).rest(10).fetches(wood).to(500, 326, 4, 3).rest(6, (-2, 1), claws=3)
    crab.sets_down((448, 327))
    laid = crab.now
    crab.rest(12, (-2, 1))
    for index in range(26):
        crab.pose(index % 2, (3, 0)[index // 2 % 2], (-2, 2), low=2, sound=CLICK if index % 6 == 0 else None)
    lit = crab.now
    crab.rest(12, (-2, 1), stalk=5).hop(1, 9, (-2, 0)).rest(12, (0, -1))
    dances = crab.now
    for turn in range(3):
        for goal, claws in ((520, 1), (484, 2), (520, 1), (484, 2)):
            crab.to(goal, 327, 3.6, claws, (0, 0))
        crab.hop(2, 14, (0, -1))
        crab.to(520, 332, 5, 3).to(396, 334, 5, 3, (0, 0)).hop(1, 14, (1, -1))
        for goal, claws in ((372, 2), (404, 1), (372, 2), (404, 1)):
            crab.to(goal, 327, 3.6, claws, (0, 0))
        crab.hop(1, 14, (0, -1)).to(396, 334, 5, 3).to(500, 334, 5, 3, (0, 0))
    danced = crab.now
    crab.to(504, 326).rest(10, (-2, 0))
    for index in range(70):
        crab.pose(look=(-2, 0), lids=1 if index < 40 else 2 if index % 30 < 20 else 0, low=5 + index // 9 % 2)
    out = crab.now
    crab.to(490, 326)
    out = crab.now
    crab.douses(event, 448, 327).rest(8)
    for index in range(0, danced - dances, 8):
        event.hear(dances + index, TOM if index // 8 % 4 == 2 else DRUM)
    event.lay(laid, Actor(448, 327).wait(lit - laid, [flames[0]]))
    blaze = Actor(448, 327).wait(10, [flames[1]], sound=CRACKLE)
    while len(blaze.frames) < out - lit - 40:
        blaze.wait(20, [flames[2], flames[3]], 3, sound=CRACKLE if len(blaze.frames) % 100 == 10 else None)
    blaze.wait(max(1, out - lit - len(blaze.frames)), [flames[1]])
    crab.to(*D)
    event.lay(lit, blaze)
    event.lay(0, crab)  # In front of the fire.
    for index in range(lit, out, 9):
        event.lay(index, Actor(448 + index % 5, 296).go(460 + index % 7, 236, 2.6, puff_, 8).wait(3, [puff_[1]]).wait(3, [puff_[0]]))
    event.star = crab

    # And so to bed.
    event = found["bed"] = Event()
    crab = Crab(*D).rest(14).to(424, 325, 3).rest(10, (-2, -2))
    yawns(crab)
    crab.rest(16, (-2, -2)).wave(20, (-2, -2), 5, (2, 0)).rest(8)  # Good night, stars.
    yawns(crab).dig(30)
    for low in range(4, 18, 4):
        for _ in range(4):
            crab.pose(low=low, lids=1)
    for index in range(50):
        crab.pose(low=17, stalk=2, lids=1 if index % 30 < 22 else 2, look=(0, 0) if index < 25 else (-1, -1))
    for _ in range(5):
        crab.pose(low=18, lids=2)
    sleeps = crab.now
    heaves(crab, 190)
    snoring(event, sleeps + 10, 170, 430, 300)
    streak = Actor(180, 70)
    for index in range(16):
        streak.x, streak.y = 180 + index * 16, 70 + index * 4
        streak.show(trails[min(3, index // 2, max(0, (15 - index) // 2))])
    event.lay(sleeps + 90, streak, far=True)
    event.lay(0, crab)
    event.sleeper = crab

    # Most of the night it sleeps. It dreams of this and that.
    event = found["dreams"] = Event()
    crab = Crab(424, 325)
    heaves(crab, 72, pace=5)
    dreams = []
    for what, count in (("fish", 60), ("her", 66), ("gull", 44)):
        dreams.append((crab.now, count, what))
        heaves(crab, count + (48 if what != "gull" else 0), pace=5)
    crab.pose(low=12, lids=0, stalk=8, sound=SCRATCH)
    for look in ((-2, 0), (2, 0), (-2, -1), (2, -2)):  # Where is it?
        for _ in range(11):
            crab.pose(low=8, look=look, stalk=7)
    for index in range(26):
        crab.pose(low=12, lids=1 if index < 14 else 2, look=(0, 0), stalk=2)
    for low in (14, 16, 18):
        crab.pose(low=low, lids=2).pose(low=low, lids=2)
    again = crab.now
    heaves(crab, 72, pace=5)
    dreams.append((crab.now, 70, "fish"))
    heaves(crab, 120, pace=5)
    snoring(event, 4, 60, 430, 300)
    snoring(event, again + 6, 60, 430, 300)
    snoring(event, crab.now - 40, 30, 430, 300)
    event.lay(0, crab)
    for start, count, what in dreams:
        for index in range(3):  # Small bubbles lead up to it.
            event.lay(start + index * 3, Actor(428 + index * 3, 302 - index * 5).wait(count - index * 3, [bubbles[min(index, 1)]]))
        event.lay(start + 9, Actor(444, 286).wait(count - 9, [bubble_of[what]]))
    event.sleeper = crab

    # Even the gull has to sleep. Neither would want this known.
    event = found["sleeps"] = Event()
    crab = Crab(424, 325)
    heaves(crab, 590, pace=5)
    gull = Actor(-110, 70).go(260, 150, 5, soar, 2, 3).go(376, 326, 5, flap, 1)
    look_around(gull, "ahead", "back", "ahead", "down", "ahead")
    dozes = len(gull.frames)
    gull.wait(290, [stand["preen"]])
    look_around(gull, "ahead", "back", "ahead")
    gull.go(180, 190, 5, flap, 1).go(-110, 80, 5.5, soar, 2, 2)
    settles(gull)
    for start, count, x, y in ((4, 90, 430, 300), (120, 420, 430, 300), (62 + dozes, 260, 374, 298)):
        snoring(event, start, count, x, y)
    streak = Actor(330, 60)
    for index in range(16):
        streak.x, streak.y = 330 + index * 16, 60 + index * 4
        streak.show(trails[min(3, index // 2, max(0, (15 - index) // 2))])
    event.lay(330, streak, far=True)
    event.lay(0, crab)
    event.lay(50, gull)
    event.sleeper = crab

    # Somebody else is still about. It doesn't have to know.
    event = found["she looks in"] = Event()
    crab = Crab(424, 325)
    her = Crab(150, 352, True)
    her.swim(286, 340, 2.2).wade(306, 326).rest(24, (2, 0)).to(352, 326, 1.8, 0, (2, 0)).rest(20, (2, 0), stalk=4)
    looks = her.now
    for _ in range(10):
        her.pose(lids=2)
    her.rest(26, (2, 0)).to(368, 326, 1.4, 0, (2, 0)).rest(20, (2, 1), stalk=5)
    dreams = her.now
    her.rest(40, (2, -1), stalk=5).rest(14, (0, 0)).rest(16, (2, -2), stalk=3)
    for _ in range(14):  # Oh, please.
        her.pose(lids=2, look=(0, 0))
    her.to(312, 326, 4.5).wade(286, 340, False).swim(110, 354, 2.8).goes_under(event, 20)
    heaves(crab, max(500, her.now + 60), pace=5)
    for start in range(4, crab.now - 60, 150):
        if not dreams - 80 < start < dreams + 60:
            snoring(event, start, 72, 430, 300)
    for index in range(3):
        event.lay(dreams + index * 3, Actor(428 + index * 3, 302 - index * 5).wait(76 - index * 3, [bubbles[min(index, 1)]]))
    event.lay(dreams + 9, Actor(444, 286).wait(67, [bubble_of["her"]]))
    event.lay(20, her)
    event.lay(0, crab)
    event.sleeper = crab

    # A ship goes by with its lamp lit, and a turtle. It could have waved to both.
    event = found["sleeps on"] = Event()
    crab = Crab(424, 325)
    heaves(crab, 640, pace=5)
    ship = Actor(-80, HORIZON + 26).go(960, HORIZON + 26, 1.7, boats, 8)
    lamps = [sprites[0] for sprites, _ in ship.frames]
    event.lay(0, ship, far=True)
    for index, sprite in enumerate(lamps):
        x, y = place_of(sprite)
        event.lay(index, Actor(x + 24, y - 20).wait(1, [lamp_]), far=True)
    event.lay(90, swimming(swimming(Actor(-90, 372), 190, 362, 1.9), 960, 372, 1.9))
    streak = Actor(420, 50)
    for index in range(16):
        streak.x, streak.y = 420 + index * 12, 50 + index * 5
        streak.show(trails[min(3, index // 2, max(0, (15 - index) // 2))])
    event.lay(400, streak, far=True)
    for start in range(4, crab.now - 80, 130):
        snoring(event, start, 84, 430, 300)
    event.lay(0, crab)
    event.sleeper = crab

    def stirs(crab, *parts):
        """Half awake: parts of how deep it is, its lids, for how long, and where it looks."""
        for low, lids, count, look in parts:
            for _ in range(count):
                crab.pose(low=low, lids=lids, look=look, stalk=2)
        return crab

    def sleeper(name):
        event = found[name] = Event()
        crab = event.sleeper = Crab(424, 325)
        return event, crab

    def tucks_in(crab):
        """Back into the sand."""
        crab.dig(16)
        return stirs(crab, (4, 1, 4, (0, 0)), (8, 1, 4, (0, 0)), (12, 1, 4, (0, 0)), (16, 1, 12, (0, 0)), (17, 2, 6, (0, 0)))

    # The palm lends it a blanket. The wind wants it back.
    event, crab = sleeper("blanket")
    tilts = [fallen_leaf(tilt) for tilt in (-24, -12, 0, 12, 24)]
    cover = tilts[2]
    heaves(crab, 84, 5)
    snoring(event, 6, 60, 430, 300)
    leaf_ = Actor(452, 190)
    for index in range(1, 61):
        share = index / 60
        leaf_.x, leaf_.y = 452 - 28 * share + 26 * math.sin(share * 9) * (1 - share), 186 + 141 * share
        leaf_.show(tilts[2 + round(2 * math.cos(share * 9) * (1 - share))])
    event.lay(24, leaf_)
    under = crab.now
    stirs(crab, (16, 1, 16, (0, -2)), (17, 2, 8, (0, 0)))
    heaves(crab, 190, 5)
    blows = crab.now
    event.lay(under, Actor(424, 327).wait(blows - under, [cover]))
    gone = Actor(424, 327)
    for index in range(1, 61):
        share = index / 60
        gone.x, gone.y = 424 + 440 * share ** 1.6, 327 - 120 * share - 14 * math.sin(share * 12)
        gone.show(tilts[2 + round(2 * math.sin(share * 12))])
    event.lay(blows, gone)
    heaves(crab, 14, 5)
    for index in range(20):  # Brr.
        crab.pose(index % 2, low=14, lids=1 if index < 12 else 2, look=(2, -1))
    stirs(crab, (16, 1, 8, (2, -1)), (18, 2, 10, (0, 0)))
    heaves(crab, 130, 5)
    for start, count in ((under + 40, 130), (crab.now - 110, 90)):
        snoring(event, start, count, 430, 300)
    event.behind(*palm)
    event.lay(0, crab)
    for sprites, _ in event.frames:  # On top of it.
        sprites.sort(key=lambda sprite: sprite[0] in tilts)

    # Two fireflies think that a claw is as good as a flower.
    event, crab = sleeper("night light")
    heaves(crab, 130, 5)
    stirs(crab, (16, 1, 30, (-2, -1)), (15, 0, 24, (-2, -1)), (15, 1, 16, (-2, -1)), (17, 2, 10, (0, 0)))
    heaves(crab, 210, 5)
    stirs(crab, (16, 1, 14, (-2, -2)), (17, 2, 6, (0, 0)))
    heaves(crab, 110, 5)
    for begin, side, seat in ((20, -1, (400, 302)), (96, 1, (448, 302))):
        light = Actor(424 + side * 190, 214)
        light.go(424 + side * 120, 262, 2.2, [glows[1], glows[1], glows[0]], 7, 6, turn=False)
        light.go(424 + side * 20, 250, 2.2, [glows[1], glows[0]], 9, 8, turn=False)
        light.go(*seat, 1.6, [glows[1]], 7, turn=False)
        light.wait(330 - begin - len(light.frames), [glows[1], glows[1], glows[1], glows[0]], 9)
        light.go(seat[0] + side * 30, 262, 1.6, [glows[1]], 7, 3, turn=False)
        light.go(424 + side * 250, 196, 2.6, [glows[1], glows[0]], 9, 8, turn=False)
        for index in range(len(light.frames) - 12, len(light.frames)):
            if index % 3:
                light.frames[index] = ([], None)
        event.lay(begin, light)
    snoring(event, 4, 120, 430, 296)
    snoring(event, crab.now - 90, 80, 430, 300)
    event.behind(*palm)
    event.lay(0, crab)
    for sprites, _ in event.frames:
        sprites.sort(key=lambda sprite: sprite[0] in glows)

    # It walks in its sleep, and the sea wakes it.
    event, crab = sleeper("sleepwalks")
    heaves(crab, 90, 5)
    snoring(event, 4, 60, 430, 300)

    def strolls(x, y, speed=1.9):
        x0, y0, count = crab.x, crab.y, max(1, round(math.hypot(x - crab.x, y - crab.y) / speed))
        for index in range(1, count + 1):
            crab.x, crab.y = x0 + (x - x0) * index / count, y0 + (y - y0) * index / count
            crab.pose(index // 4 % 2, 3, lids=2, low=index // 8 % 2, sound=SNORE if index % 40 == 1 else None)

    for low in (14, 10, 6, 2):
        for _ in range(4):
            crab.pose(low=low, lids=2, claws=3 if low < 8 else 0)
    strolls(530, 325)
    for _ in range(16):
        crab.pose(0, 3, lids=2)
    strolls(300, 325, 2.2)
    wet = crab.now
    event.lay(wet, drop(292, 336, middle, PLUNK))
    crab.pose(0, 3, (0, 0), 8, rise=6).hop(2, 16, (0, 0)).rest(16, (-2, 1), stalk=8).rest(12, (2, 0), stalk=6).rest(14, (0, 0), stalk=5)
    crab.wave(14, (0, 0), 3, (3, 0)).rest(8, (2, -1), lids=1).to(424, 325, 3.4)  # Nobody saw that.
    crab.rest(8, (-2, 0), stalk=4).rest(8, (2, 0), stalk=4)
    tucks_in(crab)
    heaves(crab, 130, 5)
    snoring(event, crab.now - 110, 90, 430, 300)
    event.behind(*palm)
    event.lay(0, crab)

    # The dolphins are up late, and not very quiet.
    event, crab = sleeper("dolphins at night")
    heaves(crab, 150, 5)
    for delay, y in ((0, 366), (20, 374)):
        event.lay(20 + delay, Actor(-40, y).go(150, y, 2.8, fins, 3).gone(1))
    start = 110
    for x in (170, 330, 480, 640):
        leap(event, start + 7, x - 56, y=374)
        start = leap(event, start, x, y=374) + 14
    stirs(crab, (16, 1, 14, (-1, 1)), (14, 0, 30, (1, 1)))
    for index in range(16):  # That one was wet.
        crab.pose(index % 2, low=12, lids=2)
        crab.adds(at(drips[index % 3], crab.x, crab.y - 14))
    stirs(crab, (13, 3, 26, (2, 1)), (16, 1, 14, (0, 0)), (19, 2, 10, (0, 0)))
    heaves(crab, 190, 5)
    snoring(event, 4, 110, 430, 300)
    snoring(event, crab.now - 170, 150, 430, 300)
    for delay, y in ((0, 372), (26, 364)):
        event.lay(crab.now - 190 + delay, Actor(940, y).go(520, y, 3.4, fins, 3).gone(1))
    hop(event, crab.now - 60, 300, 372, True)
    event.behind(*palm)
    event.lay(0, crab)

    # The snail has somewhere to be, and it isn't going round.
    event, crab = sleeper("snail at night")
    slow = Actor(462, 289)
    for x, y in ((402, 292), (376, 304), (384, 320), (400, 312), (412, 304), (436, 304), (450, 312), (462, 326), (532, 326), (550, 306), (532, 294), (464, 288)):
        if y == 304 and x > 430:
            top = len(slow.frames)
        slow.go(x, y, 1.0, crawling, 10)
    digs_in(slow)
    heaves(crab, top - 6, 5)
    stirs(crab, (17, 1, 12, (-1, -2)), (17, 1, 16, (0, -2)), (17, 1, 16, (2, -2)), (17, 2, 8, (0, 0)))
    heaves(crab, len(slow.frames) + 40 - crab.now, 5)
    snoring(event, 4, 110, 430, 300)
    snoring(event, top + 90, 150, 430, 300)
    begins = [bool(sprites) and place_of(sprites[0])[1] > 300 for sprites, _ in slow.frames]
    far, near = Actor(0, 0), Actor(0, 0)
    far.frames = [([], None) if front else frame for front, frame in zip(begins, slow.frames)]
    near.frames = [frame if front else ([], None) for front, frame in zip(begins, slow.frames)]
    event.lay(0, far)
    event.behind(*palm)
    event.lay(0, crab)
    event.lay(0, near)

    # The palm has a heavy sleep too, and drops something.
    event, crab = sleeper("nut at night")
    heaves(crab, 110, 5)
    hit = crab.now
    fall = Actor(446, 196)
    for index in range(1, 13):
        fall.x, fall.y = 446 - 20 * index / 12, 196 + 108 * (index / 12) ** 2
        fall.show(nuts[index // 2 % 8])
    event.lay(hit - 12, fall)
    roll = Actor(426, 304)
    for index in range(1, 15):
        share = index / 14
        roll.x, roll.y = 426 - 50 * share, 304 + 24 * share - 92 * share * (1 - share)
        roll.show(nuts[index // 2 % 8])
    roll.go(346, 336, 3, nuts[::-1], 2, turn=False)
    lands = len(roll.frames)
    for index in range(1, 260):
        roll.x, roll.y = 346 - 1.9 * index, 346 + min(18, index * 0.3) + 1.5 * math.sin(index / 6)
        roll.show(afloat[index // 12 % 8])
    event.lay(hit, roll)
    event.lay(hit + lands, drop(344, 344, tiny, PLUNK))
    crab.pose(low=20, lids=2, sound=THUD)
    stirs(crab, (21, 2, 6, (0, 0)), (12, 0, 10, (0, 0)))
    crab.rest(10, (-2, 1), stalk=7, low=10).rest(10, (0, -2), stalk=6, low=10)
    for index in range(30):  # It knows who that was.
        crab.pose(0, (1, 2)[index // 4 % 2], (1, -2), 2, 3, 8)
    stirs(crab, (10, 3, 16, (1, -2)), (13, 1, 12, (0, 0)), (17, 2, 8, (0, 0)))
    heaves(crab, 210, 5)
    snoring(event, 4, 80, 430, 300)
    snoring(event, crab.now - 190, 170, 430, 300)
    event.behind(*palm)
    event.lay(0, crab)

    # Somebody far out snores louder.
    event, crab = sleeper("whale at night")
    event.ticks = 8
    heaves(crab, 120, 5)
    animal = surface(Actor(170, 270), 2, 0.8)
    event.lay(40, animal, far=True)
    stirs(crab, (16, 1, 20, (-2, -1)), (14, 0, 50, (-2, -1)), (16, 1, 20, (-2, -1)), (18, 2, 8, (0, 0)))
    heaves(crab, max(170, len(animal.frames) + 90 - crab.now), 5)
    snoring(event, 4, 100, 430, 300)
    snoring(event, crab.now - 150, 130, 430, 300)
    event.lay(0, crab)

    # One can also snore in bubbles.
    event, crab = sleeper("bubble at night")
    sizes = [bubble(size) for size in (2, 3, 4, 5, 7, 9, 11)]
    heaves(crab, 60, 5)
    for breath in range(5):
        event.lay(crab.now, Actor(432, 306).wait(30, [sizes[min(index, 9 - index) if breath < 4 else min(6, index)] for index in range(10)][:10], 3))
        heaves(crab, 30, 5)
    event.hear(crab.now, CLICK)
    for side in (-1, 1):
        event.lay(crab.now, Actor(432, 302).go(432 + side * 14, 292, 3, [bubbles[0]], turn=False))
    stirs(crab, (12, 0, 16, (0, 0)), (12, 0, 10, (-2, 0)), (12, 0, 10, (2, 0)), (15, 1, 16, (0, 0)), (18, 2, 8, (0, 0)))
    again = crab.now
    heaves(crab, 230, 5)
    for index in range(8):
        if index != 3:
            event.lay(again + 10 + index * 26, Actor(432, 306).go(446 + index % 3 * 8, 226, 1.4, [sizes[1 + index % 3]], bob=2, turn=False).go(450 + index % 3 * 8, 214, 1.4, [sizes[0]], turn=False))
    streak = Actor(230, 44)
    for index in range(16):
        streak.x, streak.y = 230 + index * 15, 44 + index * 5
        streak.show(trails[min(3, index // 2, max(0, (15 - index) // 2))])
    event.lay(again + 90, streak, far=True)
    event.lay(0, crab)
    for sprites, _ in event.frames:
        sprites.sort(key=lambda sprite: sprite[0] in sizes)

    # Not everything that lies on the beach is a thing.
    event = found["starfish"] = Event()
    rests, rolls = starfish(8, flat=0.85), [starfish(angle, True) for angle in range(0, 72, 9)]
    waves_ = [starfish(angle, True) for angle in (-9, 9)]
    washed = ashore(rests, rests, (-90, 358), (312, 327))
    crab = Crab(*D).rest(16).to(470, 326, 3).rest(8, (-2, 0))
    crab.rest(30, (0, 0)).watch(max(1, 116 - crab.now), lambda frame: (min(312, frame * 4 - 90), 312), 6).hop(1, 9, (-2, 0)).to(352, 325, 4).rest(14, (-2, 2), stalk=3)
    for _ in range(2):
        crab.pose(0, 2, (-2, 2), sound=CLICK).wave(4, (-2, 2), 4, (2,)).rest(9, (-2, 2))
    wakes = crab.now + 6
    washed.wait(wakes - len(washed.frames), [rests])
    crab.rest(8, (-2, 2)).hop(1, 18, (-2, 1)).to(384, 325, 7, 3, (-2, 1)).rest(14, (-2, 1), stalk=8)
    washed.wait(crab.now - len(washed.frames), [waves_[0]])
    washed.wait(40, waves_, 5)  # Hello.
    crab.rest(24, (-2, 1), stalk=6).wave(28, (-2, 1), 5, (2, 0)).to(352, 325, 3, 0, (-2, 1)).rest(6, (-2, 1))
    dances = crab.now
    washed.wait(dances - len(washed.frames), [waves_[0], waves_[1]], 12)
    for turn in range(2):  # It knows one trick.
        washed.go(330 if turn == 0 else 312, 327, 1.5, rolls if turn == 0 else rolls[::-1], 1, turn=False)
        washed.wait(8, [waves_[0]])
    crab.rest(18, (-2, 1), stalk=4).hop(3, 12, (-2, 0)).wave(14, (-2, 1), 3, (3, 0))
    washed.wait(max(1, crab.now - len(washed.frames)), waves_, 6)
    leaves = crab.now
    washed.go(288, 332, 1.5, rolls[::-1], 1, turn=False)
    for index in range(1, 41):
        washed.x, washed.y = 288 - 1.6 * index, 332 + 0.4 * index
        part = dipped(waves_[index // 5 % 2], washed.y + index * 0.55, washed.y)
        washed.frames.append(([at(part, washed.x, washed.y + index * 0.55)] if part else [], None))
    event.lay(leaves + 20, drop(286, 338, tiny, PLIP))
    crab.to(330, 325, 2.4, 0, (-2, 1)).wave(40, (-2, 1), 6, (2, 0)).rest(20, (-2, 0), stalk=5).rest(12, (0, 0), lids=1).to(*D)
    event.lay(0, washed)
    event.lay(0, crab)
    event.star = crab

    # It can't sleep.
    event = found["up at night"] = Event()
    crab = Crab(424, 325)
    heaves(crab, 40)
    for low, lids, count, look in ((16, 1, 12, (0, 0)), (14, 0, 14, (-2, 0)), (14, 0, 14, (2, 0)), (15, 1, 16, (0, 0)), (18, 2, 34, (0, 0)), (14, 0, 22, (0, -2))):
        for _ in range(count):
            crab.pose(low=low, lids=lids, look=look, stalk=2)
    for low in (12, 9, 6, 3):
        crab.pose(low=low, sound=SCRATCH if low == 12 else None).pose(low=low)
    crab.shake().rest(12)
    yawns(crab).rest(14, (-1, -2)).to(*D, 2.8)
    event.lay(0, crab)
    event.star = crab

    # Not every minute can be exciting. These are for in between.
    event = found["loafs"] = Event()
    crab = Crab(*D).rest(8).to(520, 325, 2.6).rest(14, (2, 0))
    for low in (2, 4, 6):
        crab.pose(low=low, look=(1, 0)).pose(low=low, look=(1, 0))
    for count, look, lids in ((44, (2, -1), 0), (18, (0, 0), 1), (36, (-2, -1), 0), (10, (0, 0), 2), (30, (0, -2), 0), (24, (1, 0), 1)):
        for index in range(count):
            crab.pose(low=6 + crab.now // 12 % 2, look=look, lids=2 if crab.now % 53 > 50 else lids)
    crab.wave(16, (1, 1), 2, (1, 0))  # Something itches.
    for index in range(50):
        crab.pose(low=6 + crab.now // 12 % 2, look=(2, 0), lids=2 if crab.now % 47 > 44 else 0)
    crab.rest(8).to(*F, 2.8)
    event.lay(0, crab)
    event.star = crab

    # An artist needs no paper.
    event = found["draws"] = Event()
    crab = Crab(*D).rest(8).to(452, 326, 3).rest(12, (-2, 1))
    begins, marks = crab.now, []
    for stage, x in enumerate((430, 430, 434, 462)):
        crab.to(x, 326, 2, 0, (-2, 2))
        for index in range(26):
            crab.pose(0, (round(-3 + 2 * math.sin(index * 0.8)), 0), (-2, 2), low=2, sound=SCRATCH if index % 13 == 0 else None)
            if index == 3:
                marks.append(crab.now)
        crab.rest(8, (-2, 1), stalk=stage)
    crab.to(462, 326, 2.4, 0, (-2, 1)).rest(30, (-2, 1), stalk=5)
    for index in range(24):
        crab.pose(lids=1, look=(-2, 1), low=3)
    crab.rest(12, (-2, 1)).rest(10, (0, 0))  # Better if nobody sees it.
    crab.to(392, 326, 3)
    wipes = crab.now
    crab.dig(12).to(376, 326, 2)
    for index in range(20):
        crab.pose(index // 2 % 2, 0, (0, 2), low=2)
        crab.adds(at(puffs[index // 2 % 4], crab.x + (-20, 20)[index // 5 % 2], crab.y))
    crab.to(402, 326, 2).dig(8).rest(10, (0, -1)).to(*D)
    for stage, (start, until) in enumerate(zip(marks, marks[1:] + [wipes])):
        sketch = Actor(384, 330)
        for part in range(1, 8):
            sketch.wait(3, [once(doodle, stage, part / 8)])
        event.lay(start, sketch.wait(until - start - 21, [doodles[stage]]))
    event.lay(wipes, Actor(384, 330).wait(18, [doodles[1]]).wait(14, [doodles[0]]))
    event.lay(wipes, Actor(384, 330).wait(34, puffs, 2))
    event.lay(0, crab)
    event.star = crab

    # It blows bubbles.
    event = found["bubbles"] = Event()
    crab = Crab(*D).rest(8).to(500, 326, 3).rest(12, (0, 1))
    blown = []
    for size in (0, 1, 0, 2, 1, 2):
        for index in range(12):
            crab.pose(0, 0, (0, 0), lids=1, low=1 + index // 4)
        blown.append((crab.now, size))
        crab.pose(sound=PLIP).watch(20, lambda frame: (500, 300 - (frame - blown[-1][0]) * 1.6), 2)
    for index in range(20):
        crab.pose(0, 0, (0, 0), lids=2, low=1 + index // 5)
    blown.append((crab.now, 2))
    last = crab.now
    crab.pose(sound=PLIP).watch(36, lambda frame: (500 + (frame - last) * 0.9, 290 - (frame - last) * 0.5), 4)
    crab.to(538, 325, 1.6, 0, (1, -2)).watch(12, lambda frame: (552, 258), 6)
    crab.pose(0, 1, (1, -2), rise=8).pose(0, 1, (1, -2), rise=14)
    pops = crab.now
    crab.pose(0, 1, (1, -2), rise=10, sound=CLICK).pose(0, 0, (1, -2), rise=4)
    for _ in range(6):
        crab.pose(lids=2)
    crab.rest(20, (1, -2), stalk=5).wave(12, (0, 0), 3, (3, 0)).to(*D)
    for start, size in blown[:-1]:
        event.lay(start, Actor(500, 292).go(512 + size * 9, 196 + size * 14, 1.5, [bubbles[size]], bob=2, turn=False))
    big = Actor(500, 292)
    for index in range(1, pops - last + 1):
        share = index / (pops - last)
        big.x, big.y = 500 + 50 * share, 292 - 38 * share + 2 * math.sin(index / 4)
        big.show(bubbles[2])
    event.lay(last, big)
    event.lay(0, crab)
    event.star = crab

    # How hard can it be?
    event = found["juggles"] = Event()
    crab = Crab(*D).rest(8).fetches(nuts[0], nuts[0], nuts[0]).to(500, 326, 4, 3).rest(8, (0, -1), claws=3)
    starts = crab.now

    circle = lambda turn: (-24 + 48 * (turn if turn < 0.7 else (1 - turn) * 7 / 3) / 0.7, -36 - (4 * 66 * turn / 0.7 * (1 - turn / 0.7) if turn < 0.7 else 0))

    def gathers(places, high, up=True, count=12):
        """The nuts on their way to the pile in his claws, or from there. places: from his feet."""
        for index in range(1, count + 1):
            share = index / count if up else 1 - index / count
            crab.pose(0, 3, (0, -2))
            for number, (x, y) in enumerate(places):
                held_x, held_y, _ = crab.where_held(nuts[0], number, 3, True)
                crab.adds(at(nuts[index // 2 % 8 if share < 1 else 0], crab.x + x + (held_x - x) * share, crab.y + y + (held_y - y) * share - high * math.sin(math.pi * share)))
        crab.carries = (nuts[0],) * 3 if up else None

    def tossed(count, drops):
        """Three nuts in the air, half a turn apart. The last throw comes down on its head."""
        begin = crab.now
        for index in range(count):
            crab.pose(0, (1, 2)[index // 5 % 2], ((-1, -2), (1, -2))[index // 5 % 2], 1, sound=PLIP if index % 5 == 0 else None)
            for number in range(3):
                turn = (index / 15 + number / 3) % 1
                x, y = circle(turn)
                crab.adds(at(nuts[index // 2 % 8], crab.x + x, crab.y + y))
        return begin

    def falls_down():
        """All of them at once. One finds its head."""
        begin = crab.now
        for index in range(16):
            share = index / 15
            hit = index >= 7
            crab.pose(0, 0, (0, -2) if not hit else (0, 0), lids=2 if hit else 0, low=6 if hit else 0, sound=THUD if index in (7, 13) else None)
            for x0, x1, high in ((-20, -58, 36), (0, 34, 52), (22, 62, 30)):
                crab.adds(at(nuts[index // 2 % 8 if index < 15 else 0], crab.x + x0 + (x1 - x0) * share, crab.y - high * (1 - share * share) - (30 * (1 - share) if x0 == 0 else 0)))
        return crab.now

    gathers([circle(number / 3) for number in range(3)], 0, False)
    tossed(60, True)
    lies_ = [falls_down()]
    crab.rest(18, (0, 0), low=4).rest(14, (-2, 1)).rest(10, (2, 1))
    crab.hop(1, 16, (0, 2))
    event.hear(crab.now - 1, THUD)  # So hard that they all jump.
    again = crab.now
    gathers([(-58, 0), (62, 0), (34, 0)], 40, count=16)
    crab.rest(12, (0, -2), claws=3)
    gathers([circle(number / 3) for number in range(3)], 0, False)
    tossed(150, False)
    gathers([circle(number / 3) for number in range(3)], 0)
    crab.hop(2, 9, (0, -2)).rest(14, (0, 0), claws=3).stows().to(*D)
    event.lay(lies_[0], Actor(442, 326).wait(again - lies_[0], [nuts[0]]))
    event.lay(lies_[0], Actor(534, 326).wait(again - lies_[0], [nuts[0]]))
    event.lay(lies_[0], Actor(562, 326).wait(again - lies_[0], [nuts[0]]))
    event.lay(0, crab)
    event.star = crab

    # Somebody is even slower than the day. Once round the palm takes it a minute.
    event = found["snail"] = Event()
    crab = Crab(*D).rest(8).to(500, 325, 3).rest(24, (-2, 0)).rest(14, (-2, 1), stalk=5)
    slow = Actor(462, 288)
    for x, y in ((402, 292), (376, 304), (384, 322), (404, 330), (520, 331), (548, 322), (550, 306), (532, 294), (464, 288)):
        slow.go(x, y, 0.8, crawling, 10)
    digs_in(slow)
    slow_at = lambda frame: (place_of((slow.frames[min(frame, len(slow.frames) - 1)][0] or [at(crawling[0], 462, 288)])[0])[0], 300)
    crab.to(446, 325, 3).watch(60, slow_at, 5).wave(14, (-2, 1), 7, (2, 0)).watch(40, slow_at, 3)
    for index in range(50):
        crab.pose(look=(-2, 1), lids=1 if index % 40 > 12 else 0, low=5 + index // 12 % 2)
    crab.to(430, 315, 3).watch(24, slow_at, 5)
    for index in range(60):
        crab.pose(lids=2, low=6 + index // 18 % 2, sound=SNORE if index % 72 == 0 else None)
    crab.rest(8, (-2, 0)).rest(10, (0, 0), stalk=5).watch(max(1, len(slow.frames) - 70 - crab.now), slow_at, 4)
    crab.wave(18, (2, 0), 6, (2, 0)).watch(max(1, len(slow.frames) - crab.now), slow_at, 5).rest(10).to(*F)
    near = Actor(0, 0)
    near.frames = [frame if frame[0] and index < len(crab.frames) and place_of(frame[0][0])[1] > crab_y else ([], None)
                   for index, (frame, crab_y) in enumerate(zip(slow.frames, [place_of(sprites[0])[1] for sprites, _ in crab.frames]))]
    event.lay(0, slow)
    event.behind(*palm)
    event.lay(0, crab)
    event.lay(0, near)
    event.star = crab

    # It stays until the last of the others is gone.
    # He paints what he sees, and a little more. Nobody is safe from critics.
    event = found["paints"] = Event()
    boards, brushes = [easel(stage) for stage in range(8)], {color: brush(color) for color in (BLUE, YELLOW, GREEN, ROSE, WHITE)}
    crab = Crab(*D).rest(8).fetches(boards[0]).to(348, 326, 5, 3).rest(4, (0, 1), claws=3)
    crab.sets_down((348, 322))
    stands = [(crab.now, 0)]
    crab.to(402, 327, 5, 0, (-2, 0)).rest(8, (-2, 0))

    def holds_brush(count, color, look=(-2, -1), dabs=False, **more):
        for index in range(count):
            x, y = (6 * math.sin(index * 0.9), 3 * math.cos(index * 0.6)) if dabs else (0, 0)
            crab.pose(0, (round(6 + y), 0), look, sound=SCRATCH if dabs and index % 14 == 0 else None, **more)
            crab.adds(at(brushes[color], crab.x - 24 + x * 0.4, crab.y - 32 - y))
            crab.claws_at(-1, -23 + x * 0.4, -26 - y, -20)

    for index in range(8):  # He keeps it behind his back.
        crab.pose(0, (-3 + index, 0), (-1, 1))
        crab.frames[-1][0].insert(0, at(brushes[BLUE], crab.x - 24 * index / 8, crab.y - 8 - 24 * index / 8))
    holds_brush(14, BLUE, (-2, -2), stalk=5)  # What does one begin with?
    for stage, color in ((1, BLUE), (2, YELLOW), (3, GREEN), (4, ROSE)):
        holds_brush(16, color, dabs=True)
        stands.append((crab.now, stage))
        holds_brush(8, color, dabs=True)
        holds_brush(10, color, ((-2, -2), (2, -2), (1, -2), (0, 1))[stage - 1], stalk=5)
    holds_brush(14, ROSE, (0, 0), lids=1)  # Something is missing.
    holds_brush(18, ROSE, dabs=True)
    stands.append((crab.now, 5))
    holds_brush(20, ROSE, (-2, -1), stalk=5)
    event.lay(crab.now - 20, Actor(crab.x - 6, 288).go(crab.x + 4, 236, 1.4, [love], 1, 2, turn=False))
    admired = crab.now
    gull = Actor(-110, 60).go(250, 180, 9, soar, 1, 2).go(348, 268, 7, flap, 1)
    comes = admired - len(gull.frames) + 26
    lands = len(gull.frames)
    look_around(gull, "ahead", "down", "call", "back")
    marks = comes + len(gull.frames) - 8
    gull.go(250, 180, 7, flap, 1).go(-110, 60, 8, soar, 1)
    settles(gull)
    holds_brush(comes + lands - crab.now, ROSE, (-2, -2), stalk=3)
    holds_brush(marks - crab.now, ROSE, (-2, -2), lids=3)
    stands.append((marks, 6))
    event.hear(marks, PLUNK)
    holds_brush(14, ROSE, (-2, -1), stalk=8)
    for index in range(44):
        crab.pose(1 + index // 2 % 2, (3, 0)[index // 3 % 2], (-2, -2), 2, 3, sound=CLICK if index % 8 == 0 else None, rise=9 * abs(math.sin(math.pi * index / 11)))
        high = 11 if index // 3 % 2 == 0 else 0
        crab.adds(at(brushes[ROSE], crab.x - 24, crab.y - 32 - high - 9 * abs(math.sin(math.pi * index / 11))))
        crab.claws_at(-1, -23, -26 - high, -20)
    holds_brush(16, ROSE, (-2, -1), lids=1)
    holds_brush(10, ROSE, (0, -2), stalk=4)  # Wait.
    holds_brush(22, ROSE, dabs=True)
    stands.append((crab.now, 7))
    holds_brush(20, ROSE, (-2, -1), stalk=5)
    for index in range(8):
        crab.pose(0, (4 - index, 0), (-1, 1))
        crab.frames[-1][0].insert(0, at(brushes[ROSE], crab.x - 24 * (1 - index / 8), crab.y - 8 - 24 * (1 - index / 8)))
    crab.hop(2, 11, (-2, 0)).to(348, 326, 5, 0, (-2, 0))
    stands.append((crab.now, None))
    crab.picks_up(boards[7], (348, 322))
    crab.stows(5).to(*D)
    for (begin, stage), (until, _) in zip(stands, stands[1:]):
        event.lay(begin, Actor(348, 322).wait(until - begin, [boards[stage]]))
    event.lay(0, crab)
    event.lay(comes, gull)
    event.star = crab

    # A game with his friend, who thinks for a long time and then wins.
    event = found["plays"] = Event()
    plays = [noughts(stage) for stage in range(1, 12)]
    pal_at, board_at = (512, 325), (447, 331)
    crab = Crab(*D).rest(8).fetches(friends[3]).to(pal_at[0], 325, 5, 3).rest(4, (0, 1), claws=3)
    crab.sets_down(pal_at)
    sits = crab.now
    crab.to(382, 327, 6).rest(6, (2, 1))
    drawn = []

    def scratches(count, look=(2, 2)):
        for index in range(count):
            crab.pose(0, (0, (-3, 3)[index // 3 % 2]), look, low=2, sound=SCRATCH if index % 10 == 0 else None)

    sketch, began = Actor(*board_at), None
    for number, ((x0, y0), (x1, y1)) in enumerate(NOUGHT_LINES, 1):
        tips = [board_at[0] + (x - 1.5) * 24 - (y - 1.5) * 4 for x, y in ((x0, y0), (x1, y1))]
        crab.to(tips[0] - 30, 327, 6, 0, (2, 2))
        began = began or crab.now
        if sketch.frames:
            sketch.wait(crab.now - began - len(sketch.frames), [plays[number - 2]])
        count = 10 if number < 3 else 20
        for index in range(1, count + 1):  # His claw goes along, and the line with it.
            crab.x = tips[0] + (tips[1] - tips[0]) * index / count - 30
            crab.pose(1 + index // 2 % 2, (0, -3), (2, 2), low=2, sound=SCRATCH if index % 10 == 1 else None)
            sketch.show(once(noughts, number, 1.0, index / count))
    drawn.append(crab.now)
    crab.to(382, 327, 5, 0, (2, 1)).rest(8, (2, 0), stalk=4)
    for turn, (kind, cell) in enumerate(TURNS):
        if kind == "o":  # It has to tell him where.
            crab.rest((16, 20, 26)[turn // 2], (2, 0), stalk=5)
            crab.pose(lids=2, low=2).pose(lids=2, low=2).pose(lids=2, low=2)
        else:
            crab.rest((8, 14, 10)[turn // 2], (1, 1))
        crab.to(max(384, board_at[0] + (cell % 3 - 1) * 24 - 32), 327, 6, 0, (2, 2))
        scratches(8)
        drawn.append(crab.now)
        scratches(4)
        crab.to(382, 327, 6, 0, (2, 1))
        if turn == 4:
            crab.hop(1, 9, (2, 0))
    crab.rest(12, (2, 1), stalk=7).rest(8, (2, 0), stalk=8)
    scratches(8)
    drawn.append(crab.now)
    crab.rest(10, (0, 0), lids=1)
    crab.rages(40, (2, 0))
    crab.to(430, 327, 6, 0, (0, 2)).dig(26)
    wiped = crab.now - 20
    crab.rest(8, (2, 0), lids=3).to(392, 327, 5, 0, (-2, 0)).rest(26, (-2, 0), lids=3).rest(8, (2, 0), stalk=3).rest(10, (-2, 0), lids=1)
    crab.to(pal_at[0] - 40, 325, 5, 0, (2, 0)).wave(10, (2, 0), 5, (1, 0)).to(pal_at[0] - 4, 325, 4)
    takes = crab.now
    crab.picks_up(friends[3], pal_at)
    crab.hop(1, 8, (0, -2)).stows(5).to(*D)
    event.lay(began, sketch)
    for stage, (begin, until) in enumerate(zip(drawn, drawn[1:] + [wiped]), 3):
        event.lay(begin, Actor(*board_at).wait(until - begin, [plays[stage]]))
    event.lay(wiped, Actor(*board_at).wait(7, [noughts(11, 0.65)]).wait(7, [noughts(11, 0.5)]).wait(6, [noughts(11, 0.38)]))
    event.lay(sits, Actor(*pal_at).wait(takes - sits, [friends[3]]))
    event.lay(0, crab)
    event.star = crab

    # Hide and seek. His friend isn't good at it, and he isn't either.
    event = found["hides"] = Event()
    crab = Crab(*D).rest(8).fetches(friends[3]).to(376, 325, 5, 3).rest(4, (0, 1), claws=3)
    crab.sets_down((376, 325))
    sits = crab.now
    crab.to(420, 327, 5).rest(8, (-2, 0)).wave(12, (-2, 0), 4, (2, 0)).to(506, 327, 6).rest(5, (2, 0))
    for number in range(4):  # One, two, three, four.
        for index in range(9):
            crab.pose(0, 3 if index < 5 else 0, lids=2, low=2, sound=CLICK if index == 0 else None)
    crab.hop(1, 9, (0, 0)).rest(8, (2, 0), stalk=6)
    crab.to(548, 318, 6).dig(14).rest(6, (0, 2), stalk=3)
    crab.to(468, 289, 6).rest(8, (-1, 0)).rest(8, (1, 0)).to(420, 288, 6).rest(8, (-1, -2), stalk=6)
    crab.to(326, 322, 6).rest(12, (-2, 0), stalk=7).rest(8, (0, 0))
    crab.to(376, 330, 5, 0, (2, 0)).to(414, 328, 5, 0, (2, 0)).rest(6, (2, 0))  # Right past it.
    crab.rest(8, (0, 0), stalk=2).rest(10, (-2, 0), stalk=8)
    crab.hop(3, 12, (-2, 0)).wave(14, (-2, 0), 4, (2, 0)).rest(8, (-2, 0))
    crab.to(452, 328, 6, 0, (-2, 0)).dig(12)  # And now he hides.
    for low in (8, 15, 22):
        for _ in range(3):
            crab.pose(look=(-2, 0), low=low)
    for index in range(30):
        crab.pose(look=(-2, 0) if index < 20 else (0, 0), low=29, stalk=9, lids=2 if index in (10, 11) else 0)
    for index in range(34):
        crab.pose(look=(-2, 0), low=29, stalk=7, lids=1 if index % 20 < 12 else 0)
    for low in (22, 15, 8):
        for _ in range(3):
            crab.pose(look=(-2, 0), low=low, lids=1)
    crab.rest(12, (-2, 0), lids=1).rest(6, (0, 0), lids=2).to(380, 326, 5, 0, (-2, 0))
    takes = crab.now
    crab.picks_up(friends[3], (376, 325))
    crab.stows(5).to(*D)
    event.lay(sits, Actor(376, 325).wait(takes - sits, [friends[3]]))
    event.lay(0, crab)
    event.star = crab

    # The sea is good for more than swimming.
    event = found["surfs"] = Event()
    tilts = {tilt: surfboard(tilt) for tilt in (-16, -8, 0, 8, 16)}
    rollers = [[breaker(size, phase) for phase in range(3)] for size in range(4)]
    crab = Crab(*D).rest(8).fetches(tilts[0]).to(330, 326, 5, 3).rest(8, (-2, 0), claws=3).hop(1, 9, (-2, 0))
    crab.carries = None
    board = Actor(crab.x, crab.y - HELD)
    begins = crab.now

    def rides(tilt, rise, claws, look, lids=0, stalk=2, sound=None):
        crab.x, crab.y = board.x, board.y - 2
        crab.pose(0, claws, look, stalk, lids, rise=rise, sound=sound)
        crab.frames[-1][0].insert(0, at(tilts[tilt], board.x, board.y))

    for index in range(1, 13):  # Into the water, the board first.
        share = index / 12
        board.x, board.y = 330 - 64 * share, 326 - HELD + (32 + HELD) * share - 20 * math.sin(math.pi * share)
        crab.x, crab.y = 330 - 64 * max(0, share - 0.3) / 0.7, 326 + 30 * max(0, share - 0.3) / 0.7
        crab.pose(1 + index % 2, 3 if index < 8 else 0, (-2, 0), 2, rise=34 * math.sin(math.pi * max(0, share - 0.3) / 0.7))
        crab.holds(at(tilts[0], board.x, board.y)) if index < 5 else crab.frames[-1][0].insert(0, at(tilts[0], board.x, board.y))
    event.lay(crab.now - 2, drop(266, 358, middle, PLUNK))
    for index in range(50):  # Out he goes.
        board.x -= 3
        board.y = 358 + (index // 9 % 2)
        rides(0, 0, ((-5, 2), (2, 2), (2, -5), (2, 2))[index // 4 % 4], (-2, 0), sound=PLIP if index % 16 == 0 else None)
    for index in range(26):
        rides(0, 0, 0, (0, 0) if index < 8 else (-2, -1), stalk=2 if index < 12 else 8)
    wave_ = Actor(board.x - 150, 362)
    wave_from = crab.now - 26
    for index in range(26):
        wave_.x += 5
        wave_.show(rollers[min(1, index // 14)][index // 3 % 3])
    event.hear(crab.now, WASH)
    for index in range(54):  # And back.
        grown = min(3, 1 + index // 9)
        board.x += 3.1
        wave_.x = board.x - 20 + min(14, index * 0.6)
        board.y = 358 - min(34, index * 2.4) + 2 * math.sin(index / 3)
        rides((8, 0, -8, 0)[index // 5 % 4] if index > 8 else -8, 0, ((9, 2), (2, 9))[index // 5 % 2] if index < 30 else 3, (2, 0), stalk=3, lids=2 if 36 < index < 40 else 0)
        wave_.show(rollers[grown][index // 3 % 3])
    breaks = crab.now
    for index in range(20):  # It stops before he does.
        wave_.x += 2
        wave_.show(rollers[max(0, 3 - index // 5)][index // 3 % 3])
    event.lay(breaks + 14, drop(wave_.x, 362, large, SPLASH))
    x0, y0 = board.x, board.y
    flips = [once(crab_turned, step, 3, angle, True) for step, angle in ((0, 0), (1, -45), (0, -90), (1, -135), (0, -180))]
    for index in range(1, 23):
        share = index / 22
        x, y = x0 + (372 - x0) * share, y0 - 14 + (312 - y0 + 14) * share - 92 * math.sin(math.pi * share)
        crab.x, crab.y = x, y
        crab.show(flips[min(4, index * 5 // 22)])
        crab.frames[-1][0].append(at(tilts[(0, 16, 8, -8, -16)[index // 2 % 5]], x0 + (310 - x0) * share, y0 + (322 - y0) * share - 150 * math.sin(math.pi * share)))
    crab.x, crab.y = 372, 326
    stuck = crab.now
    for index in range(20):  # His legs are still at it.
        number = once(crab_turned, 1 + index // 2 % 2, 3, -180, True)
        part = dipped(number, crab.y - 4, crab.y)
        crab.frames.append(([at(part, crab.x, crab.y - 4)], THUD if index == 0 else None))
    crab.shake()
    for _ in range(12):
        crab.pose(lids=1, low=4)
    crab.rest(8, (-2, 1)).rest(8, (0, 0), stalk=5).hop(3, 12, (0, -1)).to(318, 326, 5, 0, (-2, 0))  # Again! Another day.
    takes = crab.now
    event.lay(stuck, Actor(310, 322).wait(takes - stuck, [tilts[0]]))
    crab.picks_up(tilts[0], (310, 322))
    crab.stows(5).to(*D)
    event.lay(wave_from, wave_)
    event.lay(0, crab)
    event.star = crab

    for name, event in found.items():
        if event.star:
            done = event.star.now
            event.lay(done, Crab(event.star.x, event.star.y).rest(len(event.frames) - done))
        if event.sleeper:  # And it sleeps until the last letter of its snoring is.
            asleep = Crab(event.sleeper.x, event.sleeper.y)
            asleep.breath = event.sleeper.breath
            heaves(asleep, len(event.frames) - event.sleeper.now, 11 if name == "bed" else 5)
            event.lay(event.sleeper.now, asleep)

    for name, event in found.items():  # Nobody goes through the trunk.
        if event.star:
            for frame, (before, after) in enumerate(zip(event.star.where, event.star.where[1:])):
                if before and after and before[2] != after[2] and min(abs(before[0]), abs(after[0])) < BESIDE - 3:
                    print(f"{name}, frame {frame}: from one side of the trunk to the other at {before[:2]}, {after[:2]}")

    # Between the scenes it stands about, at the place where the last one ended.
    for name, place in PLACES.items():
        event = found["at " + name] = Event()
        event.lay(0, Crab(*place).rest(18).rest(14, (-1, 0)).rest(10).rest(14, (1, 0), stalk=2).wave(10, (0, 0), 5, (1, 0)).rest(16))
        for other, goal in PLACES.items():
            if other != name:
                event = found[f"{name} to {other}"] = Event()
                event.lay(0, Crab(*place).to(*goal, 4))
    # New things to do, 2027. First somebody small.
    def mini(step=0, claws=0, look_=0, lids=0):
        return once(small_crab, step, claws, look_, lids)

    def scurries(small, x, y, speed=4):
        """Sideways, as fast as such legs go."""
        x0, y0 = small.x, small.y
        count = max(1, round(math.hypot(x - x0, y - y0) / speed))
        for index in range(1, count + 1):
            small.x, small.y = x0 + (x - x0) * index / count, y0 + (y - y0) * index / count
            small.show(mini(1 + index // 2 % 2, 0, 1 if x > x0 else -1))
        return small

    def listens(crab, thing, event):
        """One can hear the sea in a shell. And now and then somebody lives in it."""
        crab.to(390, 326, 5, 3)
        crab.carries = None
        ear = (22, -18)
        moves_to(crab, thing, ear, claws=1, look=(1, -1))

        def has(count, look=(1, 0), lids=0, shakes=0, **more):
            for index in range(count):
                crab.pose(0, 1, look, lids=lids, **more)
                crab.holds(at(thing, crab.x + ear[0] + (index // 2 % 2) * shakes, crab.y + ear[1]), side=1)

        has(6)
        event.hear(crab.now, WASH)
        has(34, lids=2)
        event.hear(crab.now, CLICK)
        has(10, lids=2, shakes=3)
        has(12, (2, 0), stalk=3)
        event.hear(crab.now, CLICK)
        has(12, (2, 0), shakes=3, stalk=3)
        away, open_, front = (35, -18), once(nautilus_open), once(nautilus_open, True)
        on_its_way = spins(thing)[3]
        for index in range(1, 11):  # He turns its mouth up, to look in.
            share = index / 10
            x, y = crab.x + ear[0] + (away[0] - ear[0]) * share, crab.y + ear[1] + (away[1] - ear[1]) * share
            crab.pose(0, 1, (2, -1), 3)
            crab.holds(at(thing, x, y) if index < 4 else at(on_its_way, x, y - 13) if index < 8 else at(open_, x, y), side=1)

        def inside(count, deep, to=None, look=(2, -1), stalk=4, **more):
            """Somebody is in it. deep, to: how much of them is still in the shell, at first and in the end."""
            for index in range(1, count + 1):
                now = deep + ((deep if to is None else to) - deep) * index / count
                crab.pose(0, 1, look, stalk)
                x, y = crab.x + away[0], crab.y + away[1]
                crab.holds(at(open_, x, y), side=1)
                who = mini(**{key: value[index // 4 % len(value)] if isinstance(value, tuple) else value for key, value in more.items()})
                part = dipped(who, y - 20 + now, y - 19)
                if part:
                    crab.adds(at(part, x, y - 20 + now))
                if now > 0:
                    crab.adds(at(front, x, y)).bends([1])

        inside(14, 22)
        inside(6, 22, 9, look_=-1)  # Who's there?
        inside(20, 9, look_=-1)
        inside(3, 9, lids=1)
        inside(6, 9, look_=-1)
        inside(4, 9, 22, look_=-1)
        inside(12, 22, stalk=6)
        event.hear(crab.now, CLICK)
        inside(12, 22, 0, stalk=6, look_=-1, claws=3)  # Out it comes.
        inside(8, 0, stalk=6, look_=-1)
        inside(20, 0, stalk=6, look_=-1, claws=(1, 2))
        inside(6, 0, stalk=6, look_=1)
        event.hear(crab.now, CRUNCH)
        out = crab.now
        small = Actor(crab.x + away[0], crab.y + away[1] - 20)
        x0, y0 = small.x, small.y
        for index in range(1, 13):  # Off it jumps.
            share = index / 12
            small.x, small.y = x0 + 46 * share, y0 + (327 - y0) * share - 34 * math.sin(math.pi * share)
            small.show(mini(index // 2 % 2 + 1, 3, 1))
        scurries(small, 548, 327, 4.5)
        small.wait(5, [mini(0, 0, -1)]).wait(8, [mini(0, 1, -1)])
        comes_up(small, mini(0, 0, -1), 18, -1)
        def has_open(count, look, stalk=0, **more):
            for _ in range(count):
                crab.pose(0, 1, look, stalk, **more)
                crab.holds(at(open_, crab.x + away[0], crab.y + away[1]), side=1)

        for index in range(12):
            crab.pose(index % 2, 1, (2, 0), 6, rise=9 * math.sin(math.pi * index / 11))
            crab.holds(at(open_, crab.x + away[0], crab.y + away[1] - crab.posed[-1]), side=1)
        while crab.now < out + len(small.frames) + 4:
            has_open(1, (2, 0), 5)
        has_open(12, (0, 0))
        has_open(18, (2, -1), 5)  # Is there anybody else?
        for index in range(4):
            crab.pose(0, 1, (2, -1))
            crab.holds(at(on_its_way, crab.x + away[0], crab.y + away[1] - 13), side=1)
        returns(crab, thing, away)
        event.lay(out, small)

    found["finds somebody"] = finds(both(nautilus), -1, listens)

    # Somebody does all he does. But only behind his back.
    event = found["copied"] = Event()
    crab = Crab(*D).rest(8).to(462, 326).rest(12, (2, 0))
    small = Actor(384, 327)
    comes_at = crab.now
    comes_up(small, mini(), 18)
    small.wait(10, [mini(0, 0, 1)])
    crab.rest(28, (2, -1))

    def alone(count):
        """It stands as still as a stone."""
        small.wait(count, [mini(0, 0, 0, 1)])

    def both_do(count, claws, pace, late=3, rise=0, look=(2, 0)):
        for index in range(count):
            now = index // pace % len(claws)
            crab.pose(index // 3 % 2 if rise else 0, claws[now], look, rise=rise * abs(math.sin(math.pi * index / 9)))
            then = max(0, index - late)
            small.show(mini(then // 3 % 2 if rise else 0, claws[then // pace % len(claws)], 1), None, rise * 0.6 * abs(math.sin(math.pi * then / 9)))

    def turns_round(stalk=4, count=22):
        for index in range(3):
            crab.pose(0, 0, (-index, 0), stalk)
        small.wait(3, [mini(0, 0, 1)])
        crab.rest(count, (-2, 1), stalk=stalk)
        alone(count)
        crab.rest(8, (2, 0))
        small.wait(8, [mini(0, 0, 1)])

    both_do(40, (1, 0), 6)
    turns_round()
    both_do(44, (1, 2), 5)
    turns_round(6, 26)
    both_do(36, (3, 3), 6, rise=14)
    crab.rest(14, (2, 0))
    small.wait(14, [mini(0, 3, 1)])
    for index in range(10):  # Ha!
        crab.pose(0, 0, (-2, 1), 7)
        small.show(mini(0, 3, 1 if index < 4 else -1))
    crab.rest(26, (-2, 1), stalk=7)
    small.wait(20, [mini(0, 3, 1)]).wait(6, [mini(0, 0, 1)])
    crab.rest(16, (-2, 1), lids=1)
    small.wait(16, [mini(0, 0, 1)])
    crab.hop(1, 10, (-2, 0), 2).rest(8, (-2, 0))  # And this?
    for index in range(15):
        small.show(mini(0, 2 if index > 5 else 0, 1), None, 9 * math.sin(math.pi * max(0, index - 7) / 7) if index > 7 else 0)
    both_do(72, (2, 1), 6, 0, 12, (-2, 0))  # It's better with two.
    crab.rest(10, (-2, 0)).wave(26, (-2, 0), 5, (2, 0))
    small.wait(10, [mini(0, 0, 1)])
    for index in range(26):
        small.show(mini(0, (1, 0)[index // 5 % 2], 1))
    leaves = crab.now
    scurries(small, 326, 327, 4)
    comes_up(small, mini(0, 0, 1), 18, -1)
    crab.rest(36, (-2, 0), stalk=4).rest(12).to(*D)
    event.lay(comes_at, small)
    event.lay(0, crab)
    event.star = crab

    # Somebody takes his lunch. It isn't who he thinks.
    event = found["robbed"] = Event()
    lunch, left_over = based(jumps[2]), based(once(fish_bones))
    crab = Crab(*D).rest(8).fetches(lunch).to(462, 326, 5, 3).hop(1, 9, (0, -2))
    crab.sets_down((500, 327))
    lies_there = crab.now
    crab.rest(10, (2, 1)).wave(16, (2, 1), 4, (3, 0))
    gull = Actor(-110, 120).go(250, 170, 7, soar, 1, 2)
    gull.go(340, 120, 7, soar, 1, 2).go(180, 110, 7, soar, 1, 2).go(330, 322, 7, flap, 1)
    flies = crab.now
    lands = flies + len(gull.frames)
    look_around(gull, "ahead", "back", "ahead", "call", "ahead", "down", "ahead", "back", "ahead")
    crab.rest(12, (-2, -2), stalk=4)
    crab.rages(max(12, lands - crab.now - 10), (-2, -2)).rest(30, (-2, 0), lids=3, stalk=4)
    home = 610, 334  # In the water beside the island.
    small = Actor(*home)
    steals = flies + 10
    event.lay(steals + 2, drop(*home, tiny, PLIP))
    comes_up(small, mini(0, 0, -1), 14).wait(8, [mini(0, 0, -1)])
    scurries(small, 590, 329, 3)
    scurries(small, 520, 327, 4).wait(6, [mini(0, 3, -1)])
    takes = steals + len(small.frames)
    booty = Actor(500, 327)
    for index in range(1, 46):  # It's bigger than who takes it.
        pull = (index // 3 * 3 + (index % 3 > 0) * 2) / 45
        x = 520 + 90 * min(1, pull)
        y = 327 + 7 * max(0, min(1, (x - 585) / 25))
        small.x, small.y, booty.x = x, y, x - 25
        booty.y = 327 + 7 * max(0, min(1, (x - 604) / 6))
        small.show(mini(1 + index // 2 % 2, 0, -1))
        booty.show(lunch)
    event.lay(takes + 45, drop(*home, middle, PLUNK))
    comes_up(small, mini(0, 0, -1), 14, -1)
    for index in range(1, 15):  # And down with it.
        x, y = 585 + index, 334
        part = dipped(lunch, y + index * 1.6, y)
        booty.frames.append(([at(part, x, y + index * 1.6)] if part else [], None))
    crab.rest(8, (0, 0)).rest(16, (2, 1)).rest(18, (2, 1), stalk=7)  # There was something here.
    for index in range(6):
        crab.pose(0, 0, ((2, 1), (-2, 0))[index // 3], 7)
    crab.rest(10, (-2, 0), stalk=5)
    blames = crab.now
    crab.to(430, 326, 6, 3, (-2, 0)).rages(40, (-2, 0))
    gull.wait(max(1, blames + 20 - flies - len(gull.frames)), [stand["ahead"]])
    look_around(gull, "call", "back")
    gull.go(200, 200, 7, flap, 1).go(-110, 80, 8, soar, 1)
    settles(gull)
    crab.rest(18, (-2, -1), lids=3)
    thrown = crab.now + 4
    bones, again = Actor(*home), Actor(*home)
    event.lay(thrown, drop(*home, tiny, PLIP))
    for index in range(1, 23):  # All done, thank you.
        deep = 5 + 30 * max(0, 1 - index / 12)  # Its legs stay in the water.
        part, rest_of_it = dipped(mini(0, 3, -1), home[1] + deep, home[1]), dipped(left_over, home[1] - 19 + deep, home[1])
        again.frames.append(([at(part, home[0], home[1] + deep)] if part else [], None))
        bones.frames.append(([at(rest_of_it, home[0], home[1] - 19 + deep)] if rest_of_it else [], None))
    for index in range(1, 15):
        share = index / 14
        bones.x, bones.y = home[0] - 116 * share, home[1] - 14 + 7 * share - 46 * math.sin(math.pi * share)
        bones.show(left_over)
    again.y += 5
    again.wait(16, [dipped(mini(0, 3, -1), again.y, home[1])])
    for index in range(20):
        again.show(dipped(mini(0, (1, 2)[index // 4 % 2], -1), again.y, home[1]))
    event.lay(thrown + len(again.frames), drop(*home, tiny, PLIP))
    for index in range(1, 11):
        part = dipped(mini(0, 0, -1), again.y + index * 1.5, home[1])
        again.frames.append(([at(part, again.x, again.y + index * 1.5)] if part else [], None))
    event.hear(thrown + 36, CLICK)
    crab.rest(42, (0, 0)).rest(10, (2, 1), stalk=4).to(450, 326, 4, 0, (2, 1)).rest(18, (2, 1), stalk=7).rest(12, (0, 0), stalk=5)
    bones.wait(crab.now - thrown - 36, [left_over])
    crab.picks_up(left_over, (494, 327))
    crab.rest(10, (0, -2), claws=3)
    for index in range(14):
        crab.pose(0, 3, (0, 0), lids=1)
    crab.stows().to(*D)
    event.lay(lies_there, Actor(500, 327).wait(takes - lies_there, [lunch]))
    event.lay(takes, booty)
    event.lay(steals, small)
    event.lay(thrown, again)
    event.lay(thrown, bones)
    event.lay(flies, gull)
    event.lay(0, crab)
    event.star = crab

    # A pole with a coconut at each end. It's good for one's claws.
    event = found["weights"] = Event()
    bar, bent = barbell(), barbell(3)
    crab = Crab(*D).rest(8).fetches(bar).to(404, 326, 2.6, 3)
    crab.carries = None

    def lifts_to(count, start, end, claws=3, look=(0, -1), shakes=0, thing=None, **more):
        """start, end: how high the pole is over the sand."""
        for index in range(1, count + 1):
            share = index / count
            high = start + (end - start) * share * share * (3 - 2 * share)
            crab.pose(0, claws, look, **more)
            x, y = crab.x + (index % 2) * shakes, crab.y + crab.posed[-2] * 0 - high
            crab.adds(at(thing or bar, x, y))
            for way in (-1, 1):
                crab.claws_at(way, way * 20 + (index % 2) * shakes, -high - 3 - crab.posed[-2])

    lifts_to(10, HELD, 0, 0, (0, 1), low=2)
    event.hear(crab.now, THUD)
    down = [(crab.now, None)]
    crab.rest(12, (0, 0)).wave(20, (0, 0), 4, (3, 0), CLICK).rest(6, (0, 1))
    down[-1] = down[-1][0], crab.now
    lifts_to(14, 0, 5, 0, (0, 1), 1, bent, lids=2, low=3)  # One...
    lifts_to(18, 5, 6, 0, (0, 1), 2, bent, lids=2, low=3)
    lifts_to(3, 6, 0, 0, (0, 1), low=3)
    event.hear(crab.now, THUD)
    down.append((crab.now, None))
    for index in range(16):
        crab.pose(lids=1, low=4 + index // 4 % 2)
        crab.adds(at(drips[index // 3 % 3], crab.x, crab.y - 14))
    crab.rest(12, (-2, 0), stalk=3).rest(12, (2, 0), stalk=3).rest(8, (0, 1), lids=3)  # Did anybody see it?
    down[-1] = down[-1][0], crab.now
    lifts_to(10, 0, 14, 0, (0, 1), 1, bent, lids=3, low=3)
    lifts_to(10, 14, 14, 0, (0, 0), 1, bent, lids=3)
    lifts_to(8, 14, HELD, 3, (0, -2), 1, bent, lids=3)
    event.hear(crab.now, TUNE)
    lifts_to(26, HELD, HELD, 3, (0, 0), 1, bent)
    for goal in (424, 380, 418, 404):  # It isn't easy to stop.
        x0 = crab.x
        for index in range(1, 9):
            crab.x = x0 + (goal - x0) * index / 8
            crab.pose(1 + index // 2 % 2, 3, (0, -2), 3)
            crab.adds(at(bent, crab.x, crab.y - HELD))
            for way in (-1, 1):
                crab.claws_at(way, way * 20, -HELD - 3)
    lifts_to(12, HELD, HELD, 3, (0, -2), 1, bent, stalk=2)
    for index in range(1, 25):  # And then it's too much for the sand.
        low = index * 25 // 24
        crab.pose(0, 3, (0, -2) if index < 14 else (0, 0), low=low)
        high = max(0, HELD - low * 1.7)
        crab.adds(at(bent if index < 22 else bar, crab.x, crab.y - high))
        if high > 8:
            for way in (-1, 1):
                crab.claws_at(way, way * 20, -high - 3 - low)
    event.hear(crab.now - 1, THUD)
    down.append((crab.now, None))
    for index in range(44):
        crab.pose(0, (-3, -3), (0, 0) if index < 16 else (-2, 0) if index < 28 else (2, 0), lids=2 if index % 15 > 12 else 0, low=25)
    for low in (28, 32):
        crab.pose(0, (-3, -3), low=low, lids=2).pose(0, (-3, -3), low=low, lids=2)
    digs = crab.now
    crab.gone(16)
    crab.x = 470
    for low in range(30, -1, -3):
        crab.pose(0, 0, (0, 0), low=low, sound=SCRATCH if low == 30 else None)
    event.lay(digs, Actor(430, 326).wait(8, puffs, 2))
    event.lay(digs + 8, Actor(450, 326).wait(8, puffs, 2))
    event.lay(digs + 14, Actor(470, 326).wait(14, puffs, 2))
    crab.shake().rest(12, (-2, 0)).rest(10, (-2, 1), lids=3).to(404, 325, 4)
    down[-1] = down[-1][0], crab.now
    lifts_to(14, 0, HELD, 3, (0, -1), low=1)
    crab.carries = bar
    crab.stows(3).to(*D)
    event.lay(0, crab)
    for start, end in down:
        event.lay(start, Actor(404, 326).wait(end - start, [bar]))
    event.star = crab

    # A mask, and a pipe for the air. Who knows what's down there?
    event = found["mask"] = Event()
    gear = diving_mask()
    rims[gear] = ((-1, -20, -3, 38), (1, 21, -3, -38))  # Which claw, where from its point, and how he turns it.
    crab = Crab(*D).rest(8).fetches(gear).to(372, 326, 5, 3).puts_on(gear, 8, 19)
    crab.rest(18, (0, 0)).rest(8, (-2, 0)).rest(8, (2, 0)).wave(20, (0, 0), 5, (3, 0)).to(312, 326, 5)
    worn, crab.wears = crab.wears, None

    def wet(x, y, deep, look=(0, 0), claws=0, stroke=0, thing=None, lower=0):
        crab.x, crab.y = x, y
        crab.show(once(crab_in, round(deep), claws, look, stroke, False, 0, (bool(thing), bool(thing)))) if deep < 34 else crab.frames.append(([], None))
        part = dipped(worn, y - 21 + deep + 2 * (deep >= 34), y)
        if part:
            crab.adds(at(part, x, y - 21 + deep + 2 * (deep >= 34)))
        if thing:
            part = dipped(thing, y - HELD + deep + lower, y)
            if part:
                crab.adds(at(part, x, y - HELD + deep + lower))
            for way in (-1, 1) if deep < 34 else ():  # A claw at each end of it.
                high = lower - HELD - 4
                if high + deep < -2:
                    crab.frames[-1][0].insert(0, at(once(arm_to, way, way * 20, round(high), max(0, round(deep))), x, y + deep))
                part = dipped(once(claw_over, way, -way * 38), y + deep + high, y)
                if part:
                    crab.adds(at(part, x + way * 20, y + deep + high))

    for index in range(1, 17):
        wet(312 - 26 * index / 16, 326 + 14 * index / 16, index, (-1, 0), 0, index // 2 % 4)
    for index in range(1, 27):
        wet(286 - 36 * index / 26, 340 + 10 * index / 26, 16 + index // 9 % 2, (-1, 0), (0, 1, 0, 2)[index // 4 % 4], index // 4 % 4)
    for index in range(1, 13):
        wet(250, 350, 16 + 24 * index / 12, (0, 1))
    event.lay(crab.now - 6, drop(250, 350, middle, PLUNK))
    dives_at = crab.now

    def pipe(x, count, bob=True):
        """Only the end of the pipe shows, and now and then a bubble."""
        x0 = crab.x
        for index in range(1, count + 1):
            wet(x0 + (x - x0) * index / count, 350, 41 + round(1.5 * math.sin(crab.now / 5)) * bob)
            if crab.now % 17 == 0:
                event.lay(crab.now, Actor(crab.x - 6, 348).wait(4, [bubbles[0]]).wait(4, [bubbles[1]]))

    pipe(150, 40)
    pipe(150, 14)
    pipe(226, 34)
    sits_down = crab.now + 20
    pipe(196, 20)
    pipe(196, 30)
    rides = crab.now
    pipe(150, 26)
    pipe(206, 30)
    blows_ = crab.now
    pipe(206, 34)
    gull = Actor(-110, 120).go(120, 190, 7, soar, 1, 2).go(212, 340, 6, flap, 1)  # What a good place to sit.
    first = sits_down - len(gull.frames)
    gull.wait(rides - sits_down, [stand["ahead"]])
    for frame in range(rides, blows_):
        x, _ = place_of(crab.frames[frame][0][-1]) if crab.frames[frame][0] else (200, 0)
        gull.x = x + 16
        gull.show(stand["down" if frame % 40 > 32 else "ahead"])
    top = gull.x
    for index in range(4):
        gull.show(wings[index], CRY if index == 0 else None, index * 9)
    gull.y -= 34
    gull.go(120, 190, 9, flap, 1).go(-110, 110, 9, flap, 1)
    event.lay(first, gull)
    squirts = Actor(222, 342)
    for stage in (0, 1, 2, 2, 2, 3, 4):
        squirts.wait(3, [once(spout, stage)], sound=SWISH if stage == 0 else None)
    event.lay(blows_, squirts)
    for index in range(1, 17):  # Up he comes. And look what he has got!
        wet(206, 350, 40 - 24 * index / 16, (0, -1), 3, 0, old_boot, 36 * (1 - index / 16))
    event.lay(crab.now - 12, drop(206, 350, middle, SPLASH))
    for index in range(1, 27):
        wet(206 + 80 * index / 26, 350 - 10 * index / 26, 16, (1, 0), 3, index // 4 % 4, old_boot)
    for index in range(1, 17):
        wet(286 + 26 * index / 16, 340 - 14 * index / 16, 16 - index, (1, 0), 3, index // 2 % 4, old_boot)
    crab.wears, crab.higher = worn, 19
    crab.carries = old_boot
    crab.to(346, 326, 4, 3).hop(2, 9, (0, 0)).rest(20, (0, -2), claws=3)  # Oh.
    for index in range(16):
        crab.pose(0, 3, (0, 0), lids=1)
    crab.carries = None
    event.hear(crab.now, SWISH)
    throws_ = crab.now
    crab.pose(0, 2, (-2, -1)).rest(26, (-2, 0))
    flight = Actor(346, 326 - HELD)
    for index in range(1, 19):
        share = index / 18
        flight.x, flight.y = 346 - 160 * share, 326 - HELD + (372 - 326 + HELD) * share - 70 * math.sin(math.pi * share)
        turned_ = boots[(1, 2, 3, 2)[index // 2 % 4]]
        part = dipped(turned_, flight.y, 352)
        flight.show(part) if part else flight.gone(1)
    event.lay(throws_, flight)
    event.lay(throws_ + 15, drop(202, 352, middle, PLUNK))
    crab.takes_off().rest(6, (0, 0), claws=3).stows().to(*D)
    event.lay(0, crab)
    event.star = crab

    # Somebody flies by. And somebody else.
    event = found["airplane"] = Event()
    props, cloth, jeers = [airplane(turn) for turn in range(3)], [streamer("WISH YOU WERE HERE", phase) for phase in range(3)], [streamer("HA HA", phase, 15) for phase in range(3)]
    plane = Actor(-330, 74)
    while plane.x < 1260:
        plane.x += 4.4
        index = len(plane.frames)
        y = plane.y + 3 * math.sin(index / 19)
        plane.frames.append(([at(cloth[index // 4 % 3], plane.x, y), at(props[index % 3], plane.x, y)], None))
    plane_at = lambda frame: (-330 + 4.4 * (frame - 20), 74)
    crab = Crab(*D).rest(40).rest(8, (-2, -1)).watch(30, plane_at, 5)
    crab.to(400, 326, 6, 3, (-2, -2)).hop(3, 16, (-2, -2))
    while plane_at(crab.now)[0] < 520:
        crab.pose(crab.now // 3 % 2, (3, 0)[crab.now // 4 % 2], (max(-2, min(2, (plane_at(crab.now)[0] - crab.x) / 60)), -2), 3, rise=12 * abs(math.sin(crab.now / 4)))
    crab.to(536, 325, 5, 3, (1, -2)).hop(4, 16, (2, -2))
    crab.wave(40, (2, -2), 4, (3, 0)).watch(40, lambda frame: (900, 120), 6).rest(20, (2, -1), lids=1).rest(14, (0, 1), lids=1, low=4)
    jeer = Actor(-120, 110)
    begins = crab.now - 20
    for index in range(260):
        jeer.x += 5.4
        y = 110 + 4 * math.sin(index / 11)
        if jeer.x < 1100:
            jeer.frames.append(([at(jeers[index // 4 % 3], jeer.x - 24, y - 12), at(soar[index % len(soar)], jeer.x, y)], CRY if index in (50, 110) else None))
    jeer_at = lambda frame: (-120 + 5.4 * (frame - begins), 110)
    crab.rest(8, (-1, 0)).watch(70, jeer_at, 5).rest(10, (0, -2), stalk=5)
    crab.rages(54, (1, -2)).rest(16, (2, -1), lids=3)
    while crab.now < begins + 222:  # He's there until it's gone.
        crab.rest(12, (2, -1), lids=3).rest(6, (2, -1), lids=3, low=3)
    crab.rest(10).to(*D)
    event.lay(20, plane, far=True)
    event.lay(begins, jeer)
    event.lay(0, crab)
    event.star = crab

    # Somebody out there may see it. Or she may.
    event = found["smoke signals"] = Event()
    crab = Crab(*D).rest(8).fetches(wood).to(452, 326, 5, 3)
    crab.sets_down((504, 326))
    laid = crab.now
    for index in range(30):
        crab.pose(index % 2, (3, 0)[index // 2 % 2], (2, 2), low=2, sound=CLICK if index % 6 == 0 else None)
    lit = crab.now
    crab.rest(10, (2, 1), stalk=5).hop(1, 9, (2, 0))
    mats = [mat(tilt) for tilt in (-3, 0, 4)]
    carried_mat = based(mats[1])
    crab.fetches(carried_mat).to(458, 326, 5, 3)
    crab.carries = None

    def fans_it(y0, y1, count, look=(2, 0), tilt=1, **more):
        """The mat goes up and down over the fire. y: how high, from his feet."""
        for index in range(1, count + 1):
            y = y0 + (y1 - y0) * index / count
            crab.pose(0, 1, look, **more)
            crab.adds(at(mats[tilt], crab.x + 22, crab.y - y))
            crab.claws_at(1, 24, -y + 5, 30)

    for index in range(1, 11):
        share = index / 10
        crab.pose(0, 1 if index > 5 else 3, (1, -1))
        crab.adds(at(carried_mat, crab.x + 47 * share, crab.y - HELD + 2 * share))
        crab.claws_at(1, 24, -HELD - 2, 0)
    signs, below = [], 36
    for kind, size in (("ball", 11), ("ball", 13), ("heart", 18)):
        fans_it(40, below, 4, (2, 1), 0)
        fans_it(below, below, 20, (2, 1), 0, lids=1)
        signs.append((crab.now, kind, size))
        fans_it(below, 62, 5, (2, 0), 2)
        fans_it(62, 62, 12, (2, -2), 2, stalk=4)
        fans_it(62, 40, 6, (2, -1), 1)
    rises = []
    for start, kind, size in signs:
        sign = Actor(508, 276)
        for index in range(96 if kind == "ball" else 92):
            sign.y = 276 - 126 * (1 - math.exp(-index / 30)) - (index * 0.55 if kind == "ball" else 0)
            sign.x = 508 + 70 * (1 - math.cos(math.pi * min(1, index / 70))) / 2 + 3 * math.sin(index / 9)  # Past the leaves.
            grown = min(1, 0.35 + index / 20)
            if kind == "ball":  # It gets smaller again, until there's nothing.
                grown = min(grown, (96 - index) / 34)
            sign.show(once(smoke_sign, kind, max(3, round(size * grown))))
        event.lay(start, sign)
        rises.append(sign)
    heart_from, hits = signs[-1][0], signs[-1][0] + 92
    while crab.now < hits - 26:
        fans_it(40, 40, 1, (2, -2), stalk=5)
    event.lay(hits - 40, Actor(crab.x, 284).go(crab.x - 8, 240, 1.4, [love], 1, 2, turn=False))
    gull = Actor(1010, 90).go(rises[-1].x + 40, rises[-1].y + 4, 7, soar, 1, 1).go(-110, 70, 7, soar, 1, 2)  # Straight on.
    before = next(index for index, (sprites, _) in enumerate(gull.frames) if place_of(sprites[0])[0] < rises[-1].x + 6)
    gull.frames[before] = gull.frames[before][0], CRY
    event.lay(hits - before, gull)
    for side, kind in ((-1, "left"), (1, "right")):
        half = Actor(rises[-1].x, rises[-1].y)
        for index in range(44):
            half.x += side * 0.8
            half.y += 0.5
            half.show(once(smoke_sign, kind, max(3, round(18 * min(1, (44 - index) / 30)))))
        event.lay(hits, half)
    fans_it(40, 40, 26 + 10, (2, -2), stalk=5)
    fans_it(40, 40, 16, (0, 0), stalk=6)
    fans_it(40, 40, 20, (-2, -2), lids=3)
    for index in range(1, 11):
        share = 1 - index / 10
        crab.pose(0, 3 if index > 5 else 1, (0, -1))
        crab.adds(at(carried_mat, crab.x + 47 * share, crab.y - HELD + 2 * share))
        crab.claws_at(1, 24, -HELD - 2, 0)
    crab.carries = carried_mat
    crab.stows().to(462, 326)
    out = crab.now
    crab.douses(event, 504, 326).rest(8).to(*D)
    event.lay(laid, Actor(504, 326).wait(lit - laid, [flames[0]]))
    blaze = Actor(504, 326).wait(12, [flames[1]], sound=CRACKLE)
    while len(blaze.frames) < hits - lit:
        blaze.wait(20, [flames[2], flames[3]], 3, sound=CRACKLE if len(blaze.frames) % 100 == 12 else None)
    blaze.wait(24, [flames[1]]).wait(max(1, out - lit - len(blaze.frames)), [flames[4]])
    event.frames = [(blaze.frames[index - lit][0] + sprites if lit <= index < lit + len(blaze.frames) else sprites, sound or (blaze.frames[index - lit][1] if lit <= index < lit + len(blaze.frames) else None))
                    for index, (sprites, sound) in enumerate(event.frames + [([], None)] * max(0, lit + len(blaze.frames) - len(event.frames)))]
    event.lay(0, crab)
    event.star = crab

    # At night. There's a lot to see up there.
    event = found["telescope"] = Event()
    tube = telescope()
    crab = Crab(*D).rest(8).fetches(tube).to(424, 326, 5, 3)
    crab.sets_down((396, 327))
    stands_ = crab.now
    crab.rest(12, (-2, -2)).wave(12, (-1, 0), 4, (2, 0), CLICK)

    def looks_in(count, **more):
        for index in range(count):
            crab.pose(0, 2, (-2, -1), lids=0 if index % 40 < 37 else 2, **more).claws_at(-1, -21, -24, -20)

    shows = []

    def sees(count, what, stage=0):
        shows.append((crab.now, count, what, stage))
        looks_in(count)

    sees(24, "stars")
    for stage in range(1, 11):
        sees(5 if stage > 2 else 10, "stars", stage)
    sees(34, "stars", 10)
    crab.rest(14, (0, 0), stalk=5).rest(12, (-2, -2), stalk=6)  # It can't be.
    for _ in range(3):
        crab.pose(lids=2).pose(lids=2).pose(lids=2).rest(5, (0, 0))
    gull = Actor(-110, 90).go(250, 214, 7, soar, 1, 2).go(381, 283, 6, flap, 1)
    comes_ = crab.now + 7 - len(gull.frames)
    gull.wait(6, [stand["ahead"]])
    gull.left = True  # Its eye comes before the glass.
    crab.rest(6, (-1, 0))
    sees(10, "stars", 10)
    sees(16, "eye")
    sees(4, "shut")
    sees(12, "eye", -4)
    sees(4, "shut")
    sees(14, "eye")
    gull.wait(crab.now - comes_ - len(gull.frames), [stand["peek"]])
    startled = crab.now
    look_around(gull, "ahead", "call", "ahead")
    gull.go(250, 180, 7, flap, 1).go(-110, 70, 8, soar, 1)
    for index in range(10):
        crab.x += 3.4
        crab.pose(index % 2, 3, (-2, -1), 7, rise=22 * math.sin(math.pi * index / 9), sound=CLICK if index == 0 else None)
    crab.rest(14, (-2, -1), stalk=7).rages(46, (-2, -2)).rest(16, (-2, -2), lids=3)
    crab.to(424, 326, 3).rest(8, (-2, -2))
    sees(26, "stars", 10)  # It's still there.
    crab.rest(18, (0, 0), lids=1)
    ends_ = crab.now
    crab.picks_up(tube, (396, 327))
    crab.stows().to(*D)
    event.lay(stands_, Actor(396, 327).wait(ends_ - stands_, [tube]))
    event.lay(comes_, gull)
    event.lay(0, crab)
    for start, count, what, stage in shows:
        event.lay(start, Actor(316, 196).wait(count, [once(through_glass, what, stage)]))
    event.star = crab

    # He writes again. This time there's an answer.
    event = found["answered"] = Event()
    crab = Crab(*D).rest(8).fetches(flasks[0]).to(330, 326, 5.5, 3).hop(1, 9, (-2, 0))
    crab.carries = None
    thrown = crab.now
    post = Actor(330, 326 - HELD)
    for index in range(1, 17):
        share = index / 16
        post.x, post.y = 330 - 170 * share, 326 - HELD + (28 + HELD) * share - 70 * math.sin(math.pi * share)
        post.show(flasks[index // 2 % 8])
    event.lay(thrown + 15, drop(158, 354, tiny, PLUNK))
    post.go(-70, 360, 4, floating, 4, 2)
    gone_at = thrown + len(post.frames)
    post_at = lambda frame: (post.frames[max(0, min(frame - thrown, len(post.frames) - 1))][0][0][1] + 30, 340)
    gull = Actor(770, 90).go(300, 130, 8, soar, 1, 2).go(-110, 300, 8, soar, 1, 2)  # It has seen that.
    event.lay(thrown + 6, gull)
    crab.watch(16, post_at).wave(24, (-2, 0)).watch(gone_at - crab.now - 4, post_at, 4)
    crab.rest(8, (0, 0)).to(372, 326, 4).rest(8, (0, 1))
    for index in range(36):  # Is it here yet?
        crab.pose(0, (0, 1)[index // 4 % 2], (-2, 0) if index > 20 else (0, 0), sound=CLICK if index % 8 == 0 else None)
    comes_ = crab.now - 30
    post.gone(comes_ - gone_at).go(286, 344, 5, floating, 4, 2)
    crab.rest(6, (-2, 0), stalk=7).hop(2, 11, (-2, 0)).to(326, 326, 5, 3, (-2, 0))
    while crab.now < thrown + len(post.frames):
        crab.pose(0, (1, 2)[crab.now // 4 % 2], (-2, 1), 4)
    crab.picks_up(flasks[0], (286, 344))
    crab.to(388, 326, 5, 3)
    crab.sets_down((338, 327))
    opened = crab.now
    crab.rest(6, (-2, 1))
    rolled, half, sheet = (once(reply, stage) for stage in range(3))
    for index in range(1, 19):  # Out of its neck, and up.
        out, up = min(1, index / 7), max(0, min(1, (index - 7) / 11))
        crab.pose(0, (0, 11) if up > 0.6 else 0, (-2 + 2 * up, 1 - 3 * up))
        aside = max(0, (up - 0.75) * 4)  # Past his eyes, and then over them.
        x, y = 352 + 22 * out - 16 * min(1, up * 3) * (1 - aside) + 14 * aside, 325 - (HELD - 1) * up
        part = once(comes_out, rolled, max(3, min(SPRITES[rolled].shape[1], round(x + 11 - 364)))) if not up else rolled
        crab.adds(at(part, x, y)).claws_at(-1, x - crab.x + 2, min(-4, y - crab.y + 3))
    crab.carries = rolled
    crab.rest(3, (0, -2), claws=3)
    crab.carries = half
    crab.rest(4, (0, -2), claws=3)
    crab.carries = sheet
    crab.rest(66, (0, -2), claws=3).rest(18, (0, -2), claws=3, stalk=5).rest(18, (0, -1), claws=3, lids=3)
    laughs = crab.now - 34
    gull = Actor(-110, 190).go(150, 130, 7, soar, 1, 2).go(780, 90, 7, soar, 1, 2)
    gull.frames[46] = gull.frames[46][0], CRY
    gull.frames[66] = gull.frames[66][0], CRY
    event.lay(laughs, gull)
    balls = [once(paper_ball, turn) for turn in range(4)]
    event.hear(crab.now, CRUNCH)
    crab.carries = half
    crab.rest(4, (0, -2), claws=3, lids=3)
    crab.carries = balls[0]
    crab.rest(5, (0, -2), claws=3, lids=3)
    gull_at = lambda frame: (gull.frames[max(0, min(frame - laughs, len(gull.frames) - 1))][0][0][1] + 20, 110)
    while gull_at(crab.now)[0] < 300:
        crab.pose(0, 3, ((gull_at(crab.now)[0] - crab.x) / 60, -2), 3, 3)
    crab.carries = None
    hurled = crab.now
    ball = Actor(388, 326 - HELD)
    for index in range(1, 31):  # And it misses.
        share = index / 30
        ball.x, ball.y = 388 - 236 * share, 326 - HELD + (28 + HELD) * share - 190 * math.sin(math.pi * share)
        ball.show(balls[index // 2 % 4])
    event.lay(hurled, ball)
    event.lay(hurled + 30, drop(152, 354, tiny, PLIP))
    crab.hop(1, 8, (-1, -2)).watch(24, gull_at, 4).rest(14, (-2, 0), lids=1)
    lifted = crab.now
    crab.picks_up(flasks[0], (338, 327))
    crab.stows().to(*D)
    event.lay(thrown, post)
    event.lay(opened, Actor(338, 327).wait(lifted - opened, [flasks[0]]))
    event.lay(0, crab)
    event.star = crab

    # A castle for a king. Somebody moves in, and then the sea does.
    event = found["moved in"] = Event()
    castles_, flags = [once(big_castle, stage) for stage in range(7)], [once(small_flag, phase) for phase in range(3)]
    place_x, place_y = 532, 331
    crab = Crab(*D).rest(8).to(470, 327, 5)
    built = []
    for stage in range(5):
        crab.dig(20, (2, 1)).rest(5, (2, -stage // 3), stalk=stage)
        built.append(crab.now)
    crab.hop(2, 11, (2, -1)).rest(8, (2, -1)).to(452, 327, 4).rest(20, (-1, 0), lids=2, claws=3)  # Isn't he good?
    pile = Actor(place_x, place_y)
    pile.gone(built[0] - 16)
    comes_up(pile, castles_[0], 16)
    for stage, until in enumerate(built[1:], 0):
        pile.wait(until - len(pile.frames), [castles_[stage]])
    flag_from = built[4] + 4
    crowns = {4: 46, 5: 31, 6: 16, 0: 8}
    small = Actor(*home)
    moves_ = crab.now - 40
    event.lay(moves_, drop(*home, tiny, PLIP))
    comes_up(small, mini(0, 0, -1), 14)
    scurries(small, 590, 330, 4)
    scurries(small, place_x, place_y + 2, 4).wait(5, [mini(0, 3, 0)])
    doorway = lambda deep: once(in_door, mini(0, 0, 0), deep)
    for index in range(15):
        small.frames.append(([at(doorway(round(index * 1.7)), place_x, place_y)], None))
    small.gone(4)
    small.y = place_y - crowns[4] - 2
    for index in range(1, 11):  # What a view!
        part = dipped(mini(0, 0, -1), small.y + 20 - index * 2, small.y)
        small.frames.append(([at(part, small.x, small.y + 20 - index * 2)] if part else [], None))
    small.wait(10, [mini(0, 0, -1)])
    up_there = moves_ + len(small.frames)
    crab.rest(max(1, up_there - crab.now - 14), (-1, 0)).rest(12, (2, -1)).rest(12, (2, -2), stalk=7)
    crab.hop(1, 10, (2, -2)).rages(26, (2, -1)).rest(14, (2, -1), lids=3)
    while moves_ + len(small.frames) < crab.now:
        small.show(mini(0, (1, 2)[len(small.frames) // 5 % 2], -1))
    waves = []
    for count, (reach, look) in enumerate(((58, (2, 1)), (84, (2, 1)), (96, (2, 1)))):
        begins = crab.now
        waves.append((begins, reach))
        event.hear(begins, WASH)
        for index in range(36):
            share = index / 35
            crab.pose(index // 3 % 2 if count and index < 9 else 0, 3 if 8 < index < 20 else 0, look, 6 if index < 24 else 2, rise=0)
            if count == 1 and index < 9:
                crab.x -= 2
            kind = (4, 5, 6)[count] if share < 0.5 else (5, 6, 0)[count]
            small.y = place_y - crowns[kind] - (2 if kind in (4, 5) else 0)
            if count < 2 or share < 0.5:
                small.show(mini(0, 3 if 0.4 < share < 0.7 else (1, 2)[index // 5 % 2], -1, 0))
    levels = []
    for begins, reach in waves:
        for index in range(36):
            levels.append((begins + index, reach * math.sin(math.pi * index / 35)))
    first = waves[0][0]
    pile.wait(first + 18 - len(pile.frames), [castles_[4]])
    pile.wait(4, [castles_[5]], sound=THUD).wait(32, [castles_[5]])
    pile.wait(4, [castles_[6]], sound=THUD).wait(32, [castles_[6]])
    pile.wait(4, [castles_[0]])
    comes_up(pile, castles_[0], 12, -1)
    sails = moves_ + len(small.frames)
    for index in range(70):  # There it goes, and it has never had so much fun.
        small.x = place_x + 2.6 * index
        small.y = place_y + min(9, index * 0.5) + 2 * math.sin(index / 5)
        part = dipped(mini(0, 1, 1), small.y, round(place_y + min(9, index * 0.5)) - 3)
        small.show(part)
    flag = Actor(place_x, 0)
    for frame in range(flag_from, sails + 70):
        index = frame - moves_
        spot = (place_x, place_y - 50)
        if frame >= first and index < len(small.frames) and small.frames[index][0]:
            number, x, y, left = small.frames[index][0][0]
            x, y = place_of(small.frames[index][0][0])
            spot = x + 12, y - 15
        elif frame >= up_there - 20:
            spot = place_x + 12, place_y - 50
        flag.frames.append(([at(flags[frame // 5 % 3], *spot)], None))
    crab.rest(10, (2, 0), stalk=5).rest(12, (2, 1), lids=1)
    crab.wave(36, (2, 0), 5, (0, 2)).rest(16, (2, 0)).rest(14, (0, 0), lids=1).to(*D)
    event.lay(0, pile)
    event.lay(flag_from, flag)
    event.lay(moves_, small)
    for frame, level in levels:
        wave = once(washes_in, round(level / 4) * 4)
        if wave is not None:
            event.lay(frame, Actor(0, 0).wait(1, [wave]))
    event.lay(0, crab)
    event.star = crab

    # A bed in the air. It looks so easy.
    event = found["hammock"] = Event()
    post_, bundle = once(net_pole), once(net_bundle)
    post_x, hook_x, hook_y = 316, 447, 240
    nets = {}  # In each frame where its far end is, how deep it hangs, and whether he's in it.
    crab = Crab(*D).rest(6).fetches(post_, bundle).to(350, 326, 5.5, 3)
    crab.sets_down((post_x, 329), (384, 328))
    stands_ = crab.now
    for index in range(16):
        crab.pose(0, (2, 0)[index // 4 % 2], (-2, -1), sound=CLICK if index % 8 == 4 else None)
    takes = crab.now
    crab.picks_up(bundle, (384, 328))
    crab.carries = None
    ties = crab.now
    for index in range(1, 27):
        share = index / 26
        crab.x = 350 + 72 * share
        rise = 20 * math.sin(math.pi * min(1, (index - 20) / 6) / 2) if index > 20 else 0
        crab.pose(1 + index // 2 % 2, (0, 11), (2, -1), rise=rise)
        end = (crab.x + 24, 326 - 42 - rise) if index < 26 else (hook_x, hook_y)
        nets[crab.now - 1] = end[0] - post_x, end[1] - hook_y, 12 + 14 * share, False
        crab.claws_at(1, 23, -38)
    full, loose = (hook_x - post_x, 0), 24

    def lies(count, sag=loose, inside=True, move=None, **more):
        """He's in it, or beside it. move: what else happens in each frame."""
        for index in range(count):
            deep = sag(index) if callable(sag) else sag
            nets[crab.now] = *full, deep, inside
            if inside:
                crab.y = hook_y + deep + 3
            if move:
                move(index)
            else:
                crab.pose(**{key: value(index) if callable(value) else value for key, value in more.items()})

    bed_x = (post_x + hook_x) / 2

    def climbs(slow=1):
        x0, y0 = crab.x, 326
        count = round(10 * slow)
        for index in range(1, count + 1):
            share = index / count
            nets[crab.now] = *full, loose if share < 0.9 else loose + 6, False
            crab.x, crab.y = x0 + (bed_x - x0) * share, y0 + (hook_y + loose + 3 - y0) * share - 24 * math.sin(math.pi * share)
            crab.pose(index % 2, 3, (0, -1))

    def turns(count, start, end, x0, y0, x1, y1, high=0, sag=lambda share: loose):
        """Round its middle, through the air."""
        for index in range(1, count + 1):
            share = index / count
            nets[crab.now] = *full, sag(share), False
            crab.x, crab.y = x0 + (x1 - x0) * share, y0 + (y1 - y0) * share * share - high * math.sin(math.pi * share)
            crab.show(once(crab_turned, index // 2 % 2, 3, round((start + (end - start) * share) / 15) * 15, True))

    swings = lambda index: loose + 5 * math.exp(-index / 6) * math.cos(index / 2)
    lies(8, inside=False, look=(0, -1))
    crab.to(bed_x + 44, 326, 4)
    for frame in range(max(nets) + 1, crab.now):
        nets[frame] = *full, loose, False
    climbs()
    lies(16, swings, look=(0, 0), claws=3, stalk=3)
    lies(8, look=lambda index: (2, 1), lids=0, stalk=4)
    turns(10, 0, -180, bed_x, hook_y + loose - 12, bed_x + 34, 313, 8)  # Out again, at the other side.
    event.hear(crab.now - 1, THUD)
    for index in range(16):
        nets[crab.now] = *full, loose, False
        crab.show(once(crab_turned, 1 + index // 2 % 2, 3, -180, True))
    turns(6, -180, -360, crab.x, 313, crab.x, 311, 10)
    crab.y = 326
    lies(10, inside=False, look=(-2, -1), lids=3)
    climbs()
    lies(12, swings, look=(0, 0), claws=3, stalk=3)
    for index in range(1, 9):  # And now it's the one on top.
        share = index / 8
        nets[crab.now] = *full, loose + 4, False
        crab.x, crab.y = bed_x + 20 * math.sin(math.pi * share), hook_y + loose - 12 + 30 * share
        crab.show(once(crab_turned, 0, 3, round(180 * share / 15) * 15, True))
    for index in range(26):
        nets[crab.now] = *full, loose + 4, False
        crab.x = bed_x + 4 * math.sin(index / 4)
        crab.show(once(crab_turned, 0, (3, 0)[index // 9 % 2], 180 + round(math.sin(index / 4)) * 15, True))
    turns(8, 180, 360, bed_x, hook_y + loose + 18, bed_x + 40, 311, 0)
    event.hear(crab.now - 1, THUD)
    crab.y = 326
    lies(16, inside=False, look=(-2, -1), lids=3)
    climbs(1.6)
    lies(14, swings, look=(0, 1), stalk=2)
    lies(10, look=(0, 0), lids=1)
    dozes = crab.now
    event.hear(dozes + 6, SNORE)
    breathes = lambda index: loose + 1.5 * math.sin(index / 7)
    lies(58, breathes, look=(0, 0), lids=2)
    hit = crab.now
    event.hear(hit, THUD)
    lies(4, lambda index: loose + 6 + index * 3, look=(0, -1), low=5)
    turns(18, 0, 720, bed_x, hook_y + loose, 232, 340, 76, lambda share: loose + 14 * math.exp(-share * 5) * math.cos(share * 16))
    event.lay(crab.now - 1, drop(232, 350, middle, SPLASH))  # That far.
    crab.x, crab.y = 232, 350
    for deep in (34, 34, 32, 28, 24, 20, 18, 16, 16, 16):
        for _ in range(2):
            crab.show(once(crab_in, deep, 0, (0, 0), 0))
    crab.swim(286, 340, 4).wade(326, 326).shake()
    crab.rest(8, (2, -2), stalk=6)
    crab.rages(24, (2, -2)).rest(10, (2, -1), lids=3)
    # It was the gull.
    fell = hit - 12
    hangs = Actor(408, 170)  # Behind the leaves, until it slips.
    for index in range(1, 13):
        hangs.y = 170 + 22 * index / 12
        hangs.show(nuts[0])
    hangs.wait(8, [nuts[0], nuts[1], nuts[0], nuts[7]], 3)
    nut = Actor(408, 192)
    for index in range(1, 13):
        share = index / 12
        nut.x, nut.y = 408 + (bed_x - 408) * share, 192 + (hook_y + loose - 30 - 192) * share * share
        nut.show(nuts[index // 2 % 8])
    for index in range(1, 15):  # Off his head, and into the sea.
        share = index / 14
        nut.x, nut.y = bed_x + 30 * share, hook_y + loose - 30 + (356 - hook_y - loose + 30) * share * share - 34 * math.sin(math.pi * share)
        nut.show(nuts[index // 2 % 8])
    event.lay(fell - 20, hangs, far=True)
    event.lay(hit + 14, drop(bed_x + 30, 356, middle, PLUNK))
    gull = Actor(810, 60).go(424, 148, 7, flap, 1)
    gull_from = fell - 34 - len(gull.frames)
    look_around(gull, "ahead", "down", "down")
    while gull_from + len(gull.frames) < hit + 10:
        gull.show(stand["down"])
    look_around(gull, "call", "ahead")
    while gull_from + len(gull.frames) < crab.now - 20:
        gull.show(stand["ahead"])
    gull.show(stand["call"], CRY)
    gull.wait(10, [stand["call"]])
    gull.go(600, 90, 7, flap, 1).go(820, 50, 8, soar, 1)
    settles(gull)
    crab.to(422, 326, 6, 0, (2, 0))
    unties = crab.now
    for frame in range(max(nets) + 1, unties):
        nets[frame] = *full, loose, False
    for index in range(1, 25):
        share = index / 24
        rise = 20 * math.cos(math.pi * index / 12) if index < 6 else 0
        crab.x = 422 - 72 * share
        crab.pose(1 + index // 2 % 2, (0, 11), (-2, 0), rise=rise, lids=1)
        crab.claws_at(1, 23, -38)
        nets[crab.now - 1] = crab.x + 24 - post_x, 326 - 42 - rise - hook_y, 26 - 14 * share, False
    crab.carries = bundle
    crab.rest(4, (-2, 0), claws=3)
    pulls = crab.now
    crab.picks_up(post_, (post_x, 329), other=bundle)
    crab.stows().to(*D)
    event.lay(stands_, Actor(post_x, 329).wait(pulls - stands_, [post_]))
    event.lay(stands_, Actor(384, 328).wait(takes - stands_, [bundle]))
    for frame, (across, down, sag, _) in sorted(nets.items()):
        event.lay(frame, Actor(post_x, hook_y).wait(1, [once(hammock, round(across), round(down), round(sag))]))
    event.lay(gull_from, gull)
    event.lay(0, crab)
    for frame, (across, down, sag, inside) in sorted(nets.items()):
        if inside:
            event.lay(frame, Actor(post_x, hook_y).wait(1, [once(hammock, round(across), round(down), round(sag), True)]))
    event.lay(fell, nut)
    event.star = crab

    for name, event in found.items():
        quicken(name, event)
    return found


# --- The file layout -----------------------------------------------------------------------------

def words(*values):
    return b"".join(struct.pack("<H", v & 0xFFFF) for v in values)


def piece(tag, body):
    return tag.encode() + b":" + struct.pack("<I", len(body)) + body


def group(tag, *pieces):
    body = b"".join(pieces)
    return tag.encode() + b":" + struct.pack("<I", len(body) | 0x80000000) + body


def packed(data):
    """Run lengths: a count and a byte to repeat, or a count of bytes to take as they are."""
    out, plain, at = bytearray(), bytearray(), 0

    def flush():
        while plain:
            part = plain[:127]
            out.append(len(part))
            out.extend(part)
            del plain[:127]

    while at < len(data):
        run = 1
        while run < 127 and at + run < len(data) and data[at + run] == data[at]:
            run += 1
        if run > 2:
            flush()
            out.extend((0x80 | run, data[at]))
        else:
            plain.extend(data[at:at + run])
        at += run
    flush()
    return b"\x01" + struct.pack("<I", len(data)) + bytes(out)


def nibbles(pictures):
    flat = np.concatenate([p.ravel() for p in pictures])
    flat = np.append(flat, 0) if len(flat) % 2 else flat
    return (flat[::2] << 4 | flat[1::2]).astype(np.uint8).tobytes()


def sheet(pictures):
    info = words(len(pictures), *[p.shape[1] for p in pictures], *[p.shape[0] for p in pictures])
    return group("BMP", piece("INF", info), piece("BIN", packed(nibbles(pictures))))


def screen(picture):
    return group("SCR", piece("DIM", words(W, H)), piece("BIN", packed(nibbles([picture]))))


def reel(sections):
    script, count = b"", 0
    for section, (event, scenery) in sections.items():
        for index, (sprites, sound) in enumerate(event.frames + [(event.frames[-1][0], None)]):
            if index == 0:
                script += words(0x1111, section)
                for slot, name in enumerate((b"THINGS.BMP\0\0", b"FIRE.BMP\0\0", b"FAR.BMP\0", b"FARFIRE.BMP\0")):
                    script += words(0x1051, slot, 0xF02F) + name
                if scenery:
                    script += words(0xF01F) + b"OCEAN00.SCR\0"
                script += words(0x1021, event.ticks)
            # The empty sprite keeps the last picture from being shown again.
            for sprite, x, y, mirrored in sprites or [(0, 0, 0, False)]:
                glows, far = sprite % FARNESS in GLOWING, sprite >= FARNESS
                listed = (FAR_GLOWING if glows else FAR) if far else GLOWING if glows else NEAR
                if listed is not GLOWING and sprite % FARNESS not in listed:
                    listed.append(sprite % FARNESS)
                number = listed.index(sprite % FARNESS)
                script += words(0xA524 if mirrored else 0xA504, x, y, number, far * 2 + glows)
            if sound:
                script += words(0xC051, sound)
            if index == len(event.frames):
                script += words(0x0110)
            script += words(0x0FF0)
            count += 1
    return piece("PAG", words(count)) + piece("TT3", packed(script)) + group("TTI", piece("TAG", words(0)))


def scene(parts, reel_name="THINGS.TTM"):
    """Each part plays its sections one after another, once, and ends."""
    script = b""
    for part, sections in parts.items():
        script += words(part, 0x1330, 1, sections[0], 0x2005, 1, sections[0], 1, 0, 0x1510)
        for before, after in zip(sections, sections[1:]):
            script += words(0x1350, 1, before, 0x2005, 1, after, 1, 0, 0x1510)
        script += words(0x1350, 1, sections[-1], 0xF010, 0xFFFF, 0x1510, 0xFFFF)
    return group("ADS", piece("RES", words(1, 1) + reel_name.encode() + b"\0"), piece("SCR", packed(script)), piece("TAG", words(0)))


# What happens in each of the engine's scenes. With it, the places where the engine has the crab before and after, if any.
# The order of the events follows how far the engine may move the island in each: some need the sea at its left.
SCENES = {
    "FISHING": {1: ("fishing", "dd"), 2: ("coconut", "dd"), 3: ("castle", "df"), 4: ("turtle at sea", "e"), 5: ("turtle", "e"),
                6: ("dive", "da"), 7: ("fishing at sea", "ee"), 8: ("bottle at sea", "ee")},
    "MISCGAG": {1: ("sailboat", "d"), 2: ("whale", "d")},
    "ACTIVITY": {1: ("dive", "e"), 4: ("nap", "ee"), 5: ("butterfly", "e"), 6: ("ride", "d"), 7: ("gull", "df"), 8: ("visitor", "ad"),
                 9: ("dive", "e"), 10: ("sailboat", "df"), 11: ("dolphins", "a"), 12: ("gull", "d")},
    "VISITOR": {1: ("ride", "aa"), 3: ("gull", "b"), 4: ("coconut", "d"), 5: ("fishing at sea", "ed"), 6: ("nap", "dd"), 7: ("dolphins", "dd")},
    "BUILDING": {1: ("castle", "fa"), 2: ("visitor", "f"), 3: ("nap", "ac"), 4: ("turtle", "a"), 5: ("cook", "dd"),
                 6: ("fireflies", "a"), 7: ("bottle", "dd"), 8: ("cook", "dd"), 9: ("shooting stars", "dd")},
    "MARY": {1: ("visitor", "ea"), 2: ("whale", "e"), 3: ("sailboat", "f"), 4: ("turtle", "e"), 5: ("bottle at sea", "")},
    "JOHNNY": {1: ("open sea", ""), 2: ("bottle", "ef"), 3: ("coconut", "ef"), 4: ("message", "ef"), 5: ("whale", "ef"), 6: ("whale at sea", "")},
    "SUZY": {1: ("open sea", ""), 2: ("whale at sea", "")},
    "WALKSTUF": {1: ("dolphins", "a"), 2: ("castle", "ed"), 3: ("jog", "de")},
}
# Where the crab is at the beginning and at the end of each event.
FROM_TO = {
    "cook": "dd", "jog": "de", "message": "ef", "nap": "ff", "dive": "ea", "coconut": "fd", "dolphins": "df", "turtle": "ea", "whale": "de", "castle": "fa", "visitor": "da", "bottle": "df",
    "gull": "df", "butterfly": "dd", "sailboat": "df", "ride": "df", "fishing": "dd", "shooting stars": "dd", "fireflies": "dd",
}
# Its own day. The engine has the same list, with what it needs to know about each, in IslandDay.swift.
DAY = ["wakes", "wash", "breakfast", "jog", "gull", "butterfly", "fishing", "dive", "coconut", "dolphins", "whale", "turtle", "nap", "castle",
       "visitor", "sailboat", "ride", "bottle", "message", "reads", "rain", "raft", "cook", "music", "sunset", "fireflies", "shooting stars", "dance", "bed",
       "fishing at sea", "bottle at sea", "turtle at sea", "finds a shell", "finds a twig", "dive with a roll", "dive flat",
       "visitor and flower", "visitor and boot", "friend", "dreams", "sleeps",
       "she looks in", "sleeps on", "up at night", "loafs", "draws", "bubbles", "juggles", "snail", "starfish",
       "blanket", "night light", "sleepwalks", "dolphins at night", "snail at night", "nut at night", "whale at night", "bubble at night",
       "finds a fan", "finds a horn", "finds a hat", "finds long hair", "finds a weight", "finds a disc", "finds the future",
       "paints", "plays", "hides", "surfs", "big fish", "fish for the gull", "fish to go",
       "mask", "weights", "finds somebody", "copied", "robbed", "airplane", "smoke signals", "telescope", "answered", "moved in", "hammock"]
STANDS = {1: "a", 2: "a", 3: "a", 4: "b", 5: "b", 6: "b", 7: "c", 8: "c", 9: "d", 10: "d", 11: "e", 12: "f", 13: "a", 14: "a", 15: "a", 16: "c"}


def cast(numbers):
    """The sections for every scene of the engine's list, with the crab's way there and back."""
    chosen = {}
    for file, parts in SCENES.items():
        chosen[file] = {}
        for part, (name, places) in parts.items():
            sections, here = [numbers[name]], FROM_TO.get(name)
            if here and places and places[0] != here[0]:
                sections.insert(0, numbers[f"{places[0]} to {here[0]}"])
            if here and len(places) > 1 and places[1] != here[1]:
                sections.append(numbers[f"{here[1]} to {places[1]}"])
            chosen[file][part] = sections
    return chosen


def walking():
    """The crab in the pictures the engine shows between scenes. It goes sideways whatever its way."""
    steps = [crab_picture(step, 0, (1, 0)) for step in (1, 2)]
    stands = {0: (1, 0), 15: (0, -1), 16: (0, 0), 17: (-1, 0), 18: (-1, -1)}
    result = []
    for number in range(36):
        picture = crab_picture(0, 0, stands[number]) if number in stands else steps[number // 2 % 2]
        # The engine puts the middle of the picture over its feet.
        result.append(picture[160:200, 165:236])
    return result


# --- The title -----------------------------------------------------------------------------------

def bend(points, steps=14):
    """A smooth line through all the points."""
    path = [np.array(p, float) for p in points]
    path = [2 * path[0] - path[1]] + path + [2 * path[-1] - path[-2]]
    line = []
    for index in range(1, len(path) - 2):
        a, b, c, d = path[index - 1:index + 3]
        for t in np.linspace(0, 1, steps, endpoint=False):
            line.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return line + [path[-2]]


# The width of each letter, and how a claw goes along it in a box from 0 to 1.
LETTERS = {
    "C": (0.80, [bend([(0.93, 0.24), (0.74, 0.06), (0.48, 0.02), (0.20, 0.18), (0.08, 0.5), (0.20, 0.82), (0.48, 0.98),
                       (0.76, 0.94), (0.96, 0.74)])]),
    "A": (0.84, [[(0.02, 1), (0.48, 0), (0.97, 1)], [(0.24, 0.66), (0.80, 0.63)]]),
    "S": (0.70, [bend([(0.90, 0.18), (0.66, 0.02), (0.36, 0.03), (0.13, 0.20), (0.26, 0.42), (0.56, 0.52), (0.86, 0.68),
                       (0.78, 0.90), (0.5, 0.98), (0.24, 0.95), (0.05, 0.78)])]),
    "T": (0.80, [[(0, 0.03), (1, 0)], [(0.5, 0.03), (0.52, 1)]]),
    "W": (1.05, [[(0, 0), (0.26, 1), (0.50, 0.28), (0.74, 1), (1, 0)]]),
    "Y": (0.82, [[(0.02, 0), (0.5, 0.5)], [(0.98, 0), (0.5, 0.5), (0.48, 1)]]),
}


def strokes_of(name, left=50, right=590, top=84, tall=128, gap=24):
    """For each letter its strokes, each a row of points 1.5 dots apart."""
    size = (right - left - gap * (len(name) - 1)) / sum(LETTERS[c][0] for c in name)
    word = []
    for index, c in enumerate(name):
        wide, y = LETTERS[c][0] * size, top + [4, -6, 5, -3, 6, -4, 3, -5][index % 8]
        letter = []
        for line in LETTERS[c][1]:
            line = [np.array((left + across * wide, y + down * tall)) for across, down in line]
            points = [line[0]]
            for a, b in zip(line, line[1:]):
                count = max(1, int(np.hypot(*(b - a)) / 1.5))
                points += [a + (b - a) * i / count for i in range(1, count + 1)]
            letter.append(points)
        word.append(letter)
        left += wide + gap
    return word


def beach():
    """The sand from above, wet where the tide comes, and the bottle on it."""
    tone_ = rough(100, 150, 40)
    picture = np.where((tone_ > 0.4) & (tone_ < 0.6), mix(WHITE, YELLOW), mix(SILVER, YELLOW)).astype(np.uint8)
    picture[tone_ >= 0.62] = YELLOW
    dice = random.Random(8)
    for _ in range(420):
        x, y = dice.randrange(W - 2), dice.randrange(330)
        picture[y, x:x + dice.choice([1, 2])] = dice.choice([BROWN, BROWN, WHITE, GRAY])
    paint(picture, YY > shoreline() - 20, mix(BROWN, YELLOW))
    paint(picture, YY > shoreline() - 6, mix(BROWN, GRAY))
    flask = SPRITES[bottle(0)]
    place = picture[298:298 + flask.shape[0], 94:94 + flask.shape[1]]
    place[flask > 0] = flask[flask > 0]
    return picture


def shoreline():
    return 358 + 34 * np.sin(XX / 118 + 0.6) + (rough(103, 70, 40)[10] - 0.5) * 46


def tide(share):
    """The edge of the sea, from 0, all the way up the beach, to 1."""
    picture = layer()
    rise = (share * 2 - 1) * 18
    edge = shoreline() + 20 + rise + 5 * np.sin(XX / 47 + rise / 9)
    drift = int(rise * 0.6)
    for depth, color in ((0, WHITE), (6, mix(CYAN, WHITE)), (15, CYAN)):
        paint(picture, YY > edge + depth, color)
    paint(picture, (YY > edge + 9) & (np.roll(rough(104, 46, 14), drift, 0) > 0.6), WHITE)
    paint(picture, YY > edge + 42, mix(CYAN, BLUE))
    paint(picture, (YY > edge + 42) & (YY < edge + 47), mix(WHITE, CYAN))
    paint(picture, (YY > edge + 50) & (np.roll(rough(105, 70, 12), drift, 0) > 0.6), mix(CYAN, WHITE))
    paint(picture, YY > edge + 86, BLUE)
    return picture


def scratched(sand_, groove):
    """The sand with a groove in it, and what came out of it heaped up beside."""
    picture = sand_.copy()
    heap = groove
    for _ in range(4):
        heap = heap | moved(heap, 1, 0) | moved(heap, -1, 0) | moved(heap, 0, 1) | moved(heap, 0, -1)
    heap &= rough(102, 12, 10) > 0.36
    paint(picture, moved(heap, 3, 4), mix(BROWN, YELLOW))
    paint(picture, heap, mix(WHITE, YELLOW))
    paint(picture, heap & ~moved(heap, 2, 2), WHITE)
    paint(picture, groove, mix(BROWN, BLACK))
    paint(picture, groove & ~moved(groove, 3, 4), BLACK)
    paint(picture, groove & ~moved(groove, -2, -2), BROWN)
    return picture


def moved(mask, right, down):
    return np.roll(mask, (down, right), (0, 1))


def crab_scratching(step, lift):
    """One claw is down in the sand. Its tip is 34 to the left of the middle and 6 below the feet."""
    picture = crab_picture(step, 0, (-1, 2))
    picture[(XX < 186) & (YY < 183)] = 0
    hand = (169 + lift * 0.5, 192 - lift)
    paint(picture, shape("line", [(188, 187), (176, 181 - lift), hand], width=3, joint="curve"), RED, BLACK)
    claw = blob([(hand[0] - 6, hand[1]), (hand[0] - 6, hand[1] + 6), (166 + lift * 0.5, 206 - lift), (hand[0] + 5, hand[1] + 7),
                 (hand[0] + 6, hand[1]), (hand[0], hand[1] - 3)])
    paint(picture, claw, ramp((XX - hand[0] + YY - hand[1] + 8) / 20, [YELLOW, ROSE, ROSE, RED]), BLACK)
    paint(picture, shape("line", [(hand[0] - 1, hand[1] + 4), (166 + lift * 0.5, 205 - lift)], width=2), BLACK)
    return picture


def flying_sand(seed):
    picture, dice = layer(), random.Random(seed)
    for _ in range(9):
        x, y = 200 + dice.gauss(-4, 9), 200 - abs(dice.gauss(0, 9))
        paint(picture, shape("rectangle", (x, y, x + 1, y + 1)), dice.choice([YELLOW, WHITE, BROWN]))
    return picture


class Title:
    """A crab writes the name in the sand. What it has written stays there.

    Each frame has the pieces that stay, the sprites in front of them and perhaps a sound.
    """

    TIP = np.array((34, -6))  # From the tip of the claw to where the crab stands.
    TIDES, TURN = 14, 50      # Stages of the tide, and frames from one wave to the next.

    def __init__(self):
        self.sprites, self.anchors, self.frames = [np.zeros((1, 1), np.uint8)], [(0, 0)], []
        self.tides = [self.add(tide(stage / (self.TIDES - 1)), 0, 0) for stage in range(self.TIDES)]
        self.at = np.array((-40.0, 236.0))
        self.clean = self.sand = beach()

    def add(self, picture, x=200, y=199):
        rows, columns = np.nonzero(picture)
        self.sprites.append(trim(picture))
        self.anchors.append((x - columns.min(), y - rows.min()))
        return len(self.sprites) - 1

    def put(self, number, x, y):
        left, top = self.anchors[number]
        return number, round(x - left), round(y - top), False

    def show(self, number, sound=None, stays=(), dust=None):
        wave_ = math.sin(len(self.frames) * 2 * math.pi / self.TURN)
        shown = [self.put(self.tides[round((wave_ + 1) / 2 * (self.TIDES - 1))], 0, 0)]
        shown += [self.put(dust, *(self.at - self.TIP))] if dust else []
        self.frames.append((list(stays), shown + [self.put(number, *self.at)], sound))

    def wait(self, count, pictures, pace=4, sound=None):
        for index in range(count):
            self.show(pictures[index // pace % len(pictures)], sound if index % (pace * 2) == 0 else None)

    def go(self, to, speed):
        start, to = self.at, np.array(to, float)
        steps = self.steps[-1 if to[0] < start[0] else 1]
        count = max(1, round(np.hypot(*(to - start)) / speed))
        for index in range(1, count + 1):
            self.at = start + (to - start) * index / count
            self.show(steps[index % 2])

    def write(self, points, groove, speed=29):
        wobble = (rough(101, 9, 9) - 0.5) * 7
        for index in range(0, len(points), speed):
            part = points[index:index + speed]
            for x, y in part:
                box = np.s_[max(0, int(y) - 13):int(y) + 14, max(0, int(x) - 13):int(x) + 14]
                groove[box] |= np.hypot(XX[box] - x, YY[box] - y) < 7.5 + wobble[box]
            before, self.sand = self.sand, scratched(self.clean, groove)
            changed = np.where(self.sand != before, self.sand, 0)
            stays = [self.put(self.add(changed, 0, 0), 0, 0)] if changed.any() else []
            self.at = part[-1] + self.TIP
            number = len(self.frames)
            self.show(self.writing[number % 2][number // 2 % 2], SCRATCH if number % 3 == 0 else None, stays, self.dust[number % 4])

    def play(self):
        self.steps = {side: [self.add(crab_picture(step, 0, (side, 0))) for step in (1, 2)] for side in (-1, 1)}
        self.writing = [[self.add(crab_scratching(step, lift)) for lift in (0, 3)] for step in (0, 1)]
        self.dust = [self.add(flying_sand(seed), 200, 199) for seed in range(4)]
        rest, cheer = self.add(crab_picture(0)), self.add(crab_picture(0, 3))
        wipe = [self.add(crab_picture(0, 2, (-1, 0))), self.add(crab_picture(0, 2))]
        proud = self.add(crab_picture(0, 0, (0, -2)))
        waves = [self.add(crab_picture(0, claws)) for claws in (1, 2)]

        word = strokes_of("CASTAWAY")
        groove = np.zeros((H, W), bool)
        self.wait(7, [rest], sound=WASH)
        self.go(word[0][0][0] + self.TIP, 20)
        self.wait(5, [rest])
        for number, letter in enumerate(word):
            for points in letter:
                self.go(points[0] + self.TIP, 38)
                self.write(points, groove)
            if number == 3:  # Hard work. It needs a break.
                self.wait(4, [rest])
                self.wait(10, wipe, 3)
        self.go((560, 300), 20)
        self.go((338, 312), 20)
        written = len(self.frames)
        self.wait(6, [proud])
        self.wait(24, waves, 4, CLICK)
        self.wait(4, [rest])
        self.wait(12, [cheer], sound=None)
        long = self.frames
        # From the second time on the name is already there.
        self.frames = []
        self.wait(6, [rest], sound=WASH)
        self.wait(24, waves, 4, CLICK)
        self.wait(4, [rest])
        self.wait(12, [cheer])
        print(f"title: {len(long) * 0.11:.1f} s, written after {written * 0.11:.1f} s, then {len(self.frames) * 0.11:.1f} s")
        return {1: ("BEACH.SCR", long), 2: ("INTRO.SCR", self.frames)}

    def reel(self, sections):
        script, count = b"", 0
        for number, (backdrop_, frames) in sections.items():
            for index, (stays, sprites, sound) in enumerate(frames):
                if index == 0:
                    script += words(0x1111, number, 0x1051, 0) + words(0xF02F) + b"TITLE.BMP\0"
                    # 6 ticks are always two updates of the engine, 0.11 s. 7 are sometimes three.
                    script += words(0xF01F) + backdrop_.encode() + b"\0" + words(0x1021, 6)
                for sprite, x, y, _ in stays:
                    script += words(0xA504, x, y, sprite, 0)
                if stays:
                    script += words(0x4204, 0, 0, W, H)
                for sprite, x, y, _ in sprites:
                    script += words(0xA504, x, y, sprite, 0)
                script += words(0xC051, sound) if sound else b""
                script += words(0x0110) if index == len(frames) - 1 else b""
                script += words(0x0FF0)
                count += 1
        return piece("PAG", words(count)) + piece("TT3", packed(script)) + group("TTI", piece("TAG", words(0)))


# --- Sounds --------------------------------------------------------------------------------------

RATE = 11025


def tone(seconds, function):
    t = np.arange(int(RATE * seconds)) / RATE
    return function(t)


def sounds():
    noise = np.random.default_rng(1)

    def hiss(t, width):
        raw = noise.uniform(-1, 1, len(t) + width)
        return np.convolve(raw, np.ones(width) / width, "valid")[:len(t)] * math.sqrt(width)

    def cry(t):
        out = np.zeros(len(t))
        for start, pitch in ((0, 1500), (0.28, 1350), (0.52, 1250)):
            local = np.clip(t - start, 0, 0.22)
            sweep = np.sin(2 * np.pi * (pitch * local + 700 * local ** 2 - 4200 * local ** 3))
            out += np.sign(sweep) * 0.3 * np.sin(np.pi * local / 0.22) + sweep * 0.5 * np.sin(np.pi * local / 0.22)
        return out

    return {
        # A dolphin comes down: a thump, the water, and drops that fall after it.
        SPLASH: tone(1.1, lambda t: np.minimum(1, t * 45) * (hiss(t, 7) * np.exp(-t * 6) * 0.3 + hiss(t, 2) * np.exp(-(t - 0.22) ** 2 * 40) * 0.07
                                                          + np.sin(2 * np.pi * (95 * t - 40 * t ** 2)) * np.exp(-t * 14) * 0.35)),
        CRY: tone(0.8, cry),
        THUD: tone(0.25, lambda t: np.sin(2 * np.pi * (190 * t - 220 * t ** 2)) * np.exp(-t * 18)),
        SPOUT: tone(1.1, lambda t: hiss(t, 3) * np.sin(np.pi * t / 1.1) ** 2 * 0.4),
        SCRATCH: tone(0.34, lambda t: hiss(t, 2) * np.sin(np.pi * t / 0.34) * (0.55 + 0.45 * np.sin(2 * np.pi * 23 * t)) * 0.3),
        CLICK: tone(0.3, lambda t: sum(np.sin(2 * np.pi * 1900 * (t - s)) * np.exp(-np.maximum(0, t - s) * 90) * (t >= s) for s in (0, 0.13)) * 0.5),
        WASH: tone(3.2, lambda t: hiss(t, 9) * np.sin(np.pi * t / 3.2) ** 2 * 0.3),
        # A fish is hardly heard.
        PLIP: tone(0.16, lambda t: np.sin(2 * np.pi * (620 * t + 2600 * t ** 2)) * np.sin(np.pi * np.minimum(1, t / 0.09)) * 0.1
                   + hiss(t, 3) * np.exp(-t * 34) * 0.05),
        # A dolphin comes out of the water.
        SWISH: tone(0.5, lambda t: hiss(t, 4) * np.sin(np.pi * t / 0.5) ** 2 * np.exp(-t * 3) * 0.16),
        # A coconut falls in.
        PLUNK: tone(0.45, lambda t: np.sin(2 * np.pi * (260 * t - 180 * t ** 2)) * np.exp(-t * 16) * 0.35 + hiss(t, 6) * np.exp(-t * 11) * 0.14),
        SNORE: tone(1.3, lambda t: hiss(t, 14) * np.sin(np.pi * t / 1.3) ** 2 * (0.6 + 0.4 * np.sin(2 * np.pi * 24 * t)) * 0.13),
        CRACKLE: tone(2.2, lambda t: (hiss(t, 5) * 0.05 + hiss(t, 2) * (noise.uniform(0, 1, len(t) // 60 + 1).repeat(60)[:len(t)] > 0.965) * 0.3) * np.sin(np.pi * t / 2.2) ** 0.5),
        CRUNCH: tone(0.3, lambda t: hiss(t, 2) * (np.sin(2 * np.pi * 31 * t) > 0.2) * np.exp(-t * 9) * 0.28),
        RAIN: tone(2.6, lambda t: hiss(t, 3) * np.sin(np.pi * t / 2.6) ** 0.6 * (0.7 + 0.3 * np.sin(2 * np.pi * 3 * t)) * 0.12),
        # Two coconut halves, struck with a claw.
        DRUM: tone(0.3, lambda t: np.sin(2 * np.pi * (240 * t - 160 * t ** 2)) * np.exp(-t * 17) * 0.4),
        TOM: tone(0.22, lambda t: np.sin(2 * np.pi * (430 * t - 260 * t ** 2)) * np.exp(-t * 22) * 0.35),
        # A few notes, for an evening together.
        TUNE: tone(2.4, lambda t: sum(np.sin(2 * np.pi * f * np.maximum(0, t - s)) * np.exp(-np.maximum(0, t - s) * 3.2) * (t >= s)
                                      for f, s in ((392, 0), (494, 0.4), (587, 0.8), (784, 1.2), (740, 1.6))) * 0.13),
        # A sea shell, blown with all he has.
        HORN: tone(1.9, lambda t: sum(np.sin(2 * np.pi * 196 * part * (t + 0.012 * np.minimum(0, t - 0.25) ** 2 * 8)) / part ** 1.3 for part in (1, 2, 3, 4, 5))
                   * np.minimum(1, t * 9) * np.minimum(1, (1.9 - t) * 4) * (1 + 0.15 * np.sin(2 * np.pi * 5 * t)) * 0.16),
        # The engine plays its chapter chime from file 0.
        0: tone(1.2, lambda t: sum(np.sin(2 * np.pi * f * np.maximum(0, t - s)) * np.exp(-np.maximum(0, t - s) * 5) * (t >= s)
                                   for f, s in ((523, 0), (659, 0.14), (784, 0.28))) * 0.3),
    }


# --- All of it -----------------------------------------------------------------------------------

def main():
    veil, deep = mix(TEAL, SILVER), mix(GRAY, NAVY)
    day = backdrop(1, WHITE, [(mix(TEAL, CYAN), 9), (veil, 16), (deep, 20)],
                   [(mix(BLUE, SILVER), 3, 150, 14, 250, 330), (mix(BLUE, NAVY), 6, 170, 18, 290, 470)], [(mix(BLUE, NAVY), 420, 24)])
    noon = backdrop(2, SILVER, [(veil, 18), (deep, 14)],
                    [(PINK, 9, 190, 20, 262, 345), (NAVY, 14, 170, 20, 285, 450)], [(NAVY, 400, 26), (mix(NAVY, BLACK), 440, 22)])
    evening = backdrop(3, YELLOW, [(mix(TEAL, YELLOW), 8), (mix(TEAL, GRAY), 18), (deep, 12)],
                       [(mix(BLUE, CYAN), 17, 160, 12, 235, 320), (NAVY, 23, 190, 24, 300, 460)], [(NAVY, 425, 24)])

    between = late(noon.copy()), dusk(evening.copy()), dawn(day.copy())
    day, evening = sunrise(day), sunset(evening)

    nothing = np.zeros((1, 1), np.uint8)
    high, low, rock = land(), shore() > 0, low_rock() > 0
    low |= high
    background = [cut(sand(), 288, 279), cut(shore(), 249, 303), cut(low_rock(), 150, 328)]
    for x, y, right in ((270, 306, 364), (364, 319, 518), (518, 303, W)):
        background += [cut(ring(high, phase, 306), x, y, right) for phase in range(3)]
    background += [cut(crown(), 365, 122), cut(np.where(crown() > 0, 0, trunk()), 442, 148), cut(shadow(), 396, 279)]
    background += [cloud(84, 34, 1, "left"), cloud(138, 52, 2, "right"), cloud(214, 80, 5, "left")]
    background += [nothing] * 12
    for x, y, right in ((233, 323, 367), (367, 356, 558), (558, 323, W)):
        background += [cut(ring(low, phase, 323), x, y, right) for phase in range(3)]
    background += [cut(ring(rock, phase, 344), 129, 340, 240) for phase in range(3)]

    found = events()
    numbers = {name: index for index, name in enumerate(found, 1)}
    sections = {numbers[name]: (event, name in ("open sea", "whale at sea")) for name, event in found.items()}

    moves = reel(sections)  # It also finds out what is far.

    title = Title()
    opening = title.play()

    entries = [
        ("JOHNCAST.PAL", group("PAL", piece("VGA", bytes(int(c[i:i + 2], 16) >> 2 for c in PALETTE for i in (0, 2, 4)) + bytes(720)))),
        ("OCEAN00.SCR", screen(day)), ("OCEAN01.SCR", screen(noon)), ("OCEAN02.SCR", screen(evening)),
        ("NIGHT.SCR", screen(night())), ("INTRO.SCR", screen(title.sand)),
        ("LATE.SCR", screen(between[0])), ("DUSK.SCR", screen(between[1])), ("DAWN.SCR", screen(between[2])),
        ("BEACH.SCR", screen(title.clean)), ("TITLE.BMP", sheet(title.sprites)), ("TITLE.TTM", title.reel(opening)),
        ("TITLE.ADS", scene({1: [1], 2: [2]}, "TITLE.TTM")),
        ("BACKGRND.BMP", sheet(background)),
        ("MRAFT.BMP", sheet([cut(driftwood(stage), 512, 266) for stage in range(1, 6)])),
        ("HOLIDAY.BMP", sheet([cut(pumpkin(), 410, 298), cut(clovers(), 333, 286), cut(fir(), 404, 267), cut(lanterns(), 361, 155)])),
        ("JOHNWALK.BMP", sheet(walking())),
        ("FIRE.BMP", sheet([SPRITES[number] for number in GLOWING])),
        ("FAR.BMP", sheet([SPRITES[number] for number in FAR])), ("FARFIRE.BMP", sheet([SPRITES[number] for number in FAR_GLOWING])),
        ("THINGS.BMP", sheet([SPRITES[number] for number in NEAR])), ("THINGS.TTM", moves),
        ("ARRIVAL.ADS", scene({1: [numbers["arrival"]]})),  # The app asks for it once the game files are there.
        ("CRAB.ADS", scene({part: [numbers[name]] for part, name in enumerate(DAY, 1)})),
        ("STAND.ADS", scene({part: [numbers["at " + place]] for part, place in STANDS.items()})),
    ]
    entries += [(f"{file}.ADS", scene(parts)) for file, parts in cast(numbers).items()]

    index, volume = b"", b""
    for name, body in entries:
        index += struct.pack("<II", len(body), len(volume))
        volume += name.encode().ljust(13, b"\0") + struct.pack("<I", len(body)) + body
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "SAMPLE.MAP").write_bytes(bytes(6) + b"RESOURCE.001\0" + words(len(entries)) + index)
    (OUT / "SAMPLE.001").write_bytes(volume)
    for number, samples in sounds().items():
        with wave.open(str(OUT / f"sound{number}.wav"), "wb") as file:
            file.setnchannels(1)
            file.setsampwidth(1)
            file.setframerate(RATE)
            file.writeframes((np.clip(samples, -1, 1) * 110 + 128).astype(np.uint8).tobytes())
    print(f"{OUT}: {len(volume) // 1024} KB")
    for name, event in [(name, found[name]) for name in DAY]:
        print(f"{name}: {len(event.frames) * event.ticks * 0.016:.0f} s")


main()
