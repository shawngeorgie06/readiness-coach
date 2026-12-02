import os
import gen
from health import INK, CREAM, COBALT, TOMATO, STYLE, tabs

OUT = os.path.dirname(os.path.abspath(__file__))
CW = 288

# 30 days ending Sat Oct 24. Matches Today: HRV 41 ms (usual 48-55), resting HR 58 bpm (usual 52-56).
HRV = [51, 53, 50, 52, 54, 49, 51, 52, 55, 50, 53, 51, 49, 52, 54, 50, 52, 53, 51, 49,
       52, 54, 51, 52, 50, 49, 47, 45, 43, 41]
RHR = [54, 53, 54, 55, 53, 54, 52, 54, 53, 55, 54, 53, 52, 54, 53, 55, 54, 53, 54, 53,
       54, 52, 53, 54, 54, 55, 56, 56, 57, 58]
DATES = [(0, 'Sep 25'), (7, 'Oct 2'), (14, 'Oct 9'), (21, 'Oct 16'), (29, 'Sat')]


def trend(vals, lo, hi, vmin, vmax, unit, bad_low, W=CW, H=132):
    n = len(vals); L, R = 0, 34; top, bot = 10, H - 22
    x = lambda i: L + (i + .5) / n * (W - L - R)
    y = lambda v: bot - (v - vmin) / (vmax - vmin) * (bot - top)
    out = (lambda v: v < lo) if bad_low else (lambda v: v > hi)
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">']
    s.append(f'<rect x="0" y="{y(hi):.1f}" width="{W - R + 4}" height="{y(lo) - y(hi):.1f}" fill="{CREAM}" fill-opacity=".16"/>')
    for v in (lo, hi):
        s.append(f'<line x1="0" x2="{W - R + 4}" y1="{y(v):.1f}" y2="{y(v):.1f}" stroke="{CREAM}" stroke-opacity=".7" stroke-dasharray="3 3"/>')
        s.append(f'<text x="{W}" y="{y(v) + 3.5:.1f}" text-anchor="end" font-family="Archivo" font-weight="800" font-size="10" fill="{CREAM}">{v}</text>')
    pts = " ".join(f"{x(i):.1f},{y(v):.1f}" for i, v in enumerate(vals))
    s.append(f'<polyline points="{pts}" fill="none" stroke="{CREAM}" stroke-width="2.25" stroke-linejoin="round" stroke-linecap="round"/>')
    for i, v in enumerate(vals[:-1]):
        if out(v):
            s.append(f'<circle cx="{x(i):.1f}" cy="{y(v):.1f}" r="3.2" fill="{TOMATO}" stroke="{INK}" stroke-width="1.25"/>')
    lx, ly = x(n - 1), y(vals[-1])
    s.append(f'<circle cx="{lx:.1f}" cy="{ly:.1f}" r="5" fill="{TOMATO}" stroke="{INK}" stroke-width="1.5"/>')
    ty = ly + 17 if bad_low else ly - 9
    s.append(f'<text x="{lx + 3:.1f}" y="{ty:.1f}" text-anchor="end" font-family="Archivo Black" font-size="13" fill="{CREAM}">{vals[-1]} {unit}</text>')
    for i, lbl in DATES:
        s.append(f'<text x="{x(i):.1f}" y="{H - 2}" text-anchor="{"end" if lbl == "Sat" else "middle" if i else "start"}" '
                 f'font-family="Archivo" font-weight="800" font-size="10" letter-spacing=".04em" fill="{CREAM}">{lbl}</text>')
    s.append('</svg>')
    return ''.join(s)


def seg(active):
    return '<div class="seg">' + ''.join(f'<span class="{"on" if t == active else ""}">{t}</span>' for t in ('HRV', 'Resting HR')) + '</div>'


def legend(usual, below):
    return (f'<div class="legend"><span><i style="width:14px;height:10px;background:{CREAM};opacity:.3;border-radius:1px"></i>Your usual {usual}</span>'
            f'<span><i style="width:9px;height:9px;background:{TOMATO};border:1.5px solid {INK};border-radius:50%"></i>{below}</span></div>')


TOP = '<div class="top"><span class="lab">Sat, Oct 24</span><span class="lab">Recovery</span></div>'

BODY = f'''<div class="ph pc">{{SB}}
 {TOP}
 <h1>Heart's<br>still<br><span class="hl">tired</span>.</h1>
 <div class="hero"><div class="stk"><span>RECOVERY</span><b>44</b><span>OF 100</span></div></div>
 <p class="lede">HRV has dropped six days in a row and resting heart rate is up 4 bpm since Monday. Thursday's hard session and two short nights are the likely cause.</p>
 <div class="blk"><div class="bh"><span class="lab">Last 30 days</span>{seg("HRV")}</div>{legend("48–55 ms", "Below usual")}
  <div style="margin-top:14px">{trend(HRV, 48, 55, 38, 60, "ms", True)}</div></div>
 <div class="sec"><span class="lab">Compared with your normal</span>
  <div class="p"><span class="n">HRV<span class="tag lo">LOW</span></span><span class="v">41 ms</span><span class="c">Usually 48–55 ms. Lowest in three weeks.</span></div>
  <div class="p"><span class="n">Resting heart rate<span class="tag lo">HIGH</span></span><span class="v">58 bpm</span><span class="c">Usually 52–56 bpm. Up 4 bpm since Monday.</span></div>
  <div class="p"><span class="n">Heart rate, yesterday<span class="tag">OK</span></span><span class="v">52–131</span><span class="c">Lowest overnight, highest on an afternoon walk. Normal for an easy day.</span></div>
 </div>
 {tabs("Recovery")}
</div>'''

WEEK = [('Sun', 52, 54), ('Mon', 50, 54), ('Tue', 49, 55), ('Wed', 47, 56), ('Thu', 45, 56), ('Fri', 43, 57), ('Sat', 41, 58)]


def cell(v, bad, unit):
    return f'<span class="{"out" if bad else ""}">{v} <small>{unit}</small></span>'


rows = ''.join(f'<div class="d{" now" if d == "Sat" else ""}"><span>{d}</span>{cell(h, h < 48, "ms")}{cell(r, r > 56, "bpm")}</div>' for d, h, r in WEEK)

SCROLLED = f'''<div class="ph pc">{{SB}}
 {TOP}
 <h2 class="h2">Six days<br>down.</h2>
 <div class="blk"><div class="bh"><span class="lab">Last 30 days</span>{seg("Resting HR")}</div>{legend("52–56 bpm", "Above usual")}
  <div style="margin-top:14px">{trend(RHR, 52, 56, 48, 60, "bpm", False)}</div></div>
 <div class="week"><span class="lab">Day by day</span>
  <div class="d hd"><span></span><span>HRV</span><span>Resting HR</span></div>{rows}
 </div>
 <div class="card"><span class="lab">What usually helps</span><b>One full night.</b><p>Your HRV has bounced back after nights of 7 hours or more. Bed by 10:45 PM gets you there.</p>
  <div class="btn">Ask the coach →</div></div>
 <div style="height:20px"></div>
 {tabs("Recovery")}
</div>'''

EXTRA = f'''<style>
.pc .h2{{font-family:"Archivo Black";font-size:40px;line-height:.92;letter-spacing:-.02em;text-transform:uppercase;margin:18px 20px 18px}}
.pc .bh{{display:flex;justify-content:space-between;align-items:center;margin-bottom:10px}}
.pc .seg{{display:flex;gap:4px}}
.pc .seg span{{font-weight:800;font-size:10.5px;letter-spacing:.04em;padding:4px 9px;border:2px solid {CREAM};border-radius:999px}}
.pc .seg span.on{{background:{CREAM};color:{INK};border-color:{INK}}}
.pc .d{{display:grid;grid-template-columns:1fr 92px 104px;align-items:center;padding:9px 0;border-top:2px solid {INK};font-weight:700;font-size:15px}}
.pc .d:last-child{{border-bottom:2px solid {INK}}}
.pc .d span:not(:first-child){{text-align:right;font-family:"Archivo Black";font-weight:400}}
.pc .d small{{font-family:"Archivo";font-weight:700;font-size:11px}}
.pc .d .out{{justify-self:end;background:{TOMATO};border:2px solid {INK};border-radius:6px;padding:0 6px}}
.pc .d.hd{{border-top:0;padding-top:0;font-size:10.5px}}
.pc .d.hd span{{font-family:"Archivo";font-weight:800;letter-spacing:.06em;text-transform:uppercase}}
.pc .d.now>span:first-child:after{{content:"TODAY";font-weight:800;font-size:9.5px;letter-spacing:.08em;border:2px solid {INK};border-radius:999px;padding:1px 6px;margin-left:8px;vertical-align:2px}}
</style>'''

cells = [('Recovery', 'top of the tab', BODY), ('Recovery · scrolled', 'resting HR and the week', SCROLLED)]
html = "".join(f'<div class="cell"><div class="cap"><b>{t}</b>{c}</div>{STYLE}{EXTRA}{h.replace("{SB}", gen.sb(INK))}</div>' for t, c, h in cells)
with open(os.path.join(OUT, 'recovery.html'), 'w', encoding='utf-8') as f:
    f.write(f'<!doctype html><html><head><meta charset="utf-8">{gen.FONTS}{gen.BASE}</head><body><div class="pair">{html}</div></body></html>')
print('ok')
