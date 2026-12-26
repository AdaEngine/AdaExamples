"""Run the real AdaEngine scene, snapshot optionally, require the actual outcome."""
import argparse
from capture import executable, window, grab, root
import time, re, subprocess

cli = argparse.ArgumentParser()
cli.add_argument('name')
cli.add_argument('--shots', action='store_true')
args, game = cli.parse_known_args()
directory = root / '.local' / args.name
directory.mkdir(parents=True, exist_ok=True)
path = directory / 'play.log'
exe = executable()
log = path.open('wb')
proc = subprocess.Popen([exe,'--playtest','--mute','--width','1280','--height','720',*game],
                        stderr=log, stdout=log, cwd=exe.parent)
begin = time.monotonic()
last_wave = 0
start = None
next_shot = 0
finish = False
wave_start = re.compile(r'^WAVE (\d+) ', re.MULTILINE)
try:
    while proc.poll() is None:
        now = time.monotonic()
        if now - begin > 200: raise TimeoutError('No end screen after 200s')
        data = path.read_text(encoding="utf-8",errors="replace")
        waves = wave_start.findall(data)
        if waves and int(waves[-1]) != last_wave:
            if not start: start = now
            last_wave = int(waves[-1])
            print(data.split('WAVE ')[-1].splitlines()[0],flush=True)
        if args.shots and start:
            if 'BATTLE' in data:
                if not finish:
                    time.sleep(.28)
                    grab(window(proc.pid),directory/'end.png')
                    finish=True
            elif now-start >= next_shot:
                grab(window(proc.pid),directory/f'{next_shot:03d}.png')
                next_shot+=2
        time.sleep(.033 if args.shots else .22)
finally:
    if proc.poll() is None: proc.terminate()
    proc.wait()
    log.close()
text = path.read_text(encoding="utf-8",errors="replace")
# Survival exits on the sixth wave. Its final line may have arrived after
# the last poll, so evaluate the complete log only after the writer exits.
waves = wave_start.findall(text)
print(text[-550:])
if proc.returncode: raise RuntimeError(f'game exited with status {proc.returncode}')
if '--idle' in game:
    assert 'BATTLE fallen' in text
elif '--survival' in game:
    assert 'OVERTIME' in text and waves == ['1','2','3','4','5','6']
else:
    assert waves==['1','2','3','4'] and 'BATTLE cleared' in text and 'kills=49' in text
assert 'submissions=' in text and 'p95=' in text
print('PASS', args.name)
