#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Import the official HiYoung Harness artwork. Run with the young-harness checkout as an optional argument."""
from pathlib import Path
from shutil import copyfile
import sys
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / 'app/src/main/res'


def vector(mark, dot, size, viewport, origin, monochrome=False):
    path, color = mark.attrib['d'], mark.attrib['fill']
    cx, cy, r = (int(dot.attrib[key]) for key in ('cx', 'cy', 'r'))
    spot = dot.attrib['fill']
    if monochrome:
        color = spot = '#FFFFFF'
    circle = f'M{cx-r},{cy}a{r},{r} 0 1,0 {r*2},0a{r},{r} 0 1,0 {-r*2},0Z'
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Generated from HiYoung Harness by tools/brand/build_icons.py. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="{size}dp" android:height="{size}dp"
    android:viewportWidth="{viewport}" android:viewportHeight="{viewport}">
    <group android:translateX="{-origin[0]}" android:translateY="{-origin[1]}">
        <path android:fillColor="{color}" android:pathData="{path}" />
        <path android:fillColor="{spot}" android:pathData="{circle}" />
    </group>
</vector>
'''


def main(source):
    public = source / 'apps/web/public'
    for theme in ('light', 'dark'):
        logo = ET.parse(source / f'branding/soyoung/logo-{theme}.svg')
        mark, dot = list(logo.find('{*}g'))
        icon = vector(mark, dot, 32, 674, (172, 167))
        (RES / f'drawable/iyoung_mark_{theme}.xml').write_text(icon, encoding='utf-8')
        if theme == 'light':
            # The system masks the central 72dp of the 108dp foreground.
            for name, xml in (
                ('iyoung_launcher_foreground', vector(mark, dot, 108, 1350, (-166, -171))),
                ('ic_notification', vector(mark, dot, 24, 674, (172, 167), monochrome=True)),
            ):
                (RES / f'drawable/{name}.xml').write_text(xml, encoding='utf-8')
    copyfile(source / 'apps/desktop/resources/icon.svg', ROOT / 'docs/media/logo.svg')
    copyfile(public / 'icon-512.png', ROOT / 'docs/media/logo.png')
    copyfile(public / 'icon-512.png', RES / 'drawable-nodpi/iyoung_launcher_art.png')
    copyfile(public / 'icon-192.png', ROOT / 'companions/mika/scripts/mika_desk/mika-logo.png')


if __name__ == '__main__':
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT.parent / 'young-harness')
