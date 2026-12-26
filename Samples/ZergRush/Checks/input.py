"""Exercise the controls via the Windows message loop of the test instance."""
from capture import *
import math
import win32api
folder=root/'.local'/'controls'
folder.mkdir(exist_ok=True,parents=True)
logfile=folder/'session.log'
start=time.monotonic()
exe=executable()
log=open(logfile,'wb')
proc=subprocess.Popen([exe,'--input-check','--width','1056','--height','594'],stdout=log,stderr=log,cwd=exe.parent if exe.parent.name=='Play' else root)
def logs():return logfile.read_text(encoding="utf-8",errors="replace")
def last():return [row for row in logs().splitlines() if row.startswith('STATE')]
def wait(phase,sel=0):
    end=time.monotonic()+3.0
    while time.monotonic()<end:
        s=last()
        if s and s[-1].startswith('STATE '+phase+' focus='+str(sel)+' '):
            time.sleep(.09)
            return
        time.sleep(.025)
    raise RuntimeError(f'expected {phase} {sel}, got {logs()[-540:]}')
def send(msg,code,param):
    if not hwnd or proc.poll() is not None or win32process.GetWindowThreadProcessId(hwnd)[1]!=proc.pid:raise RuntimeError('No game window')
    win32gui.PostMessage(hwnd,msg,code,param)
def key(k,d=.073):
    if type(k)==str:k=ord(k)
    scan=win32api.MapVirtualKey(k,0)
    p=1+(scan<<16)
    if k in [37,38,39,40]:p+=1<<24
    send(win32con.WM_KEYDOWN,k,p)
    time.sleep(d)
    send(win32con.WM_KEYUP,k,p|0xC0000000)
    time.sleep(.074)
def hover(x,y):
    _,_,w,h=win32gui.GetClientRect(hwnd)
    scale=min(w/1120,h/720)
    px=round(x*scale+max(0,(w-1570*scale)*.25))
    py=round(y*scale+(h-720*scale)*.5)
    pt=win32api.MAKELONG(px,py)
    send(win32con.WM_MOUSEMOVE,0,pt)
    return pt
def click(x,y,d=.083):
    pt=hover(x,y)
    time.sleep(.114)
    send(win32con.WM_LBUTTONDOWN,1,pt)
    time.sleep(d)
    if proc.poll() is None and win32gui.IsWindow(hwnd):
        send(win32con.WM_LBUTTONUP,0,pt)
    time.sleep(.16)
def capture(s):grab(hwnd,folder/(s+'.png'))
try:
    while 'READY' not in logs() and proc.poll() is None and time.monotonic()-start<90: time.sleep(.08)
    hwnd=window(proc.pid)
    if not hwnd:raise RuntimeError(logs()[-1100:])
    print("Foreground",win32gui.GetForegroundWindow()==hwnd,flush=True)
    time.sleep(.32)
    hover(165,346)
    wait('title')
    capture('entry')
    key(9,0)
    wait('title',1)
    key(9,0)
    wait('title',2)
    key(13)
    wait('guide')
    key(27)
    wait('title')
    click(180,511)
    wait('settings')
    for i in [0,1,2,3,4,6,7,8,9,10]:
        click(551,134+44*i)
        wait('settings',i)
        click(430,134+44*i)
    click(551,134+44*10)
    capture('options')
    click(181,134+44*5)
    wait('calibrating')
    # Leave the silent lead-in. Alternate Space and mouse on distinct beats.
    time.sleep(.44)
    for i in range(8):
        tap_start=time.monotonic()
        if i%2==0:
            key(32,0)
        else:
            point=win32api.MAKELONG(240,190)
            send(win32con.WM_MOUSEMOVE,0,point)
            send(win32con.WM_LBUTTONDOWN,1,point)
            send(win32con.WM_LBUTTONUP,0,point)
        time.sleep(max(.02,.4-(time.monotonic()-tap_start)))
    wait('settings',5)
    click(187,134+44*11)
    wait('title')
    if '--fullscreen' in sys.argv:
        original=win32gui.GetClientRect(hwnd)[2:]
        key('F')
        time.sleep(.8)
        wide=win32gui.GetClientRect(hwnd)[2:]
        key('F')
        time.sleep(.8)
        restored=win32gui.GetClientRect(hwnd)[2:]
        if wide==original or restored!=original:raise RuntimeError(('window geometry',original,wide,restored))
        print('PASS fullscreen',original,wide,restored)
    click(165,346)
    wait('fighting')
    key('W',.45)
    key(32)
    key(32)
    key(16)
    key(39,.13)
    key(38,.07)
    key('E',0)
    click(640,360,.4)
    key('R')
    key('Q')
    time.sleep(.25)
    capture('aim')
    key('1')
    key('2')
    escape=1+(win32api.MapVirtualKey(27,0)<<16)
    send(win32con.WM_KEYDOWN,27,escape)
    send(win32con.WM_KEYUP,27,escape|0xC0000000)
    deadline=time.monotonic()+3
    while not last()[-1].startswith("STATE paused ") and time.monotonic()<deadline:
        time.sleep(.002)
    # Model the absolute cursor restoration event after leaving a fight.
    # A click must still work, but restoration alone must not pick "Home".
    hover(185,526)
    time.sleep(.14)
    wait('paused')
    print('PASS keyboard selection on pointer release',flush=True)
    capture('pause')
    click(165,340)
    wait('guide')
    click(163,630)
    wait('paused')
    click(176,404)
    wait('settings')
    key(27)
    wait('paused')
    click(163,275)
    wait('fighting')
    key(27)
    wait('paused')
    click(160,465)
    wait('fighting')
    key(27)
    wait('paused')
    click(185,526)
    wait('title')
    click(323,566)
    wait('title',4)
    click(130,402)
    wait('fighting')
    time.sleep(.8)
    capture('survival')
    key(27)
    wait('paused')
    click(185,526)
    wait('title')
    click(185,618)
    proc.wait(timeout=4)
    if proc.returncode:raise RuntimeError('Exit '+str(proc.returncode))
    for event in ('sense=6','fov=74','music=7','fx=8','offset=5','steady=true','easy=false','fps=true',
                  'second=true','fast=true','blur=1','blur=2','cues=jump','cues=dash','trigger=true','cues=reload','PLAY gun=1','cues=gun'):
        if event not in logs():raise RuntimeError('Expected event '+event)
    moves=[tuple(map(float,p)) for p in re.findall(r'PLAY gun=\d x=(\S+) y=(\S+) z=(\S+) yaw=(\S+) pitch=(\S+)',logs())]
    # Forward is relative to the camera. The ungrabbed QA window can receive
    # real pointer motion from Windows while the test posts keyboard events.
    x0, _, z0, yaw0, pitch0 = moves[0]
    assert any(y > .8 and (x-x0)*math.sin(yaw0)+(z-z0)*math.cos(yaw0) > 1
               for x, y, z, _, _ in moves), 'Jump while advancing in the facing direction'
    assert any(yaw-yaw0 > .08 and pitch-pitch0 > .03 for _, _, _, yaw, pitch in moves), 'Turn right and up'
    print('PASS settings, music, calibration, rapid press, movement, double jump, dash, look, fire, reload and swap')
    print('PASS native controls',len(last()),'state transitions')
finally:
    if proc.poll() is None:proc.terminate()
    proc.wait()
    log.close()
