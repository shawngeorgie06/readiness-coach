import os, gen
from health import INK, CREAM, COBALT, TOMATO, STYLE, tabs, SLEEP28

OUT = os.path.dirname(os.path.abspath(__file__))
CW = 288


def clock(m):  # minutes after 10 PM -> "11:05 PM"
    t = (22 * 60 + m) % (24 * 60); h, mm = divmod(t, 60)
    return f'{(h - 1) % 12 + 1}:{mm:02d} {"AM" if h < 12 else "PM"}'


def hm(m):
    return f'{m // 60}h {m % 60:02d}m'


# ---------- Last night: stages from 12:52 AM to 7:06 AM (alarm)
STAGES = [('C', 18), ('D', 30), ('C', 22), ('R', 12), ('C', 40), ('D', 25), ('C', 35), ('R', 18),
          ('C', 45), ('A', 2), ('C', 38), ('R', 20), ('C', 35), ('R', 16), ('C', 18)]
TOT = {k: sum(m for s, m in STAGES if s == k) for k in 'ADRC'}
assert TOT['D'] + TOT['R'] + TOT['C'] == 372  # 6h 12m asleep, matches Today


def night_chart(W=CW, H=134):
    L = 40; t0, t1 = 60, 9 * 60 + 15          # 11:00 PM .. 7:15 AM
    x = lambda m: L + (m - t0) / (t1 - t0) * (W - L)
    lane = {'A': 18, 'R': 44, 'C': 70, 'D': 96}; bh = 12
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">']
    for k, name in [('A', 'Awake'), ('R', 'REM'), ('C', 'Core'), ('D', 'Deep')]:
        y = lane[k] + bh / 2
        s.append(f'<text x="0" y="{y + 3.5}" font-family="Archivo" font-weight="800" font-size="10" letter-spacing=".04em" fill="{CREAM}">{name.upper()}</text>')
        s.append(f'<line x1="{L}" x2="{W}" y1="{y}" y2="{y}" stroke="{CREAM}" stroke-opacity=".22" stroke-dasharray="1 3"/>')
    # late start: usual sleep onset 11:05 PM, actual 12:52 AM
    late0, late1 = 65, 172
    s.append(f'<rect x="{x(late0):.1f}" y="{lane["A"]}" width="{x(late1) - x(late0):.1f}" height="{bh}" rx="3" fill="{TOMATO}" stroke="{INK}" stroke-width="1.5"/>')
    s.append(f'<text x="{x(late0):.1f}" y="{lane["A"] - 6}" font-family="Archivo" font-weight="800" font-size="9.5" letter-spacing=".06em" fill="{CREAM}">1H 47M LATE</text>')
    m = late1; prev = None
    for k, d in STAGES:
        if prev:
            y0, y1 = sorted((lane[prev] + bh / 2, lane[k] + bh / 2))
            s.append(f'<line x1="{x(m):.1f}" x2="{x(m):.1f}" y1="{y0}" y2="{y1}" stroke="{CREAM}" stroke-width="1.5" stroke-opacity=".7"/>')
        w = max(x(m + d) - x(m), 2.5)
        s.append(f'<rect x="{x(m):.1f}" y="{lane[k]}" width="{w:.1f}" height="{bh}" rx="3" fill="{CREAM}" stroke="{INK}" stroke-width="1.5"/>')
        m += d; prev = k
    for tm, lbl in [(60, '11 PM'), (180, '1 AM'), (300, '3 AM'), (420, '5 AM'), (540, '7 AM')]:
        s.append(f'<text x="{x(tm):.1f}" y="{H - 2}" text-anchor="middle" font-family="Archivo" font-weight="800" font-size="10" letter-spacing=".04em" fill="{CREAM}">{lbl}</text>')
    s.append('</svg>')
    return ''.join(s)


# ---------- Last 14 nights: in-bed windows, minutes after 10 PM
BED = [70, 60, 85, 65, 75, 40, 70, 80, 100, 75, 110, 115, 90, 160]
ASLEEP = [round(h * 60) for h in SLEEP28[-14:]]
ASLEEP[-1] = 372
WAKE = [b + a + 14 for b, a in zip(BED, ASLEEP)]
DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'] * 2


def fortnight_chart(W=CW, H=170):
    R = 40; slot = (W - R) / 14; top, bot = 10, H - 22
    t0, t1 = 30, 9 * 60 + 30                   # 10:30 PM .. 7:30 AM
    y = lambda m: top + (m - t0) / (t1 - t0) * (bot - top)
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">']
    for m, lbl in [(60, '11 PM'), (180, '1 AM'), (540, '7 AM')]:
        s.append(f'<line x1="0" x2="{W - R + 4}" y1="{y(m):.1f}" y2="{y(m):.1f}" stroke="{CREAM}" stroke-opacity=".18"/>')
        s.append(f'<text x="{W}" y="{y(m) + 3.5:.1f}" text-anchor="end" font-family="Archivo" font-weight="800" font-size="10" fill="{CREAM}">{lbl}</text>')
    for m in (65, 545):                          # usual window 11:05 PM .. 7:05 AM
        s.append(f'<line x1="0" x2="{W - R + 4}" y1="{y(m):.1f}" y2="{y(m):.1f}" stroke="{CREAM}" stroke-opacity=".7" stroke-dasharray="3 3"/>')
    for i, (b, w) in enumerate(zip(BED, WAKE)):
        cx = slot * (i + .5); last = i == 13
        s.append(f'<rect x="{cx - 4:.1f}" y="{y(b):.1f}" width="8" height="{y(w) - y(b):.1f}" rx="3" fill="{TOMATO if last else CREAM}" stroke="{INK}" stroke-width="1.5"/>')
        if i % 7 == 0 or last:
            s.append(f'<text x="{cx:.1f}" y="{H - 2}" text-anchor="middle" font-family="Archivo" font-weight="800" font-size="10" fill="{CREAM}">{"Sat" if last else ("Oct " + str(11 + i))}</text>')
    s.append('</svg>')
    return ''.join(s)


avg_asleep = sum(ASLEEP) // 14
avg_bed = sum(BED) // 14
under7 = sum(a < 420 for a in ASLEEP)
spread = max(BED) - min(BED)

LEGEND_N = (f'<div class="legend"><span><i style="width:16px;height:9px;background:{TOMATO};border:1.5px solid {INK};border-radius:2px"></i>Usually asleep by now</span></div>')
LEGEND_F = (f'<div class="legend"><span><i style="width:9px;height:12px;background:{CREAM};border:1.5px solid {INK};border-radius:2px"></i>In bed</span>'
            f'<span style="opacity:.85"><i style="width:14px;border-top:1.5px dashed {CREAM}"></i>Your usual 11:05 PM – 7:05 AM</span></div>')

TOP = '<div class="top"><span class="lab">Sat, Oct 24</span><span class="lab">Sleep</span></div>'

SLEEP = f'''<div class="ph pc">{{SB}}
 {TOP}
 <h1>Tonight,<br>bed by<br><span class="hl">10:45</span>.</h1>
 <div class="hero"><div class="stk"><span>ASLEEP</span><b style="font-size:28px">6:12</b><span>HOURS</span></div></div>
 <p class="lede">You fell asleep at 12:52 AM, almost two hours past your usual time, and the alarm cut your last REM cycle short.</p>
 <div class="blk"><div class="lab" style="margin-bottom:6px">Last night · 12:40 – 7:06 AM</div>{LEGEND_N}
  <div style="margin-top:14px">{night_chart()}</div></div>
 <div class="sec"><span class="lab">Stages</span>
  <div class="p"><span class="n">REM<span class="tag lo">LOW</span></span><span class="v">{hm(TOT["R"])}</span><span class="c">Usually 1h 35m – 1h 50m. Most REM comes in the last two hours.</span></div>
  <div class="p"><span class="n">Deep<span class="tag">OK</span></span><span class="v">{hm(TOT["D"])}</span><span class="c">Usually 50m – 1h 05m.</span></div>
  <div class="p"><span class="n">Core<span class="tag">OK</span></span><span class="v">{hm(TOT["C"])}</span><span class="c">Usually 4h 00m – 4h 30m.</span></div>
  <div class="p"><span class="n">Awake<span class="tag">OK</span></span><span class="v">{TOT["A"] + 12}m</span><span class="c">12 minutes to fall asleep, one short wake at 4:57 AM.</span></div>
 </div>
 {tabs("Sleep")}
</div>'''

TREND = f'''<div class="ph pc">{{SB}}
 {TOP}
 <h2 class="h2">Two<br>weeks.</h2>
 <div class="blk"><div class="lab" style="margin-bottom:6px">When you slept</div>{LEGEND_F}
  <div style="margin-top:14px">{fortnight_chart()}</div></div>
 <div class="week"><span class="lab">Last 14 nights</span>
  <div class="r"><span>Average asleep</span><span>{hm(avg_asleep)}</span></div>
  <div class="r"><span>Average bedtime</span><span>{clock(avg_bed)}</span></div>
  <div class="r"><span>Bedtimes ranged over</span><span>{hm(spread)}</span></div>
  <div class="r" style="border-bottom:2px solid {INK}"><span>Nights under 7 hours</span><span>{under7} of 14</span></div>
 </div>
 <div class="card"><span class="lab">Tonight</span><b>Lights out by 10:45 PM</b><p>That gets you eight hours before a 6:45 AM wake-up, and puts Sunday's hard session on a full night.</p>
  <div class="btn">Ask the coach →</div></div>
 <div style="height:20px"></div>
 {tabs("Sleep")}
</div>'''

EXTRA = '''<style>
.pc .h2{font-family:"Archivo Black";font-size:40px;line-height:.92;letter-spacing:-.02em;text-transform:uppercase;margin:18px 20px 18px}
</style>'''

cells = [('Sleep', 'top of the tab', SLEEP), ('Sleep · scrolled', 'the two-week view', TREND)]
body = "".join(f'<div class="cell"><div class="cap"><b>{t}</b>{c}</div>{STYLE}{EXTRA}{h.replace("{SB}", gen.sb(INK))}</div>' for t, c, h in cells)
with open(os.path.join(OUT, 'sleep.html'), 'w') as f:
    f.write(f'<!doctype html><html><head><meta charset="utf-8">{gen.FONTS}{gen.BASE}</head><body><div class="pair">{body}</div></body></html>')
print('ok', hm(avg_asleep), clock(avg_bed), hm(spread), under7, [clock(w) for w in WAKE[-2:]])
