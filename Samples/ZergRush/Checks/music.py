"""Measure periodic transient activity without reconstructing the score."""
from pathlib import Path
import numpy as np
import wave
root=Path(__file__).resolve().parents[1]
for name,beats,lead in [('Choir',240,27),('Furnace',192,30)]:
    path=root/'Assets'/(name+'.wav')
    with wave.open(str(path)) as stream:
        assert stream.getframerate()==48000
        assert stream.getnchannels()==2 and stream.getsampwidth()==2
        assert stream.getnframes()==19200*beats
        audio=np.frombuffer(stream.readframes(stream.getnframes()),dtype='<i2').reshape(-1,2).astype(float)/32768
    assert np.abs(audio).max()<.995 and np.abs(audio[[0,-1]]).max()<.002
    # Positive spectral differences on 5 ms hops. Wrap both edges for the loop seam.
    mono=audio.mean(axis=1)
    window=np.lib.stride_tricks.sliding_window_view(np.pad(mono,(480,480),mode='wrap'),960)[::240]
    bands=np.abs(np.fft.rfft(window*np.hanning(960),axis=1))
    strength=np.maximum(0,np.diff(np.log1p(bands),axis=0)).sum(axis=1)
    fold=strength.reshape(-1,80).mean(axis=0)
    def phase(grid):return ((int(grid.argmax())*5+200)%400)-200
    print(name,beats,'beats',len(audio)/48000,'s  RMS',round(audio.std(),4),'peak',round(np.abs(audio).max(),4),
          'transient peak',phase(fold),'ms  quarters',[phase(x.reshape(-1,80).mean(axis=0)) for x in np.split(strength,4)])
    assert abs(phase(fold)+lead)<=15 and fold.max()/fold.mean()>1.4
print('PASS stereo PCM, loop boundaries, beat period and offset')
