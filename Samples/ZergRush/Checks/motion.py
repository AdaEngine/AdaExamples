"""Sample the unpaused in-game window for view-model motion and missing frames."""
import argparse, csv, ctypes, subprocess, time
from capture import executable, window, root, win32gui, win32ui
import numpy as np

def measure():
    cli=argparse.ArgumentParser()
    cli.add_argument('name')
    cli.add_argument('--seconds',type=float,default=10)
    cli.add_argument('--pilot',action='store_true')
    cli.add_argument('--save',action='store_true')
    cli.add_argument('--validate',action='store_true')
    cli.add_argument('--pan',action='store_true',help='Measure scene, weapon and HUD edge contrast under a controlled turn')
    cli.add_argument('--reference',help='Pick the closest frame to a reference pan for visual inspection')
    args, game = cli.parse_known_args()
    if args.pan:
        if args.pilot or args.validate:cli.error('Use the separate color benchmark for --pan')
        game.append('--pan-check')
        from PIL import Image
        closest=None
        best=float('inf')
        if args.reference:
            reference=np.array(Image.open(root/'.local'/args.reference/'pan.png'))[:,:,1].astype(np.int16)
    if args.validate:
        if args.pilot:cli.error('Use the fixed-pose benchmark for validation')
        game.extend(['--view-test','--inspect','depth'])
    directory = root/'.local'/args.name
    directory.mkdir(exist_ok=True,parents=True)
    exe=executable()
    log=directory/'motion.log'
    rows=[]
    with log.open('wb') as trace:
        mode = '--playtest' if args.pilot else '--benchmark'
        p = subprocess.Popen([exe,mode,'--mute','--duration',str(args.seconds+1),
                              '--width','960','--height','540',*game],cwd=exe.parent,stdout=trace,stderr=trace)
        try:
            start=time.monotonic()
            while b'READY' not in log.read_bytes():
                if p.poll() is not None or time.monotonic()-start>50:raise RuntimeError('No game window')
                time.sleep(.025)
            hwnd=window(p.pid)
            _,_,w,h=win32gui.GetClientRect(hwnd)
            dc=win32gui.GetDC(hwnd)
            base=win32ui.CreateDCFromHandle(dc)
            dest=base.CreateCompatibleDC()
            bmp=win32ui.CreateBitmap()
            bmp.CreateCompatibleBitmap(base,w,h)
            prior=dest.SelectObject(bmp)
            try:
                begin=time.monotonic()
                i=0
                prev=None
                while (t:=time.monotonic()-begin)<args.seconds and p.poll() is None:
                    if not ctypes.windll.user32.PrintWindow(hwnd,dest.GetSafeHdc(),3):raise RuntimeError('No readback')
                    raw=bmp.GetBitmapBits(True)
                    frame=np.frombuffer(raw,np.uint8).reshape((h,w,4))
                    patch=frame[int(.585*h):int(.851*h):3,int(.535*w):int(.92*w):3,1].astype(np.int16)
                    diff=float(np.abs(patch-prev).mean()) if prev is not None else 0
                    if diff>0 or prev is None:
                        # The depth visualization reserves black for the sky.
                        # Values from 3 to 14 isolate the barrel and sights.
                        near = (patch>=3)&(patch<=14)
                        rows.append([i,round(t,4),round(patch.mean(),3),round(diff,4),round((patch<=2).mean(),5),
                                     round((patch<=12).mean(),5),round((patch<=42).mean(),5),round(near.mean(),5)])
                        if args.pan:
                            # Same areas of the 16:9 client for all three shutter settings.
                            # Use the horizontal second difference to detect fine vertical edges.
                            def sharpness(x0,y0,x1,y1):
                                green=frame[int(y0*h):int(y1*h):2,int(x0*w):int(x1*w),1]
                                return round(float(np.abs(np.diff(green.astype(np.int16),n=2,axis=1)).mean()),5)
                            rows[-1].extend([sharpness(.08,.15,.92,.52),sharpness(.60,.726,.711,.881),
                                             sharpness(.017,.852,.114,.938)])
                            if t>.7:
                                plane=frame[h//8:h//2:7,w//10:9*w//10:7,1].astype(np.int16)
                                if args.reference:
                                    score=np.abs(plane-reference[h//8:h//2:7,w//10:9*w//10:7]).mean()
                                else:
                                    # Center the distant furnace at the fastest part of the pan.
                                    score=-frame[h//4:h//2:3,int(.47*w):int(.53*w):3,2].mean()
                                if score<best:
                                    closest=(i,raw)
                                    best=score
                        if args.save:
                            with (directory/f'{i:05d}.bmp').open('wb') as f:
                                import struct
                                f.write(struct.pack('<2sIHHIIiiHHIIiiII',b'BM',54+len(raw),0,0,54,40,w,-h,1,32,0,len(raw),0,0,0,0))
                                f.write(raw)
                        prev=patch
                        i+=1
                print('read',w,h,i)
            finally:
                dest.SelectObject(prior)
                win32gui.DeleteObject(bmp.GetHandle())
                dest.DeleteDC()
                if win32gui.IsWindow(hwnd):win32gui.ReleaseDC(hwnd,dc)
        finally:
            if p.poll() is None:
                if args.pilot:p.terminate()
                else:
                    try:p.wait(7)
                    except subprocess.TimeoutExpired:p.terminate()
            p.wait()
    if not args.pilot:
        if p.returncode:
            raise RuntimeError(f'Game exited with status {p.returncode} during camera verification')
        if b'BENCH buffer=' not in log.read_bytes():
            raise RuntimeError('Missing end-of-run timing report')
    with (directory/'motion.csv').open('w',newline='') as f:
        out=csv.writer(f)
        out.writerow(['id','t','mean','delta','low2','low12','low42','weaponDepth']+
                     (['world','weapon','hud'] if args.pan else []))
        out.writerows(rows)
    data=np.array([r for r in rows if r[1]>.6])
    assert len(rows)>20
    if args.pan:
        assert data[-1,1]>args.seconds-.4 and len(data)>60 and closest
        frame_id,raw=closest
        Image.frombytes('RGB',(w,h),raw,'raw','BGRX',0,1).save(directory/'pan.png')
        a,b,c=np.median(data[:,-3:],axis=0)
        report=f'frames={len(data)} world={a:.4f} weapon={b:.4f} hud={c:.4f} sample={frame_id} sampleWorld={rows[frame_id][-3]}'
        (directory/'edges.txt').write_text(report+'\n')
        print(args.name,report)
    elif not args.validate:
        print('min, median, 95%, max of mean, delta, frac<=2, <=12, <=42, weapon\n',np.percentile(data[:,2:], [0,50,95,100],axis=0))
        print('worst',data[data[:,3].argmax()])
    if args.validate:
        near = data[:,-1]
        lo,median,hi=np.percentile(near,[0,50,100])
        report=f'frames={len(near)}  seconds={data[-1,1]-data[0,1]:.2f}  weapon min={lo:.5f} median={median:.5f} max={hi:.5f} range={hi-lo:.5f}'
        print(report)
        (directory/'range.txt').write_text(report+'\n')
        assert data[-1,1]>args.seconds-.4 and len(near)>60
        assert lo>.32 and hi-lo<.08, 'Unexpected view-model movement in a fixed local pose'
        print('PASS stable weapon')

if __name__=='__main__':measure()
