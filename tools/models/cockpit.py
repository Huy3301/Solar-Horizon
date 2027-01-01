"""Canopy, coaming and illuminated controls. Origin at the seated pilot's eye. Pass the models directory."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import bake_vertex_ao, box, export, join, new_obj, paint, reset, tube

reset()
rubber = (0.055, 0.075, 0.10)
carbon = (0.13, 0.17, 0.22)
lining = (0.19, 0.24, 0.30)
seat_pad = (0.105, 0.135, 0.17)
trim = (0.39, 0.45, 0.51)
amber = (1.0, 0.47, 0.14)
ice = (0.43, 0.92, 1.0)
parts = []


def coat(ob, col, power=0):
    parts.append(paint(ob, col, 0.34 if col == trim else 0.62, 0.72 if col == trim else 0.1, power))


def panel(size, centre, col, bevel=0.005, power=0, rot=(0, 0, 0)):
    coat(box('panel', size, centre, bevel, 1, rot=rot), col, power)


# A bent transverse carry-through spar, with an inset metal channel.
for y, z, r, col in [(0.98, 0.538, 0.066, carbon), (0.94, 0.5, 0.018, trim)]:
    coat(tube('arch', [(-1.05, y, z-.21), (-.63, y, z-.038), (-.40, y, z),
                       (.40, y, z), (.63, y, z-.038), (1.05, y, z-.21)], r, 8), col)

panel((2.55, .62, .32), (0, .74, -.625), carbon, .039)
panel((2.18, .31, .49), (0, .71, -.907), carbon, .034)
panel((1.01, .26, .18), (0, 1.01, -.51), rubber, .028)
panel((.85, .23, .04), (0, 1.05, -.417), trim, .014)
panel((.79, .21, .042), (0, 1.047, -.413), rubber, .013)

# Short roof liner and floor leave the front and both side windows open.
coat(new_obj('roof liner', [(-.78, .35, .65), (.78, .35, .65), (.88, -.63, .66), (.85, -1.08, .56),
                            (-.85, -1.08, .56), (-.88, -.63, .66)], [(0, 1, 2, 5), (5, 2, 3, 4)], False), seat_pad)
panel((2.21, 2.14, .12), (0, -.07, -1.02), carbon, .044)
panel((2.12, .10, 1.60), (0, -1.13, -.23), lining, .04)
for side in (-1, 1):
    # The pillars lean out at the sill to keep the forward field clear.
    path = [(side*.59, .93, .54), (side*.68, .97, .39),
            (side*.98, 1.08, -.29), (side*1.04, .96, -.53)]
    coat(tube('pillar', path, .059, 8), carbon)
    coat(tube('seal', [(x-side*.046, y-.024, z) for x, y, z in path], .021, 6), rubber)
    coat(tube('trim', [(x+side*.037, y-.039, z) for x, y, z in path], .012, 6), trim)
    coat(tube('sill', [(side*.45, 1.02, -.47), (side*.98, 1.04, -.33),
                       (side*1.12, .61, -.34), (side*1.07, -.28, -.34)], .083, 8), carbon)
    # Wrap the two side apertures from the windscreen to the rear bulkhead.
    header = [(side*.59, .93, .54), (side*.79, .43, .63),
              (side*.89, -.61, .65), (side*.85, -1.08, .56)]
    sill = [(side*1.12, .61, -.34), (side*1.07, -.28, -.34), (side*1.01, -1.08, -.38)]
    rear = [header[-1], (side*.95, -1.10, .29), sill[-1]]
    coat(tube('side header', header, .060, 8), carbon)
    coat(tube('side seal', [(x - side*.030, y, z - .047) for x, y, z in header], .018, 6), rubber)
    coat(tube('rear pillar', rear, .078, 8), carbon)
    coat(tube('rear brace', [(x - side*.065, y + .038, z) for x, y, z in rear], .027, 6), trim)
    coat(tube('side sill', sill, .077, 8), carbon)
    coat(tube('window trim', [(x - side*.047, y, z + .019) for x, y, z in sill], .022, 6), trim)

    # The lower wall tapers inward from the sill to clear the forward wing root.
    wall = (0, side*.40, -side*.06)
    panel((.14, 1.84, .89), (side*.803, -.23, -.747), lining, .034, rot=wall)
    panel((.068, 1.02, .236), (side*.770, -.27, -.615), seat_pad, .026, rot=wall)
    panel((.176, .71, .072), (side*.804, -.32, -.454), rubber, .025, rot=(0, 0, wall[2]))
    panel((.080, .212, .105), (side*.830, .24, -.527), trim, .020, rot=wall)
    panel((.014, .139, .024), (side*.792, .238, -.510), amber, .005, power=.76, rot=wall)
    for i in range(3):
        panel((.012, .039, .019), (side*(.715 + i*.004), -.57 + i*.065, -.623), ice, .004, power=.68, rot=wall)

    for i in range(3):
        panel((.037, .032, .018), (side*(.691+i*.022), .909+i*.008, .356-i*.05),
              amber if i == 2 else trim, .004, .9 if i == 2 else 0, (0, side*-.41, 0))
    panel((.49, .24, .21), (side*.687, .968, -.465), carbon, .026, rot=(0, -side*.18, 0))
    panel((.38, .019, .118), (side*.671, .842, -.449), rubber, .007, rot=(0, -side*.18, 0))
    for i in range(10):
        panel((.024, .009, .034), (side*(.521+i*.033), .828, -.471+i*.006),
              amber if i > 7 else ice, .002, .78, (0, -side*.18, 0))
        panel((.014, .012, .007), (side*(.521+i*.033), .828, -.436+i*.006), trim, .001)
    for i in range(7):
        panel((.024, .01, .008), (side*(.14+i*.032), .94, -.411), ice, .001, .8)
    panel((.044, .01, .009), (side*.053, .94, -.409), amber, .002, 1.25, (0, -side*.38, 0))
    for i in range(5):
        panel((.044, .03, .07), (side*(.83+i*.054), .873, -.444+i*.004), trim, .005)
        panel((.02, .01, .012), (side*(.83+i*.054), .853, -.426+i*.004), amber, .002, .8)

seat = join(parts, 'Canopy')
bake_vertex_ao(seat, 32, .35, .75)
export(os.path.join(sys.argv[1], 'cockpit.glb'), [seat])
