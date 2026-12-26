"""Click both end-screen choices after full runs of the real rules and renderer."""
import time, win32api, win32con, win32gui, win32process, subprocess
from capture import executable, root, grab, window

base=root/'.local'/'results'
base.mkdir(parents=True,exist_ok=True)
exe=executable()

def exercise(lost,again):
    name=('loss' if lost else 'win')+('-replay' if again else '-home')
    trace=base/(name+'.log')
    with trace.open('wb') as log:
        proc=subprocess.Popen([exe,'--input-check','--playtest','--mute','--width','920','--height','560',
                               *(['--idle'] if lost else [])],stdout=log,stderr=log,cwd=exe.parent)
        def output():
            return trace.read_text(encoding='utf-8',errors='replace')
        def wait(phase,seconds):
            deadline=time.monotonic()+seconds
            while proc.poll() is None and time.monotonic()<deadline:
                states=[x for x in output().splitlines() if x.startswith('STATE')]
                if states and states[-1].startswith('STATE '+phase+' '):
                    time.sleep(.28)
                    return
                time.sleep(.05)
            raise RuntimeError(output()[-1400:])
        try:
            wait('fallen' if lost else 'cleared',90)
            hwnd=window(proc.pid)
            if hwnd is None: raise RuntimeError('No matching window')
            assert 'BATTLE fallen' in output() if lost else 'kills=49' in output()
            grab(hwnd,base/(name+'.png'))
            _,_,w,h=win32gui.GetClientRect(hwnd)
            scale=min(w/1120,h/720)
            pt=win32api.MAKELONG(round(178*scale+max(0,(w-1570*scale)*.25)),
                                round((527 if again else 589)*scale+(h-720*scale)*.5))
            def send(msg,code,param=pt):
                assert win32process.GetWindowThreadProcessId(hwnd)[1]==proc.pid
                win32gui.PostMessage(hwnd,msg,code,param)
            send(win32con.WM_MOUSEMOVE,0)
            time.sleep(.1)
            send(win32con.WM_LBUTTONDOWN,1)
            time.sleep(.055)
            send(win32con.WM_LBUTTONUP,0)
            wait('fighting' if again else 'title',4)
            if again: assert 'STATE fighting focus=0 audio=0.0' in output().split('BATTLE')[-1]
            send(win32con.WM_CLOSE,0,0)
            proc.wait(timeout=8)
            assert proc.returncode==0
            print('PASS',name,flush=True)
        finally:
            if proc.poll() is None:proc.terminate()
            proc.wait()

for lost in (True,False):
    for again in (True,False):exercise(lost,again)
