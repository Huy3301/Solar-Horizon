#!/usr/bin/env python3
"""Compress large texture entries without changing their bytes, then align and sign the APK."""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED
import zlib

MIB = 1024 * 1024
SIGNATURE_SUFFIXES = {'.SF', '.RSA', '.DSA', '.EC'}


def is_signature(name):
    if not name.startswith('META-INF/'):
        return False
    basename = name.removeprefix('META-INF/')
    return '/' not in basename and (basename == 'MANIFEST.MF' or Path(basename).suffix in SIGNATURE_SUFFIXES)


def is_texture(info):
    return (info.compress_type == ZIP_STORED and info.file_size >= 256 * 1024
            and info.filename.startswith('assets/.godot/imported/')
            and info.filename.endswith('.ctex'))


def compact(apk, aligner, signer):
    original_size = apk.stat().st_size
    with tempfile.TemporaryDirectory(prefix='compact-', dir=apk.parent) as work:
        raw = Path(work) / 'packed.apk'
        aligned = Path(work) / 'aligned.apk'
        signed = Path(work) / 'signed.apk'
        textures = 0
        with ZipFile(apk) as source, ZipFile(raw, 'w') as packed:
            for source_info in source.infolist():
                if is_signature(source_info.filename):
                    continue
                data = source.read(source_info)
                compression = source_info.compress_type
                if is_texture(source_info) and len(zlib.compress(data)) < int(len(data) * 0.80):
                    compression = ZIP_DEFLATED
                    textures += 1
                packed.writestr(source_info, data, compress_type=compression)
        if textures == 0 or raw.stat().st_size >= original_size:
            return
        subprocess.run([aligner, '-P', '16', '4', raw, aligned], check=True)
        subprocess.run([
            signer, 'sign',
            '--ks', os.environ['GODOT_ANDROID_KEYSTORE_RELEASE_PATH'],
            '--ks-key-alias', os.environ['GODOT_ANDROID_KEYSTORE_RELEASE_USER'],
            '--ks-pass', 'env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD',
            '--v4-signing-enabled', 'false', '--out', signed, aligned,
        ], check=True)
        subprocess.run([aligner, '-c', '-P', '16', '4', signed], check=True)
        subprocess.run([signer, 'verify', signed], check=True)
        saved = original_size - signed.stat().st_size
        if saved > 0:
            signed.replace(apk)
            apk.with_name(apk.name + '.idsig').unlink(missing_ok=True)
            print(f'APK is {saved / MIB:.1f} MiB smaller after lossless compression of {textures} textures.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('apk', type=Path)
    parser.add_argument('zipalign')
    parser.add_argument('apksigner')
    args = parser.parse_args()
    compact(args.apk, args.zipalign, args.apksigner)
