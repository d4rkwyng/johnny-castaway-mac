#!/usr/bin/env python3
"""Draws the empty island that the iPhone and iPad app shows until someone adds the game files.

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
from PIL import Image, ImageDraw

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
    paint(picture, moon, WHITE)
    paint(picture, moon & (rough(4, 14, 12) > 0.52), mix(SILVER, WHITE))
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
        thick = height * 0.085 * np.clip(1 - share, 0, 1) * (0.4 + 1.3 * rough(seed + 20 + number, 26, 30)[number * 30])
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
    paint(picture, mound, mix(SILVER, WHITE))
    paint(picture, mound & (waves + depth * 0.4 > 0.66), YELLOW)
    paint(picture, mound & (np.abs(depth - crest - (waves - 0.5) * 0.5) < 0.13), WHITE)
    paint(picture, mound & (depth + (rough(seed + 4, 70, 9) - 0.5) * 0.7 > 0.74), mix(YELLOW, BROWN))
    paint(picture, mound & (YY > ends - 3), BROWN)
    paint(picture, mound & (YY > ends - 2), mix(BROWN, BLACK))
    paint(picture, mound & (YY < rows + 1), mix(WHITE, YELLOW))
    return picture


def grass(picture, x, y, blades):
    for lean, tall in blades:
        tip = curve((x + lean * 0.25, y), (x + lean * 0.4, y - tall), (x + lean, y - tall * 0.9), 12)
        points = [tuple(p) for p in tip] + [(p[0] - 2.2 * (1 - i / 11) - 0.3, p[1] + 0.8) for i, p in enumerate(tip)][::-1]
        paint(picture, shape("polygon", points), [mix(GREEN, LIME), GREEN, mix(GREEN, GRAY)][(lean + tall) % 3])


def sand():
    picture = dune([(290, 318), (300, 303), (338, 296), (392, 287), (448, 283), (505, 288), (548, 298), (582, 308), (588, 320),
                    (560, 331), (505, 337), (440, 341), (376, 338), (326, 335), (296, 329)], 12, 0.3)
    # A boulder with a small one beside it.
    rock = blob([(327, 307), (331, 293), (342, 285), (356, 286), (366, 295), (371, 308), (350, 313), (334, 312)])
    light = (XX - 330) / 44 + (YY - 286) / 40 + (rough(5, 12, 8) - 0.5) * 0.9
    paint(picture, rock, ramp(light * 0.62, [WHITE, SILVER, GRAY, BLACK]), mix(BLACK, GRAY))
    paint(picture, shape("line", [(347, 288), (344, 296), (350, 303)]), BLACK)
    pebble = blob([(371, 311), (373, 304), (381, 303), (386, 309), (380, 313)])
    paint(picture, pebble, ramp((XX - 371) / 16, [SILVER, GRAY, BLACK]), mix(BLACK, GRAY))
    grass(picture, 548, 306, [(-15, 13), (-9, 20), (-3, 25), (3, 23), (9, 18), (15, 11), (-5, 12), (6, 11)])
    grass(picture, 391, 291, [(-7, 8), (-2, 12), (4, 11), (8, 6)])
    for x, y in [(420, 322), (474, 330), (518, 319)]:
        paint(picture, shape("ellipse", (x, y, x + 3, y + 2)), WHITE)
        picture[y + 2, x:x + 4] = GRAY
    return picture


def shore():
    picture = dune([(250, 336), (270, 318), (300, 306), (440, 304), (584, 304), (618, 318), (631, 336), (606, 354), (540, 364),
                    (440, 368), (340, 365), (276, 355)], 21, 0.5)
    picture[YY < 303] = 0
    picture[shape("ellipse", (293, 284, 584, 338))] = 0
    return picture


def low_rock():
    picture = layer()
    rock = blob([(150, 353), (156, 337), (170, 329), (186, 332), (200, 330), (213, 343), (217, 355), (184, 360)])
    light = (XX - 152) / 80 + (YY - 330) / 44 + (rough(8, 14, 9) - 0.5)
    paint(picture, rock, ramp(light * 0.6 + 0.1, [SILVER, GRAY, GRAY, BLACK]), mix(BLACK, GRAY))
    paint(picture, rock & (YY > 349) & (rough(9, 12, 8) > 0.45), mix(GREEN, BLACK))
    return picture


def ring(box, phase, top):
    """Thin lines of surf around the front of an island, in one of three stages."""
    picture = layer()
    x0, y0, x1, y1 = box
    center_x, center_y = (x0 + x1) / 2, (y0 + y1) / 2
    angle = np.arctan2((YY - center_y) / (y1 - y0), (XX - center_x) / (x1 - x0))
    uneven = (noise(60 + phase, 70, 60) - 0.5) * 3
    for number, (grow, color) in enumerate([(1, NAVY), (3, WHITE), (6, NAVY), (9, WHITE), (13, NAVY)]):
        grow = grow + [0, 1.5, 3][phase] + uneven
        edge = np.hypot((XX - center_x) / ((x1 - x0) / 2 + grow * 1.9), (YY - center_y) / ((y1 - y0) / 2 + grow))
        line = (edge < 1) & ~((np.roll(edge, -1, 0) < 1) & (np.roll(edge, 1, 0) < 1) & (np.roll(edge, 2, 1) < 1) & (np.roll(edge, -2, 1) < 1))
        gap = np.sin(angle * (5 + number * 2) + number * 1.9 + phase * 0.8) > -0.95 + number * 0.27
        paint(picture, line & gap & (YY >= top), color)
    return picture


TRUNK = curve((468, 304), (472, 236), (520, 172))


def trunk():
    picture = layer()
    for index in range(len(TRUNK) - 1):
        (x0, y0), (x1, y1) = TRUNK[index], TRUNK[index + 1]
        width = 9.5 - index * 0.09 + (3 if index < 2 else 0)
        part = shape("polygon", [(x0 - width, y0), (x0 + width, y0), (x1 + width - 1, y1 - 1), (x1 - width + 1, y1 - 1)])
        paint(picture, part, ramp((XX - x0 + width) / (2 * width), [SILVER, SILVER, GRAY, BROWN, RED, BLACK]))
    for index in range(1, len(TRUNK) - 1, 3):
        x, y = TRUNK[index]
        width = 10 - index * 0.09
        # Each ring of bark sticks out a little over the next.
        paint(picture, shape("polygon", [(x - width, y - 1), (x + width, y + 1), (x + width - 1, y + 2)]), BLACK)
        paint(picture, shape("line", [(x - width, y - 2), (x + width * 0.2, y - 1)]), WHITE)
    for x in (-14, -5, 7, 16):
        root = shape("polygon", [(462 + x / 3, 295), (474 + x / 3, 295), (469 + x * 1.3, 309)])
        paint(picture, root, ramp((x + 20) / 40, [SILVER, GRAY, RED, BLACK]))
        paint(picture, shape("line", [(474 + x / 3, 296), (470 + x * 1.3, 308)]), BLACK)
    return picture


FRONDS = [  # tip, bend, width, light half, dark half, rib. The ones at the back come first.
    ((424, 160), (470, 122), 15, (GREEN, GRAY), (GREEN, BLACK), GREEN),
    ((604, 150), (566, 118), 15, (GREEN, GRAY), (GREEN, BLACK), GREEN),
    ((464, 230), (470, 170), 15, (GREEN, GRAY), (GRAY, BLACK), SILVER),
    ((560, 242), (562, 180), 15, (GREEN, GREEN), (GREEN, BLACK), GRAY),
    ((408, 220), (440, 134), 21, (GREEN, LIME), (GREEN, GRAY), RED),
    ((622, 222), (606, 134), 21, (GREEN, LIME), (GREEN, GREEN), YELLOW),
    ((438, 188), (478, 128), 18, (LIME, LIME), (GREEN, LIME), YELLOW),
    ((608, 184), (570, 120), 18, (LIME, LIME), (GREEN, LIME), WHITE),
    ((522, 232), (546, 158), 16, (GREEN, LIME), (GREEN, GREEN), YELLOW),
]


def crown():
    picture = layer()
    heart = (521, 166)
    dice = random.Random(6)
    for tip, bend, full, light, dark, rib in FRONDS:
        spine = curve(heart, bend, tip, 60)
        way = np.gradient(spine, axis=0)
        across = np.stack([-way[:, 1], way[:, 0]], 1) / np.hypot(*way.T)[:, None]
        if across[10:, 1].mean() > 0 or tip[1] > 225 and tip[0] < 500:
            across = -across
        for side, color in ((1, light), (-1, dark)):
            # The blade is torn into broad strips that point toward the tip.
            edge, tear = [], 0
            for index in range(60):
                share = index / 59
                width = full * math.sin(math.pi * (share * 0.9 + 0.08)) ** 0.75
                if index % 9 == 8 and dice.random() < 0.85:
                    tear = 0.62
                tear = max(0, tear - 0.13)
                ahead = min(59, index + 4)
                edge.append(tuple(spine[ahead] + across[index] * side * width * (1 - tear) * (0.75 if side > 0 else 1.1)))
            half = shape("polygon", [tuple(p) for p in spine] + edge[::-1])
            paint(picture, half, mix(*color), mix(NAVY, GREEN) if side < 0 else None)
            for index in range(10, 52, 9):
                if side < 0:
                    paint(picture, half & shape("line", [tuple(spine[index]), edge[min(59, index + 5)]]), color[1] if color[0] != color[1] else BLACK)
        for (x0, y0), (x1, y1) in zip(spine[3:-3], spine[4:-2]):
            paint(picture, shape("line", [(x0, y0), (x1, y1)]), rib)
    for x, y in [(511, 176), (529, 178), (519, 184)]:
        paint(picture, shape("ellipse", (x - 7, y - 7, x + 7, y + 7)), ramp((XX - x + YY - y + 13) / 24, [BROWN, RED, RED, BLACK]), BLACK)
        picture[y - 4:y - 2, x - 3:x] = YELLOW
    return picture


def shadow():
    """Where the crown keeps the sun off the sand. Every other dot stays sand."""
    picture = layer()
    dark = np.zeros((H, W), bool)
    for points in [[(462, 312), (505, 304), (560, 303), (536, 309)], [(462, 312), (520, 310), (572, 315), (530, 318)],
                   [(462, 311), (500, 316), (528, 327), (486, 322)], [(464, 312), (440, 317), (418, 327), (450, 323)],
                   [(464, 310), (436, 308), (410, 312), (440, 314)]]:
        dark |= blob(points)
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

def pumpkin():
    picture = layer()
    for x0, x1 in [(414, 434), (436, 456), (423, 447)]:
        paint(picture, shape("ellipse", (x0, 306, x1, 332)), ramp((XX - 412) / 48, [YELLOW, ROSE, ROSE, RED]), BLACK)
    paint(picture, shape("polygon", [(432, 306), (438, 306), (442, 299), (437, 299)]), GREEN, BLACK)
    for points in [[(424, 317), (431, 317), (428, 311)], [(439, 317), (446, 317), (442, 311)],
                   [(423, 322), (447, 322), (441, 328), (435, 325), (429, 328)]]:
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
    paint(picture, shape("rectangle", (422, 312, 428, 322)), BROWN, BLACK)
    for y, half in [(312, 19), (301, 15), (290, 11)]:
        tier = shape("polygon", [(425 - half, y), (425 + half, y), (425, y - 19)])
        paint(picture, tier, ramp((XX - 425 + half) / (2.4 * half), [LIME, GREEN, GREEN, TEAL]), BLACK)
    for x, y, color in [(415, 308, ROSE), (426, 306, YELLOW), (435, 309, CYAN), (419, 297, CYAN), (430, 295, ROSE), (424, 286, YELLOW)]:
        paint(picture, shape("ellipse", (x - 2, y - 2, x + 2, y + 2)), color, BLACK)
    paint(picture, shape("polygon", [(425, 267), (428, 273), (434, 273), (429, 277), (431, 283), (425, 279), (419, 283), (421, 277), (416, 273), (422, 273)]), YELLOW, BLACK)
    return picture


def lanterns():
    """Paper lanterns between the palm and a pole, for New Year."""
    picture = layer()
    paint(picture, shape("rectangle", (380, 206, 383, 300)), ramp(0.5, [BROWN, RED]), BLACK)
    line = curve((382, 208), (430, 262), (489, 226), 60)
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


def bottle(tilt):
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
    elif pose == "call":
        neck, head, beak = [(204, 176), (213, 178), (215, 165), (208, 165)], (212, 162), [(217, 158), (227, 151), (220, 161), (229, 160), (217, 165)]
    else:
        neck, head, beak = [(204, 176), (213, 178), (215, 165), (208, 165)], (212, 163), [(218, 161), (228, 164), (218, 166)]
    paint(picture, shape("polygon", beak), YELLOW, BLACK)
    paint(picture, shape("ellipse", (head[0] - 6, head[1] - 6, head[0] + 6, head[1] + 5)), WHITE, BLACK)
    paint(picture, shape("polygon", neck), WHITE)
    for x0, y0, x1, y1 in ((*neck[1], *neck[2]), (*neck[0], *neck[3])):
        paint(picture, shape("line", [(x0, y0), (x1, y1)]), SILVER)
    eye = {"back": -2, "preen": -2}.get(pose, 2)
    picture[head[1] - 2:head[1], head[0] + eye:head[0] + eye + 2] = BLACK
    return add(picture, 200, 200)


def crab_picture(step, claws=0, look=(0, 0)):
    """claws: 0 low, 1 one up, 2 the other up, 3 both. look: where its eyes are turned."""
    picture = layer()
    for side in (-1, 1):
        for leg in range(3):
            lift = 3 if (leg + step) % 2 else 0
            knee = (200 + side * (17 + leg * 3), 188 + leg * 2 - lift)
            foot = (knee[0] + side * (5 - leg), 199 - lift)
            for a, b in (((200 + side * 10, 190 + leg), knee), (knee, foot)):
                paint(picture, shape("line", [a, b], width=2), RED, BLACK if leg == 0 else None)
        up = 11 if claws & (1 if side > 0 else 2) else 0
        elbow, hand = (200 + side * 20, 183 - up * 0.4), (200 + side * 22, 176 - up)
        paint(picture, shape("line", [(200 + side * 12, 186), elbow, hand], width=3), RED, BLACK)
        claw = blob([(hand[0] - 6, hand[1] - 1), (hand[0] - 5, hand[1] - 8), (hand[0] + 1, hand[1] - 11), (hand[0] + 6, hand[1] - 7), (hand[0] + 6, hand[1])])
        paint(picture, claw, ramp((XX - hand[0] + YY - hand[1] + 14) / 20, [YELLOW, ROSE, ROSE, RED]), BLACK)
        paint(picture, shape("polygon", [(hand[0] - side, hand[1] - 3), (hand[0] - side * 3 - 2, hand[1] - 12), (hand[0] - side * 3 + 2, hand[1] - 12)]), BLACK)
        paint(picture, shape("line", [(200 + side * 4, 183), (200 + side * 5, 174)], width=2), RED)
    paint(picture, blob([(181, 188), (187, 180), (200, 177), (213, 180), (219, 188), (211, 195), (200, 197), (189, 195)]),
          ramp((YY - 178) / 19 + (XX - 200) / 90, [ROSE, ROSE, ROSE, RED]), BLACK)
    paint(picture, shape("line", [(190, 183), (199, 180)]), YELLOW)
    paint(picture, shape("line", [(195, 192), (205, 192)]), BLACK)
    for x, y in ((188, 187), (212, 187), (200, 185)):
        picture[y:y + 2, x:x + 2] = RED
    for side in (-1, 1):
        paint(picture, shape("ellipse", (200 + side * 5 - 3, 168, 200 + side * 5 + 3, 175)), WHITE, BLACK)
        x, y = 200 + side * 5 + look[0], 171 + look[1]
        picture[y:y + 2, x:x + 2] = BLACK
    return picture


def crab_digging(deep):
    """A crab that is still partly in the sand."""
    picture = np.roll(crab_picture(0, 3 if deep < 12 else 0), deep, 0)
    picture[199:] = 0
    dice = random.Random(deep)
    for _ in range(26):
        x, y = 200 + dice.gauss(0, 13), 199 - abs(dice.gauss(0, 3))
        paint(picture, shape("rectangle", (x, y, x + 1, y + 1)), dice.choice([YELLOW, WHITE, BROWN]))
    return add(picture, 200, 199)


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


def dolphin(angle):
    def body(draw):
        back = [tuple(p) for p in curve((14, 64), (54, 32), (98, 58), 24)]
        belly = [tuple(p) for p in curve((98, 66), (58, 66), (14, 67), 24)]
        draw.polygon([(48, 50), (66, 48), (46, 32)], fill=1)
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
    picture = layer()
    paint(picture, shape("polygon", [(190, 199), (193, 190), (201, 181), (204, 180), (204, 190), (209, 199)]), mix(GRAY, NAVY), BLACK)
    picture[199:] = 0
    for y, first, last in ((199, 172, 214), (202, 180, 208)):
        paint(picture, shape("line", [(first, y), (last, y)]) & ((XX + stage * 4) % 11 < 7), WHITE)
    return add(picture, 200, 199)


def splash(stage, size=1.0):
    picture = layer()
    dice = random.Random(stage)
    wide = (12 + stage * 8) * size
    paint(picture, shape("ellipse", (200 - wide, 196, 200 + wide, 203 + stage)) & ~shape("ellipse", (200 - wide + 4, 197, 200 + wide - 4, 201 + stage)), WHITE)
    for _ in range([5, 9, 7, 0][stage]):
        lean, high = dice.uniform(-1, 1), dice.uniform(0.5, 1) * [16, 34, 26, 0][stage] * size
        x = 200 + lean * wide * 0.8
        drop = shape("polygon", [(x - 2.5 * size, 199), (x + lean * 9 * size, 199 - high), (x + 2.5 * size, 199)])
        paint(picture, drop, dice.choice([WHITE, mix(CYAN, WHITE)]))
    for _ in range([6, 16, 18, 0][stage]):
        x, y = 200 + dice.gauss(0, wide * 0.6), 197 - abs(dice.gauss(0, [12, 26, 24, 1][stage])) * size
        paint(picture, shape("rectangle", (x, y, x + 1, y + 1)), dice.choice([WHITE, WHITE, CYAN]))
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


def coconut(turn):
    picture = layer()
    paint(picture, shape("ellipse", (193, 186, 207, 200)), ramp((XX + YY - 380) / 25, [BROWN, RED, RED, BLACK]), BLACK)
    for number in range(3):
        angle = turn * math.pi / 2 + number * 0.9
        x, y = int(200 + 4 * math.cos(angle)), int(193 + 4 * math.sin(angle))
        picture[y:y + 2, x:x + 2] = BLACK
    picture[188:190, 196:199] = YELLOW
    return add(picture, 200, 200)


def turtle(stroke, land, tucked=False):
    picture = layer()
    if land:
        for x, side in ((180, 0), (216, 1)):
            step = [(-5, 0), (3, -3)][(stroke + side) % 2]
            paint(picture, blob([(x - 5, 186), (x + 6, 186), (x + 6 + step[0], 199 + step[1]), (x - 6 + step[0], 200 + step[1])]), mix(GREEN, LIME), BLACK)
    else:
        for x, side in ((182, 0), (214, 1)):
            lift = [0, 7][(stroke + side) % 2]
            paint(picture, blob([(x - 4, 190), (x + 7, 190), (x - 4, 208 - lift), (x - 16, 206 - lift)]), mix(GREEN, LIME), BLACK)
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
    if not land:
        picture[199:] = 0
        paint(picture, shape("line", [(156, 199), (250, 199)]) & ((XX + stroke * 5) % 12 < 8), WHITE)
        paint(picture, shape("line", [(168, 202), (238, 202)]) & ((XX + stroke * 4) % 10 < 5), CYAN)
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
SPLASH, CRY, THUD, SPOUT, SCRATCH, CLICK, WASH, CHIME = 1, 2, 3, 4, 5, 6, 7, 25


class Event:
    """A row of frames. Each has the sprites to draw and perhaps a sound."""

    def __init__(self, ticks=7):
        self.ticks, self.frames = ticks, []

    def show(self, *sprites, sound=None):
        self.frames.append((list(sprites), sound))

    def lay(self, start, actor):
        """Adds what one of them does from a frame on, in front of what is there."""
        for index, (sprites, sound) in enumerate(actor.frames, start):
            while len(self.frames) <= index:
                self.frames.append(([], None))
            before, heard = self.frames[index]
            self.frames[index] = (before + sprites, heard or sound)
        return start + len(actor.frames)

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


def events():
    found = {}
    floating = [bottle(t) for t in (16, 9, 2, -6, -12, -6, 2, 9)]
    wings = [gull_flying(w) for w in range(4)]
    stand = {pose: gull_standing(pose) for pose in ("ahead", "back", "down", "preen", "call", "left foot", "right foot")}
    walk = [add(crab_picture(s), 200, 199) for s in (0, 1)]
    wave_ = [add(crab_picture(0, c), 200, 199) for c in (1, 2)]
    scare = add(crab_picture(1, 3), 200, 199)
    dig = [crab_digging(d) for d in (24, 17, 10, 4)]
    leaps = [dolphin(a) for a in (52, 42, 31, 20, 8, -4, -16, -28, -40, -52)]
    jumps = [fish(a) for a in (55, 30, 0, -30, -55)]
    fins = [fin(s) for s in (0, 1)]
    small = [splash(s, 0.55) for s in range(4)]
    large = [splash(s) for s in range(4)]
    boats = [sailboat(r) for r in (-2, -1, 0, 1)]
    boats = [boats[i] for i in (0, 1, 2, 3, 2, 1)]
    nuts = [coconut(t) for t in range(4)]
    paddle = [turtle(s, False) for s in (0, 1)]
    crawl = [turtle(s, True) for s in (0, 1)]
    tucked = turtle(0, True, True)
    risen = {(s, d): whale(s, d) for s, d in ((0, 34), (0, 22), (0, 11), (0, 4), (0, 0), (1, 0), (2, 0), (3, 0))}
    tails = [fluke(s) for s in range(5)]
    flutter = [butterfly(o) for o in (True, False)]
    trails = [star(n) for n in (8, 20, 34, 44)]
    glows = glow(2), glow(4)
    palm = [(len(SPRITES), 442, 148, False), (len(SPRITES) + 1, 365, 122, False)]
    for picture, x, y in ((trunk(), 442, 148), (crown(), 365, 122)):
        SPRITES.append(cut(picture, x, y))
        ANCHORS.append((0, 0))

    flap = [wings[i] for i in (0, 1, 2, 3, 2, 1)]
    soar = flap * 3 + [wings[1]] * 16 + flap * 2 + [wings[1]] * 22

    def emerge(crab):
        for number in dig:
            crab.wait(5, [number])
        return crab.wait(12, [walk[0]])

    def bury(crab):
        for number in dig[::-1]:
            crab.wait(4, [number])
        return crab

    def look_around(gull, *poses):
        for pose in poses:
            gull.wait({"down": 7, "call": 9, "preen": 22}.get(pose, 16), [stand[pose]], sound=CRY if pose == "call" else None)
        return gull

    def leap(event, start, x, left=False, wide=120, high=88, y=366):
        way = -1 if left else 1
        for index, number in enumerate(leaps):
            share = (index + 0.5) / len(leaps)
            jumper = Actor(x + way * wide * share, y - high * math.sin(math.pi * share) + 4, left)
            jumper.show(number)
            event.lay(start + index, jumper)
        event.lay(start, drop(x, y, large))
        event.lay(start + len(leaps) - 1, drop(x + way * wide, y, large))
        return start + len(leaps) + 6

    def drop(x, y, rings):
        water = Actor(x, y).wait(1, [rings[0]], sound=SPLASH)
        return water.wait(2, [rings[1]]).wait(2, [rings[2]]).wait(4, [rings[3]])

    def hop(event, start, x, y, left=False):
        """A small fish."""
        for index in range(10):
            share = (index + 0.5) / 10
            jumper = Actor(x + (-34 if left else 34) * share, y - 30 * math.sin(math.pi * share), left)
            jumper.show(jumps[index // 2])
            event.lay(start + index, jumper)
        event.lay(start, drop(x, y, small))
        return event.lay(start + 9, drop(x + (-34 if left else 34), y, small))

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

    # The engine can move the island 100 dots down, so whatever swims in front of it stays above 380.

    # A bottle washes up. A crab comes out of the sand for a look and walks along with it.
    event = found["bottle"] = Event()
    event.lay(0, Actor(-60, 370).go(326, 364, 2.6, floating, 3, 2.5).wait(120, floating, 5, 1.5)
              .go(476, 366, 1.6, floating, 4, 2).wait(56, floating, 5, 1.5).go(940, 370, 2.8, floating, 3, 2.5))
    crab = emerge(Actor(534, 328).gone(84))
    crab.go(388, 334, 2.2, walk).wait(24, [walk[0]]).go(348, 332, 2, walk).wait(48, wave_, 5).wait(16, [walk[0]])
    crab.go(474, 336, 1.7, walk).wait(36, wave_, 6).wait(30, [walk[0]]).go(540, 326, 2.2, walk).wait(24, wave_, 6).wait(14, [walk[0]])
    event.lay(0, bury(crab))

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
    event.lay(0, gull)
    hop(event, start - 8, 930 - start * 2.2 - 80, 372)

    # A gull lands on the boulder, has a look around, and meets the crab that lives there.
    event = found["gull"] = Event()
    gull = Actor(-60, 60).go(420, 92, 5, soar, 2, 3).go(690, 60, 5, soar, 2, 3).go(560, 110, 5, soar, 2, 2).go(349, 284, 5.4, flap, 2)
    look_around(gull, "ahead", "back", "ahead", "preen", "ahead", "call", "ahead", "back")
    gull.left = False
    look_around(gull, "ahead", "preen", "ahead")
    gull.go(402, 318, 5, flap, 2)
    feet = [stand["left foot"], stand["ahead"], stand["right foot"], stand["ahead"]]
    look_around(gull, "ahead", "down", "ahead", "down", "ahead")
    gull.go(446, 326, 1.4, feet, 3)
    look_around(gull, "down", "down", "ahead", "back")
    meeting = len(gull.frames)
    gull.go(466, 328, 1.4, feet, 3)
    look_around(gull, "down", "ahead", "ahead", "down")
    nip = len(gull.frames)
    gull.wait(6, [stand["call"]], sound=CRY).go(560, 230, 6, flap, 1).go(960, 40, 5.5, soar, 2, 3)
    event.lay(meeting, bury(emerge(Actor(512, 330)).wait(max(1, nip - meeting - 50), [walk[0]]).go(496, 330, 4, [scare]).wait(40, wave_, 4)
                            .wait(30, [walk[0]]).go(430, 332, 2.2, walk).wait(24, [walk[0]])))
    event.lay(0, gull)

    # Two crabs, and a butterfly that neither of them can catch.
    event = found["crabs"] = Event()
    fly, points = Actor(-40, 200), [(300, 250), (350, 276), (410, 256), (460, 288), (440, 262), (500, 276), (548, 280)]
    for x, y in points:
        fly.go(x, y, 2.6, flutter, 1, 5, 8)
    fly.wait(70, flutter, 7).go(520, 250, 2, flutter, 1, 5).go(430, 276, 2.4, flutter, 1, 5, 8).go(395, 278, 2, flutter, 1, 3).wait(54, flutter, 7).go(-40, 120, 3.4, flutter, 1, 6)
    first = emerge(Actor(360, 330).gone(60)).go(424, 330, 2, walk).wait(36, [walk[0]]).go(538, 324, 2.2, walk).wait(50, wave_, 4).wait(10, [walk[0]])
    first.go(410, 326, 2.4, walk).wait(48, wave_, 4).wait(30, [walk[0]]).go(368, 332, 2, walk)
    second = emerge(Actor(500, 334).gone(130)).go(560, 324, 1.8, walk).wait(60, [walk[0]]).go(470, 334, 2.2, walk).wait(40, wave_, 7).wait(24, [walk[0]])
    second.go(520, 332, 2, walk)
    event.lay(0, bury(first))
    event.lay(0, bury(second))
    event.lay(0, fly)

    # Dolphins: fins first, then leaps, and back again.
    event = found["dolphins"] = Event()
    for delay, y in ((0, 362), (22, 372), (40, 366)):
        event.lay(delay, Actor(-40, y).go(300, y, 3.4, fins, 3).gone(1))
    start = 112
    for x in (300, 480, 660):
        leap(event, start + 6, x - 60, y=372)
        start = leap(event, start, x) + 16
    for delay, y in ((0, 370), (18, 362)):
        event.lay(start + 20 + delay, Actor(940, y).go(560, y, 3.6, fins, 3))
    hop(event, start + 8, 330, 372)
    hop(event, start + 44, 520, 374, True)
    hop(event, start + 58, 470, 368, True)
    start += 118
    for x in (560, 390, 220, 50):
        leap(event, start + 9, x + 70, True, 110, 74, 372)
        start = leap(event, start, x, True) + 18
    event.lay(start + 10, Actor(300, 368).go(200, 369, 2, fins, 3).go(-60, 370, 3, fins, 3))

    # A sailboat goes by far away, and a gull leaves it for a rest on the island.
    event = found["sailboat"] = Event(8)
    event.lay(0, Actor(-80, HORIZON + 26).go(960, HORIZON + 26, 2.1, boats, 5))
    gull = Actor(-90, 130).go(250, 118, 2.3, soar, 2, 3).go(300, 150, 3, soar, 2, 2)
    event.lay(0, gull)
    event.behind(*palm)
    rest = Actor(300, 150).go(349, 284, 3.6, flap, 2)
    rest.left = False
    look_around(rest, "ahead", "ahead", "back", "ahead", "preen", "preen", "ahead", "call", "ahead", "back", "ahead", "ahead")
    rest.go(420, 200, 5, flap, 1).go(700, 100, 5, soar, 2, 3).go(960, 90, 5, soar, 2, 3)
    event.lay(len(gull.frames), rest)

    # A crab under the palm, and what falls from it.
    event = found["coconut"] = Event()
    crab = emerge(Actor(380, 330)).go(452, 330, 2, walk).wait(26, [walk[0]]).go(520, 326, 1.8, walk).wait(44, [walk[0]]).wait(20, wave_, 5).wait(24, [walk[0]])
    crab.go(492, 328, 1.8, walk).wait(20, [walk[0]])
    fall = len(crab.frames)
    crab.wait(12, [scare]).go(396, 332, 5, walk, 1).wait(46, [scare, walk[0]], 14).wait(30, [walk[0]])
    crab.go(500, 332, 1.8, walk).wait(34, [walk[0]]).go(566, 326, 1.8, walk).wait(40, wave_, 6).wait(40, [walk[0]]).go(470, 332, 2, walk)
    event.lay(0, bury(crab))
    # It wobbles first.
    hanging = Actor(529, 194).wait(fall - 60, [nuts[0]]).wait(60, [nuts[0], nuts[1], nuts[0], nuts[3]], 4)
    for index in range(1, 9):
        hanging.y = 194 + 126 * (index / 8) ** 2
        hanging.show(nuts[index // 2 % 4], THUD if index == 8 else None)
    hanging.go(546, 322, 2.4, nuts, 2, arc=22).wait(1, nuts, sound=THUD).go(558, 324, 1.8, nuts, 3, arc=8)
    hanging.wait(96, [nuts[2]]).go(606, 342, 1.1, nuts, 5)
    event.lay(0, hanging)
    sea = event.lay(len(hanging.frames), drop(614, 352, small)) - 5
    event.lay(sea, Actor(616, 354).wait(60, nuts, 12, 1.5).go(940, 368, 2.4, nuts, 10, 2))

    # A turtle comes ashore for a nap.
    event = found["turtle"] = Event(8)
    turtle_ = Actor(940, 370).go(610, 366, 2.4, paddle, 6, 1.5).go(540, 356, 1.4, paddle, 6)
    turtle_.go(452, 332, 0.9, crawl, 7).wait(30, [crawl[0]]).go(430, 330, 0.8, crawl, 7).wait(20, [crawl[0]]).wait(90, [tucked])
    turtle_.wait(24, [crawl[0]]).wait(14, [crawl[1]]).go(360, 350, 0.9, crawl, 7).go(300, 366, 1.4, paddle, 6).go(-70, 370, 2, paddle, 6, 1.5)
    event.lay(0, Actor(-60, 70).go(470, 96, 4, soar, 2, 3).go(960, 40, 4, soar, 2, 3))
    asleep = 138 + 54 + 98 + 30 + 28 + 20
    event.lay(asleep - 40, bury(emerge(Actor(520, 334)).go(478, 338, 1.8, walk).wait(30, [walk[0]]).wait(24, wave_, 6).wait(14, [walk[0]]).go(540, 330, 2.4, walk)))
    event.lay(0, turtle_)

    # A whale between the horizon and the island.
    event = found["whale"] = Event(8)
    first = surface(Actor(150, 270), 2).gone(40)
    first.x = 400
    event.lay(10, surface(first, 2))
    event.lay(230, Actor(-60, 80).go(500, 60, 4.4, soar, 2, 3).go(960, 100, 4.4, soar, 2, 3))
    event.behind(*palm)

    # These have open water at the front, whatever the island does.
    event = found["bottle at sea"] = Event()
    event.lay(0, Actor(-60, 408).go(420, 404, 2, floating, 4, 2.5).wait(40, floating, 5, 2).go(710, 410, 1.8, floating, 4, 2.5))
    for start, x, left in ((90, 330, True), (150, 260, False), (164, 380, False), (290, 520, True), (302, 470, True), (400, 540, False)):
        hop(event, start, x, 430, left)
    event = found["turtle at sea"] = Event(8)
    event.lay(0, Actor(720, 410).go(300, 404, 1.6, paddle, 6, 1.5).wait(30, paddle, 12, 1.5).go(-70, 410, 1.8, paddle, 6, 1.5))
    event.lay(90, Actor(-40, 434).go(700, 436, 3, fins, 3))
    event.lay(112, Actor(-40, 446).go(700, 444, 3, fins, 3))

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

    # At night.
    event = found["shooting stars"] = Event()
    for start, x, y in ((30, 20, 76), (78, 420, 70), (120, 260, 84), (132, 330, 66), (196, 80, 80), (250, 460, 74), (262, 0, 68), (318, 210, 82), (356, 380, 72), (366, 480, 66)):
        streak = Actor(x, y)
        for index in range(16):
            streak.x, streak.y = x + index * 16, y + index * 4
            streak.show(trails[min(3, index // 2, max(0, (15 - index) // 2))])
        event.lay(start, streak)
    event.lay(396, Actor(0, 0).gone(30))
    event.behind(*palm)
    event.lay(20, bury(emerge(Actor(400, 332)).go(446, 332, 1.8, walk).wait(90, [walk[0]]).wait(24, wave_, 6).wait(50, [walk[0]]).go(500, 332, 1.8, walk)
                       .wait(60, [walk[0]]).wait(24, wave_, 6).wait(20, [walk[0]])))

    event = found["fireflies"] = Event()
    event.lay(110, bury(emerge(Actor(520, 332)).go(470, 334, 1.8, walk).wait(60, wave_, 9).wait(20, [walk[0]]).go(410, 332, 1.8, walk).wait(60, wave_, 9).wait(20, [walk[0]])))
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
    for number, (event, scenery) in sections.items():
        for index, (sprites, sound) in enumerate(event.frames + [([], None)]):
            if index == 0:
                script += words(0x1111, number, 0x1051, 0) + words(0xF02F) + b"THINGS.BMP\0\0"
                if scenery:
                    script += words(0xF01F) + b"OCEAN00.SCR\0"
                script += words(0x1021, event.ticks)
            # The empty sprite keeps the last picture from being shown again.
            for sprite, x, y, mirrored in sprites or [(0, 0, 0, False)]:
                script += words(0xA524 if mirrored else 0xA504, x, y, sprite, 0)
            if sound:
                script += words(0xC051, sound)
            if index == len(event.frames):
                script += words(0x0110)
            script += words(0x0FF0)
            count += 1
    return piece("PAG", words(count)) + piece("TT3", packed(script)) + group("TTI", piece("TAG", words(0)))


def scene(parts, reel_name="THINGS.TTM"):
    """Each part plays one section once and ends."""
    script = b""
    for part, section in parts.items():
        script += words(part, 0x1330, 1, section, 0x2005, 1, section, 1, 0, 0x1510)
        script += words(0x1350, 1, section, 0xF010, 0xFFFF, 0x1510, 0xFFFF)
    return group("ADS", piece("RES", words(1, 1) + reel_name.encode() + b"\0"), piece("SCR", packed(script)), piece("TAG", words(0)))


# What the engine calls each scene, and what happens in it here.
OPEN_SEA = {("JOHNNY", 1), ("JOHNNY", 6), ("SUZY", 1), ("SUZY", 2)}
DAYLIGHT = {("MISCGAG", 1), ("ACTIVITY", 12), ("ACTIVITY", 10), ("ACTIVITY", 6), ("ACTIVITY", 7), ("VISITOR", 1),
            ("VISITOR", 3), ("MARY", 3), ("WALKSTUF", 1)}
# The engine draws these for an island on the left, and doesn't move them with it.
AT_SEA = {("FISHING", 4), ("FISHING", 7), ("FISHING", 8), ("VISITOR", 5), ("MARY", 5)}
NIGHT = {("BUILDING", 9), ("BUILDING", 8), ("BUILDING", 6)}
SCENES = {
    "FISHING": range(1, 9), "MISCGAG": (1, 2), "ACTIVITY": (1, 4, 5, 6, 7, 8, 9, 10, 11, 12), "VISITOR": (1, 3, 4, 5, 6, 7),
    "BUILDING": range(1, 10), "MARY": range(1, 6), "JOHNNY": range(1, 7), "SUZY": (1, 2), "WALKSTUF": (1, 2, 3),
}
ANY_TIME = ["bottle", "coconut", "dolphins", "turtle", "crabs", "whale"]
BY_DAY = ["gull", "sailboat", "ride"]
BY_NIGHT = ["shooting stars", "fireflies"]


def cast(names):
    """Gives every scene of the engine's list one of the events, evenly."""
    turn = {"any": 0, "day": 0, "night": 0, "open": 0, "sea": 0}

    def next_of(kind, choices):
        turn[kind] += 1
        return choices[(turn[kind] - 1) % len(choices)]

    chosen = {}
    for file, parts in SCENES.items():
        chosen[file] = {}
        for part in parts:
            if (file, part) in OPEN_SEA:
                name = next_of("open", ["open sea", "whale at sea"])
            elif (file, part) in AT_SEA:
                name = next_of("sea", ["bottle at sea", "turtle at sea"])
            elif (file, part) in DAYLIGHT:
                name = next_of("day", BY_DAY)
            elif (file, part) in NIGHT:
                name = next_of("night", BY_NIGHT)
            else:
                name = next_of("any", ANY_TIME)
            chosen[file][part] = names[name]
    return chosen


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
        self.steps = {side: [self.add(crab_picture(step, 0, (side, 0))) for step in (0, 1)] for side in (-1, 1)}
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
        SPLASH: tone(0.7, lambda t: hiss(t, 5) * np.exp(-t * 7) * np.minimum(1, t * 60) * 0.6),
        CRY: tone(0.8, cry),
        THUD: tone(0.25, lambda t: np.sin(2 * np.pi * (190 * t - 220 * t ** 2)) * np.exp(-t * 18)),
        SPOUT: tone(1.1, lambda t: hiss(t, 3) * np.sin(np.pi * t / 1.1) ** 2 * 0.4),
        SCRATCH: tone(0.34, lambda t: hiss(t, 2) * np.sin(np.pi * t / 0.34) * (0.55 + 0.45 * np.sin(2 * np.pi * 23 * t)) * 0.3),
        CLICK: tone(0.3, lambda t: sum(np.sin(2 * np.pi * 1900 * (t - s)) * np.exp(-np.maximum(0, t - s) * 90) * (t >= s) for s in (0, 0.13)) * 0.5),
        WASH: tone(3.2, lambda t: hiss(t, 9) * np.sin(np.pi * t / 3.2) ** 2 * 0.3),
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

    nothing = np.zeros((1, 1), np.uint8)
    high, low = (288, 281, 588, 341), (248, 292, 632, 370)
    background = [cut(sand(), 288, 279), cut(shore(), 249, 303), cut(low_rock(), 150, 328)]
    for x, y, right in ((270, 306, 364), (364, 319, 518), (518, 303, W)):
        background += [cut(ring(high, phase, 306), x, y, right) for phase in range(3)]
    background += [cut(crown(), 365, 122), cut(trunk(), 442, 148), cut(shadow(), 396, 279)]
    background += [cloud(84, 34, 1, "left"), cloud(138, 52, 2, "right"), cloud(214, 80, 5, "left")]
    background += [nothing] * 12
    for x, y, right in ((233, 323, 367), (367, 356, 558), (558, 323, W)):
        background += [cut(ring(low, phase, 323), x, y, right) for phase in range(3)]
    background += [cut(ring((146, 338, 220, 362), phase, 344), 129, 340, 240) for phase in range(3)]

    found = events()
    numbers = {name: index for index, name in enumerate(found, 1)}
    pause = Event(40)
    pause.show()
    sections = {numbers[name]: (event, name in ("open sea", "whale at sea")) for name, event in found.items()}
    sections[99] = (pause, False)

    title = Title()
    opening = title.play()

    entries = [
        ("JOHNCAST.PAL", group("PAL", piece("VGA", bytes(int(c[i:i + 2], 16) >> 2 for c in PALETTE for i in (0, 2, 4)) + bytes(720)))),
        ("OCEAN00.SCR", screen(day)), ("OCEAN01.SCR", screen(noon)), ("OCEAN02.SCR", screen(evening)),
        ("NIGHT.SCR", screen(night())), ("INTRO.SCR", screen(title.sand)),
        ("BEACH.SCR", screen(title.clean)), ("TITLE.BMP", sheet(title.sprites)), ("TITLE.TTM", title.reel(opening)),
        ("TITLE.ADS", scene({1: 1, 2: 2}, "TITLE.TTM")),
        ("BACKGRND.BMP", sheet(background)),
        ("MRAFT.BMP", sheet([cut(driftwood(stage), 512, 266) for stage in range(1, 6)])),
        ("HOLIDAY.BMP", sheet([cut(pumpkin(), 410, 298), cut(clovers(), 333, 286), cut(fir(), 404, 267), cut(lanterns(), 361, 155)])),
        ("JOHNWALK.BMP", sheet([nothing] * 36)),  # Nobody lives here.
        ("THINGS.BMP", sheet(SPRITES)), ("THINGS.TTM", reel(sections)),
        ("STAND.ADS", scene({part: 99 for part in range(1, 17)})),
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
    for name, event in found.items():
        print(f"{name}: {len(event.frames) * event.ticks * 0.016:.0f} s")


main()
