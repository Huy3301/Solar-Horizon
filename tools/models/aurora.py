"""Build AURORA in metres. Blender +Y runs from the landing pad towards the habitat."""
import bpy
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import bake_vertex_ao, box, cyl, export, join, lathe, paint, reset, tube

reset()
out = sys.argv[-1]
porcelain = (.88, .9, .91)
metal = (.48, .55, .62)
graphite = (.16, .21, .28)
rubber = (.055, .076, .12)
solar = (.13, .22, .44)
saffron = (.99, .51, .11)
ice = (.32, .90, 1.)
white = (.94, .98, 1.)
gold = (.91, .69, .35)
parts = []
modules = []


def finish(name, reach):
    section = join(parts, name)
    bake_vertex_ao(section, 16, reach, .88)
    modules.append(section)
    parts.clear()


def coat(obj, color, light=0):
    shiny = color in (metal, gold, solar)
    parts.append(paint(obj, color, .36 if shiny else .68, .58 if shiny else .11, light))


def panel(size, center, color, bevel=0, light=0, rot=(0, 0, 0)):
    coat(box('panel', size, center, bevel, 1, rot=rot), color, light)


def label(text, center, size, color):
    # Bake lettering into the same draw as the wall. Blender's built-in font faces +Z.
    curve = bpy.data.curves.new('sign', 'FONT')
    curve.body = text
    curve.align_x = curve.align_y = 'CENTER'
    curve.size = size
    curve.resolution_u = 2
    obj = bpy.data.objects.new('sign', curve)
    bpy.context.collection.objects.link(obj)
    obj.location = center
    obj.rotation_euler.x = math.pi / 2
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    coat(obj, color, 1.15)


def bar(start, end, radius, color):
    coat(tube('spar', [start, end], radius, 6), color)


def band(axis, loc, radius, depth, thickness, color, light=0):
    inner = radius - thickness
    h = depth / 2
    profile = [(inner, -h), (radius, -h), (radius, h), (inner, h), (inner, -h)]
    coat(lathe('band', profile, 64, axis, loc), color, light)


# One moving mesh centred on its axle. Yellow lifeboat bays break the rotational symmetry.
band('Y', (0, 0, 0), 88, 12, 10, graphite)
for y in (-5, 5):
    band('Y', (0, y, 0), 89, 3, 3, porcelain)
    band('Y', (0, y, 0), 79, 4, 2, metal)
for i in range(32):
    angle = math.tau * i / 32
    x, z = math.cos(angle), math.sin(angle)
    rot = (0, -angle, 0)
    panel((9.6, 15, 14.7), (83*x, 0, 83*z), saffron if i % 8 == 0 else porcelain, 1.15, rot=rot)
    for sign in (-1, 1):
        panel((3.1, .36, 12), (83*x, sign*7.5, 83*z), rubber, rot=rot)
        for offset in (-3.5, 0, 3.5):
            panel((1.1, .42, 2.7), (83*x - offset*z, sign*7.6, 83*z + offset*x),
                  gold if i % 3 else ice, light=1.75, rot=rot)
    if i % 4 == 0:
        panel((70, 5, 3), (45*x, 0, 45*z), metal, .48, rot=rot)
        for sign in (-1, 1):
            bar((13*x, -5, 13*z), (78*x - sign*8*z, 0, 78*z + sign*8*x), .56, porcelain)
        panel((7, 8, 5), (64*x, 0, 64*z), saffron, .55, rot=rot)
finish('Habitat', 8)

# Main pressure spine and two solar farms. The wheel rotates behind a fixed observation deck.
coat(cyl('hub', 12, 65, (0, 99, 18), 'Y', 32, 2), porcelain)
for y in (68, 73, 85, 117, 128):
    coat(cyl('collar', 13, 2.5, (0, y, 18), 'Y', 32, .3), graphite)
band('Y', (0, 66, 18), 9, 2, .86, ice, 2)
panel((9, 64, 5), (0, 60, -3.1), metal, .85)
for side in (-1, 1):
    panel((179, 4, 4), (side*94, 121, 18), porcelain, .46)
    bar((side*12, 122, 18), (side*116, 122, 39), 1, metal)
    for j in range(4):
        x = side * (107 + j*22)
        for sign in (-1, 1):
            z = 18 + sign*24
            panel((20, 1, 42), (x, 121, z), gold, .33)
            for row in range(6):
                panel((19.4, 1.15, 6.45), (x, 121, z + (row-2.5)*6.9), solar)
            panel((.46, 1.3, 42), (x, 121, z), metal)
    # Pressure tanks and radiator ducts under the apron.
    for i in range(3):
        x = side * (13 + 4*i)
        coat(cyl('tank', 1.94, 28, (x, 21, -4), 'Y', 16, 1.6), porcelain)
        for y in (12, 29):
            coat(cyl('strap', 2, .73, (x, y, -4), 'Y', 16, .06), saffron)
    bar((side*18, -9, -2), (side*5, 32, -9), .9, graphite)
    bar((side*3, 36, -9), (side*8, 70, 14), 1.4, porcelain)
finish('Spine', 6)

# Berth. The centre of the circular deck coincides with the feet of the ship.
panel((39, 60, 2), (0, 11, -1.04), graphite, .56)
coat(cyl('apron', 15.8, .42, (0, 0, -.219), 'Z', 64, .1), metal)
coat(cyl('pad', 14.8, .12, (0, 0, -.06), 'Z', 64, .04), graphite)
band('Z', (0, 0, .006), 12, .02, .32, saffron)
band('Z', (0, 0, .01), 10.6, .024, .074, white, 1.1)
for i in range(12):
    a = math.tau * i / 12
    panel((.76, 1.45, .065), (13.5*math.cos(a), 13.5*math.sin(a), 0), ice, light=2, rot=(0, 0, a))
for side in (-1, 1):
    panel((1.2, 58, 1.26), (side*19, 11, .31), metal, .18)
    panel((.15, 57, .12), (side*18.7, 11, .95), ice, light=1.4)
    for y in range(-17, 39, 5):
        panel((1.6, 1.4, 1.54), (side*19, y, .3), graphite, .15)
        panel((.48, .5, .13), (side*19, y, 1.07), saffron, light=2.4)
    for j in range(8):
        panel((.8, 1.55, .02), (side*16.7, -15 + j*4, -.025), porcelain)
    for y in (-18.4, 40.5):
        panel((18, .6, .43), (side*9.5, y, .08), saffron, .10)
    for j in range(6):
        panel((.18, 1.15, .045), (side*1.9, 15.8 + j*1.35, -.015), ice, light=1.3)
# Rescue berth outside the starboard gallery. Leave a sight line to the capsule.
panel((5, 6.2, .62), (21, 33, .12), graphite, .13)
for y in (31.3, 34.7):
    panel((4.6, .55, .58), (21, y, .62), saffron, .08)
    panel((.62, .62, 1.04), (23, y, 1.28), porcelain, .09)
    panel((.46, .49, .16), (23, y, 1.84), ice, light=1.8)
finish('Apron', 2)

# The control gallery has continuous wraparound windows and an open central entrance.
panel((23, 17, .38), (0, 32, -.19), metal, .09)
panel((23, 17, .65), (0, 32, 6.24), porcelain, .25)
panel((22, .52, 1), (0, 40, .5), graphite, .09)
panel((22, .52, .9), (0, 40, 5.6), graphite, .1)
for x in (-10.85, -5.4, 0, 5.4, 10.85):
    panel((.38, .8, 6.25), (x, 40, 3), porcelain, .07)
for side in (-1, 1):
    panel((8, .6, 5.95), (side*7, 24, 2.94), graphite, .12)
    panel((7.55, .74, 3.85), (side*7, 24, 2.6), porcelain, .1)
    panel((7.35, .12, 1.75), (side*7, 23.58, 2.7), rubber, .03)
    label('A U R O R A' if side < 0 else 'BERTH   01', (side*7, 23.50, 2.7), 1.05, white)
    for z in (1.1, 4.12):
        panel((7.38, .12, .16), (side*7, 23.58, z), saffron)
    for j in range(5):
        x = side * (3.8 + 1.6*j)
        panel((1.36, .2, .26), (x, 23.59, .48), metal, .04)
        panel((1.1, .06, .068), (x, 23.48, .48), ice, light=1.1)
    panel((.48, 1.1, 6.48), (side*3, 24, 3.15), metal, .09)
    panel((.1, 1.14, 4.4), (side*3, 24, 2.5), ice, light=1.45)
    for z in (.53, 5.5):
        panel((.78, 16, 1.1), (side*11, 32, z), graphite, .1)
    for y in (28, 33, 37):
        panel((.41, .34, 5.9), (side*11, y, 3), porcelain, .05)
    panel((.67, 15, .24), (side*6, 32, 5.81), white, .045, 1.4)
    panel((.15, 13, .025), (side*2, 31, .013), gold)
    # Recessed ceiling ribs and grilles in the walkway.
    for i in range(5):
        y = 25.6 + i*3.1
        panel((5.35, .32, .26), (side*3, y, 5.81), graphite, .05)
        panel((3.2, .15, .05), (side*3, y, 5.68), white, light=.95)
        panel((.56, 2.9, .018), (side*2.6, y, .01), graphite)
        for j in range(9):
            panel((.48, .13, .018), (side*2.6, y - 1.2 + j*.3, .02), rubber)
        panel((7.4, .04, .02), (side*6.8, y, .011), graphite)
    panel((.15, 15, .06), (side*10.52, 32, .89), ice, light=1)
    for x in (5.4, 10.85):
        panel((.12, .1, 2.95), (side*x, 39.58, 3), ice, light=1.35)
    # The two emergency channels are also identified by their number of strips.
    color = ice if side == 1 else saffron
    panel((1.8, 1.4, 1.2), (side*8, 32, .6), graphite, .13)
    panel((1.9, 1.5, .19), (side*8, 32, 1.21), metal, .045)
    panel((1.56, .14, 1.03), (side*8, 32.5, 1.71), rubber, .05)
    panel((1.55, .09, .67), (side*8, 31.29, .67), rubber)
    label('02' if side == 1 else '01', (side*8, 31.23, .67), .64, color)
    for j in range(2 if side == 1 else 1):
        panel((1.25, .04, .12), (side*8, 32.41, 1.9 - .33*j), color, light=1.85)
        panel((.16, 1.24, .04), (side*(8 + .35*j), 32, 1.32), color, light=1.4)
    for j in range(4):
        panel((.66, .11, .03), (side*(3.6 + 1.1*j), 32, .018), color, light=.8)
panel((6, 1, 1.55), (0, 24, 5.37), graphite, .14)
label('FLIGHT CONTROL', (0, 23.47, 5.43), .58, ice)
panel((4.8, .11, .07), (0, 23.48, 4.98), ice, light=1.6)
panel((4.2, 1.25, 1.05), (0, 36, .53), graphite, .09)
panel((4.4, 1.45, .14), (0, 36, 1.1), porcelain, .04)
label('DISTRESS   /   COMMS', (0, 35.35, .68), .30, white)
for x in (-1.35, 0, 1.35):
    panel((1.24, .16, .81), (x, 36.2, 1.52), rubber, .042)
    for j in range(4):
        panel((.42 + .15*j, .055, .04), (x, 36.1, 1.73 - j*.125), ice if x else saffron, light=1.4)
finish('Gallery', 2)

# A two-seat rescue capsule, local origin at the centre of the pressure vessel.
coat(cyl('shell', 2.15, 5.6, (0, 0, 0), 'Y', 16, .56, 1.25), porcelain)
for y, r in ((-2.1, 2.15), (-1.5, 2.04), (2.3, 1.48)):
    coat(cyl('collar', r, .34, (0, y, 0), 'Y', 16, .05), saffron)
for side in (-1, 1):
    panel((.4, 1.65, 1.2), (side*1.55, .86, .13), rubber, .12)
    panel((.2, 1.26, .67), (side*1.76, .86, .13), ice, .08, .93)
coat(cyl('engine', 1.6, .8, (0, -2.91, 0), 'Y', 16, .11), graphite)
band('Y', (0, -3.32, 0), 1.36, .07, .12, ice, 1.6)
finish('Lifeboat', .75)
export(os.path.join(out, 'aurora.glb'), modules)
