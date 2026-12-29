#!/usr/bin/env python3
"""Copies Godot, or its Android template, and gives its mobile renderer a second way to read the shadows of the sun.

    python3 tools/patch_engine.py <godot | android_release.apk> <copy>
    python3 tools/patch_engine.py --check <godot | any .apk>

The driver of the newest Adreno chips (8xx) now and then reads a picture with the sampler of another picture of the same
shader. Godot reads shadow maps with a sampler of their own, one that compares, and so blocks of sunlit ground flicker
into shadow. (Measured on an Adreno 840: https://github.com/randomboygh/cloeverden/pull/1761) All pictures of this game
are read with one and the same sampler. With this change the shadow map can be, too: the shader reads four depths,
compares them itself and mixes them like the sampler would. The picture is the same, but it costs more reads. So the
game asks for it only on those chips (Quality.plain_shadows), and otherwise nothing changes. The sign for it is bit 31 of
the light_cull_mask of the first directional light. Godot has 20 layers, so that bit is free.

The text of Godot's shaders lies in the program as it is. The new text takes the place of the old one and is made exactly
as long. If Godot's text is not the one this was written for, nothing is changed and the script fails.
"""
import hashlib
import os
import re
import shutil
import sys
import zipfile

START = b'\n#version 450\n\n#VERSION_DEFINES\n\n#define SHADER_IS_SRGB false\n#define SHADER_SPACE_FAR 0.0'
OLD = 'a868c7ae6a7d6b4903c0b07fc19673d3a46592748ea458685b885b282cf5abcb'     # sha256 of the text in Godot 4.7.2
CHANGES = [(b'''half sample_directional_pcf_shadow(texture2D shadow, vec2 shadow_pixel_size, vec4 coord, float taa_frame_count) {
	vec2 pos = coord.xy;
	float depth = coord.z;
''', b'''float sun_tap(texture2D map, vec2 uv, float z, bool plain) {
	if (!plain) {
		return textureProj(sampler2DShadow(map, shadow_sampler), vec4(uv, z, 1.0));
	}
	vec2 px = scene_data_block.data.directional_shadow_pixel_size;
	vec2 f = fract(uv / px - 0.5);
	vec4 at = uv.xyxy + vec4(-f, 1.0 - f) * px.xyxy;
#define SUN_DEPTH(m_at) textureLod(sampler2D(map, SAMPLER_LINEAR_WITH_MIPMAPS_ANISOTROPIC_REPEAT), m_at, 0.0).r
	vec4 lit = vec4(lessThan(vec4(SUN_DEPTH(at.xy), SUN_DEPTH(at.zy), SUN_DEPTH(at.xw), SUN_DEPTH(at.zw)), vec4(z)));
	lit.xy = mix(lit.xz, lit.yw, f.x);
	return mix(lit.x, lit.y, f.y);
}

half sample_directional_pcf_shadow(texture2D shadow, vec2 shadow_pixel_size, vec4 coord, float taa_frame_count) {
	vec2 pos = coord.xy;
	float depth = coord.z;
	bool plain = (directional_lights.data[0].mask & 0x80000000u) == 0u;
'''), (b'''	if (sc_directional_soft_shadow_samples() == 0) {
		return half(textureProj(sampler2DShadow(shadow, shadow_sampler), vec4(pos, depth, 1.0)));
''', b'''	if (sc_directional_soft_shadow_samples() == 0) {
		return half(sun_tap(shadow, pos, depth, plain));
'''), (b'''		avg += textureProj(sampler2DShadow(shadow, shadow_sampler), vec4(pos + shadow_pixel_size * (disk_rotation * scene_data_block.data.directional_soft_shadow_kernel[i].xy), depth, 1.0));
''', b'''		avg += sun_tap(shadow, pos + shadow_pixel_size * (disk_rotation * scene_data_block.data.directional_soft_shadow_kernel[i].xy), depth, plain);
''')]


def texts(data):
    """Start and end of every scene shader text in a program."""
    at = data.find(START)
    while at >= 0:
        end = data.index(b'\0', at)
        yield at, end
        at = data.find(START, end)


def patched(text):
    size = len(text)
    for old, new in CHANGES:
        if text.count(old) != 1:
            sys.exit('The shader reads its shadows in another way than expected.')
        text = text.replace(old, new)
    # make room after the last change by dropping empty lines, then fill up to the old length with new ones
    cut = text.index(CHANGES[-1][1])
    head, tail = text[:cut], text[cut:]
    while len(head) + len(tail) > size:
        tail, dropped = re.subn(rb'\n[ \t]*\n', b'\n', tail, count=1)
        if not dropped:
            sys.exit('The new text does not fit.')
    return head + tail + b'\n' * (size - len(head) - len(tail))


def patch(data, what):
    found = [(a, b) for a, b in texts(data) if hashlib.sha256(data[a:b]).hexdigest() == OLD]
    if not found:
        sys.exit('%s: the shader text of Godot 4.7.2 is not in there. PLAIN_GODOT=1 builds without this change.' % what)
    for a, b in found:           # programs for two kinds of processor hold it twice
        data = data[:a] + patched(data[a:b]) + data[b:]
    return data


def is_patched(data):
    return any(all(new in data[a:b] for old, new in CHANGES) for a, b in texts(data))


def main(args):
    if args[0] == '--check':
        if zipfile.is_zipfile(args[1]):
            z = zipfile.ZipFile(args[1])
            data = [(n, z.read(n)) for n in z.namelist() if n.endswith('/libgodot_android.so')]
        else:
            data = [(args[1], open(args[1], 'rb').read())]
        missing = [n for n, d in data if not is_patched(d)]
        sys.exit('not patched: ' + ', '.join(missing or [args[1]]) if missing or not data else 0)
    source, copy = args
    os.makedirs(os.path.dirname(os.path.abspath(copy)), exist_ok=True)
    if zipfile.is_zipfile(source):
        with zipfile.ZipFile(source) as z, zipfile.ZipFile(copy + '.new', 'w') as out:
            for i in z.infolist():
                data = z.read(i)
                if i.filename.endswith('/libgodot_android.so'):
                    data = patch(data, i.filename)
                out.writestr(i, data, compress_type=i.compress_type, compresslevel=1)
    else:
        with open(source, 'rb') as f, open(copy + '.new', 'wb') as out:
            out.write(patch(f.read(), source))
        shutil.copymode(source, copy + '.new')
    os.replace(copy + '.new', copy)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1:])
