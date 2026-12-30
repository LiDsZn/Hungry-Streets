"""Original Hungry Streets round-result instrumental stingers (v0.5.7).
No external samples, reference songs, MIDI libraries or copied melodies.
All voices are synthesized here; note events, attacks, decay, spatial mix and
reverb are original and reproducible. Writes ONLY round_win/loss.wav.
Run project-local Python 3 + numpy: python scripts/audio/generate_v057_round_stingers.py
"""
from pathlib import Path
import math
import wave
import numpy as np

FS = 44100
DURATION = 5.0
N = round(FS * DURATION)
OUT = Path(__file__).resolve().parents[2] / "assets" / "audio" / "sfx"

def note(midi):
    return 440 * 2 ** ((midi - 69) / 12.0)

def timebase(seconds):
    return np.arange(round(seconds * FS), dtype=np.float64) / FS

def envelope(t, attack, decay, release_at, tail):
    rise = np.sin(np.minimum(t / attack, 1.0) * np.pi / 2.0) ** 2
    decay_shape = np.exp(-t / decay)
    rel = np.maximum(t - release_at, 0.0)
    return rise * decay_shape * np.exp(-rel / tail)

def pluck(midi, length, seed, warm=False):
    # A plucked zither/lute-like voice: harmonic partials with independent decay,
    # very faint detuned strings and a brief soft pick transient.
    hz = note(midi)
    t = timebase(length + 0.43)
    rng = np.random.default_rng(seed)
    y = np.zeros(t.size)
    weights = (1.0, .50, .24, .16, .11, .07, .045, .025)
    if warm: weights = (1.0, .35, .12, .07, .035, .02, .012, .005)
    for k, amp in enumerate(weights, 1):
        f = hz * k * (1 + .00009 * k * k)
        if f > FS * .40: break
        decay = (.55 if warm else .66) / (k ** .54)
        env = envelope(t, .005 + k * .0004, decay, length, .086 if warm else .10)
        phase = rng.uniform(-.18, .18)
        y += amp * env * (np.sin(2*np.pi*f*t + phase)
                 + .075*np.sin(2*np.pi*f*1.0018*t + phase + .21))
    n = rng.uniform(-1, 1, t.size)
    n = np.convolve(n, np.array([1, 2, 3, 2, 1])/9., 'same')
    y += n * (.033 if warm else .055) * envelope(t,.002,.018,.025,.008)
    return y / 1.9

def mallet(midi,length,seed,warm=False):
    # Rounded wooden-bar tone, tuned partials with short natural ring.
    hz = note(midi); t = timebase(length + .29)
    y = np.zeros(t.size)
    rng=np.random.default_rng(seed)
    for ratio,gain,tau in ((1,1,.40),(2.00,.12,.12),(3.96,.14,.055),(9.03,.026,.025)):
        f=hz*ratio
        if f>FS*.43: continue
        y += gain*envelope(t,.003,.37 if warm and ratio==1 else tau,length,.10)*np.sin(2*np.pi*f*t+rng.uniform(-.08,.08))
    return y*.86

def bell(midi,length,seed):
    hz=note(midi); t=timebase(length + .45)
    y=np.zeros(t.size); rng=np.random.default_rng(seed)
    for ratio,gain,tau in ((1,1,.55),(2.006,.16,.24),(3.013,.18,.20),(4.19,.047,.095),(6.31,.032,.06)):
        f=hz*ratio
        if f>FS*.42: continue
        y+=gain*envelope(t,.005,tau,length,.14)*np.sin(2*np.pi*f*t+rng.uniform(-.2,.2))
    return y*.65

def shake(seed, strength=1.):
    # Tiny tambourine jingles and warm hand drum transient, not any sampled hit.
    rng=np.random.default_rng(seed)
    t=timebase(.22); noise=rng.standard_normal(t.size)
    smooth=np.convolve(noise,np.ones(7)/7.,'same')
    high=noise-smooth
    y=.14*high*envelope(t,.002,.034,.085,.027)
    for f,amp,tau in ((1743,.12,.07),(2479,.09,.045),(3397,.07,.030),(4937,.026,.025)):
        y+=amp*np.sin(2*np.pi*f*t+rng.uniform(0,math.tau))*envelope(t,.002,tau,.08,.030)
    return strength*y

def wood(seed, hz=175.):
    rng=np.random.default_rng(seed); t=timebase(.18)
    return (.70*np.sin(2*np.pi*(hz*t-36*t*t))+.16*np.sin(2*np.pi*hz*1.8*t)
            +.07*rng.standard_normal(t.size))*envelope(t,.003,.036,.085,.018)

class Mix:
    def __init__(self, seed):
        self.audio=np.zeros((N,2),np.float64)
        self.seed=seed
        self.i=0
    def add(self,samples,when,volume,pan=0):
        offset=round(FS*when); end=min(N,offset+len(samples))
        if end<=offset:return
        x=samples[:end-offset]*volume
        angle=(pan+1)*np.pi/4
        self.audio[offset:end,0]+=x*np.cos(angle)
        self.audio[offset:end,1]+=x*np.sin(angle)
    def play(self, instrument, midi, when, length, volume, pan=0, warm=False):
        self.i+=1; seed=self.seed+self.i*101
        if instrument=="pluck":y=pluck(midi,length,seed,warm)
        elif instrument=="mallet":y=mallet(midi,length,seed,warm)
        else:y=bell(midi,length,seed)
        self.add(y,when,volume,pan)
    def finish(self,target_peak):
        # Diffuse low-level asymmetric short room tails; no sampled impulse.
        dry=self.audio.copy()
        for dt,coeff,swap in ((.041,.075,False),(.073,.060,True),(.127,.045,True),(.193,.032,False),(.264,.018,True)):
            k=round(dt*FS)
            self.audio[k:]+=coeff*(dry[:-k,::-1] if swap else dry[:-k])
        self.audio-=self.audio.mean(axis=0)
        # Soften beginning and keep the final 0.32s free of any cut-off clicks.
        n=round(.012*FS); self.audio[:n]*=np.linspace(0,1,n)[:,None]
        n=round(.32*FS); self.audio[-n:]*=(.5+.5*np.cos(np.linspace(0,np.pi,n)))[:,None]
        self.audio*=target_peak/max(np.max(np.abs(self.audio)),1e-10)
        self.audio[0]=0;self.audio[-1]=0
        return np.rint(self.audio*32767).astype('<i2')

def victory():
    # Original 2-phrase D color tune with buoyant asymmetric pickups.
    # Motif: D-F#-B-A then F#-G-A; the answer rises and lands on D.
    m=Mix(5701)
    melody=[(.03,74,.23,.60),(.27,78,.24,.65),(.51,83,.28,.70),
            (.85,81,.37,.66),(1.28,78,.19,.55),(1.50,79,.19,.59),(1.72,81,.35,.70),
            (2.14,76,.21,.54),(2.37,79,.22,.59),(2.60,83,.27,.70),(2.92,81,.30,.65),
            (3.29,78,.19,.55),(3.50,76,.20,.49),(3.73,74,.22,.65),(4.00,86,.34,.77)]
    for when,pitch,dur,amp in melody:
        m.play("pluck",pitch,when,dur,amp,-.12)
        m.play("mallet",pitch,when+.008,min(dur,.22),amp*.36,.20)
    # Voiced bass, offbeat strums and complementary two-note glints.
    chord_steps=[
        (0.00,(50,57,62,66,71)),(1.28,(55,62,66,71,74)),
        (2.14,(57,64,69,73,76)),(3.29,(57,64,69,73,78)),(4.00,(50,57,62,66,74))]
    for k,(when,pitches) in enumerate(chord_steps):
        m.play("pluck",pitches[0],when,.58 if k<4 else .52,.27,-.07,True)
        for j,p in enumerate(pitches[1:]):
            m.play("pluck",p,when+.033*j,.33 if k<4 else .40,.20-.015*j,.28 if j%2==0 else -.35)
    for when,pitch in [(0.73,69),(1.17,74),(1.92,76),(2.72,73),(3.08,76),(4.02,81),(4.08,90)]:
        m.play("bell",pitch,when,.20 if when<4 else .38,.12 if when<4 else .18,.42)
    for j,when in enumerate([0.04,.52,1.05,1.51,2.15,2.65,3.30,3.75,4.02]):
        m.add(wood(800+j,185. if j%2 else 155.),when,.11 if j%2 else .16,-.23)
    for j,when in enumerate([.31,.88,1.66,2.37,2.95,3.73,4.04]):
        m.add(shake(200+j),when,.18 if when<4 else .24,.33)
    return m.finish(.63)

def defeat():
    # Independent B-minor color phrase: warm falling answer, consoling final chord.
    # Not a slowed/transposed version of victory.
    m=Mix(5702)
    melody=[(.06,78,.32,.45),(.43,74,.40,.51),(.94,76,.23,.43),
            (1.22,73,.31,.45),(1.65,71,.49,.53),(2.22,74,.23,.42),
            (2.49,73,.32,.42),(2.89,69,.30,.38),(3.25,66,.38,.42),(3.77,71,.53,.48)]
    for when,pitch,dur,amp in melody:
        m.play("pluck",pitch,when,dur,amp,-.10,True)
        m.play("mallet",pitch,when+.012,dur,.27*amp,.22,True)
    for when,pitches in [(.02,(47,54,59,62)),(.95,(43,50,55,62)),(1.65,(47,54,59,62)),
                         (2.85,(45,52,57,61)),(3.77,(47,54,59,62,66))]:
        m.play("pluck",pitches[0],when,.65,.21,-.10,True)
        for j,p in enumerate(pitches[1:]):
            m.play("pluck",p,when+.052*(j+1),.43,.14,.20 if j%2==0 else -.30,True)
    for when,pitch in [(.44,66),(1.70,66),(2.52,69),(3.83,78)]:
        m.play("bell",pitch,when,.27,.075,.33)
    for j,when in enumerate([.10,1.66,2.9,3.78]):
        m.add(wood(990+j,145.),when,.055,-.20)
    return m.finish(.52)

def save(name,pcm):
    path=OUT/(name+".wav")
    with wave.open(str(path),'wb') as w:
        w.setnchannels(2);w.setsampwidth(2);w.setframerate(FS);w.writeframes(pcm.tobytes())
    floats=pcm.astype(np.float64)/32768
    peak=float(np.max(np.abs(floats))); rms=float(np.sqrt(np.mean(floats**2)))
    assert len(pcm)==N and peak<.90 and np.all(pcm[0]==0) and np.all(pcm[-1]==0)
    print(f"{name}: {len(pcm)/FS:.3f}s | 44100Hz stereo PCM16 | peak={20*np.log10(peak):.2f}dBFS RMS={20*np.log10(rms):.2f}dBFS | {path}")

def main():
    assert OUT.is_dir(), OUT
    save("round_win",victory())
    save("round_loss",defeat())
if __name__=="__main__":main()
