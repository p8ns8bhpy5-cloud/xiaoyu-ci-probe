#!/usr/bin/env python3
"""Generate 1:1 preference panels for Xiaoyu from the DynamicSeth panel dump.

Keys / defaults / ranges / titles are copied verbatim; only the preference domain,
Darwin notification name, controller class names and the per-page plist/icon keys
are renamed to the Xiaoyu namespace.
"""
import json, plistlib, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(os.path.dirname(ROOT), 'research_dynamicseth', 'analysis', 'prefs_full.json')
OUT = os.path.join(ROOT, 'AxsXiaoyuPrefs', 'Resources')

RENAME = {
    'com.whoops.dynamicseth': 'com.axs.xiaoyu',
    'com.whoops.dynamicseth/prefs': 'com.axs.xiaoyu/prefs',
    'DSPageController': 'AxsXiaoyuPageController',
    'DSHoldGestureController': 'AxsXiaoyuHoldGestureController',
    'dsPlist': 'xyPlist',
    'dsColor': 'xyColor',
    'dsSymbol': 'xySymbol',
    'dsBit': 'xyBit',
}


def conv(obj):
    if isinstance(obj, str):
        for k, v in RENAME.items():
            obj = obj.replace(k, v)
        return obj
    if isinstance(obj, list):
        return [conv(x) for x in obj]
    if isinstance(obj, dict):
        return {k: conv(v) for k, v in obj.items()}
    return obj


def main():
    data = json.load(open(SRC))
    os.makedirs(OUT, exist_ok=True)
    names = {'Root': 'AxsXiaoyuRoot'}
    for panel in ['Appearance', 'Motion', 'Gestures', 'Notch', 'Activities', 'Notices', 'Experimental']:
        names[panel] = 'AxsXiaoyu' + panel
    for src_name, out_name in names.items():
        plist = conv(data[src_name + '.plist'])
        # Root links to the renamed panel plists.
        for item in plist.get('items', []):
            if isinstance(item, dict) and item.get('cell') == 'PSLinkCell' and 'xyPlist' in item:
                item['xyPlist'] = 'AxsXiaoyu' + item['xyPlist']
        out = os.path.join(OUT, out_name + '.plist')
        with open(out, 'wb') as f:
            plistlib.dump(plist, f, sort_keys=False)
        print(out)


if __name__ == '__main__':
    main()
