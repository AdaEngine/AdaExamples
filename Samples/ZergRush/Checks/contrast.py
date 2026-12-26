"""Sample foreground and backing colors from native client captures of every menu row."""
import argparse
from pathlib import Path
import numpy as np
from PIL import Image

root = Path(__file__).resolve().parents[1]
# Source units in the same resolution-independent canvas as Menu.layout.
# Entries are image number, top, row pitch, number of rows.
menus = [(0,319,55,6), (2,247,62,5), (3,112,44,12), (4,604,57,1),
         (7,496,62,2), (8,496,62,2), (9,604,57,1)]


def luminance(rgb):
    rgb = np.asarray(rgb, dtype=np.float64) / 255
    linear = np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055)**2.4)
    return linear @ np.array([.2126,.7152,.0722])


def check(path, top, pitch, count):
    picture = np.asarray(Image.open(path).convert('RGB'))
    height, width = picture.shape[:2]
    scale = min(height / 720, width / 1120)
    left = 84 + max(0, (width / scale - 1570) * .25)
    pad = (height / scale - 720) * .5
    def box(a, b, w, h):
        x1, y1 = round((left+a)*scale), round((pad+b)*scale)
        x2, y2 = round((left+a+w)*scale), round((pad+b+h)*scale)
        assert 0 < x1 < x2 < width and 0 < y1 < y2 < height, (path,x1,x2,y1,y2)
        return picture[y1:y2,x1:x2]
    contrasts, focus = [], []
    for i in range(count):
        y = top + pitch*i
        # The narrow margin to the left of the first letter uses exactly
        # the same background fill as the label. Ignore antialiased edges.
        margin = box(3, y + pitch*.35, 7, pitch*.3)
        darkest = np.median(luminance(margin))
        glyphs = luminance(box(14, y+7, 152, pitch-15))
        selected = darkest > .3
        if selected:
            focus.append(i)
        ink = np.quantile(glyphs, .01 if selected else .99)
        contrast = (max(ink, darkest)+.05) / (min(ink, darkest)+.05)
        if contrast < 4.5:
            raise AssertionError(f'{path} row {i+1}, ratio {contrast:.2f}')
        contrasts.append(contrast)
    assert len(focus)==1, (path,focus)
    return f'{width}x{height}', focus[0]+1, contrasts


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('tours', nargs='+')
    parser.add_argument('--settings',action='store_true',help='Also check the input test at the new motion option.')
    args = parser.parse_args()
    for name in args.tours:
        labels, selected = [], []
        for number, top, pitch, count in menus:
            size, row, ratios = check(root/'.local'/name/f'{number}.png',top,pitch,count)
            labels.extend(ratios)
            selected.append(row)
        print(f'{name} {size} {len(labels)} rows, lowest sampled contrast {min(labels):.2f}:1, focus {selected}')
    if args.settings:
        size, row, ratios = check(root/'.local'/'controls'/'options.png',112,44,12)
        assert row == 11, f'Expected blur row, got {row}'
        print(f'Options {size} blur row {row} contrast {ratios[row-1]:.2f}:1')
    print('PASS menu rows and one selection per screen')
