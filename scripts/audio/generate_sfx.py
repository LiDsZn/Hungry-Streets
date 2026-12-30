"""Original Hungry Streets UI/gameplay foley; no external samples or musical tracks.
Run with the project's Python 3: python scripts/audio/generate_sfx.py
Writes project-local mono PCM16 WAVs under assets/audio/sfx only.
"""
from pathlib import Path
import math
import random
import struct
import wave

FS = 44100
TAU = math.tau
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "audio" / "sfx"

def zeros(seconds):
    return [0.0] * round(seconds * FS)

def add(dst, src, delay=0.0, gain=1.0):
    start = round(delay * FS)
    for i, value in enumerate(src):
        if start + i >= len(dst):
            break
        dst[start + i] += value * gain

def resonator(seconds, hz, decay, gain=1.0, end_hz=None, attack=0.002):
    data = zeros(seconds)
    phase = 0.0
    for i in range(len(data)):
        t = i / FS
        f = hz if end_hz is None else hz + (end_hz - hz) * min(1.0,t/seconds)
        phase += TAU * f / FS
        amp = min(1.0, t / max(attack, 1/FS)) * math.exp(-t/decay)
        data[i] = math.sin(phase) * amp * gain
    return data

def colored_noise(seconds, seed, low_hz, high_hz, attack, decay, gain=1.0, bell=False):
    data = zeros(seconds)
    rng = random.Random(seed)
    low = 0.0
    high = 0.0
    a = 1.0 - math.exp(-TAU*low_hz/FS)
    b = 1.0 - math.exp(-TAU*high_hz/FS)
    for i in range(len(data)):
        t = i/FS
        x = rng.uniform(-1.0,1.0)
        low += a*(x-low)
        high += b*(x-high)
        env = min(1.0,t/max(attack,1/FS)) * math.exp(-t/max(decay,1/FS))
        if bell:
            env *= math.sin(math.pi*min(1.0,t/seconds))**1.5
        data[i] = (high-low)*env*gain
    return data

def bell_hit(seconds, pitches, decays, weights):
    dst = zeros(seconds)
    for f, decay, gain in zip(pitches,decays,weights):
        add(dst,resonator(seconds,f,decay,gain))
    return dst

def write(name, data, peak=0.28):
    # Short terminal fade prevents click discontinuities. No loop or hidden track.
    fade = min(round(0.015*FS), len(data)//5)
    for i in range(fade):
        data[-i-1] *= i/max(1,fade)
    dc = sum(data)/len(data)
    data = [x-dc for x in data]
    # Restore exact silence at both endpoints after tiny DC compensation.
    for i in range(min(round(.003*FS),len(data))):
        data[i] *= i/max(1,round(.003*FS)-1)
        data[-i-1] *= i/max(1,round(.003*FS)-1)
    m = max(abs(x) for x in data)
    if m <= 1e-8: raise RuntimeError("Silent sound: "+name)
    gain = peak/m
    pcm = [max(-32767,min(32767,round(v*gain*32767))) for v in data]
    file = OUT / (name+".wav")
    with wave.open(str(file),"wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(FS)
        f.writeframes(struct.pack("<"+"h"*len(pcm),*pcm))
    rms = math.sqrt(sum(v*v for v in pcm)/len(pcm))/32767
    print(f"{name:12s} {len(pcm)/FS:.3f}s peak={max(abs(v) for v in pcm)/32767:.3f} rms={rms:.3f}")

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    # Rounded wooden menu tap.
    s=zeros(.105)
    add(s,resonator(.100,265,.018,.7,end_hz=180.0))
    add(s,colored_noise(.065,12,350,3600,.001,.009,.38))
    write("click",s,.17)

    # Two unequal metallic coin contacts; inharmonic shell ring, not a melody.
    s=zeros(.32)
    add(s,bell_hit(.29,[975,1670,2430,3480],[.075,.067,.04,.024],[.34,.46,.30,.16]))
    add(s,colored_noise(.055,13,900,6300,.001,.012,.35))
    add(s,bell_hit(.25,[1105,1875,2680,3810],[.065,.045,.032,.018],[.26,.40,.25,.11]),.068,.55)
    write("buy",s,.28)

    # Brisk airy flutter, no musical pitch sequence.
    s=zeros(.27)
    add(s,colored_noise(.235,14,550,5800,.04,.19,1.0,True))
    add(s,resonator(.20,470,.085,.11,end_hz=850,attack=.025),.02)
    add(s,resonator(.11,690,.027,.15,end_hz=440),.16)
    write("refresh",s,.24)

    # One rising glassy pitch bend as a level event, not a composed motif.
    s=zeros(.43)
    add(s,resonator(.39,385,.22,.48,end_hz=900,attack=.035))
    add(s,resonator(.35,771,.16,.20,end_hz=1803,attack=.025))
    add(s,resonator(.27,1250,.10,.14,end_hz=2505,attack=.02),.09)
    add(s,colored_noise(.16,15,1200,7000,.026,.11,.18,True),.13)
    write("level_up",s,.27)

    # A dish contacts a wooden counter: low thump then porcelain tick.
    s=zeros(.22)
    add(s,resonator(.13,178,.032,.66,end_hz=138))
    add(s,colored_noise(.105,16,180,2600,.002,.024,.24))
    add(s,bell_hit(.17,[1320,2230,3365],[.048,.030,.019],[.23,.17,.10]),.018)
    write("serve",s,.24)

    # Subtle crisp bite, two texture pulses (not sampled chewing).
    s=zeros(.29)
    add(s,colored_noise(.14,17,400,4400,.005,.028,.72))
    add(s,resonator(.12,250,.030,.17,end_hz=165))
    add(s,colored_noise(.13,18,650,3200,.009,.036,.45),.112)
    write("eat",s,.19)

    # Small glass bead/score pop distinct from metallic coin.
    s=zeros(.20)
    add(s,resonator(.19,1290,.044,.48,end_hz=1470,attack=.003))
    add(s,resonator(.15,2145,.029,.22,end_hz=2370,attack=.004))
    add(s,colored_noise(.045,19,1800,7400,.003,.012,.14))
    write("vote",s,.21)

    # Muffled low damage thud, without alarm or harshness.
    s=zeros(.275)
    add(s,resonator(.26,138,.075,.72,end_hz=68))
    add(s,resonator(.115,270,.031,.28,end_hz=103))
    add(s,colored_noise(.18,20,100,2500,.004,.040,.58))
    write("damage",s,.31)

    # Short guild medal/gong ring: single strike and shimmering decaying partials.
    s=zeros(.68)
    add(s,bell_hit(.64,[411,893,1420,2035,3190],[.19,.22,.16,.094,.07],[.34,.36,.24,.15,.07]))
    add(s,colored_noise(.38,21,650,5400,.025,.16,.13,True))
    write("victory",s,.28)

    # Neutral end-of-match ranking seal (one softer modal hit).
    s=zeros(.43)
    add(s,bell_hit(.41,[440,1095,1830,2920],[.12,.10,.069,.04],[.33,.32,.19,.10]))
    add(s,colored_noise(.11,22,450,3900,.005,.03,.17))
    write("rank",s,.22)

if __name__ == "__main__":
    main()

