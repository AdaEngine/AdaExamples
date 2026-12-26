"""Measure changes in the game's WGC compositor surface. No desktop capture or image files."""
import argparse
import csv
import ctypes
import math
import re
import subprocess
import sys
import threading
import time
import win32api
import win32gui
import win32process

sys.dont_write_bytecode = True
from capture import executable, root, window

TICKS = 10_000_000  # WGC SystemRelativeTime is QPC expressed in 100 ns units.
frequency = ctypes.c_int64()
ctypes.windll.kernel32.QueryPerformanceFrequency(ctypes.byref(frequency))


def stamp():
    value = ctypes.c_int64()
    ctypes.windll.kernel32.QueryPerformanceCounter(ctypes.byref(value))
    return value.value * TICKS // frequency.value


class SystemLoad:
    """Only sample the target game and machine-wide counters, never other windows."""
    def __init__(self, path):
        self.path = path
        self.previous = None
        self.samples = []

    def record(self, game, hwnd):
        idle, kernel, user = (ctypes.c_ulonglong() for _ in range(3))
        if not ctypes.windll.kernel32.GetSystemTimes(ctypes.byref(idle),ctypes.byref(kernel),ctypes.byref(user)):
            raise ctypes.WinError()
        current = (idle.value, kernel.value + user.value)
        busy = 0
        if self.previous and current[1] > self.previous[1]:
            busy = round(100 * (1-(current[0]-self.previous[0])/(current[1]-self.previous[1])),1)
        self.previous = current
        available = win32api.GlobalMemoryStatusEx()['AvailPhys'] // (1024*1024)
        active = win32gui.GetForegroundWindow() == hwnd
        try:
            mem = win32process.GetProcessMemoryInfo(int(game._handle))
        except win32api.error:
            if game.poll() is not None: return
            raise
        self.samples.append((stamp(), int(active), busy, available, mem['WorkingSetSize']//(1024*1024), mem['PageFaultCount']))

    def save(self):
        with self.path.open('w', newline='') as stream:
            writer = csv.writer(stream)
            writer.writerow(['qpc_100ns','foreground','cpu_percent','free_mb','game_mb','game_faults'])
            writer.writerows(self.samples)


def record(directory, flags, width, height):
    load = SystemLoad(directory/'load.csv')
    helper = root / '.local/display/Display.exe'
    inputs = [root / 'Checks' / name for name in ('Display.cpp', 'Display.cmd')]
    if not helper.is_file() or helper.stat().st_mtime < max(f.stat().st_mtime for f in inputs):
        subprocess.run(['cmd.exe', '/d', '/c', r'Checks\Display.cmd'], cwd=root, check=True)
    exe = executable()
    if not exe.is_file() or exe.name.lower() != 'zergrush.exe':
        raise RuntimeError('ZG_EXE must identify a local ZergRush.exe test build')
    cmd = [exe, '--playtest', '--mute', '--width', str(width), '--height', str(height), *flags]
    print('Running', *cmd, flush=True)
    with (directory / 'play.log').open('wb') as log, \
         (directory / 'events.csv').open('w', newline='', encoding='utf8') as events, \
         (directory / 'frames.csv').open('wb') as frames, \
         (directory / 'display.log').open('wb') as trace:
        log.write(("TEST " + " ".join(cmd[1:]) + "\n").encode("ascii"))
        writer = csv.writer(events)
        writer.writerow(['qpc_100ns', 'event'])
        game = subprocess.Popen(cmd, cwd=exe.parent, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)

        def copy_log():
            for data in game.stdout:
                now = stamp()
                log.write(data)
                log.flush()
                if data.startswith((b'WAVE ', b'BATTLE ', b'OVERTIME ')):
                    line = data.decode('utf8', errors='replace').strip()
                    writer.writerow([now, line])
                    events.flush()
                    print(line, flush=True)

        reader = threading.Thread(target=copy_log, daemon=True)
        reader.start()
        display = None
        try:
            start = time.monotonic()
            while game.poll() is None:
                if time.monotonic() - start > 240:
                    raise RuntimeError('Test run timed out')
                if display is None:
                    hwnd = window(game.pid)
                    if hwnd:
                        display = subprocess.Popen([helper, str(game.pid), str(hwnd)], cwd=root,
                                                   stdin=subprocess.DEVNULL, stdout=frames, stderr=trace)
                    time.sleep(.015)
                else:
                    if display.poll() is not None and game.poll() is None:
                        raise RuntimeError('WGC helper exited early. See display.log')
                    load.record(game, hwnd)
                    time.sleep(.05)
        finally:
            load.save()
            if game.poll() is None:
                game.terminate()
            game.wait()
            reader.join()
            game.stdout.close()
            if display:
                try:
                    display.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    display.terminate()
                    display.wait()
        if game.returncode or not display or display.returncode:
            raise RuntimeError('Capture failed. See play.log and display.log')


def summarize(directory):
    log = (directory / "play.log").read_text(encoding="utf8", errors="replace")
    launch = next((line for line in log.splitlines() if line.startswith("TEST ")), "")
    resolutions = [line for line in log.splitlines() if line.startswith("RESOLUTION ")]
    waves = {}
    finished = None
    with (directory / 'events.csv').open(newline='', encoding='utf8') as stream:
        for row in csv.DictReader(stream):
            when = int(row['qpc_100ns'])
            line = row['event']
            wave = re.match(r'WAVE (\d+) tick=(\d+) ', line)
            if wave:
                waves[int(wave[1])] = when
            elif line.startswith(('BATTLE ', 'OVERTIME ')):
                finished = when, line
    if not finished:
        raise RuntimeError('Missing BATTLE or OVERTIME marker')
    end, outcome = finished
    overtime = outcome.startswith('OVERTIME ')
    if launch and ("--survival" in launch.split()) != overtime:
        raise RuntimeError("Survival must reach wave 6 and report OVERTIME")
    if launch and not overtime:
        expected_easy = str("--easy" in launch.split()).lower()
        if f"easy={expected_easy}" not in outcome:
            raise RuntimeError("Logged difficulty does not match the test options")
    final = 5 if overtime else 4
    expected = list(range(1, 7 if overtime else 5))
    if list(waves) != expected or (not overtime and not re.search(r'^BATTLE cleared .*\bkills=49\b', outcome)):
        raise RuntimeError(f'Incomplete test: waves={list(waves)}, outcome={outcome}')
    with (directory / 'frames.csv').open(newline='', encoding='utf8') as stream:
        # WGC can deliver two samples stamped on the same compositor tick.
        # Keep the first, without counting an additional display interval.
        # Preserve the unmodified callbacks in frames.csv for re-analysis.
        raw = []
        coincident = 0
        for sample in csv.DictReader(stream):
            if raw and sample['qpc_100ns'] == raw[-1]['qpc_100ns']:
                coincident += 1
                continue
            raw.append(sample)
        frames = [(int(r['qpc_100ns']), int(r['changed'])) for r in raw]
    zero = waves[1]
    begin = zero + 2*TICKS
    if not frames or frames[0][0] > begin or frames[-1][0] < end - TICKS//2:
        raise RuntimeError('WGC did not span the battle. See display.log and events.csv')
    if any(b[0] <= a[0] for a, b in zip(frames, frames[1:])):
        raise RuntimeError('Repeated or reversed WGC timestamp')
    changed = [t for t, different in frames if different and begin <= t < end]
    with (directory / 'intervals.csv').open('w', newline='', encoding='utf8') as stream:
        writer = csv.writer(stream)
        writer.writerow(['qpc_100ns', 'battle_s', 'wave', 'delta_ms'])
        for a, b in zip(changed, changed[1:]):
            phase = max(i for i, t in waves.items() if t <= b)
            writer.writerow([b, f'{(b-zero)/TICKS:.7f}', phase, f'{(b-a)/10000:.4f}'])
    sections = [('battle', begin, end), ('waves3+4', waves[3], waves.get(5, end))]
    for n in range(1, final + 1):
        sections.append((f'wave{n}', max(begin, waves[n]), end if n == final else waves[n+1]))
    report = [
        'Windows Graphics Capture: changes in the Zerg Rush compositor surface.',
        'Not physical display refresh or engine submissions. Small scene regions can miss changes elsewhere.',
        'QPC boundaries use arrival of game log lines. First 2 s and results screen excluded.',
        'Mean Hz counts changed samples over the full interval. Quantiles use complete gaps (nearest rank).',
        (directory / 'display.log').read_text(encoding='utf8', errors='replace').strip(),
        f'Coalesced {coincident} coincident WGC timestamps, keeping the first callback per tick.',
        *([launch] if launch else []), *resolutions, outcome,
    ]
    if 'region_mask' in raw[0]:
        masks = [int(row['region_mask']) for row in raw if begin <= int(row['qpc_100ns']) < end]
        assert sum(mask != 0 for mask in masks) == len(changed)
        regions = [sum(bool(mask & (1 << bit)) for mask in masks) for bit in range(4)]
        report.append(f'Changes per region {regions}, in any region {len(changed)}, outside first only {len(changed)-regions[0]}')
    if (directory/'load.csv').is_file():
        with (directory/'load.csv').open() as stream:
            samples = [row for row in csv.DictReader(stream) if begin <= int(row['qpc_100ns']) < end]
        if samples:
            active = sum(int(row['foreground']) for row in samples)
            free = min(int(row['free_mb']) for row in samples)
            cpu = sum(float(row['cpu_percent']) for row in samples)/len(samples)
            largest = max(int(b['qpc_100ns']) - int(a['qpc_100ns']) for a,b in zip(samples,samples[1:]))
            report.append(f'Game foreground {active}/{len(samples)} polls, CPU mean {cpu:.1f}%, available RAM min {free} MiB, longest poll gap {largest/10000:.1f}ms')
    with (directory / 'summary.csv').open('w', newline='', encoding='utf8') as stream:
        writer = csv.writer(stream)
        writer.writerow(['phase','start_s','end_s','samples','changes','mean_hz',
                         'mean_ms','p50_ms','p95_ms','p99_ms','max_ms'])
        for name, a, b in sections:
            seen = sum(a <= t < b for t, _ in frames)
            values = [t for t in changed if a <= t < b]
            gaps = sorted((t2-t1)/10000 for t1,t2 in zip(values, values[1:]))
            if not gaps:
                raise RuntimeError(f'No changed frame intervals in {name}')
            rate = len(values)*TICKS/(b-a)
            mean = sum(gaps)/len(gaps)
            p50,p95,p99 = [gaps[math.ceil(q*len(gaps))-1] for q in (.50,.95,.99)]
            writer.writerow([name, f'{(a-zero)/TICKS:.5f}', f'{(b-zero)/TICKS:.5f}', seen, len(values),
                             f'{rate:.3f}', f'{mean:.4f}', p50, p95, p99, gaps[-1]])
            report.append(f'{name:9s} {len(values)}/{seen} changed over {(b-a)/TICKS:.2f}s: '
                          f'{rate:.2f} Hz mean={mean:.2f}ms p50={p50:.2f}ms '
                          f'p95={p95:.2f}ms p99={p99:.2f}ms max={gaps[-1]:.2f}ms')
    text = '\n'.join(report) + '\n'
    (directory / 'summary.txt').write_text(text, encoding='utf8')
    print(text, end='')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('name', help='output directory name under .local')
    switches = ('fast','survival','second','easy','no-blur','strong-blur','serial')
    parser.add_argument('--width',type=int,default=1280,help='Logical width. Read actual pixel dimensions in summary.txt.')
    parser.add_argument('--height',type=int,default=720)
    for key in switches:
        parser.add_argument('--'+key, action='store_true')
    parser.add_argument('--summarize', action='store_true', help='reuse saved measurements')
    args = parser.parse_args()
    if not re.fullmatch(r'[A-Za-z0-9_-]+', args.name):
        parser.error('Choose a simple directory name without slashes')
    location = root / '.local' / args.name
    location.mkdir(parents=True, exist_ok=True)
    if not args.summarize:
        record(location, ['--'+k for k in switches if getattr(args,k.replace('-', '_'))],args.width,args.height)
    summarize(location)
