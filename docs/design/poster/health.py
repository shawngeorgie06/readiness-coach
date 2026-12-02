import os, gen

OUT = os.path.dirname(os.path.abspath(__file__))
INK, CREAM, COBALT, TOMATO = '#101014', '#FDF6EC', '#2E4BFF', '#FF4D2E'

STYLE = gen.PLAY.split('<div class="ph pc">')[0] + '''
<style>
.pc .legend{display:flex;gap:14px;font-weight:700;font-size:11px;margin-top:2px}
.pc .legend i{display:inline-block;vertical-align:1px;margin-right:5px}
.pc .sec{margin:22px 20px 0}
.pc .sec>.lab{display:block;margin-bottom:6px}
.pc .p{display:grid;grid-template-columns:1fr auto;align-items:baseline;padding:11px 0 10px;border-top:2px solid #101014}
.pc .p:last-child{border-bottom:2px solid #101014}
.pc .p .n{font-weight:800;font-size:15px}
.pc .p .v{font-family:"Archivo Black";font-size:22px;letter-spacing:-.01em;text-align:right}
.pc .p .c{grid-column:1/-1;font-size:13.5px;font-weight:500;color:#4A4A52;margin-top:1px}
.pc .tag{display:inline-block;font-weight:800;font-size:9.5px;letter-spacing:.08em;border:2px solid #101014;border-radius:999px;padding:1px 7px;margin-left:8px;vertical-align:2px}
.pc .tag.lo{background:#FF4D2E}
.pc .plan{margin:22px 12px 0;border:2.5px solid #101014;border-radius:14px;padding:14px}
.pc .plan b{font-family:"Archivo Black";font-size:20px;display:block;margin:4px 0 4px;line-height:1.1}
.pc .plan p{margin:0;font-size:15px;font-weight:500;line-height:1.45}
.pc .plan .to{display:flex;justify-content:space-between;margin-top:12px;padding-top:10px;border-top:2px dashed #101014;font-weight:700;font-size:14px}
.pc .tabs{display:flex;margin-top:22px;border-top:2.5px solid #101014;padding:10px 8px 22px}
.pc .tabs span{flex:1;text-align:center;font-weight:700;font-size:11.5px;letter-spacing:.02em;color:#6A6A72}
.pc .tabs span.on{color:#101014;font-weight:900}
.pc .tabs span.on:after{content:"";display:block;width:22px;height:4px;background:#101014;border-radius:2px;margin:5px auto 0}
.pc .week{margin:22px 20px 0}
.pc .week .lab{display:block;margin-bottom:6px}
.pc .r b{font-family:"Archivo Black";font-weight:400}
</style>'''


def tabs(active):
    return '<div class="tabs">' + ''.join(
        f'<span class="{"on" if t == active else ""}">{t}</span>' for t in ['Today', 'Recovery', 'Sleep', 'Train']) + '</div>'


# ---------- Today chart: 28 nights ending Sat Oct 24. Bars = sleep hours, line = readiness.
READY28 = [72, 75, 73, 70, 74, 76, 73, 71] + gen.READY
SLEEP28 = [7.2, 7.5, 6.9, 7.1, 7.4, 7.8, 7.0, 6.8, 7.3, 7.6, 7.0, 7.2, 7.9, 7.1,
           7.3, 7.5, 6.9, 7.4, 7.2, 8.0, 7.1, 7.0, 6.6, 7.2, 6.5, 6.4, 6.9, 6.2]


def today_chart(W=gen.W - 28, H=126):
    n = 28; slot = W / n; base = H - 1
    sy = lambda h: base - (h - 4) / 5 * (H * 0.5)            # 4h..9h sleep into lower half
    ry = lambda r: 8 + (85 - r) / 35 * (H * 0.34)              # readiness 50..85 into upper third
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">']
    avg = base - (7.1 - 4) / 5 * (H * 0.5)
    s.append(f'<line x1="0" x2="{W}" y1="{avg:.1f}" y2="{avg:.1f}" stroke="{CREAM}" stroke-opacity=".5" stroke-dasharray="2 3"/>')
    for i, h in enumerate(SLEEP28):
        cx = slot * (i + .5); y = sy(h); last = i == n - 1
        s.append(f'<rect x="{cx-3.5:.1f}" y="{y:.1f}" width="7" height="{base-y:.1f}" rx="2" fill="{TOMATO if last else CREAM}" stroke="{INK}" stroke-width="1.5"/>')
    pts = " ".join(f"{slot*(i+.5):.1f},{ry(r):.1f}" for i, r in enumerate(READY28))
    s.append(f'<polyline points="{pts}" fill="none" stroke="{CREAM}" stroke-width="2.25" stroke-linejoin="round" stroke-linecap="round"/>')
    lx, ly = slot * (n - .5), ry(READY28[-1])
    s.append(f'<circle cx="{lx:.1f}" cy="{ly:.1f}" r="5" fill="{TOMATO}" stroke="{INK}" stroke-width="1.5"/>')
    s.append(f'<text x="{lx-9:.1f}" y="{ly+4:.1f}" text-anchor="end" font-family="Archivo Black" font-size="13" fill="{CREAM}">58</text>')
    s.append('</svg>')
    return ''.join(s)


def labels(ws):
    return '<div class="wk">' + ''.join(f'<span>{w}</span>' for w in ws) + '</div>'


TODAY = f'''<div class="ph pc">{{SB}}
 <div class="top"><span class="lab">Sat, Oct 24</span><span class="lab">Readiness Coach</span></div>
 <h1>Keep it<br><span class="hl">steady</span><br>today.</h1>
 <div class="hero"><div class="stk"><span>READY</span><b>58</b><span>OF 100</span></div></div>
 <p class="lede">A short night and a low HRV pulled readiness down. Normal day, but skip anything hard.</p>
 <div class="blk"><div class="lab" style="margin-bottom:6px">Last four weeks</div>
  <div class="legend"><span><i style="width:14px;height:2.5px;background:{CREAM}"></i>Readiness</span><span><i style="width:8px;height:10px;background:{CREAM};border:1.5px solid {INK};border-radius:2px"></i>Sleep</span><span style="opacity:.75"><i style="width:12px;border-top:1.5px dashed {CREAM}"></i>7h avg</span></div>
  <div style="margin-top:10px">{today_chart()}</div>{labels(["Sep 27", "Oct 4", "Oct 11", "Oct 18"])}<div style="display:flex;justify-content:flex-end;margin-top:12px;padding-top:10px;border-top:2px dashed {CREAM};font-weight:800;font-size:13px">History →</div></div>
 <div class="sec"><span class="lab">What's driving it</span>
  <div class="p"><span class="n">Sleep<span class="tag lo">LOW</span></span><span class="v">6h 12m</span><span class="c">Your average is 7h 06m. In bed at 12:40 AM.</span></div>
  <div class="p"><span class="n">HRV<span class="tag lo">LOW</span></span><span class="v">41 ms</span><span class="c">Usually 48–55 ms. Lowest in three weeks.</span></div>
  <div class="p"><span class="n">Resting heart rate<span class="tag">HIGH</span></span><span class="v">58 bpm</span><span class="c">Usually 52–56 bpm.</span></div>
  <div class="p"><span class="n">Strain, last 3 days<span class="tag">OK</span></span><span class="v">Moderate</span><span class="c">One hard session on Thursday.</span></div>
 </div>
 <div class="plan"><span class="lab">For today</span><b>Normal day, nothing hard.</b><p>Walks and easy movement are fine. Aim for bed by 10:45 PM.</p>
  <div class="btn">Ask the coach →</div>
  <div class="to"><span>1 hard session on your plan</span><span>Train →</span></div></div>
 {tabs("Today")}
</div>'''

# ---------- Train tab: the replay chart lives here
train_chart = gen.chart(gen.W - 28, 118, dict(e=CREAM, m=CREAM, h=TOMATO, bar_w=7, rx=2, bstroke=INK, bsw=1.5, gap=0,
                                             pstroke='rgba(253,246,236,.55)', pdash='stroke-dasharray="2 2"', line=CREAM, lw=2,
                                             dot=TOMATO, dot_r=4.5, dot_bg=COBALT, ghost=TOMATO))
TRAIN = f'''<div class="ph pc">{{SB}}
 <div class="top"><span class="lab">Sat, Oct 24</span><span class="lab">Train</span></div>
 <h1>Save the<br><span class="hl">hard</span> one<br>for Sunday.</h1>
 <p class="lede" style="margin-top:16px">Readiness is 58 today and should be near 72 by Sunday. Today's hard session will land better then.</p>
 <div class="blk"><div class="lab" style="margin-bottom:6px">Minutes per day, by effort</div>
  <div class="legend"><span><i style="width:9px;height:9px;background:{TOMATO};border:1.5px solid {INK};border-radius:2px"></i>Hard</span><span><i style="width:9px;height:9px;background:{CREAM};border:1.5px solid {INK};border-radius:2px"></i>Easy &amp; moderate</span><span style="opacity:.75"><i style="width:9px;height:9px;border:1.5px dashed {CREAM};border-radius:2px"></i>Planned</span></div>
  <div style="margin-top:10px">{train_chart}</div>{gen.weeks("wk")}</div>
 <div class="card"><span class="lab">Planned today · 7:30 AM</span><b>Hard intervals, 52 min</b><p>6 × 3 min in the Hard zone with 2 min easy between.</p>
  <div class="btn">Move to Sunday →</div><div class="lnk">Keep it today</div></div>
 <div class="week"><span class="lab">This week</span>
  <div class="r"><span>Sessions</span><span>4 of 6</span></div>
  <div class="r"><span>Time</span><span>3h 12m</span></div>
  <div class="r" style="border-bottom:2px solid {INK}"><span>Hardest day</span><span>Thu, strain 16</span></div>
 </div>
 {tabs("Train")}
</div>'''


def page(cells):
    body = "".join(f'<div class="cell"><div class="cap"><b>{t}</b>{c}</div>{STYLE}{h.replace("{SB}", gen.sb(INK))}</div>'
                   for t, c, h in cells)
    return f'<!doctype html><html><head><meta charset="utf-8">{gen.FONTS}{gen.BASE}</head><body><div class="pair">{body}</div></body></html>'


with open(os.path.join(OUT, 'health.html'), 'w', encoding='utf-8') as f:
    f.write(page([('Today', 'health first', TODAY), ('Train', 'the workout lives here', TRAIN)]))
print('ok')
