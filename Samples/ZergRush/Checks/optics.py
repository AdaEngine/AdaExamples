"""Verify the native velocity pass at constant angular displacements."""
import argparse, csv, re, subprocess, sys
import numpy as np
from capture import root

parser=argparse.ArgumentParser()
parser.add_argument('name')
parser.add_argument('--fast', action='store_true')
parser.add_argument('--seconds', default='6')
args=parser.parse_args()
medians=[]
for setting, flag in [('Off',['--no-blur']), ('Light',[]), ('Strong',['--strong-blur'])]:
    name=args.name+setting
    if args.fast:flag+=['--fast']
    if medians:flag+=['--reference', args.name+'Off']
    subprocess.run([sys.executable, root/'Checks/motion.py', name,'--pan','--seconds',args.seconds,*flag],check=True)
    log=(root/'.local'/name/'motion.log').read_text(encoding='utf8', errors='replace')
    ready=int(re.search(r'^READY frames=(\d+)',log,re.M)[1])
    updates, drawn=map(int,re.search(r'^PAN updates=(\d+) drawn=(\d+)',log,re.M).groups())
    # READY is before the first pan update. The final update reports and
    # exits before extraction. One other frame can be on the render thread.
    missing=updates-1-(drawn-ready)
    print(f'{name} scene updates {updates-1}, color submissions after warmup {drawn-ready}, difference {missing}')
    assert 0<=missing<=1, 'An empty render tick can erase the next frame of motion history'
    with (root/'.local'/name/'motion.csv').open() as f:
        samples=[list(map(float,row[-3:])) for row in list(csv.reader(f))[1:] if float(row[1])>.6]
    medians.append(np.median(samples,axis=0))
ratios=np.array(medians)/medians[0]
print('Normalized medians for the scene, weapon and HUD\n',ratios)
assert ratios[1,0]<.91 and ratios[2,0]<ratios[1,0], 'No graduated motion blur on moving objects'
assert np.all(np.abs(ratios[:,1]-1)<.12), 'Unexpected blur on camera-relative details'
assert np.all(np.abs(ratios[:,2]-1)<.04), 'Unexpected blur on interface'
print('PASS motion blur' + (' with temporal upscaling' if args.fast else ' at native resolution'))
