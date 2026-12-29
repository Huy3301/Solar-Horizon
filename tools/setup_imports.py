#!/usr/bin/env python3
"""Writes Godot .import settings for every generated asset, by folder. Run before the first import."""
import os, glob
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
os.chdir(ROOT)

TEX2D = {'compress/mode': 2, 'compress/high_quality': 'false', 'compress/lossy_quality': 0.7, 'compress/uastc_level': 0,
         'compress/rdo_quality_loss': 0.0, 'compress/hdr_compression': 1, 'compress/normal_map': 2, 'compress/channel_pack': 0,
         'mipmaps/generate': 'true', 'mipmaps/limit': -1, 'roughness/mode': 1, 'roughness/src_normal': '""',
         'process/channel_remap/red': 0, 'process/channel_remap/green': 1, 'process/channel_remap/blue': 2, 'process/channel_remap/alpha': 3,
         'process/fix_alpha_border': 'false', 'process/premult_alpha': 'false', 'process/normal_map_invert_y': 'false',
         'process/hdr_as_srgb': 'false', 'process/hdr_clamp_exposure': 'false', 'process/size_limit': 0, 'detect_3d/compress_to': 0}
CUBE = {'compress/mode': 2, 'compress/high_quality': 'false', 'compress/lossy_quality': 0.7, 'compress/uastc_level': 0,
        'compress/rdo_quality_loss': 0.0, 'compress/hdr_compression': 1, 'compress/channel_pack': 0,
        'mipmaps/generate': 'true', 'mipmaps/limit': -1, 'slices/arrangement': 2}


def write(path, importer, params, **over):
    p = dict(params); p.update({k.replace('__', '/'): v for k, v in over.items()})
    imp = path + '.import'
    body = '[remap]\n\nimporter="%s"\n\n[deps]\n\nsource_file="res://%s"\n\n[params]\n\n' % (importer, path)
    body += ''.join('%s=%s\n' % (k, v) for k, v in p.items())
    # keep Godot's own additions (uid, md5...) when the parameters already match
    if os.path.exists(imp):
        old = open(imp).read()
        if 'importer="%s"' % importer in old and all('%s=%s\n' % (k, v) in old.replace('\r', '') + '\n' for k, v in p.items() if k in ('compress/mode', 'compress/high_quality', 'slices/arrangement', 'mipmaps/generate')):
            return
    open(imp, 'w').write(body)
    print('import settings:', path)


for f in sorted(glob.glob('assets/planets/*/*')):
    b = os.path.basename(f)
    if f.endswith('.import'): continue
    if b == 'height.webp':
        write(f, 'image', {})
    elif b == 'ring.png':
        write(f, 'texture', TEX2D, compress__mode=0)
    elif b.endswith(('.jpg', '.webp', '.png')):
        write(f, 'cubemap_texture', CUBE, compress__high_quality='true' if b.startswith('normal') else 'false')
for f in sorted(glob.glob('assets/sky/*.jpg')):
    write(f, 'cubemap_texture', CUBE, compress__high_quality='true')
for f in sorted(glob.glob('assets/sky/*.png')):
    write(f, 'texture', TEX2D, compress__high_quality='true')
for f in sorted(glob.glob('assets/tiles/*_h.webp')):
    write(f, 'image', {})
for f in sorted(glob.glob('assets/tiles/*.png')):
    write(f, 'texture', TEX2D, compress__mode=0)          # tools/pipeline/tiles.py says why
for f in sorted(glob.glob('assets/sites/*_m.webp')) + ['assets/noise/patch.webp']:
    write(f, 'image', {})
for f in sorted(glob.glob('assets/sites/*.png')):
    write(f, 'texture', TEX2D, compress__mode=0)          # slopes, like the tiles
for f in sorted(glob.glob('assets/ground/*.webp')):
    # with four channels the better format is not a byte bigger
    write(f, 'texture', TEX2D, compress__high_quality='true')
for f in sorted(glob.glob('assets/noise/*.png')):
    write(f, 'texture', TEX2D, compress__high_quality='true')
for f in sorted(glob.glob('assets/models/*.png')):
    # two bytes a pixel only where it shows: normals, and the suit you look at all the time
    write(f, 'texture', TEX2D, compress__high_quality='true' if f.endswith('_normal.png') or 'astronaut' in f else 'false', compress__normal_map=1 if f.endswith('_normal.png') else 2)
for f in sorted(glob.glob('assets/scatter/*.png')):
    write(f, 'texture', TEX2D, compress__high_quality='true', compress__normal_map=2)
ICON = {'compress/mode': 0, 'compress/high_quality': 'false', 'compress/lossy_quality': 0.7, 'compress/hdr_compression': 1, 'compress/normal_map': 2,
        'mipmaps/generate': 'true', 'mipmaps/limit': -1, 'roughness/mode': 0, 'process/fix_alpha_border': 'true', 'detect_3d/compress_to': 0,
        'svg/scale': 5.0, 'editor/scale_with_editor_scale': 'false', 'editor/convert_colors_with_editor_theme': 'false'}
for f in sorted(glob.glob('assets/ui/icons/*.svg')):
    write(f, 'texture', ICON)
for f in sorted(glob.glob('assets/ui/shapes/*.png')):
    write(f, 'texture', TEX2D, compress__mode=0, mipmaps__generate='false' if f.endswith('scrim.png') else 'true')
FONT = {'antialiasing': 1, 'generate_mipmaps': 'false', 'disable_embedded_bitmaps': 'true', 'multichannel_signed_distance_field': 'false',
        'hinting': 1, 'subpixel_positioning': 4, 'keep_rounding_remainders': 'true', 'oversampling': 0.0, 'compress': 'true'}
for f in sorted(glob.glob('assets/ui/fonts/*.ttf')):
    write(f, 'font_data_dynamic', FONT)
