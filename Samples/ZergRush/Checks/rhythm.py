"""Post real input edges at offsets from the active XAudio2 sample counter."""
from capture import executable, window, root
import time, win32api, win32con, win32gui, win32process, subprocess, re, threading, queue

dest=root/'.local'/'sync'
dest.mkdir(exist_ok=True,parents=True)
exe=executable()
for track in [1,2]:
    log=(dest/f'track{track}.log').open('w',encoding='utf-8')
    events=queue.Queue()
    proc=subprocess.Popen([exe,'--input-check','--audio-check','--width','900','--height','560'],
                          stdout=subprocess.PIPE,stderr=subprocess.STDOUT,cwd=exe.parent)
    def read():
        for raw in proc.stdout:
            s=raw.decode('utf-8','replace').strip()
            print(s,file=log)
            events.put(s)
        events.put(None)
    reader=threading.Thread(target=read,daemon=True)
    reader.start()
    def until(prefix,timeout=5):
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            s=events.get(timeout=timeout)
            if s is None:raise RuntimeError('Native program closed')
            if s.startswith(prefix):return s
        raise RuntimeError('No event '+prefix)
    try:
        assert 'audio=true' in until('READY',90)
        hwnd=window(proc.pid)
        def edge(vkey):
            assert win32process.GetWindowThreadProcessId(hwnd)[1]==proc.pid
            scan=win32api.MapVirtualKey(vkey,0)
            p=1+(scan<<16)
            if vkey in [37,38,39,40]:p+=1<<24
            win32gui.PostMessage(hwnd,win32con.WM_KEYDOWN,vkey,p)
            win32gui.PostMessage(hwnd,win32con.WM_KEYUP,vkey,p|0xC0000000)
        if track==2:
            for i in [5,4]:
                edge(38)
                until(f'STATE title focus={i}')
            edge(39)
            assert 'second=true' in until('OPTIONS')
            for i in [5,0]:
                edge(40)
                until(f'STATE title focus={i}')
        # Choose Normal, including its narrower 52 and 112 ms windows.
        for i in [1,2,3]:
            edge(9)
            until(f'STATE title focus={i}')
        edge(13)
        until('STATE settings focus=0')
        for i in range(1,8):
            edge(9)
            until(f'STATE settings focus={i}')
        edge(39)
        assert 'easy=false' in until('OPTIONS')
        edge(27)
        until('STATE title focus=0')
        edge(13)
        until('STATE fighting')
        exact=[]
        for i,desired in enumerate([0,0,-.16,0,.076,0,.164,0,-.078,0,0],1):
            target=i*.4-(.027 if track==1 else .030)+desired
            while float(until('DEVICE ').split()[1]) < target-.007:pass
            edge(ord('E'))
            line=until('STRIKE')
            phase=float(re.search(r'error=(\S+)',line).group(1))
            grade=int(line.split('grade=')[1])
            expected=2 if desired==0 else 0 if abs(desired)>.14 else 1
            if desired==0:exact.append(abs(phase)*1000)
            print('Track',track,'target ms',round(desired*1000),'judged ms',round(phase*1000,1),'grade',grade,flush=True)
            assert grade==expected and f'track={track}' in line,(desired,line)
        print('PASS XAudio2',track,'max on-beat error ms',round(max(exact),2),flush=True)
        win32gui.PostMessage(hwnd,win32con.WM_CLOSE,0,0)
        proc.wait(timeout=8)
        if proc.returncode!=0: raise RuntimeError(f'Native window close status 0x{proc.returncode & 0xFFFFFFFF:08X}')
    finally:
        if proc.poll() is None:proc.terminate()
        proc.wait()
        reader.join(timeout=3)
        log.close()
