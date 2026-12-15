#!/usr/bin/env python3
"""Horizon PE: plays the game with each set of packs tools/pack_probe_fetch.py downloaded, the way
a player meets them, and says where one hangs, fails or runs out of memory.

    xvfb-run -a python3 tools/pack_probe.py --client target/fast/horizon-client \\
        --resources resources --packs DIR [--only NAME ...] [--memory-mb N]

For each set, in a home of its own:
  cold  the game started with the pack already selected (options.txt `resourcePacks`, or
        horizon-graphics.txt `pickedShaderPack`): the start an iPhone makes after the pack was
        picked, which is where players see the logo and nothing more. The time to the title
        screen, the peak memory, then a world opened and a screenshot.
  warm  (resource packs) the game started with no pack and a world open, then the pack selected
        from the options (`options-set resourcePacks`): the in-game install. The reload's time and
        peak memory, the world still drawing afterwards.
A stage that does not finish in time is a hang: every thread's stack is printed (gdb). Results go to
DIR/report.json, the job summary and one annotation per set.
"""
import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from integration_env import game_environment  # noqa: E402


def command(endpoint, line, timeout=60):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.settimeout(timeout)
        connection.connect(str(endpoint))
        connection.sendall((line + '\n').encode())
        with connection.makefile('r') as reply:
            return json.loads(reply.readline())


class Hang(Exception):
    pass


class Game:
    def __init__(self, args, home, label):
        self.home = home
        self.label = label
        self.endpoint = home / 'c.sock'
        self.endpoint.unlink(missing_ok=True)
        self.log_path = home / f'{label}.log'
        self.log = self.log_path.open('w+')
        env = {**game_environment({**os.environ}, home), 'HORIZON_HOME': str(home)}
        if args.memory_mb:
            env['HORIZON_MEMORY_LIMIT_MB'] = str(args.memory_mb)
        self.started = time.monotonic()
        self.process = subprocess.Popen([
            str(args.client), '--resources', str(args.resources), '--render-distance', '2',
            '--test-terrain', '--control-socket', str(self.endpoint), '--timeout-seconds', '1500',
            '--offscreen',
        ], cwd=home, env=env, stdout=self.log, stderr=subprocess.STDOUT)
        self.peak_kib = 0
        self.watching = True
        threading.Thread(target=self.watch, daemon=True).start()

    def watch(self):
        while self.watching and self.process.poll() is None:
            try:
                for line in Path(f'/proc/{self.process.pid}/status').read_text().splitlines():
                    if line.startswith('VmRSS:'):
                        self.peak_kib = max(self.peak_kib, int(line.split()[1]))
            except OSError:
                pass
            time.sleep(0.2)

    def __call__(self, line, timeout=60):
        return command(self.endpoint, line, timeout)

    def wait(self, line, predicate, timeout, what):
        deadline = time.monotonic() + timeout
        last = None
        while time.monotonic() < deadline:
            if self.process.poll() is not None:
                raise Hang(f'{what}: the game ended (exit {self.process.returncode})')
            try:
                last = self(line, timeout=30)
                if predicate(last):
                    return last
            except (FileNotFoundError, ConnectionRefusedError):
                pass
            except (socket.timeout, TimeoutError):
                last = 'the control socket did not answer in 30 s (the window thread is blocked)'
            except (KeyError, TypeError, IndexError, json.JSONDecodeError):
                pass
            time.sleep(0.25)
        raise Hang(f'{what}: not in {timeout} s; last answer: {str(last)[:300]}')

    def stacks(self):
        if self.process.poll() is not None or not shutil.which('gdb'):
            return ''
        try:
            out = subprocess.run(
                ['gdb', '-p', str(self.process.pid), '-batch', '-ex', 'set pagination off',
                 '-ex', 'thread apply all bt 40'],
                capture_output=True, text=True, timeout=180).stdout
        except subprocess.TimeoutExpired:
            return 'gdb did not finish'
        # Only the frames of the game's own code and the threads' names: the rest is noise.
        keep = []
        for line in out.splitlines():
            if line.startswith('Thread ') or ' in horizon' in line or ' in starling' in line \
                    or 'std::thread' in line or ' in wgpu' in line or ' in image' in line \
                    or ' in zip' in line or ' in png' in line:
                keep.append(line.strip()[:220])
        return '\n'.join(keep)

    def tail(self, lines=40):
        self.log.flush()
        text = self.log_path.read_text(errors='replace').splitlines()
        return '\n'.join(text[-lines:])

    def facts(self, limit=20):
        """What the load says of the packs' sizes and its own times."""
        keys = ('block sprites:', 'UI bundle ready', 'startup handoff', 'atlas', 'reduced',
                'resource reload', 'Reload', 'textures:', 'CEM', 'random textures')
        out = [line[:240] for line in self.log_path.read_text(errors='replace').splitlines()
               if any(k in line for k in keys)]
        return out[:limit]

    def notable(self, limit=25):
        """The log's panics, errors and the pack's warnings."""
        out = []
        for line in self.log_path.read_text(errors='replace').splitlines():
            low = line.lower()
            if 'panick' in low or ' error' in low or 'out of memory' in low or 'oom' in low \
                    or ('warn' in low and ('pack' in low or 'atlas' in low or 'texture' in low
                                           or 'shader' in low or 'cem' in low or 'model' in low)):
                out.append(line[:260])
        return out[:limit] + ([f'... {len(out) - limit} more'] if len(out) > limit else [])

    def stop(self):
        self.watching = False
        if self.process.poll() is None:
            try:
                self('quit', timeout=10)
                self.process.wait(timeout=30)
            except Exception:
                self.process.kill()
                self.process.wait(timeout=30)
        self.log.close()


def write_options(home, packs):
    listed = json.dumps(['vanilla'] + [f'file/{p}' for p in packs], separators=(',', ':'))
    (home / 'options.txt').write_text(
        f'version:4671\nresourcePacks:{listed}\nincompatibleResourcePacks:{listed}\n'
        'onboardAccessibility:false\ntutorialStep:none\nskipMultiplayerWarning:true\n',
        encoding='utf-8')


def open_world(game, seconds):
    game('open Probe 0 creative')
    return game.wait('status', lambda v: v['player'] is not None and v['pending_chunks'] == 0,
                     seconds, 'the world open')


def screenshot(game, path):
    try:
        game(f'screenshot {path}', timeout=120)
        return path.exists()
    except Exception:
        return False


def cold(args, pack_set, home, report):
    files = pack_set['files']
    if pack_set['kind'] == 'resource':
        write_options(home, files)
    else:
        write_options(home, [])
        (home / 'horizon-graphics.txt').write_text(f'pickedShaderPack:{files[0]}\n', encoding='utf-8')
    game = Game(args, home, 'cold')
    stage = 'title'
    try:
        game.wait('status', lambda v: v['screen'] == 'title' and not v.get('pack_reload'),
                  args.title_seconds, 'the title screen')
        report['cold_title_s'] = round(time.monotonic() - game.started, 1)
        report['cold_selected'] = game('status').get('resource_packs')
        stage = 'world'
        began = time.monotonic()
        status = open_world(game, args.world_seconds)
        report['cold_world_s'] = round(time.monotonic() - began, 1)
        time.sleep(5)
        status = game('status')
        report['cold_fps'] = status.get('fps')
        report['cold_screenshot'] = screenshot(game, home / 'cold.png')
        report['cold'] = 'ok'
    except Hang as e:
        report['cold'] = f'HANG at {stage}: {e}'
        report['cold_stacks'] = game.stacks()
        report['cold_tail'] = game.tail()
    finally:
        report['cold_peak_mib'] = game.peak_kib // 1024
        report['cold_notable'] = game.notable()
        report['cold_facts'] = game.facts()
        game.stop()


def warm(args, pack_set, home, report):
    write_options(home, [])
    game = Game(args, home, 'warm')
    stage = 'title'
    try:
        game.wait('status', lambda v: v['screen'] == 'title' and not v.get('pack_reload'),
                  args.title_seconds, 'the title screen')
        stage = 'world'
        open_world(game, args.world_seconds)
        before = game.peak_kib
        stage = 'reload'
        listed = json.dumps(['vanilla'] + [f'file/{p}' for p in pack_set['files']], separators=(',', ':'))
        began = time.monotonic()
        game(f'options-set resourcePacks {listed}', timeout=60)
        game.wait('status', lambda v: v['pack_reload'] is True, 20, 'the reload to start')
        game.wait('status', lambda v: not v['pack_reload'], args.reload_seconds, 'the reload to finish')
        report['warm_reload_s'] = round(time.monotonic() - began, 1)
        status = game('status')
        report['warm_selected'] = status.get('resource_packs')
        report['warm_reload_peak_extra_mib'] = (game.peak_kib - before) // 1024
        stage = 'after'
        game('key esc tap', timeout=30)
        time.sleep(5)
        report['warm_fps'] = game('status').get('fps')
        report['warm_screenshot'] = screenshot(game, home / 'warm.png')
        report['warm'] = 'ok'
    except Hang as e:
        report['warm'] = f'HANG at {stage}: {e}'
        report['warm_stacks'] = game.stacks()
        report['warm_tail'] = game.tail()
    finally:
        report['warm_peak_mib'] = game.peak_kib // 1024
        report['warm_notable'] = game.notable()
        report['warm_facts'] = game.facts()
        game.stop()


def annotate(level, title, text):
    """One annotation (a step keeps only ten of each level): the first 4000 characters."""
    text = text[:4000].replace('%', '%25').replace('\r', '').replace('\n', '%0A')
    print(f'::{level} title={title}::{text}', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--client', type=Path, required=True)
    parser.add_argument('--resources', type=Path, required=True)
    parser.add_argument('--packs', type=Path, required=True)
    parser.add_argument('--only', nargs='*', default=[])
    parser.add_argument('--memory-mb', type=int, default=0)
    parser.add_argument('--title-seconds', type=int, default=420)
    parser.add_argument('--world-seconds', type=int, default=300)
    parser.add_argument('--reload-seconds', type=int, default=420)
    parser.add_argument('--no-warm', action='store_true')
    parser.add_argument('--tag', default='', help='said in the names of this run\'s results')
    args = parser.parse_args()
    args.client, args.resources = args.client.resolve(), args.resources.resolve()
    sets = json.loads((args.packs / 'sets.json').read_text())
    if args.only:
        sets = [s for s in sets if s['name'] in args.only]
    reports = []
    shots = args.packs / 'shots'
    shots.mkdir(exist_ok=True)
    for pack_set in sets:
        report = {'name': pack_set['name'] + args.tag, 'kind': pack_set['kind'], 'files': pack_set['files'],
                  'memory_mb': args.memory_mb}
        print(f'== {pack_set["name"]}', flush=True)
        with tempfile.TemporaryDirectory(prefix='probe-', dir='/tmp') as directory:
            home = Path(directory)
            folder = home / ('resourcepacks' if pack_set['kind'] == 'resource' else 'shaderpacks')
            folder.mkdir()
            for name in pack_set['files']:
                try:
                    os.link(args.packs / name, folder / name)
                except OSError:
                    shutil.copy(args.packs / name, folder / name)
            cold(args, pack_set, home, report)
            if pack_set['kind'] == 'resource' and not args.no_warm:
                warm(args, pack_set, home, report)
            for shot in ('cold.png', 'warm.png'):
                if (home / shot).exists():
                    shutil.copy(home / shot, shots / f'{report["name"]}-{shot}')
            for log in ('cold.log', 'warm.log'):
                if (home / log).exists():
                    shutil.copy(home / log, shots / f'{report["name"]}-{log}')
        reports.append(report)
        brief = {k: v for k, v in report.items()
                 if not k.endswith(('_stacks', '_tail', '_notable', '_facts', 'selected'))}
        print(json.dumps(brief), flush=True)
        failed = any(str(report.get(k, 'ok')) != 'ok' for k in ('cold', 'warm'))
        detail = json.dumps(brief)
        for key in ('cold_stacks', 'warm_stacks', 'cold_tail', 'warm_tail'):
            if report.get(key):
                detail += f'\n--- {key}\n{report[key]}'
        for key in ('cold_facts', 'warm_facts', 'cold_notable', 'warm_notable'):
            if report.get(key):
                detail += f'\n--- {key}\n' + '\n'.join(report[key])
        annotate('error' if failed else 'notice', report['name'], detail)
    (args.packs / f'report{args.tag}.json').write_text(json.dumps(reports, indent=1), encoding='utf-8')
    summary = os.environ.get('GITHUB_STEP_SUMMARY')
    if summary:
        with open(summary, 'a') as out:
            out.write('| set | cold | title s | world s | peak MiB | warm | reload s | +MiB |\n|---|---|---|---|---|---|---|---|\n')
            for r in reports:
                out.write(f"| {r['name']} | {str(r.get('cold'))[:60]} | {r.get('cold_title_s')} | {r.get('cold_world_s')} | "
                          f"{r.get('cold_peak_mib')} | {str(r.get('warm', '-'))[:60]} | {r.get('warm_reload_s', '-')} | "
                          f"{r.get('warm_reload_peak_extra_mib', '-')} |\n")


if __name__ == '__main__':
    main()
