#!/usr/bin/env python3
"""Draws the empty island that the iPhone and iPad app shows until someone adds the game files.

    python3 Scripts/make-sample.py [output folder]      (needs Pillow and NumPy)

Writes SAMPLE.MAP and SAMPLE.001, in the layout that the engine reads, and a few sounds. By
default they go to ios/JohnnyCastaway/Sample. Everything in them is drawn and computed here.
Nothing is copied or traced from the 1992 screensaver, and its castaway isn't in it.

The engine decides where the island, the waves and the decorations go and when each scene plays.
So the pictures below are drawn at their place in the full 640 x 480 picture and cut out there.
"""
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

# The 16 standard EGA colors. 0 is see-through, and the engine wants black at 5.
NAVY, GREEN, TEAL, RED, BLACK, BROWN, SILVER, GRAY = range(1, 9)
BLUE, LIME, CYAN, ROSE, PINK, YELLOW, WHITE = range(9, 16)
PALETTE = ["FF55FF", "0000AA", "00AA00", "00AAAA", "AA0000", "000000", "AA5500", "AAAAAA", "555555",
           "5555FF", "55FF55", "55FFFF", "FF5555", "FF55FF", "FFFF55", "FFFFFF"]

YY, XX = np.mgrid[0:H, 0:W]
BAYER = np.array([[0, 2], [3, 1]])[YY % 2, XX % 2]


# --- Drawing -------------------------------------------------------------------------------------

def layer():
    return np.zeros((H, W), np.uint8)


def ramp(value, colors):
    """Shades 0 to 1 along a row of colors, with dot patterns in between."""
    steps = (len(colors) - 1) * 4
    level = np.clip(np.round(np.broadcast_to(value, (H, W)) * steps), 0, steps).astype(int)
    index = level // 4 + (level % 4 > BAYER)
    return np.array(colors, np.uint8)[np.minimum(index, len(colors) - 1)]


def shape(kind, points, **options):
    picture = Image.new("L", (W, H))
    getattr(ImageDraw.Draw(picture), kind)(points, fill=1, **options)
    return np.array(picture, bool)


def paint(target, mask, color, outline=None):
    if outline is not None:
        wide = mask.copy()
        wide[1:] |= mask[:-1]
        wide[:-1] |= mask[1:]
        wide[:, 1:] |= mask[:, :-1]
        wide[:, :-1] |= mask[:, 1:]
        target[wide] = outline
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

HORIZON = 212


def backdrop(sky, sea, seed, glints):
    dice = random.Random(seed)
    picture = ramp(YY / HORIZON, sky)
    water = ramp((YY - HORIZON) / (H - HORIZON), sea)
    picture[HORIZON:] = water[HORIZON:]
    # Long, thin swells, wider and further apart toward the front.
    y = HORIZON + 3
    while y < H:
        near = (y - HORIZON) / (H - HORIZON)
        for _ in range(dice.randint(3, 6)):
            x, length = dice.randint(-30, W), int(12 + dice.random() * (30 + 90 * near))
            for row in range(1 + int(near * 2.2)):
                inset = row * dice.randint(3, 8)
                a, b = max(0, x + inset), min(W, x + length - inset)
                if y + row < H and b > a:
                    picture[y + row, a:b] = glints[0] if row == 0 else glints[1]
        y += 5 + int(near * 13)
    return picture


def night():
    dice = random.Random(9)
    picture = backdrop([BLACK, NAVY, NAVY], [NAVY, NAVY, BLACK], 4, (BLUE, NAVY))
    for _ in range(110):
        x, y = dice.randrange(W), dice.randrange(HORIZON - 12)
        picture[y, x] = dice.choice([WHITE, SILVER, CYAN])
        if dice.random() < 0.09:
            picture[y, max(0, x - 1):x + 2] = WHITE
            picture[max(0, y - 1):y + 2, x] = WHITE
    moon = shape("ellipse", (86, 36, 134, 84)) & ~shape("ellipse", (102, 28, 148, 74))
    paint(picture, moon, ramp((XX - 84) / 40, [WHITE, YELLOW]))
    for y in range(HORIZON + 4, H - 30, 5):
        spread = 4 + (y - HORIZON) // 9
        for _ in range(3):
            x = 108 + dice.randint(-spread, spread)
            picture[y:y + 2, x - spread // 2:x + spread // 2] = dice.choice([WHITE, SILVER, YELLOW])
    return picture


LETTERS = {
    "A": "01110 10001 10001 11111 10001 10001 10001", "C": "01111 10000 10000 10000 10000 10000 01111",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
    "W": "10001 10001 10001 10101 10101 11011 10001", "Y": "10001 10001 01010 00100 00100 00100 00100",
}


def lettering(text, scale):
    rows = [" ".join(LETTERS[c].split()[row] for c in text).replace(" ", "0") for row in range(7)]
    small = np.array([[c == "1" for c in row] for row in rows])
    return small.repeat(scale, 0).repeat(scale, 1)


def intro(sea):
    picture = sea.copy()
    text = lettering("CASTAWAY", 10)
    top, left = 92, (W - text.shape[1]) // 2
    mask = np.zeros((H, W), bool)
    mask[top:top + text.shape[0], left:left + text.shape[1]] = text
    paint(picture, np.roll(mask, (4, 4), (0, 1)), NAVY)
    paint(picture, mask, ramp((YY - top) / 70, [WHITE, YELLOW, ROSE]), BLACK)
    return picture


# --- The island ----------------------------------------------------------------------------------

def sand(low=False):
    picture = layer()
    points = []
    for step in range(121):
        angle = step / 120 * 2 * math.pi
        bump = 3 * math.sin(5 * angle + 1) + 2 * math.sin(9 * angle)
        high = 30 if math.sin(angle) < 0 else 23
        points.append((438 + (147 + bump) * math.cos(angle), 313 + high * math.sin(angle) + bump / 4))
    mound = shape("polygon", points)
    light = 0.12 + (YY - 284) / 62 + (XX - 400) / 420 + np.sin(XX / 17 + YY / 5) * 0.05
    paint(picture, mound, ramp(light, [WHITE, YELLOW, YELLOW, BROWN]), BLACK)
    wet = mound & ~np.roll(mound, -5, 0)
    paint(picture, wet & (YY > 316), ramp(0.6, [YELLOW, BROWN]))
    dice = random.Random(3)
    for _ in range(60):
        x, y = dice.randint(300, 575), dice.randint(292, 330)
        if mound[y, x]:
            picture[y, x] = BROWN
    # A boulder and some beach grass.
    rock = shape("polygon", [(330, 306), (336, 293), (349, 287), (362, 291), (370, 303), (366, 310), (338, 311)])
    paint(picture, rock, ramp((XX - 330) / 60 + (YY - 288) / 60, [WHITE, SILVER, GRAY]), BLACK)
    for x, lean, tall in [(545, -6, 17), (549, -1, 22), (553, 4, 19), (558, 9, 13), (541, -11, 11)]:
        blade = shape("polygon", [(x - 2, 305), (x + 2, 305), (x + lean, 305 - tall)])
        paint(picture, blade, LIME if x % 2 else GREEN, BLACK)
    return picture


def shore():
    picture = layer()
    outer = shape("ellipse", (252, 296, 628, 366)) & (YY >= 303)
    paint(picture, outer, ramp(0.35 + (YY - 303) / 130 + np.sin(XX / 23) * 0.06, [YELLOW, YELLOW, BROWN]), BLACK)
    inner = shape("ellipse", (293, 284, 584, 338))
    picture[inner] = 0
    return picture


def low_rock():
    picture = layer()
    rock = shape("polygon", [(152, 350), (160, 336), (176, 329), (196, 332), (208, 343), (214, 352), (184, 358)])
    paint(picture, rock, ramp((XX - 152) / 90 + (YY - 330) / 50, [SILVER, GRAY, GRAY, BLACK]), BLACK)
    weed = shape("polygon", [(166, 342), (178, 340), (174, 356), (164, 352)])
    paint(picture, weed, ramp(0.5, [GREEN, TEAL]))
    return picture


def ring(box, phase, top):
    """Surf along the front of an island, in one of three stages."""
    picture = layer()
    x0, y0, x1, y1 = box
    center_x, center_y = (x0 + x1) / 2, (y0 + y1) / 2
    angle = np.arctan2((YY - center_y) / (y1 - y0), (XX - center_x) / (x1 - x0))
    for number, (grow, color) in enumerate([(0, WHITE), (6, CYAN), (12, BLUE)]):
        grow += [0, 2, 4][phase]
        edge = np.hypot((XX - center_x) / ((x1 - x0) / 2 + grow * 1.7), (YY - center_y) / ((y1 - y0) / 2 + grow))
        ripple = np.sin(angle * (23 - number * 5) + phase * 2.1 + number)
        band = np.abs(edge - 1 - ripple * 0.012) < (0.028 if number == 0 else 0.017)
        paint(picture, band & (ripple > -0.75 + number * 0.35) & (YY >= top), color)
    return picture


TRUNK = curve((468, 303), (474, 235), (522, 172))


def trunk():
    picture = layer()
    for index in range(len(TRUNK) - 1):
        (x0, y0), (x1, y1) = TRUNK[index], TRUNK[index + 1]
        width = 11 - index * 0.13
        ring_ = shape("polygon", [(x0 - width, y0), (x0 + width, y0), (x1 + width - 1, y1 - 1), (x1 - width + 1, y1 - 1)])
        paint(picture, ring_, ramp((XX - x0 + width) / (2.2 * width), [YELLOW, BROWN, BROWN, RED, BLACK]))
        if index % 4 == 0:
            line = shape("polygon", [(x0 - width - 1, y0), (x0 + width + 1, y0 - 2), (x0 + width + 1, y0), (x0 - width - 1, y0 + 2)])
            paint(picture, line, BLACK)
    body = picture > 0
    outlined = layer()
    paint(outlined, body, picture, BLACK)
    # Roots, spread out in the sand.
    for x in (-15, -5, 7, 17):
        root = shape("polygon", [(464 + x / 3, 292), (474 + x / 3, 292), (469 + x * 1.35, 307)])
        paint(outlined, root, ramp((x + 22) / 44, [BROWN, BROWN, RED]), BLACK)
    return outlined


FRONDS = [  # tip, bend
    ((408, 222), (452, 128)), ((430, 176), (468, 124)), ((452, 136), (490, 128)), ((622, 226), (590, 126)),
    ((628, 178), (578, 118)), ((594, 132), (558, 126)), ((470, 236), (482, 152)), ((566, 240), (562, 152)),
]


def crown():
    picture = layer()
    heart = (522, 170)
    for number, (tip, bend) in enumerate(FRONDS):
        spine = curve(heart, bend, tip, 26)
        above, below = [], []
        for index, (x, y) in enumerate(spine):
            share = index / 25
            width = 15 * math.sin(math.pi * min(1, share * 0.93 + 0.07)) ** 0.7
            notch = 0.55 if index % 3 == 2 else 1
            above.append((x, y - width * 0.45))
            below.append((x + (3 if tip[0] > heart[0] else -3), y + width * notch * 1.15))
        leaf = shape("polygon", above + below[::-1])
        shade = np.clip((YY - np.interp(XX, *zip(*sorted(map(tuple, spine))))) / 22 + 0.35, 0, 1)
        paint(picture, leaf, ramp(shade, [YELLOW, LIME, GREEN, GREEN, TEAL] if number < 6 else [LIME, GREEN, TEAL, BLACK]), BLACK)
        for (x0, y0), (x1, y1) in zip(spine[2:], spine[3:]):
            paint(picture, shape("line", [(x0, y0), (x1, y1)]), BLACK)
    for x, y in [(512, 176), (529, 180), (520, 187)]:
        paint(picture, shape("ellipse", (x - 7, y - 7, x + 7, y + 7)),
              ramp((XX - x + YY - y + 12) / 24, [YELLOW, BROWN, BROWN, BLACK]), BLACK)
    return picture


def shadow():
    """Where the crown keeps the sun off the sand. Every other dot stays sand."""
    picture = layer()
    blob = np.zeros((H, W), bool)
    for box in [(478, 306, 560, 320), (500, 301, 575, 314), (466, 312, 530, 325)]:
        blob |= shape("ellipse", box)
    picture[blob & ((XX + YY) % 2 == 0)] = BROWN
    return picture


def cloud(width, height, seed):
    dice = random.Random(seed)
    puffs = np.zeros((H, W), bool)
    for index in range(7):
        x = 100 + width * (index + 0.5) / 7
        tall = height * (0.45 + 0.5 * math.sin(math.pi * (index + 0.5) / 7)) * (0.85 + 0.3 * dice.random())
        wide = width / 5.2
        puffs |= shape("ellipse", (x - wide / 2 - 4, 100 + height - tall, x + wide / 2 + 4, 100 + height + tall * 0.4))
    puffs &= YY < 100 + height * 0.92
    picture = layer()
    paint(picture, puffs, ramp((YY - 100) / height - 0.25, [WHITE, WHITE, SILVER]))
    return trim(picture)


def driftwood(stage):
    """A pile of driftwood on the shore. It grows as the days go by."""
    picture = layer()
    logs = [(568, 318, 634, 326), (578, 310, 628, 318), (563, 325, 622, 334), (584, 302, 640, 311), (590, 294, 622, 303)]
    for x0, y0, x1, y1 in logs[:stage]:
        log = shape("rounded_rectangle", (x0, y0, x1, y1), radius=4)
        paint(picture, log, ramp((YY - y0) / (y1 - y0), [YELLOW, BROWN, BROWN, RED]), BLACK)
        paint(picture, shape("ellipse", (x0, y0, x0 + 6, y1)), YELLOW, BLACK)
        paint(picture, shape("ellipse", (x0 + 2, y0 + 3, x0 + 4, y1 - 3)), BROWN)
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


# --- Things that happen --------------------------------------------------------------------------

SPRITES = [np.zeros((1, 1), np.uint8)]  # 0 is empty


def add(picture, trimmed=True):
    SPRITES.append(trim(picture) if trimmed else picture)
    return len(SPRITES) - 1


def bottle(tilt):
    picture = layer()
    glass = Image.new("L", (60, 60))
    draw = ImageDraw.Draw(glass)
    draw.rounded_rectangle((8, 23, 38, 37), radius=6, fill=1)
    draw.polygon([(36, 25), (43, 28), (43, 32), (36, 35)], fill=1)
    draw.rectangle((42, 28, 49, 32), fill=1)
    draw.rectangle((13, 27, 29, 33), fill=2)
    draw.rectangle((49, 27, 53, 33), fill=3)
    glass = np.array(glass.rotate(tilt, Image.Resampling.NEAREST))
    area = np.zeros((H, W), np.uint8)
    area[100:160, 100:160] = glass
    paint(picture, area > 0, ramp((YY - 118) / 24, [CYAN, LIME, GREEN]), BLACK)
    paint(picture, area == 2, ramp((YY - 122) / 20, [WHITE, YELLOW]))
    paint(picture, area == 3, BROWN)
    water = 133
    picture[water:] = 0
    paint(picture, shape("line", [(106, water), (156, water)]) & (XX % 9 < 6), WHITE)
    paint(picture, shape("line", [(112, water + 2), (150, water + 2)]) & (XX % 7 < 4), CYAN)
    return add(picture)


def gull(wing):
    picture = layer()
    paint(picture, shape("ellipse", (100, 100, 128, 110)), ramp((YY - 100) / 12, [WHITE, WHITE, SILVER]), BLACK)
    paint(picture, shape("polygon", [(102, 104), (92, 101), (93, 108)]), SILVER, BLACK)
    paint(picture, shape("ellipse", (123, 96, 134, 106)), WHITE, BLACK)
    paint(picture, shape("polygon", [(134, 100), (141, 102), (134, 104)]), YELLOW, BLACK)
    picture[99, 130] = BLACK
    tip = [(104, 78), (100, 92), (103, 112), (107, 122)][wing]
    feather = shape("polygon", [(110, 103), (121, 103), (tip[0] + 6, tip[1] + 2), tip])
    paint(picture, feather, ramp((np.abs(YY - 103)) / 26, [WHITE, SILVER, GRAY]), BLACK)
    return add(picture)


def crab(step):
    picture = layer()
    for side in (-1, 1):
        for leg in range(3):
            lift = 2 if (leg + step) % 2 else 0
            knee = (120 + side * (13 + leg * 3), 110 + leg * 2 - lift)
            paint(picture, shape("line", [(120 + side * 8, 110 + leg), knee, (knee[0] + side * 3, 119 - lift)], width=2), RED)
        up = 3 if step == (side > 0) else 0
        paint(picture, shape("line", [(120 + side * 9, 107), (120 + side * 17, 102 - up)], width=2), RED)
        paint(picture, shape("ellipse", (120 + side * 19 - 5, 94 - up, 120 + side * 19 + 5, 103 - up)), ROSE, BLACK)
        paint(picture, shape("polygon", [(120 + side * 19, 98 - up), (120 + side * 21 - 2, 92 - up), (120 + side * 21 + 2, 92 - up)]), BLACK)
        paint(picture, shape("line", [(120 + side * 4, 103), (120 + side * 5, 97)]), RED)
        paint(picture, shape("ellipse", (120 + side * 5 - 2, 94, 120 + side * 5 + 2, 98)), WHITE, BLACK)
        picture[96, 120 + side * 5] = BLACK
    paint(picture, shape("ellipse", (108, 101, 132, 115)), ramp((YY - 101) / 15, [YELLOW, ROSE, ROSE, RED]), BLACK)
    return add(picture)


def dolphin(angle):
    small = Image.new("L", (120, 120))
    draw = ImageDraw.Draw(small)
    back = [tuple(p) for p in curve((14, 64), (54, 34), (100, 62), 24)]
    belly = [tuple(p) for p in curve((100, 65), (58, 62), (14, 67), 24)]
    draw.polygon(back + [(110, 65), (110, 68)] + belly, fill=1)
    draw.polygon([(50, 49), (66, 49), (48, 34)], fill=1)
    draw.polygon([(18, 65), (2, 54), (8, 66), (2, 77)], fill=1)
    draw.polygon([(68, 60), (78, 60), (60, 75)], fill=1)
    draw.polygon([tuple(p) for p in curve((98, 66), (62, 58), (30, 66), 20)] + [(60, 68)], fill=2)
    draw.ellipse((91, 57, 94, 60), fill=3)
    turned = np.array(small.rotate(angle, Image.Resampling.NEAREST))
    area = np.zeros((H, W), np.uint8)
    area[100:220, 100:220] = turned
    picture = layer()
    paint(picture, area > 0, ramp((YY - YY[area > 0].min()) / 44, [CYAN, SILVER, GRAY, BLUE]), BLACK)
    paint(picture, area == 2, WHITE)
    paint(picture, area == 3, BLACK)
    return add(picture)


def splash(stage):
    picture = layer()
    dice = random.Random(stage)
    paint(picture, shape("ellipse", (150 - 14 - stage * 7, 148, 150 + 14 + stage * 7, 156 + stage)) & ~shape(
        "ellipse", (150 - 9 - stage * 7, 149, 150 + 9 + stage * 7, 154 + stage)), WHITE)
    for _ in range([14, 26, 18][stage]):
        angle, far = dice.uniform(0.25, math.pi - 0.25), dice.uniform(6, [18, 34, 40][stage])
        x, y = 150 + far * math.cos(angle), 150 - far * math.sin(angle) * [1, 1, 0.6][stage]
        paint(picture, shape("ellipse", (x - 1, y - 2, x + 1, y + 2)), dice.choice([WHITE, WHITE, CYAN]))
    return add(picture)


def sailboat():
    picture = layer()
    paint(picture, shape("line", [(130, 90), (130, 136)], width=2), BROWN)
    paint(picture, shape("polygon", [(133, 92), (133, 132), (160, 132)]), ramp((XX - 133) / 30, [WHITE, WHITE, SILVER]), BLACK)
    paint(picture, shape("polygon", [(127, 96), (127, 132), (108, 132)]), ramp((XX - 108) / 26, [ROSE, ROSE, RED]), BLACK)
    paint(picture, shape("polygon", [(102, 136), (164, 136), (154, 148), (110, 148)]), ramp((YY - 136) / 14, [YELLOW, BROWN, RED]), BLACK)
    paint(picture, shape("line", [(98, 149), (168, 149)]) & (XX % 8 < 5), WHITE)
    return add(picture)


def coconut(turn):
    picture = layer()
    paint(picture, shape("ellipse", (100, 100, 113, 113)), ramp((XX + YY - 203) / 22, [YELLOW, BROWN, BROWN, BLACK]), BLACK)
    for number in range(3):
        angle = turn * math.pi / 2 + number * 0.9
        x, y = int(106 + 4 * math.cos(angle)), int(106 + 4 * math.sin(angle))
        picture[y, x] = BLACK
    return add(picture)


def turtle(stroke):
    picture = layer()
    for x, reach in [(108, 1), (134, -1)]:
        lift = 5 if (stroke + (reach > 0)) % 2 else 0
        paint(picture, shape("polygon", [(x, 112), (x + 8, 112), (x + 12 * reach, 122 - lift)]), GREEN, BLACK)
    paint(picture, shape("ellipse", (142, 98, 157, 110)), ramp((YY - 98) / 14, [YELLOW, LIME, GREEN]), BLACK)
    picture[102, 152:154] = BLACK
    shell = shape("ellipse", (100, 92, 146, 124)) & (YY < 113)
    paint(picture, shell, ramp((XX + YY - 200) / 60, [YELLOW, BROWN, GREEN, TEAL]), BLACK)
    for x in (112, 122, 132):
        paint(picture, shape("line", [(x, 97), (x - 3, 111)]), BLACK)
    paint(picture, shape("line", [(103, 104), (143, 104)]), BLACK)
    picture[117:] = 0
    paint(picture, shape("line", [(92, 117), (162, 117)]) & ((XX + stroke * 4) % 9 < 6), WHITE)
    return add(picture)


def whale(spout):
    picture = layer()
    back = shape("ellipse", (100, 120, 230, 176)) & (YY < 146)
    paint(picture, back, ramp((YY - 120) / 28 + (170 - XX) / 260, [CYAN, BLUE, BLUE, NAVY]), BLACK)
    paint(picture, shape("ellipse", (212, 136, 216, 140)), WHITE, BLACK)
    paint(picture, shape("line", [(218, 145), (228, 141)]), BLACK)
    picture[146:] = 0
    paint(picture, shape("line", [(88, 146), (240, 146)]) & (XX % 11 < 8), WHITE)
    dice = random.Random(spout)
    for _ in range(spout * 13):
        high = dice.random() * spout * 11
        side = dice.uniform(-1, 1) * (2 + high * 0.4)
        y = 118 - high + (abs(side) ** 1.5) * 0.25
        paint(picture, shape("ellipse", (195 + side - 1, y - 1, 195 + side + 1, y + 2)), dice.choice([WHITE, WHITE, CYAN]))
    return add(picture, trimmed=False)


def star(length):
    picture = layer()
    for index in range(length):
        color = WHITE if index < length * 0.3 else CYAN if index < length * 0.6 else BLUE
        picture[100 + (length - index) // 2, 200 - (length - index) * 2:202 - (length - index) * 2] = 0
        paint(picture, shape("rectangle", (300 - index * 2, 200 - index, 301 - index * 2, 200 - index)), color)
    paint(picture, shape("line", [(297, 200), (304, 200)]) | shape("line", [(300, 197), (300, 203)]), WHITE)
    return add(picture)


def glow(size):
    picture = layer()
    paint(picture, shape("ellipse", (100, 100, 100 + size, 100 + size)), YELLOW if size < 3 else LIME)
    return add(picture)


# Sounds, by the engine's numbers.
SPLASH, CRY, THUD, SPOUT, CHIME = 1, 2, 3, 4, 25


class Event:
    """A row of frames. Each has the sprites to draw and perhaps a sound."""

    def __init__(self, ticks=7):
        self.ticks, self.frames = ticks, []

    def show(self, *sprites, sound=None):
        self.frames.append(([(number, round(x), round(y), mirrored) for number, x, y, mirrored in sprites], sound))


def events():
    found = {}
    tilts = [bottle(t) for t in (18, 10, 2, -6, -12, -6, 2, 10)]
    for name, left in (("bottle", False), ("bottle back", True)):
        event = found[name] = Event()
        for index in range(200):
            x = -60 + index * 5
            bob = 3 * math.sin(index / 3)
            event.show((tilts[index // 2 % 8], 852 - x if left else x, 366 + bob - (SPRITES[tilts[index // 2 % 8]].shape[0] - 18), left))

    wings = [gull(w) for w in range(4)]
    tops = [min(np.nonzero(SPRITES[n])[0]) for n in wings]
    event = found["gull"] = Event()
    height = {0: 0, 1: 14, 2: 18, 3: 18}
    for index in range(124):
        wing = [0, 1, 2, 3, 2, 1][index % 6] if index % 40 < 26 else 1
        y = 76 + 22 * math.sin(index / 21) + height[wing]
        event.show((wings[wing], -60 + index * 8, y, False), sound=CRY if index in (26, 68) else None)

    steps = [crab(s) for s in (0, 1)]
    event = found["crab"] = Event()
    path = [(596 - 4 * i, 312) for i in range(28)] + [(488, 312)] * 22 + [(488 - 4 * i, 312) for i in range(24)]
    path += [(396, 312)] * 14 + [(396 + 5 * i, 312) for i in range(42)]
    for index, (x, y) in enumerate(path):
        still = index and path[index - 1][0] == x
        event.show((steps[index // (4 if still else 1) % 2], x, y, False))

    angles = [48, 34, 20, 6, -8, -22, -36, -50]
    leaps = [dolphin(a) for a in angles]
    drops = [splash(s) for s in range(3)]
    event = found["dolphin"] = Event()
    for start in (-150, -10, 130, 640):
        for index, number in enumerate(leaps):
            share = (index + 0.5) / 8
            tall, wide = SPRITES[number].shape
            x, y = start + share * 130 - wide / 2, 376 - 84 * math.sin(math.pi * share) - tall / 2
            parts = [(number, x, y, False)]
            if index < 3:
                parts.append((drops[index], start - SPRITES[drops[index]].shape[1] / 2, 382 - SPRITES[drops[index]].shape[0], False))
            event.show(*parts, sound=SPLASH if index == 0 else None)
        for index, number in enumerate(drops):
            event.show((number, start + 132 - SPRITES[number].shape[1] / 2, 382 - SPRITES[number].shape[0], False), sound=SPLASH if index == 0 else None)
        for _ in range(6):
            event.show()

    # What passes behind the palm needs the palm drawn over it.
    palm = [(add(cut(trunk(), 442, 148), trimmed=False), 442, 148, False), (add(cut(crown(), 365, 122), trimmed=False), 365, 122, False)]
    boat = sailboat()
    for name, y, speed in (("sailboat", 158, 3), ("open sea", 206, 4)):
        event = found[name] = Event(9)
        for index in range((980 if name == "sailboat" else 730) // speed):
            event.show((boat, -70 + index * speed, y + 1.5 * math.sin(index / 5), False), *(palm if name == "sailboat" else []))

    nuts = [coconut(t) for t in range(4)]
    event = found["coconut"] = Event(4)
    for _ in range(12):
        event.show((nuts[0], 526, 180, False))
    for index in range(11):
        event.show((nuts[index % 4], 526, 180 + index * index * 1.05, False))
    x, y = 526, 296
    for index in range(16):
        x += 5
        bounce = abs(math.sin(index / 16 * math.pi * 2.5)) * 20 * (1 - index / 16)
        event.show((nuts[index % 4], x, y + index * 1.5 - bounce, False), sound=THUD if index in (0, 7) else None)
    for index, number in enumerate(drops):
        for repeat in range(3):
            event.show((number, 616 - SPRITES[number].shape[1] / 2, 336 - SPRITES[number].shape[0], False), sound=SPLASH if index + repeat == 0 else None)
    for index in range(90):
        event.show((nuts[index // 8 % 4], 609 + index * 4, 322 + 2 * math.sin(index / 4), False))

    paddles = [turtle(s) for s in (0, 1)]
    event = found["turtle"] = Event(9)
    for index in range(200):
        event.show((paddles[index // 3 % 2], 920 - index * 5, 366 + 2 * math.sin(index / 4), True))

    spouts = [whale(s) for s in range(4)]
    spouts = [(n, *map(int, (np.nonzero(SPRITES[n])[1].min(), np.nonzero(SPRITES[n])[0].min()))) for n in spouts]
    for n, *_ in spouts:
        SPRITES[n] = trim(SPRITES[n])
    for name, x in (("whale", -60), ("whale at sea", 180)):
        event = found[name] = Event(9)
        rise = [18, 13, 8, 4, 1] + [0] * 70 + [2, 5, 9, 14, 19]
        for index, deep in enumerate(rise):
            spout = [1, 2, 3, 3, 3, 2, 1][index % 28 - 8] if 8 <= index % 28 < 15 and deep == 0 else 0
            number, left, top = spouts[spout]
            event.show((number, x + left + index, 228 + top + deep + (0 if index % 8 < 4 else 1), False),
                       sound=SPOUT if spout == 1 and index % 28 == 8 else None)

    trails = [star(n) for n in (8, 20, 34, 44)]
    event = found["shooting stars"] = Event(4)
    for x, y in ((-120, 10), (220, 24), (40, 4)):
        for index in range(20):
            number = trails[min(3, index // 2, max(0, (19 - index) // 2))]
            tall, wide = SPRITES[number].shape
            event.show((number, x + index * 15 - wide, y + 30 + index * 7.5 - tall, False), *palm)
        for _ in range(45):
            event.show()

    small, large = glow(2), glow(4)
    event = found["fireflies"] = Event()
    for index in range(190):
        shown = []
        for fly in range(7):
            phase = index / 14 + fly * 1.7
            if math.sin(index / 6 + fly * 2.3) > -0.2:
                shown.append((large if math.sin(index / 6 + fly * 2.3) > 0.5 else small,
                              430 + fly * 24 + 26 * math.sin(phase), 268 - fly * 9 + 16 * math.cos(phase * 1.3), False))
        event.show(*shown)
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


def scene(parts):
    """Each part plays one section once and ends."""
    script = b""
    for part, section in parts.items():
        script += words(part, 0x1330, 1, section, 0x2005, 1, section, 1, 0, 0x1510)
        script += words(0x1350, 1, section, 0xF010, 0xFFFF, 0x1510, 0xFFFF)
    return group("ADS", piece("RES", words(1, 1) + b"THINGS.TTM\0"), piece("SCR", packed(script)), piece("TAG", words(0)))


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
ANY_TIME = ["bottle", "crab", "dolphin", "coconut", "turtle", "whale", "bottle back"]
BY_DAY = ["gull", "sailboat"]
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
                name = next_of("sea", ["turtle", "bottle", "bottle back"])
            elif (file, part) in DAYLIGHT:
                name = next_of("day", BY_DAY)
            elif (file, part) in NIGHT:
                name = next_of("night", BY_NIGHT)
            else:
                name = next_of("any", ANY_TIME)
            chosen[file][part] = names[name]
    return chosen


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
        # The engine plays its chapter chime from file 0.
        0: tone(1.2, lambda t: sum(np.sin(2 * np.pi * f * np.maximum(0, t - s)) * np.exp(-np.maximum(0, t - s) * 5) * (t >= s)
                                   for f, s in ((523, 0), (659, 0.14), (784, 0.28))) * 0.3),
    }


# --- All of it -----------------------------------------------------------------------------------

def main():
    day = backdrop([TEAL, CYAN, CYAN, WHITE], [CYAN, BLUE, BLUE, NAVY], 1, (CYAN, WHITE))
    noon = backdrop([BLUE, CYAN, WHITE], [BLUE, BLUE, NAVY], 2, (CYAN, CYAN))
    evening = backdrop([BLUE, PINK, ROSE, YELLOW], [ROSE, BLUE, NAVY, NAVY], 3, (YELLOW, ROSE))

    nothing = np.zeros((1, 1), np.uint8)
    high, low = (288, 281, 588, 341), (248, 292, 632, 370)
    background = [cut(sand(), 288, 279), cut(shore(), 249, 303), cut(low_rock(), 150, 328)]
    for x, y, right in ((270, 306, 364), (364, 319, 518), (518, 303, W)):
        background += [cut(ring(high, phase, 306), x, y, right) for phase in range(3)]
    background += [cut(crown(), 365, 122), cut(trunk(), 442, 148), cut(shadow(), 396, 279)]
    background += [cloud(62, 20, 1), cloud(108, 32, 2), cloud(168, 46, 5)]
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

    entries = [
        ("JOHNCAST.PAL", group("PAL", piece("VGA", bytes(int(c[i:i + 2], 16) >> 2 for c in PALETTE for i in (0, 2, 4)) + bytes(720)))),
        ("OCEAN00.SCR", screen(day)), ("OCEAN01.SCR", screen(noon)), ("OCEAN02.SCR", screen(evening)),
        ("NIGHT.SCR", screen(night())), ("INTRO.SCR", screen(intro(evening))),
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
    print(f"{OUT}: {len(volume) // 1024} KB, {len(found)} events")


main()
