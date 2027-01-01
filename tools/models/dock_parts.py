"""Shared hard-surface palette and batch builders for orbital models."""
import bpy
import math

from lib import bake_vertex_ao, box, join, lathe, paint, tube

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
