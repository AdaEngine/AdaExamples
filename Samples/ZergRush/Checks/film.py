"""Step the normal Pilot simulation at 60 Hz and record the game's client area.

Video frames are read from the Vulkan game window after submission. The
soundtrack uses the shipped PCM and the events played on those same ticks.
The recorder works off-line. Its timings are never performance measurements.
"""
from capture import executable, window, root
import argparse, ctypes, os, pathlib, queue, random, re, subprocess, threading, time, wave
import imageio_ffmpeg
import win32gui, win32ui
import numpy as np

cli=argparse.ArgumentParser()
cli.add_argument('name')
cli.add_argument('--seconds',type=int,default=53)
cli.add_argument('--width',type=int,default=1280)
cli.add_argument('--height',type=int,default=720)
cli.add_argument('--night', action='store_true')
args=cli.parse_args()
folder=root/'.local'/args.name
folder.mkdir(parents=True,exist_ok=True)
log=(folder/'events.log').open('w',encoding='utf-8')
ff=imageio_ffmpeg.get_ffmpeg_exe()
exe=executable()
modes=['--survival','--second','--easy'] if args.night else []
proc=subprocess.Popen([exe,'--width',str(args.width),'--height',str(args.height),'--playtest','--film',*modes],
                      cwd=exe.parent,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
events=[]
lines=queue.Queue()
def read_log():
    for line in proc.stdout:
        lines.put(line.decode('utf-8','replace').strip())
    lines.put(None)
threading.Thread(target=read_log,daemon=True).start()

def read_line(timeout=15):
    line=lines.get(timeout=timeout)
    if line is None: raise RuntimeError('Window closed before last frame')
    if not line.startswith('FRAME '):
        print(line,file=log,flush=True)
    return line

total=0
video=None
win=None
bmp=None
ended=None
try:
    while not read_line(90).startswith('READY '): pass
    win=window(proc.pid)
    _,_,w,h=win32gui.GetClientRect(win)
    dc=win32gui.GetDC(win)
    src=win32ui.CreateDCFromHandle(dc)
    mem=src.CreateCompatibleDC()
    bmp=win32ui.CreateBitmap()
    bmp.CreateCompatibleBitmap(src,w,h)
    old=mem.SelectObject(bmp)
    print('Size',w,h,flush=True)
    video=subprocess.Popen([ff,'-v','error','-y','-f','rawvideo','-s',f'{w}x{h}',
        '-pix_fmt','bgr0','-framerate','60','-i','-','-an','-vcodec','libx264','-preset','veryfast','-threads','4',
        '-pix_fmt','yuv420p','-crf','17','-vf','pad=ceil(iw/2)*2:ceil(ih/2)*2',
        str(folder/'frames.mp4')],stdin=subprocess.PIPE)
    previous=None
    repeats=0
    for frame in range(args.seconds*60):
        proc.stdin.write(b'+')
        proc.stdin.flush()
        while True:
            line=read_line()
            if line.startswith('FRAME '):
                assert frame==int(line.split()[1])
                break
            if line.startswith('CUE '):
                _,tick,name,left,right=line.split()
                events.append((int(tick),name,float(left),float(right)))
            if line.startswith('BATTLE '):
                print(line.split('buffer=')[0],flush=True)
                ended=frame
        # A submitted image may still be in the Vulkan presentation queue.
        # Wait for the new client surface without advancing the simulation.
        if frame==0:time.sleep(.12)
        until=time.monotonic()+.45
        while True:
            if ctypes.windll.dwmapi.DwmFlush()!=0:raise RuntimeError('DWM not available')
            if not ctypes.windll.user32.PrintWindow(win,mem.GetSafeHdc(),3):
                raise RuntimeError('Window readback failed')
            if win32gui.GetClientRect(win)[2:]!=(w,h):
                raise RuntimeError('Client was resized during capture')
            pixels=bmp.GetBitmapBits(True)
            if pixels!=previous or ended is not None:break
            if time.monotonic()>=until:
                repeats+=1
                break
        previous=pixels
        video.stdin.write(pixels)
        total+=1
        if frame%180==0:print('Game seconds',frame//60,flush=True)
        if ended and frame-ended>=110: break
finally:
    if bmp:
        mem.SelectObject(old)
        win32gui.DeleteObject(bmp.GetHandle())
        mem.DeleteDC()
        if win32gui.IsWindow(win):win32gui.ReleaseDC(win,dc)
    if proc.poll() is None: proc.stdin.close()
    try:proc.wait(4)
    except subprocess.TimeoutExpired:proc.terminate();proc.wait()
    if video:
        video.stdin.close()
        if video.wait()!=0:raise RuntimeError('Encoder failed')
    log.close()
if proc.returncode:raise RuntimeError('Game exited with code '+str(proc.returncode))

def read(name):
    with wave.open(str(root/'Assets'/(name+'.wav'))) as file:
        assert file.getframerate()==48000 and file.getnchannels()==2 and file.getsampwidth()==2
        return np.frombuffer(file.readframes(file.getnframes()),dtype='<i2').reshape(-1,2).astype(np.float32)/32768

length=total*800
song=read('Furnace' if args.night else 'Choir')
mix=np.tile(song,(1+length//len(song),1))[:length]*.60
clips={}
rng=random.Random(7132)
for frame,name,left,right in events:
    if name not in clips: clips[name]=read(name)
    clip=clips[name]
    start=frame*800
    pitch=rng.uniform(.93,1.07) if name not in ('confirm','tick') else 1
    indices=np.arange(0,len(clip)-1,pitch)[:length-start]
    k=indices.astype(np.int32)
    blend=(indices-k)[:,None]
    pair=np.array([left,right])*.70
    mix[start:start+len(k)]+=(clip[k]+(clip[k+1]-clip[k])*blend)*pair
mix[-min(56000,length):]*=np.linspace(1,0,min(56000,length))[:,None]
mix=np.tanh(mix*1.41)*.94
with wave.open(str(folder/'mix.wav'),'wb') as audio:
    audio.setparams((2,2,48000,length,'NONE',''))
    audio.writeframes((mix*32767).astype('<i2').tobytes())
subprocess.run([ff,'-loglevel','error','-y','-i',str(folder/'frames.mp4'),'-i',str(folder/'mix.wav'),
                '-c:v','copy','-c:a','aac','-b:a','224k','-movflags','+faststart',str(folder/'ZergRush.mp4')],check=True)
print('Saved',total,'frames and',len(events),'cues,',repeats,'held combat frames',folder/'ZergRush.mp4')
