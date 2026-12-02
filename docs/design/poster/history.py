import os
import gen
from health import INK, CREAM, COBALT, TOMATO, STYLE, tabs, READY28, SLEEP28

OUT = os.path.dirname(os.path.abspath(__file__))
CW = 288
# Same 30-day HRV series as the Recovery mockup; last 28 used here.
HRV = [50, 52, 54, 49, 51, 52, 55, 50, 53, 51, 49, 52, 54, 50, 52, 53, 51, 49,
       52, 54, 51, 52, 50, 49, 47, 45, 43, 41]
# Daily strain, 0-10 scale. Placeholder: no backend series yet.
LOAD = [3, 5, 2, 6, 3, 0, 4, 3, 6, 2, 5, 3, 0, 4, 3, 5, 2, 6, 3, 0, 4, 2, 3, 2, 3, 8, 2, 1]


def hm(h):
    m = round(h * 60)
    return f"{m // 60}h {m % 60:02d}m"


avg = lambda xs: sum(xs) / len(xs)
WEEKS = [('Sep 27', 0), ('Oct 4', 7), ('Oct 11', 14), ('This week', 21)]
w_ready = [round(avg(READY28[i:i + 7])) for _, i in WEEKS]
w_sleep = [avg(SLEEP28[i:i + 7]) for _, i in WEEKS]
push = sum(r >= 75 for r in READY28); maint = sum(50 <= r < 75 for r in READY28); rec = sum(r < 50 for r in READY28)
long_n = [READY28[i] for i in range(28) if SLEEP28[i] >= 7]
short_n = [READY28[i] for i in range(28) if SLEEP28[i] < 7]
R_AVG = round(avg(READY28))
DATES = [(0, 'Sep 27'), (7, 'Oct 4'), (14, 'Oct 11'), (21, 'Oct 18'), (27, 'Sat')]


def band_chart(W=CW, H=150):
    n = 28; R = 62; top, bot = 6, H - 20
    x = lambda i: (i + .5) / n * (W - R)
    vmin, vmax = 44, 82
    y = lambda v: bot - (v - vmin) / (vmax - vmin) * (bot - top)
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">']
    s.append(f'<rect x="0" y="{top}" width="{W - R + 4}" height="{y(75) - top:.1f}" fill="{CREAM}" fill-opacity=".16"/>')
    for v in (75, 50):
        s.append(f'<line x1="0" x2="{W - R + 4}" y1="{y(v):.1f}" y2="{y(v):.1f}" stroke="{CREAM}" stroke-opacity=".7" stroke-dasharray="3 3"/>')
    for lbl, v in (('PUSH', (82 + 75) / 2), ('MAINTAIN', (75 + 50) / 2), ('RECOVER', (50 + 44) / 2)):
        s.append(f'<text x="{W}" y="{y(v) + 3.5:.1f}" text-anchor="end" font-family="Archivo" font-weight="800" font-size="9.5" letter-spacing=".06em" fill="{CREAM}">{lbl}</text>')
    pts = " ".join(f"{x(i):.1f},{y(v):.1f}" for i, v in enumerate(READY28))
    s.append(f'<polyline points="{pts}" fill="none" stroke="{CREAM}" stroke-width="2.25" stroke-linejoin="round" stroke-linecap="round"/>')
    for i, v in enumerate(READY28[:-1]):
        if v >= 75:
            s.append(f'<circle cx="{x(i):.1f}" cy="{y(v):.1f}" r="3" fill="{CREAM}" stroke="{INK}" stroke-width="1.25"/>')
    lx, ly = x(n - 1), y(READY28[-1])
    s.append(f'<circle cx="{lx:.1f}" cy="{ly:.1f}" r="5" fill="{TOMATO}" stroke="{INK}" stroke-width="1.5"/>')
    s.append(f'<text x="{lx + 3:.1f}" y="{ly + 18:.1f}" text-anchor="end" font-family="Archivo Black" font-size="13" fill="{CREAM}">{READY28[-1]}</text>')
    for i, lbl in DATES:
        s.append(f'<text x="{x(i):.1f}" y="{H - 2}" text-anchor="{"end" if lbl == "Sat" else "middle" if i else "start"}" '
                 f'font-family="Archivo" font-weight="800" font-size="10" letter-spacing=".04em" fill="{CREAM}">{lbl}</text>')
    s.append('</svg>')
    return ''.join(s)


def spark(vals, kind='line', W=104, H=34):
    lo, hi = min(vals), max(vals)
    n = len(vals); slot = W / n
    y = lambda v: H - 3 - (v - lo) / ((hi - lo) or 1) * (H - 8)
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">']
    if kind == 'bars':
        for i, v in enumerate(vals):
            bh = max(1.5, v / 10 * (H - 2))
            s.append(f'<rect x="{i * slot + .6:.1f}" y="{H - bh:.1f}" width="{slot - 1.2:.1f}" height="{bh:.1f}" rx="1" fill="{TOMATO if i >= 21 else INK}"/>')
    else:
        a = " ".join(f"{slot * (i + .5):.1f},{y(v):.1f}" for i, v in enumerate(vals[:22]))
        b = " ".join(f"{slot * (i + .5):.1f},{y(v):.1f}" for i, v in enumerate(vals) if i >= 21)
        s.append(f'<polyline points="{a}" fill="none" stroke="{INK}" stroke-width="1.75" stroke-linejoin="round"/>')
        s.append(f'<polyline points="{b}" fill="none" stroke="{TOMATO}" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/>')
    s.append('</svg>')
    return ''.join(s)


def chips(active):
    return '<div class="seg">' + ''.join(f'<span class="{"on" if t == active else ""}">{t}</span>' for t in ('1W', '4W', '3M', '1Y')) + '</div>'


TOP = '<div class="top"><span class="lab">← Today</span><span class="lab">History</span></div>'

split = ''.join(f'<i style="flex:{c};background:{bg}">{lbl} {c}</i>' for lbl, c, bg in (('PUSH', push, CREAM), ('MAINTAIN', maint, 'transparent'), ('RECOVER', rec, TOMATO)) if c)

wrows = ''.join(
    f'<div class="d{" now" if lbl == "This week" else ""}"><span>{lbl}</span>'
    f'<span class="{"out" if r < 70 else ""}">{r}</span><span class="{"out" if s < 7 else ""}">{hm(s)}</span></div>'
    for (lbl, _), r, s in zip(WEEKS, w_ready, w_sleep))

TREND = f'''<div class="ph pc">{{SB}}
 {TOP}
 <h1>A good<br>month,<br>bad <span class="hl">week</span>.</h1>
 <div class="hero"><div class="stk"><span>4-WEEK</span><b>{R_AVG}</b><span>AVERAGE</span></div></div>
 <p class="lede">Three steady weeks in the low 70s, then readiness slid to {READY28[-1]} this week. Mostly short nights, plus Thursday's hard session.</p>
 <div class="blk"><div class="bh"><span class="lab">Readiness</span>{chips("4W")}</div>
  <div style="margin-top:12px">{band_chart()}</div>
  <div class="split">{split}</div></div>
 <div class="week"><span class="lab">Week by week</span>
  <div class="d hd"><span></span><span>Readiness</span><span>Sleep</span></div>{wrows}
 </div>
 <div style="height:16px"></div>
 {tabs("Today")}
</div>'''

pillars = [
    ('Recovery', '40%', spark(HRV), f'HRV {HRV[-1]} ms', f'Down from a {round(avg(HRV[:21]))} ms average'),
    ('Sleep', '35%', spark(SLEEP28), hm(avg(SLEEP28[21:])), f'This week, vs {hm(avg(SLEEP28[:21]))} before'),
    ('Load', '25%', spark(LOAD, 'bars'), 'Moderate', 'One hard session, on Thursday'),
]
prows = ''.join(f'<div class="pl"><div><span class="n">{n}<small>{w} of readiness</small></span><b>{v}</b><span class="c">{c}</span></div>{sp}</div>' for n, w, sp, v, c in pillars)

SCROLLED = f'''<div class="ph pc">{{SB}}
 {TOP}
 <h2 class="h2">What<br>moved it.</h2>
 <div class="sec"><span class="lab">The three inputs · 4 weeks</span>{prows}</div>
 <div class="card"><span class="lab">Pattern</span><b>Seven hours matters.</b>
  <p>After {len(long_n)} nights of 7 hours or more, your readiness averaged <u>{round(avg(long_n))}</u>. After the other {len(short_n)}, it averaged <u>{round(avg(short_n))}</u>.</p>
  <div class="btn">Ask the coach →</div></div>
 <div style="height:20px"></div>
 {tabs("Today")}
</div>'''

EXTRA = f'''<style>
.pc .h2{{font-family:"Archivo Black";font-size:40px;line-height:.92;letter-spacing:-.02em;text-transform:uppercase;margin:18px 20px 6px}}
.pc .bh{{display:flex;justify-content:space-between;align-items:center}}
.pc .seg{{display:flex;gap:4px}}
.pc .seg span{{font-weight:800;font-size:10.5px;letter-spacing:.04em;padding:4px 8px;border:2px solid {CREAM};border-radius:999px}}
.pc .seg span.on{{background:{CREAM};color:{INK};border-color:{INK}}}
.pc .split{{display:flex;gap:4px;margin-top:14px}}
.pc .split i{{font-style:normal;font-weight:800;font-size:10px;letter-spacing:.06em;padding:5px 8px;border:2px solid {CREAM};border-radius:6px;color:{CREAM}}}
.pc .split i[style*="FDF6EC"]{{color:{INK};border-color:{INK}}}
.pc .d{{display:grid;grid-template-columns:1fr 96px 96px;align-items:center;padding:9px 0;border-top:2px solid {INK};font-weight:700;font-size:15px}}
.pc .d:last-child{{border-bottom:2px solid {INK}}}
.pc .d span:not(:first-child){{text-align:right;font-family:"Archivo Black";font-weight:400}}
.pc .d .out{{justify-self:end;background:{TOMATO};border:2px solid {INK};border-radius:6px;padding:0 6px}}
.pc .d.hd{{border-top:0;padding-top:0;font-size:10.5px}}
.pc .d.hd span{{font-family:"Archivo";font-weight:800;letter-spacing:.06em;text-transform:uppercase}}
.pc .pl{{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:13px 0;border-top:2px solid {INK}}}
.pc .pl:last-child{{border-bottom:2px solid {INK}}}
.pc .pl .n{{display:block;font-weight:800;font-size:15px}}
.pc .pl .n small{{font-weight:700;font-size:10.5px;letter-spacing:.04em;margin-left:8px;opacity:.6}}
.pc .pl b{{display:block;font-family:"Archivo Black";font-weight:400;font-size:22px;margin:2px 0 1px}}
.pc .pl .c{{display:block;font-size:12.5px;font-weight:500}}
.pc .card u{{text-decoration:none;font-family:"Archivo Black";background:{TOMATO};border:2px solid {INK};border-radius:6px;padding:0 5px}}
.pc .card{{margin-top:22px}}
</style>'''

cells = [('History', 'pushed from Today', TREND), ('History · scrolled', 'the three inputs', SCROLLED)]
html = "".join(f'<div class="cell"><div class="cap"><b>{t}</b>{c}</div>{STYLE}{EXTRA}{h.replace("{SB}", gen.sb(INK))}</div>' for t, c, h in cells)
with open(os.path.join(OUT, 'history.html'), 'w', encoding='utf-8') as f:
    f.write(f'<!doctype html><html><head><meta charset="utf-8">{gen.FONTS}{gen.BASE}</head><body><div class="pair">{html}</div></body></html>')
print('ok', R_AVG, push, maint, rec, w_ready, [hm(s) for s in w_sleep], len(long_n), round(avg(long_n)), len(short_n), round(avg(short_n)))
