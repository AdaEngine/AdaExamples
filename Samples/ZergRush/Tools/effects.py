"""Offline one-shot design, 48 kHz stereo. Run from the package root."""
import wave
from pathlib import Path
import numpy as np
from scipy.signal import butter,sosfilt
rng=np.random.default_rng(1284)
rate=48000
t=np.arange(rate*2)/rate
def air(lo,hi):
    return sosfilt(butter(2,[lo,hi],btype='bandpass',fs=rate,output='sos'),rng.normal(size=len(t))) * np.sqrt(18000/(hi-lo))
def tail(d): return np.exp(-t/d)
def ring(a,b,d): return np.sin(np.cumsum(b+(a-b)*tail(d))*2*np.pi/rate)
def shift(x,d): return np.pad(x,(int(d*rate),0))[:len(t)]
def click(p=1):return (air(2400,14200)+ring(2900*p,1100*p,.004)*.8)*tail(.01)+ring(4100*p,4030*p,.01)*.19*tail(.035)
def blast(k):
    crack=air(1400,14900)*tail(.018*k)+air(310,5700)*tail(.052*k)*.72
    punch=ring(230/k,63/k,.018)*tail(.085*k)*1.32+air(60,300)*tail(.05*k)
    return np.tanh((crack+punch)*1.85)*tail(.128*k)+shift(click(.65),.058*k)*.4+air(160,970)*tail(.16*k)*.23
def export(key,x,gain,duration):
    x=x[:int(duration*rate)]
    x[-480:]*=np.linspace(1,0,480)
    x[:8]*=np.linspace(0,1,8)
    x=np.stack((x+shift(x,.031)[:len(x)]*.11,x+shift(x,.042)[:len(x)]*.13),axis=-1)
    x=x*gain/max(abs(x).max(),.01)
    with wave.open("Assets/"+key+".wav","wb") as w:
        w.setparams((2,2,rate,len(x),'NONE',''))
        w.writeframes((x*32760).astype('<i2').tobytes())
export("gun",blast(.81),.69,.55)
export("cannon",blast(1.34)+shift(blast(1.14),.017)+shift(click(.5),.33),.99,1.2)
export("impact",(air(4900,11000)+ring(3100,1470,.01))*tail(.026),.68,.17)
export("death",np.tanh(air(80,400)+ring(260,43,.08))*tail(.12)+click(.7)*.4+shift(click(1.6),.046)*.23,.84,.59)
export("reload",click(.72)+shift(click(.6),.093)+shift(click(.52),.65)+shift(click(1.2),.73)+shift(air(340,1400)*tail(.051),.6),.72,1.03)
export("click",click(),.53,.2)
export("hurt",np.tanh((air(100,560)+ring(120,39,.047))*1.5)*tail(.18),.62,.65)
export("dash",air(110,2200)*tail(.11)*np.minimum(1,t*45)+ring(390,40,.056)*tail(.096)*.52,.68,.5)
export("jump",air(70,700)*tail(.085)+click(.41)*.3,.44,.33)
export("lift",air(210,1790)*tail(.18)+ring(64,520,.15)*tail(.19)*.61,.64,.85)
export("pickup",ring(780,1430,.016)*tail(.06)+shift(ring(1820,2090,.05)*tail(.066)*.58,.069),.27,.39)
export("salvo",(air(150,810)+ring(540,45,.09))*tail(.16),.55,.65)
export("roar",np.tanh(air(82,160)+ring(70,28,.19)+ring(121,49,.24))*air(68,520)*tail(.29),.72,1.28)
export("confirm",click(1.3)+shift(click(.9)*.74,.043),.5,.21)
export("tick",(ring(1750,1050,.01)+air(1100,4300)*.35)*tail(.038),.61,.2)
export("foot",air(64,330)*tail(.048)+click(.4)*.26,.32,.25)

# Short directional cues. Leave the low middle free for the rhythm guitars.
wind=np.exp(-((t-.052)/.044)**2)
export("flyby", (air(350,4800)*.62+ring(1130,136,.067))*wind+air(180,630)*tail(.089)*.34,.53,.34)
brass=(ring(3270,2940,.012)+ring(5010,4920,.005)*.52+air(2900,9800)*.55)*tail(.029)
export("clink",brass+shift(brass,.117)*.41+shift(brass,.193)*.19,.137,.29)
growl=np.tanh(air(94,267)+ring(93,143,.097)+ring(75,151,.136))
export("claw",(growl*.72+air(430,1650)*.43)*np.minimum(1,t*56)*tail(.105)
       +shift(air(130,3640)*tail(.038),.206)*.49,.47,.38)

def read(name):
    with wave.open(str(name)) as f:
        assert f.getframerate()==rate and f.getnchannels()==2
        return np.frombuffer(f.readframes(f.getnframes()),dtype='<i2').reshape(-1,2)/32768

def layer(name, start, duration, level, gain, decay=0):
    dry=read("Assets/"+name+".wav")
    a=round(start*rate)
    sample=reel[a:a+int(duration*rate)].copy()
    if decay: sample *= np.exp(-t[:len(sample),None]/decay)
    sample[:36] *= np.linspace(0,1,36)[:,None]
    sample[-2000:] *= np.linspace(1,0,2000)[:,None]
    track=np.zeros((max(len(dry),len(sample)),2))
    track[:len(dry)] += dry*gain
    track[:len(sample)] += sample*level
    track=np.tanh(track*1.14)*.9
    print(name,len(track)/rate,track.std(),abs(track).max())
    with wave.open("Assets/"+name+".wav","wb") as w:
        w.setparams((2,2,rate,len(track),'NONE',''))
        w.writeframes((track*32760).astype('<i2').tobytes())

source=Path("Tools/FoundryFoley.wav")
if source.is_file():
    reel=read(source)
    layer("gun",0,.44,.88,.62,.091)
    layer("cannon",2,.93,1.08,.61)
    layer("reload",6.001,.54,1.33,.59)
    layer("roar",8.06,1.51,1.06,.24)
    layer("death",9.99,.91,.95,.66)
