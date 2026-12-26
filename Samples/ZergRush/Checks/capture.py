"""Run a deterministic native window tour and capture only its client area."""
import ctypes, pathlib, os, subprocess, sys, time, re
from PIL import Image
import win32gui, win32ui, win32process, win32con

ctypes.windll.user32.SetProcessDPIAware()
root=pathlib.Path(__file__).resolve().parents[1]
def window(pid):
    result=[]
    def find(hwnd,_):
        if win32process.GetWindowThreadProcessId(hwnd)[1] == pid and win32gui.IsWindowVisible(hwnd):
            if 'Zerg Rush' in win32gui.GetWindowText(hwnd):
                result.append(hwnd)
    win32gui.EnumWindows(find,None)
    return result[0] if result else None

def grab(hwnd,name):
    x,y,w,h=win32gui.GetClientRect(hwnd)
    dc=win32gui.GetDC(hwnd)
    source=win32ui.CreateDCFromHandle(dc)
    mem=source.CreateCompatibleDC()
    bmp=win32ui.CreateBitmap()
    bmp.CreateCompatibleBitmap(source,w,h)
    old=mem.SelectObject(bmp)
    try:
        ok=ctypes.windll.user32.PrintWindow(hwnd,mem.GetSafeHdc(),3)
        img=Image.frombuffer('RGB',(w,h),bmp.GetBitmapBits(True),'raw','BGRX',0,1).copy()
        if not ok or not img.getbbox():
            raise RuntimeError('Client readback unavailable')
        img.save(name)
        print(name.name,img.size,flush=True)
    finally:
        mem.SelectObject(old)
        win32gui.DeleteObject(bmp.GetHandle())
        mem.DeleteDC()
        if win32gui.IsWindow(hwnd):
            win32gui.ReleaseDC(hwnd,dc)

def executable():
    path=os.getenv("ZG_EXE")
    if path: return pathlib.Path(path).resolve()
    return root/'.build/x86_64-unknown-windows-msvc/release/ZergRush.exe'

def tour():
    run=root/'.local'/sys.argv[1]
    run.mkdir(exist_ok=True,parents=True)
    exe=executable()
    hold=1.6
    with open(run/'tour.log','wb') as log:
        proc=subprocess.Popen([exe,'--tour','--mute','--hold',str(hold),*sys.argv[2:]],stdout=log,stderr=log,cwd=exe.parent if exe.parent.name=='Play' else root)
        start=time.monotonic()
        frames=set()
        try:
            while proc.poll() is None and time.monotonic()-start<115:
                data=(run/'tour.log').read_text(encoding="utf-8",errors="replace")
                ids=re.findall('SHOT (\\d+)',data)
                if ids and ids[-1] not in frames:
                    i=ids[-1]
                    time.sleep(.39)
                    hwnd=window(proc.pid)
                    if hwnd:
                        # The first material variants can still be compiling
                        # when the first two submissions reach the queue.
                        deadline=time.monotonic()+22
                        while True:
                            try:
                                grab(hwnd,run/(i+'.png'))
                                break
                            except RuntimeError as err:
                                if time.monotonic()>=deadline or proc.poll() is not None:raise
                                time.sleep(.15)
                        newest=re.findall(r'SHOT (\d+)',(run/'tour.log').read_text(encoding="utf-8",errors="replace"))
                        if newest[-1]!=i: raise RuntimeError('Renderer stalled past requested scene '+i)
                        frames.add(i)
                time.sleep(.04)
        finally:
            if proc.poll() is None: proc.terminate()
            proc.wait()
    print((run/'tour.log').read_text(encoding='utf8',errors='replace')[-1700:])
    if proc.returncode or frames!={str(i) for i in range(10)}: raise SystemExit(1)
if __name__=='__main__':tour()
