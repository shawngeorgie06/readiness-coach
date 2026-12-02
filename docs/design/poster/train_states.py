import os, gen, health
from health import INK, CREAM, COBALT, TOMATO, STYLE, tabs

OUT = os.path.dirname(os.path.abspath(__file__))
CW = gen.W - 28
OPTS = dict(e=CREAM, m=CREAM, h=TOMATO, bar_w=7, rx=2, bstroke=INK, bsw=1.5, gap=0,
            pstroke='rgba(253,246,236,.55)', pdash='stroke-dasharray="2 2"', line=CREAM, lw=2,
            dot=TOMATO, dot_r=4.5, dot_bg=COBALT)

LEGEND = (f'<div class="legend"><span><i style="width:9px;height:9px;background:{TOMATO};border:1.5px solid {INK};border-radius:2px"></i>Hard</span>'
          f'<span><i style="width:9px;height:9px;background:{CREAM};border:1.5px solid {INK};border-radius:2px"></i>Easy &amp; moderate</span>'
          f'<span style="opacity:.75"><i style="width:9px;height:9px;border:1.5px dashed {CREAM};border-radius:2px"></i>Planned</span></div>')


def chart(days=None, forecast=72, **extra):
    saved = (gen.DAYS, gen.FORECAST)
    if days: gen.DAYS = days
    gen.FORECAST = forecast
    try:
        return gen.chart(CW, 118, {**OPTS, **extra})
    finally:
        gen.DAYS, gen.FORECAST = saved


def swap_arrow(svg):
    slot = CW / 28; base = 117; sc = 118 * .58 / 100
    x1, x2 = slot * (gen.TODAY + .5), slot * (gen.TODAY + 1.5)
    y1, y2 = base - 30 * sc - 5, base - sum(gen.DAYS[gen.TODAY]) * sc - 6
    top = min(y1, y2) - 14
    return svg.replace('</svg>',
        f'<path d="M{x1:.1f},{y1:.1f} C{x1:.1f},{top:.1f} {x2:.1f},{top:.1f} {x2:.1f},{y2:.1f}" fill="none" stroke="{CREAM}" stroke-width="2" stroke-linecap="round"/>'
        f'<path d="M{x2-3.5:.1f},{y2-4.5:.1f} L{x2:.1f},{y2:.1f} L{x2+3.5:.1f},{y2-4.5:.1f}" fill="none" stroke="{CREAM}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>')


def screen(h1, sticker, lede, chip, svg, card, below):
    return f'''<div class="ph pc">{{SB}}
 <div class="top"><span class="lab">Sat, Oct 24</span><span class="lab">Train</span></div>
 <h1>{h1}</h1>
 <div class="hero"><div class="stk">{sticker}</div></div>
 <p class="lede">{lede}</p>
 <div class="blk"><div class="lab" style="margin-bottom:6px">Minutes per day, by effort{chip}</div>{LEGEND}
  <div style="margin-top:10px">{svg}</div>{gen.weeks("wk")}</div>
 <div class="card">{card}</div>
 {below}
 {tabs("Train")}
</div>'''


moved_days = list(gen.DAYS)
moved_days[gen.TODAY] = (30, 0, 0)
moved_days[gen.TODAY + 1] = gen.DAYS[gen.TODAY]

MOVED = screen(
    'Moved.<br>Easy one<br><span class="hl">today</span>.',
    '<span>SUNDAY</span><b>72</b><span>FORECAST</span>',
    'The hard session is on Sunday, when readiness should be back near 72. Today is thirty easy minutes.',
    '<span class="chip">SAT → SUN</span>', swap_arrow(chart(moved_days, emph=(gen.TODAY + 1,))),
    '<span class="lab">Today · 7:30 AM</span><b>Easy session, 30 min</b><p>Stay in the Easy zone the whole time. A walk, an easy ride or a light jog all count.</p>'
    '<div class="btn">Ask the coach →</div><div class="lnk">Undo</div>',
    f'''<div class="week"><span class="lab">Coming up</span>
  <div class="r"><span><b>SUN</b>&nbsp; Hard intervals</span><span>52 min</span></div>
  <div class="r"><span><b>MON</b>&nbsp; Rest</span><span>—</span></div>
  <div class="r" style="border-bottom:2px solid {INK}"><span><b>TUE</b>&nbsp; Short intervals</span><span>48 min</span></div>
 </div>''')

KEPT = screen(
    'Okay.<br>Ease into<br><span class="hl">it</span>.',
    '<span>READY</span><b>58</b><span>OF 100</span>',
    'The hard session stays on today. Start gentler than planned and let the first two efforts tell you how it is going.',
    '', chart(forecast=63),
    '<span class="lab">Today · 7:30 AM</span><b>Hard intervals, 52 min</b>'
    '<div class="rule"><i>1–2</i><span>Stay in Moderate, not Hard</span></div>'
    '<div class="rule"><i>3–6</i><span>Go Hard if those felt fine</span></div>'
    '<div class="rule"><i>178</i><span>Stop if heart rate passes 178</span></div>'
    '<div class="btn">Ask the coach →</div><div class="lnk">Move to Sunday instead</div>',
    f'''<div class="week"><span class="lab">If you do it today</span>
  <div class="r"><span>Sunday readiness</span><span>about 63</span></div>
  <div class="r" style="border-bottom:2px solid {INK}"><span>Sunday plan</span><span>Easy only</span></div>
 </div>''')

EXTRA = '''<style>
.pc .chip{display:inline-block;background:#FDF6EC;color:#101014;border:2px solid #101014;border-radius:999px;font-weight:800;font-size:10px;letter-spacing:.06em;padding:2px 8px;margin-left:8px;vertical-align:1px}
.pc .rule{display:flex;gap:10px;align-items:baseline;margin-top:8px;font-size:15px;font-weight:500}
.pc .rule i{font-style:normal;font-family:"Archivo Black";font-size:13px;min-width:24px}
.pc .card .btn{margin-top:16px}
</style>'''

cells = [('Train · moved', 'after “Move to Sunday”', MOVED), ('Train · kept', 'after “Keep it today”', KEPT)]
body = "".join(f'<div class="cell"><div class="cap"><b>{t}</b>{c}</div>{STYLE}{EXTRA}{h.replace("{SB}", gen.sb(INK))}</div>' for t, c, h in cells)
with open(os.path.join(OUT, 'train_states.html'), 'w', encoding='utf-8') as f:
    f.write(f'<!doctype html><html><head><meta charset="utf-8">{gen.FONTS}{gen.BASE}</head><body><div class="pair">{body}</div></body></html>')
print('ok')
