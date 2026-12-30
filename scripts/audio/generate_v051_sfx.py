"""Original, procedural one-shot foley and short musical stingers for v0.5.1.
Only writes new SFX IDs; preserves the existing 10 WAVs incl approved serve bell.
"""
from generate_sfx import zeros,add,resonator,colored_noise,bell_hit,write

def tone(s,hz,decay=.095,gain=1.0):
    return bell_hit(s,[hz,hz*2.01,hz*3.03],[decay,decay*.55,decay*.35],[gain,.23*gain,.10*gain])

def main():
    # Merge: a rounded double knock into a brief clear glint.
    x=zeros(.30)
    add(x,resonator(.09,235,.027,.58,end_hz=170))
    add(x,colored_noise(.060,101,300,3300,.002,.014,.24))
    add(x,tone(.22,660,.075,.65),.076)
    add(x,tone(.15,825,.048,.27),.125)
    write("merge",x,.33)
    # Level >= 6 / 12 reinforcement: bloom and three gentle rising glints.
    x=zeros(.49)
    add(x,colored_noise(.30,102,600,5800,.035,.15,.18,True))
    add(x,tone(.40,523.25,.115,.39),.025)
    add(x,tone(.33,659.25,.105,.43),.095)
    add(x,tone(.26,783.99,.092,.41),.17)
    write("enhance",x,.36)
    # Fragrant ingredient lands, small grains and soft bowl resonance.
    x=zeros(.32)
    add(x,colored_noise(.19,103,950,7100,.006,.058,.49,True))
    add(x,resonator(.12,243,.039,.32,end_hz=195),.08)
    add(x,bell_hit(.185,[950,1560,2780],[.056,.047,.025],[.31,.19,.10]),.095)
    write("spice_equip",x,.31)
    # Guest lock-on: one soft reed-like ping, audible without startling.
    x=zeros(.235)
    add(x,resonator(.23,725,.072,.56,end_hz=817,attack=.014))
    add(x,resonator(.17,1450,.055,.17,end_hz=1634,attack=.018))
    write("guest_lock",x,.27)
    # Sold out: plate lifted and a soft neutral two-stage wooden contact.
    x=zeros(.28)
    add(x,resonator(.12,283,.033,.53,end_hz=192))
    add(x,colored_noise(.09,104,440,3600,.004,.028,.32))
    add(x,resonator(.17,485,.057,.35,end_hz=310),.075)
    write("sold_out",x,.29)
    # Spirit impact: fast airy shimmer, no long overlapping magical glissandi.
    x=zeros(.28)
    add(x,colored_noise(.20,105,1400,7600,.009,.072,.28,True))
    add(x,bell_hit(.25,[815,1440,2210,3320],[.066,.056,.036,.021],[.42,.30,.18,.11]),.015)
    write("spirit_hit",x,.28)
    # Last five seconds: brief wood/glass tick, never a harsh alarm.
    x=zeros(.13)
    add(x,resonator(.126,493.88,.027,.68,end_hz=470))
    add(x,colored_noise(.075,106,450,5200,.002,.015,.28))
    write("countdown",x,.27)
    # Original short major/minor-color settlement stingers, distinct by contour.
    # No reference to any recognisable song or melody.
    x=zeros(.84)
    add(x,tone(.55,392,.16,.56))
    add(x,tone(.47,523.25,.16,.56),.10)
    add(x,tone(.44,659.25,.16,.50),.20)
    add(x,tone(.30,784,.095,.24),.31)
    write("round_win",x,.38)
    x=zeros(.78)
    add(x,tone(.42,493.88,.13,.50))
    add(x,tone(.45,415.30,.15,.48),.10)
    add(x,tone(.44,329.63,.15,.44),.22)
    add(x,resonator(.32,164.81,.105,.26),.29)
    write("round_loss",x,.33)

if __name__=="__main__":main()
