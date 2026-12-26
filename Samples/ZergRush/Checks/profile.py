"""Check the real settings directory and record in a fresh per-process user profile."""
import json
import os
import pathlib
import tempfile
import sys
import time
import subprocess
import win32api, win32con, win32process, win32gui
from capture import executable, window, grab, root

profile=root/'.local'/'savecheck'
profile.mkdir(parents=True,exist_ok=True)
sandbox=pathlib.Path(tempfile.mkdtemp(dir=profile))
settings=sandbox/'ZergRush'/'settings.json'
settings.parent.mkdir()
settings.write_text('broken',encoding='utf-8')
env=os.environ.copy()
env['LOCALAPPDATA']=str(sandbox)
exe=executable()
controls=[] if '--live' in sys.argv else ['--posted-input']

def run(stage):
    logfile=profile/f'run{stage}.log'
    with logfile.open('wb') as log:
        proc=subprocess.Popen([exe,'--trace','--mute','--width','900','--height','560',*controls],
                              stderr=log,stdout=log,cwd=exe.parent,env=env)
        def output():
            return logfile.read_text(encoding='utf8',errors='replace')
        def await_condition(ready, duration=4):
            deadline=time.monotonic()+duration
            while time.monotonic()<deadline and proc.poll() is None:
                if ready(): return
                time.sleep(.025)
            raise RuntimeError(output()[-1400:])
        try:
            await_condition(lambda:'READY' in output(),45)
            hwnd=window(proc.pid)
            print('Game has foreground',win32gui.GetForegroundWindow()==hwnd,flush=True)
            def key(code,hold=.065):
                assert win32process.GetWindowThreadProcessId(hwnd)[1]==proc.pid
                p=1+(win32api.MapVirtualKey(code,0)<<16)
                if code in [37,38,39,40]:p+=1<<24
                win32gui.PostMessage(hwnd,win32con.WM_KEYDOWN,code,p)
                time.sleep(hold)
                win32gui.PostMessage(hwnd,win32con.WM_KEYUP,code,p|0xC0000000)
                time.sleep(.07)
            def state(name,focus=0,duration=4):
                def match():
                    states=[line for line in output().splitlines() if line.startswith("STATE ")]
                    return states and states[-1].startswith('STATE '+name+' focus='+str(focus)+' ')
                await_condition(match,duration)
            def saved(condition):
                # OPTIONS is emitted before the atomic replacement. Under disk
                # pressure that line can precede the new settings by a frame.
                def complete():
                    try:
                        return condition(json.loads(settings.read_text(encoding='utf-8')))
                    except (json.JSONDecodeError, FileNotFoundError):
                        return False
                await_condition(complete)
                return json.loads(settings.read_text(encoding='utf-8'))
            time.sleep(.4)
            # Start keyboard traversal from a known hit target. The OS may
            # have restored the pointer over a different row during startup.
            _,_,w,h=win32gui.GetClientRect(hwnd)
            scale=min(w/1120,h/720)
            point=win32api.MAKELONG(round(176*scale+max(0,(w-1570*scale)*.25)),
                                    round(346*scale+(h-720*scale)*.5))
            assert win32process.GetWindowThreadProcessId(hwnd)[1]==proc.pid
            win32gui.PostMessage(hwnd,win32con.WM_MOUSEMOVE,0,point)
            state('title')
            if stage==0:
                # The unreadable settings file must yield default values.
                for i in [1,2,3]:
                    key(9)
                    state('title',i)
                key(13)
                state('settings')
                key(39)
                await_condition(lambda:'sense=6' in output())
                for i in range(1,8):
                    key(9)
                    state('settings',i)
                key(39)
                await_condition(lambda:'easy=false' in output())
                for i in [8,9,10]:
                    key(9)
                    state('settings',i)
                key(39)
                if saved(lambda s:'blur' in s)['blur'] != 2:
                    # A clean Windows profile with animations disabled starts at Off.
                    key(39)
                    saved(lambda s:s.get('blur')==2)
                key(27)
                state('title')
                key(13)
                state('fighting')
                key(ord('E'))
                state('fallen',duration=45)
                time.sleep(.48)
                grab(hwnd,profile/'defeat.png')
                data=saved(lambda s:s['record']>0)
                assert data['record']>0 and data['sense']==6 and data['easy']==False and data['blur']==2
                print('Saved',data,flush=True)
                key(13)
                state('fighting')
                state('fallen',duration=45)
                key(9)
                state('fallen',1)
                key(13)
                state('title')
            elif stage==1:
                grab(hwnd,profile/'record.png')
                key(38)
                state('title',5)
                key(38)
                state('title',4)
                key(39)
                await_condition(lambda:'second=true' in output())
                data=saved(lambda s:s['secondTrack'])
                assert data['record']>0 and data['sense']==6 and data['easy']==False and data['secondTrack'] and data['blur']==2
                assert 'blur=2' in output()
                print('Read back',data,flush=True)
                for n in [5,0,1]:
                    key(40)
                    state('title',n)
                key(13)
                state('fighting')
                key(ord('E'),.62)
                key(27)
                state('paused')
                survival=saved(lambda s:s['survivalRecord']>0)
                assert survival['record']==data['record'] and survival['survivalRecord']>0, survival
                print('Paused during survival',survival,flush=True)
                key(38)
                state('paused',4)
                key(13)
                state('title')
                assert survival==json.loads(settings.read_text(encoding='utf-8'))
            else:
                # Save an unrelated change through the game to test decoding,
                # preserving scores and the default for a pre-blur profile.
                prior=json.loads(settings.read_text(encoding='utf-8'))
                key(38)
                state('title',5)
                key(38)
                state('title',4)
                key(39)
                await_condition(lambda:'second=false' in output())
                assert 'blur=0' in output()
                prior['secondTrack']=False
                assert saved(lambda s:not s['secondTrack'])==prior
                print('Loaded pre-blur profile with reduced motion and both records',flush=True)
            win32gui.PostMessage(hwnd,win32con.WM_CLOSE,0,0)
            proc.wait(timeout=8)
            if proc.returncode:raise RuntimeError('Exit '+str(proc.returncode))
        finally:
            if proc.poll() is None:proc.terminate()
            proc.wait()
run(0)
run(1)
legacy=json.loads(settings.read_text(encoding='utf-8'))
del legacy['blur']
legacy['steady']=True
settings.write_text(json.dumps(legacy),encoding='utf-8')
run(2)
print('PASS fallback, keyboard, loss, retry, independent records, strong blur and pre-blur profiles',
      'posted Win32 messages' if controls else 'live capture')
