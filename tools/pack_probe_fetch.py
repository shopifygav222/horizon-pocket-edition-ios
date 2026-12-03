#!/usr/bin/env python3
"""Horizon PE: resource packs and shader packs players ask for, from Modrinth, for
.github/workflows/pack-probe.yml (tools/pack_probe.py plays the game with each).

    pack_probe_fetch.py DIR [--resource SLUG ...] [--shader SLUG ...] [--top N] [--top-shaders N]

Each project's newest file made for the game's version (26.3), else its newest file, checked
against its SHA-512, into DIR. A version with several files (Patrix: the basic pack, then its
models and bonus parts) gives two sets: its primary file alone, and every file stacked, primary at
the bottom. Writes DIR/sets.json: [{"name", "kind": "resource"|"shader", "files": [...]}, ...].
Nothing here is ever committed.
"""
import argparse
import hashlib
import json
import time
import urllib.parse
import urllib.request
from pathlib import Path

API = 'https://api.modrinth.com/v2'
AGENT = 'horizon-pe-ci/1.0 (resource pack compatibility probe)'
GAME = '26.3'


def get(url):
    for attempt in range(4):
        try:
            request = urllib.request.Request(url, headers={'User-Agent': AGENT})
            with urllib.request.urlopen(request, timeout=120) as r:
                return r.read()
        except Exception as e:  # a busy API or a dropped connection: try again, then give up
            if attempt == 3:
                raise
            time.sleep(5 * (attempt + 1))


def top(kind, count, text=''):
    facets = urllib.parse.quote(json.dumps([[f'project_type:{kind}']]))
    query = f'&query={urllib.parse.quote(text)}' if text else ''
    hits = json.loads(get(f'{API}/search?facets={facets}&index={"relevance" if text else "downloads"}'
                          f'&limit={count}{query}'))['hits']
    return [h['slug'] for h in hits]


def fetch(slug, out, kind):
    versions = json.loads(get(f'{API}/project/{slug}/version'))
    usable = [v for v in versions if any(f['filename'].endswith('.zip') for f in v['files'])]
    if not usable:
        print(f'{slug}: no zip file, left out')
        return []
    made_for = [v for v in usable if GAME in v.get('game_versions', [])]
    version = (made_for or usable)[0]
    files = [f for f in version['files'] if f['filename'].endswith('.zip')]
    files.sort(key=lambda f: (not f.get('primary'), f['filename']))
    names = []
    for file in files:
        name = f"{slug}--{file['filename']}".replace(' ', '_')
        path = out / name
        if not path.exists():
            data = get(file['url'])
            if hashlib.sha512(data).hexdigest() != file['hashes']['sha512']:
                raise SystemExit(f'{slug}: the file is not the one Modrinth lists')
            path.write_bytes(data)
        names.append(name)
        print(f"{slug}: {version['version_number']} for {version.get('game_versions', [])[-3:]}: "
              f"{file['filename']} ({path.stat().st_size // 1024} KiB)")
    sets = [{'name': slug, 'kind': kind, 'files': names[:1]}]
    if kind == 'resource' and len(names) > 1:
        sets.append({'name': f'{slug}+all', 'kind': kind, 'files': names})
    return sets


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('out', type=Path)
    parser.add_argument('--resource', nargs='*', default=[])
    parser.add_argument('--shader', nargs='*', default=[])
    parser.add_argument('--find-shader', nargs='*', default=[], help='the best match of each words on Modrinth')
    parser.add_argument('--find-resource', nargs='*', default=[], help='the best match of each words on Modrinth')
    parser.add_argument('--top', type=int, default=0, help='also the N most downloaded resource packs')
    parser.add_argument('--top-shaders', type=int, default=0, help='also the N most downloaded shader packs')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    wanted = [(s, 'resource') for s in args.resource] + [(s, 'shader') for s in args.shader]
    for text in args.find_resource:
        try:
            wanted += [(s, 'resource') for s in top('resourcepack', 1, text)]
        except Exception as e:
            print(f'{text}: {e}')
    for text in args.find_shader:
        try:
            wanted += [(s, 'shader') for s in top('shader', 1, text)]
        except Exception as e:
            print(f'{text}: {e}')
    if args.top:
        wanted += [(s, 'resource') for s in top('resourcepack', args.top)]
    if args.top_shaders:
        wanted += [(s, 'shader') for s in top('shader', args.top_shaders)]
    sets, seen = [], set()
    for slug, kind in wanted:
        if slug in seen:
            continue
        seen.add(slug)
        try:
            sets += fetch(slug, args.out, kind)
        except Exception as e:  # one project out of reach leaves the others
            print(f'{slug}: {e}, left out')
    (args.out / 'sets.json').write_text(json.dumps(sets, indent=1), encoding='utf-8')
    print(len(sets), 'sets')


if __name__ == '__main__':
    main()
