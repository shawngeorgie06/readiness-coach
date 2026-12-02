import os
OUT = os.path.dirname(os.path.abspath(__file__))

# ---------- shared data: Mon Oct 5 .. Sun Nov 1, today = Sat Oct 24 (idx 19)
PAT = [(0,0,0),(25,5,18),(40,0,0),(22,18,6),(30,0,0),(75,12,0),(35,0,0)]
CUR = [(0,0,0),(24,6,22),(45,0,0),(20,22,10),(38,4,0),(28,6,18),(0,0,0)]
NXT = [(0,0,0),(25,5,18),(40,0,0),(22,18,6),(30,0,0),(80,12,0),(35,0,0)]
DAYS = PAT + PAT + CUR + NXT
READY = [74,72,75,71,73,76,70, 75,73,76,72,74,77,71, 73,69,70,64,62,58]
TODAY = 19
FORECAST = 72  # Sunday, if Saturday goes easy
WEEKS = ["Oct 5", "Oct 12", "Oct 19", "Oct 26"]


def chart(W, H, o):
    n = 28; slot = W / n
    RT, RB = 6, H * 0.30
    base = H - 1; sc = (H * 0.58) / 100
    ry = lambda r: RB - (r - 50) / 35 * (RB - RT)
    s = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}" style="display:block;overflow:visible">', o.get('defs', '')]
    if o.get('today_band'):
        s.append(f'<rect x="{slot*TODAY+.5:.1f}" y="0" width="{slot-1:.1f}" height="{H}" fill="{o["today_band"]}"/>')
    for g in o.get('grid', []):
        y = base - g * sc
        s.append(f'<line x1="0" x2="{W}" y1="{y:.1f}" y2="{y:.1f}" stroke="{o["grid_c"]}" stroke-width="1" {o.get("grid_dash","")}/>')
    if o.get('week_rules'):
        for w in range(1, 4):
            x = slot * 7 * w
            s.append(f'<line x1="{x:.1f}" x2="{x:.1f}" y1="0" y2="{H}" stroke="{o["week_rules"]}" stroke-width="1"/>')
    bw = o['bar_w']; rx = o.get('rx', 0)
    for i, (e, m, h) in enumerate(DAYS):
        cx = slot * (i + .5); y = base; planned = i > TODAY
        today = i == TODAY
        for v, f in ((e, o['e']), (m, o['m']), (h, o['h'])):
            if not v: continue
            hh = v * sc; y -= hh
            gap = o.get('gap', 1)
            if planned and i in o.get('emph', ()):
                s.append(f'<rect x="{cx-bw/2:.1f}" y="{y+gap/2:.1f}" width="{bw:.1f}" height="{max(hh-gap,1):.1f}" rx="{rx}" fill="{f}" stroke="{o["bstroke"]}" stroke-width="{o.get("bsw",1.5)}"/>')
            elif planned:
                s.append(f'<rect x="{cx-bw/2+.5:.1f}" y="{y+gap/2+.5:.1f}" width="{bw-1:.1f}" height="{max(hh-gap-1,1):.1f}" rx="{rx}" fill="{o.get("pfill","none")}" stroke="{o["pstroke"]}" stroke-width="1" {o.get("pdash","")}/>')
            else:
                st = f'stroke="{o["bstroke"]}" stroke-width="{o.get("bsw",1.5)}"' if o.get('bstroke') else ''
                op = '' if not today or not o.get('today_fade') else f'fill-opacity="{o["today_fade"]}"'
                s.append(f'<rect x="{cx-bw/2:.1f}" y="{y+gap/2:.1f}" width="{bw:.1f}" height="{max(hh-gap,1):.1f}" rx="{rx}" fill="{f}" {op} {st}/>')
    # proposal: intervals ghosted onto Sunday
    if o.get('ghost'):
        e, m, h = DAYS[TODAY]; cx = slot * (TODAY + 1.5); tot = (e + m + h) * sc
        s.append(f'<rect x="{cx-bw/2:.1f}" y="{base-tot:.1f}" width="{bw:.1f}" height="{tot:.1f}" rx="{rx}" fill="none" stroke="{o["ghost"]}" stroke-width="1.25" stroke-dasharray="2.5 2"/>')
    if o.get('line'):
        pts = " ".join(f"{slot*(i+.5):.1f},{ry(r):.1f}" for i, r in enumerate(READY))
        s.append(f'<polyline points="{pts}" fill="none" stroke="{o["line"]}" stroke-width="{o.get("lw",1.5)}" stroke-linejoin="round" stroke-linecap="round"/>')
        s.append(f'<line x1="{slot*(TODAY+.5):.1f}" y1="{ry(READY[-1]):.1f}" x2="{slot*(TODAY+1.5):.1f}" y2="{ry(FORECAST):.1f}" stroke="{o["line"]}" stroke-width="{o.get("lw",1.5)}" stroke-dasharray="2 2.5" stroke-linecap="round"/>')
        s.append(f'<circle cx="{slot*(TODAY+1.5):.1f}" cy="{ry(FORECAST):.1f}" r="2.5" fill="{o.get("dot_bg","#fff")}" stroke="{o["line"]}" stroke-width="1.25"/>')
        s.append(f'<circle cx="{slot*(TODAY+.5):.1f}" cy="{ry(READY[-1]):.1f}" r="{o.get("dot_r",3.5)}" fill="{o.get("dot", o["line"])}"/>')
    s.append('</svg>')
    return "".join(s)


def weeks(cls):
    return f'<div class="{cls}">' + "".join(f"<span>{w}</span>" for w in WEEKS) + "</div>"


FONTS = ('<link rel="preconnect" href="https://fonts.googleapis.com"><link href="https://fonts.googleapis.com/css2?'
         'family=Space+Grotesk:wght@400;500;600&family=IBM+Plex+Mono:wght@400;500;600&family=Fraunces:opsz,wght@9..144,300;9..144,400&'
         'family=Archivo+Black&family=Archivo:wght@400;500;700;800;900&family=Shippori+Mincho:wght@400;500&'
         'family=Zen+Kaku+Gothic+New:wght@300;400;500&family=Anton&family=Newsreader:opsz,wght@6..72,400;6..72,500&display=swap" rel="stylesheet">')

W = 316  # chart width inside a 356 phone with 20px gutters

# ============ 1. DARK-TECH ============
dt_chart = chart(W, 132, dict(e='#2A2D33', m='#565B66', h='#C9CCD3', bar_w=6.5, rx=1.5, pstroke='rgba(255,255,255,.18)',
                             line='#F7F7F8', lw=1.25, dot='#F7F7F8', dot_bg='#0E0F11', ghost='#7C7CF0',
                             today_band='rgba(124,124,240,.10)', grid=[50, 100], grid_c='rgba(255,255,255,.06)'))
DARK = f'''
<style>
.dt{{background:#08090A;color:#F7F7F8;font-family:"Space Grotesk",system-ui,sans-serif}}
.dt .sb{{color:#F7F7F8}}
.dt .mono{{font-family:"IBM Plex Mono",ui-monospace,monospace;font-size:11px;color:#5C6370;letter-spacing:.01em}}
.dt .hd{{padding:6px 20px 18px}}
.dt h1{{font-size:30px;font-weight:500;letter-spacing:-.03em;line-height:1.05;margin:10px 0 8px}}
.dt .sub{{font-size:14px;line-height:1.5;color:#9CA3AD;margin:0}}
.dt .pn{{margin:0 12px 10px;background:#0E0F11;border:1px solid rgba(255,255,255,.08);border-radius:8px}}
.dt .pn-h{{display:flex;justify-content:space-between;align-items:baseline;padding:12px 8px 10px}}
.dt .big{{font-size:28px;font-weight:500;letter-spacing:-.02em;font-variant-numeric:tabular-nums}}
.dt .big small{{font-size:12px;color:#5C6370;font-family:"IBM Plex Mono",monospace;margin-left:6px;letter-spacing:0}}
.dt .ch{{padding:0 8px}}
.dt .wk{{display:flex;padding:8px 8px 12px;font-family:"IBM Plex Mono",monospace;font-size:10.5px;color:#5C6370}}
.dt .wk span{{flex:1}}
.dt .row{{display:flex;justify-content:space-between;align-items:baseline;padding:11px 14px;border-top:1px solid rgba(255,255,255,.08);font-size:13.5px}}
.dt .row:first-child{{border-top:0}}
.dt .row .k{{color:#9CA3AD}} .dt .row .v{{font-variant-numeric:tabular-nums}} .dt .row .v i{{font-style:normal;color:#5C6370;font-family:"IBM Plex Mono",monospace;font-size:11px;margin-left:8px}}
.dt .wo{{padding:14px 14px 4px}}
.dt .wo b{{font-size:17px;font-weight:500;letter-spacing:-.01em}}
.dt .wo p{{margin:4px 0 0;font-size:13.5px;color:#9CA3AD}}
.dt .btns{{display:flex;gap:8px;padding:14px}}
.dt .btn{{flex:1;height:38px;border-radius:6px;display:flex;align-items:center;justify-content:center;font-size:13.5px;font-weight:500}}
.dt .p{{background:#7C7CF0;color:#08090A;box-shadow:0 0 0 1px rgba(124,124,240,.35),0 0 24px rgba(124,124,240,.25)}}
.dt .g{{border:1px solid rgba(255,255,255,.16);color:#F7F7F8}}
.dt .live{{display:inline-block;width:6px;height:6px;border-radius:50%;background:#7C7CF0;margin-right:6px;vertical-align:1px}}
</style>
<div class="ph dt">
 {{SB}}
 <div class="hd">
  <div class="mono"><span class="live"></span>SAT OCT 24 · SYNCED 7:12 AM</div>
  <h1>Take it easy today.</h1>
  <p class="sub">Readiness is the lowest it's been in three weeks. The intervals fit better on Sunday.</p>
 </div>
 <div class="pn">
  <div class="pn-h"><span class="mono">READINESS</span><span class="big">58<small>usual 68–80</small></span></div>
  <div class="ch">{dt_chart}</div>
  {weeks("wk")}
 </div>
 <div class="pn">
  <div class="wo"><span class="mono">PLANNED · 7:30 AM</span><br><b>Intervals, 6 × 3 min</b><p>52 min · 6.0 mi · reps at 6:34/mi</p></div>
  <div class="btns"><div class="btn p">Move to Sunday</div><div class="btn g">Keep today</div></div>
 </div>
 <div class="pn">
  <div class="row"><span class="k">HRV</span><span class="v">41 ms<i>48–55</i></span></div>
  <div class="row"><span class="k">Resting HR</span><span class="v">58 bpm<i>52–56</i></span></div>
  <div class="row"><span class="k">Sleep</span><span class="v">6h 12m<i>avg 7h 06m</i></span></div>
 </div>
 <div style="height:14px"></div>
</div>'''

# ============ 2. EDITORIAL-MINIMAL ============
ed_chart = chart(W, 120, dict(e='#1A1A18', m='#1A1A18', h='#E34A2B', bar_w=3, gap=1.5, pstroke='rgba(26,26,24,.35)',
                             line='#1A1A18', lw=1, dot='#E34A2B', dot_r=3, dot_bg='#F5F1EA', ghost='#E34A2B',
                             grid=[0], grid_c='#1A1A18', week_rules='rgba(26,26,24,.14)'))
EDIT = f'''
<style>
.ed{{background:#F5F1EA;color:#1A1A18;font-family:"Newsreader",Georgia,serif}}
.ed .mono{{font-family:"IBM Plex Mono",ui-monospace,monospace;font-size:10.5px;letter-spacing:.12em;text-transform:uppercase;color:#6B675E}}
.ed .mast{{display:flex;justify-content:space-between;margin:4px 20px 0;padding:8px 0;border-top:1px solid #1A1A18;border-bottom:1px solid rgba(26,26,24,.14)}}
.ed h1{{font-family:"Fraunces",Georgia,serif;font-weight:300;font-size:42px;line-height:1.0;letter-spacing:-.02em;margin:22px 20px 18px}}
.ed h1 em{{font-style:italic;color:#E34A2B}}
.ed .split{{display:grid;grid-template-columns:112px 1fr;gap:16px;margin:0 20px;padding:14px 0 16px;border-top:1px solid rgba(26,26,24,.14)}}
.ed .num{{font-family:"Fraunces",Georgia,serif;font-weight:300;font-size:76px;line-height:.85;letter-spacing:-.04em}}
.ed .split p{{margin:0;font-size:15px;line-height:1.5}}
.ed .sec{{margin:0 20px;border-top:1px solid #1A1A18;padding-top:8px}}
.ed .ch{{padding:14px 0 6px}}
.ed .wk{{display:flex;font-family:"IBM Plex Mono",monospace;font-size:10px;letter-spacing:.08em;color:#6B675E;padding-bottom:16px}} .ed .wk span{{flex:1}}
.ed .idx{{display:grid;grid-template-columns:46px 1fr;padding:12px 0;border-top:1px solid rgba(26,26,24,.14);font-size:15px;line-height:1.4}}
.ed .idx .t{{font-family:"IBM Plex Mono",monospace;font-size:11px;padding-top:2px}}
.ed .idx b{{font-weight:500}}
.ed .cta{{display:flex;align-items:center;gap:18px;padding:4px 0 18px 46px}}
.ed .sq{{background:#E34A2B;color:#F5F1EA;font-family:"IBM Plex Mono",monospace;font-size:11px;letter-spacing:.12em;text-transform:uppercase;padding:12px 14px}}
.ed .ln{{font-family:"IBM Plex Mono",monospace;font-size:11px;letter-spacing:.12em;text-transform:uppercase;border-bottom:1px solid #1A1A18;padding-bottom:2px}}
.ed table{{width:100%;border-collapse:collapse;font-family:"IBM Plex Mono",monospace;font-size:12px;margin:6px 0 20px}}
.ed td{{padding:9px 0;border-top:1px solid rgba(26,26,24,.14)}} .ed td:last-child{{text-align:right;color:#6B675E}} .ed td:nth-child(2){{text-align:right}}
</style>
<div class="ph ed">
 {{SB}}
 <div class="mast"><span class="mono">Readiness Coach</span><span class="mono">Sat · Oct 24</span></div>
 <h1>Rest the legs. Run the intervals <em>Sunday.</em></h1>
 <div class="split">
  <div><div class="num">58</div><div class="mono" style="margin-top:8px">Readiness<br>usual 68–80</div></div>
  <p>Lowest in three weeks. Thursday's tempo and a short night are still in the numbers. Sunday should read close to 72.</p>
 </div>
 <div class="sec"><span class="mono">01 — Four weeks</span>
  <div class="ch">{ed_chart}</div>{weeks("wk")}</div>
 <div class="sec"><span class="mono">02 — Today</span>
  <div class="idx" style="border-top:0"><span class="t">7:30</span><span><b>Intervals,</b> 6 × 3 min at 6:34/mi with 2 min jogs. 52 min, 6.0 mi.</span></div>
  <div class="cta"><span class="sq">Move to Sunday</span><span class="ln">Keep today</span></div></div>
 <div class="sec"><span class="mono">03 — Recovery</span>
  <table><tr><td>HRV</td><td>41 ms</td><td>48–55</td></tr><tr><td>Resting HR</td><td>58 bpm</td><td>52–56</td></tr><tr><td>Sleep</td><td>6h 12m</td><td>avg 7h 06m</td></tr></table></div>
</div>'''

# ============ 3. PLAYFUL-COLOR ============
pc_chart = chart(W - 28, 118, dict(e='#FDF6EC', m='#FDF6EC', h='#FF4D2E', bar_w=7, rx=2, bstroke='#101014', bsw=1.5, gap=0,
                                  pstroke='rgba(253,246,236,.55)', pdash='stroke-dasharray="2 2"', line='#FDF6EC', lw=2,
                                  dot='#FF4D2E', dot_r=4.5, dot_bg='#2E4BFF', ghost='#FF4D2E'))
PLAY = f'''
<style>
.pc{{background:#FDF6EC;color:#101014;font-family:"Archivo",system-ui,sans-serif}}
.pc .lab{{font-weight:800;font-size:11px;letter-spacing:.06em;text-transform:uppercase}}
.pc .top{{display:flex;justify-content:space-between;align-items:center;padding:8px 20px 0}}
.pc h1{{font-family:"Archivo Black",system-ui,sans-serif;font-size:52px;line-height:.92;letter-spacing:-.02em;margin:18px 20px 0;text-transform:uppercase}}
.pc h1 .hl{{display:inline-block;background:#FF4D2E;border:2.5px solid #101014;padding:0 8px;transform:rotate(-3deg);margin-left:-4px}}
.pc .hero{{position:relative;padding:0 20px}}
.pc .stk{{position:absolute;right:22px;top:-52px;width:86px;height:86px;border-radius:50%;background:#2E4BFF;border:2.5px solid #101014;color:#FDF6EC;transform:rotate(4deg);display:flex;flex-direction:column;align-items:center;justify-content:center}}
.pc .stk b{{font-family:"Archivo Black";font-size:36px;line-height:1}} .pc .stk span{{font-weight:800;font-size:9.5px;letter-spacing:.08em}}
.pc .lede{{font-size:16px;line-height:1.5;margin:44px 20px 18px;font-weight:500}}
.pc .blk{{background:#2E4BFF;color:#FDF6EC;margin:0 12px;border:2.5px solid #101014;border-radius:14px;padding:14px}}
.pc .blk .wk{{display:flex;font-weight:800;font-size:10px;letter-spacing:.06em;margin-top:8px}} .pc .blk .wk span{{flex:1}}
.pc .card{{margin:14px 12px 0;border:2.5px solid #101014;border-radius:14px;padding:14px}}
.pc .card b{{font-family:"Archivo Black";font-size:20px;display:block;margin:4px 0 2px}}
.pc .card p{{margin:0;font-size:15px;font-weight:500}}
.pc .btn{{margin-top:14px;height:54px;background:#FF4D2E;border:2.5px solid #101014;border-radius:12px;display:flex;align-items:center;justify-content:center;font-weight:900;font-size:16px;box-shadow:5px 5px 0 #101014}}
.pc .lnk{{text-align:center;font-weight:700;font-size:14px;margin-top:12px;text-decoration:underline;text-underline-offset:3px;text-decoration-thickness:2px}}
.pc .rec{{margin:16px 20px 20px}}
.pc .r{{display:flex;justify-content:space-between;padding:10px 0;border-top:2px solid #101014;font-weight:700;font-size:15px}}
.pc .r span:last-child{{font-weight:500}}
</style>
<div class="ph pc">
 {{SB}}
 <div class="top"><span class="lab">Sat, Oct 24</span><span class="lab">Readiness Coach</span></div>
 <h1>Make it<br>an <span class="hl">easy</span><br>day.</h1>
 <div class="hero"><div class="stk"><span>READY</span><b>58</b><span>OF 100</span></div></div>
 <p class="lede">Your legs are still working off Thursday's tempo. Intervals slide to Sunday, and today is a 30-minute jog.</p>
 <div class="blk"><div class="lab" style="margin-bottom:10px">Four weeks of running</div>{pc_chart}{weeks("wk")}</div>
 <div class="card"><span class="lab">Planned · 7:30 AM</span><b>6 × 3 min intervals</b><p>52 min · 6.0 mi · 6:34/mi reps</p>
  <div class="btn">Move to Sunday →</div><div class="lnk">Keep today</div></div>
 <div class="rec">
  <div class="r"><span>HRV</span><span>41 ms, usual 48–55</span></div>
  <div class="r"><span>Resting HR</span><span>58 bpm, usual 52–56</span></div>
  <div class="r" style="border-bottom:2px solid #101014"><span>Sleep</span><span>6h 12m, avg 7h 06m</span></div>
 </div>
</div>'''

# ============ 4. BRUTALIST-INDUSTRIAL ============
br_chart = chart(W, 124, dict(e='#141414', m='#6E6C64', h='#E8540B', bar_w=7, gap=0, pstroke='#141414', pdash='stroke-dasharray="1.5 1.5"',
                             line='#141414', lw=1.25, dot='#E8540B', dot_r=3.5, dot_bg='#F2F1EC', ghost='#E8540B',
                             grid=[25, 50, 75, 100], grid_c='rgba(20,20,20,.12)', week_rules='#141414'))
BRUT = f'''
<style>
.br{{background:#F2F1EC;color:#141414;font-family:"Archivo",Arial,sans-serif}}
.br .mono{{font-family:"IBM Plex Mono",ui-monospace,monospace;font-size:10.5px;letter-spacing:.1em;text-transform:uppercase}}
.br .mast{{display:flex;justify-content:space-between;align-items:center;margin:4px 16px 0;padding:8px 0;border-top:2px solid #141414;border-bottom:1px solid #141414}}
.br .wm{{font-weight:900;font-size:13px;letter-spacing:-.01em;text-transform:uppercase}}
.br .kick{{margin:14px 16px 0}} .br .kick i{{color:#E8540B;font-style:normal}}
.br .score{{display:grid;grid-template-columns:auto 1fr;align-items:end;gap:12px;margin:6px 16px 0;padding-bottom:12px;border-bottom:1px solid #141414}}
.br .n{{font-family:"Archivo Black",Arial Black,sans-serif;font-size:104px;line-height:.8;letter-spacing:-.04em}}
.br .meta div{{padding:4px 0;border-top:1px solid #141414}} .br .meta div:first-child{{border-top:0}}
.br h1{{font-family:"Archivo Black",sans-serif;font-size:30px;line-height:.98;text-transform:uppercase;letter-spacing:-.01em;margin:14px 16px 12px}}
.br .box{{margin:0 16px;border:1px solid #141414}}
.br .bh{{display:flex;justify-content:space-between;padding:6px 8px;border-bottom:1px solid #141414}}
.br .ch{{padding:10px 0 0}}
.br .wk{{display:flex;border-top:1px solid #141414;font-family:"IBM Plex Mono",monospace;font-size:10px;letter-spacing:.08em;text-transform:uppercase}} .br .wk span{{flex:1;padding:5px 6px;border-left:1px solid #141414}} .br .wk span:first-child{{border-left:0}}
.br table{{width:100%;border-collapse:collapse;font-size:13px}}
.br td{{border-top:1px solid #141414;padding:7px 8px}} .br td:first-child{{font-family:"IBM Plex Mono",monospace;font-size:10.5px;letter-spacing:.1em;width:42%;border-right:1px solid #141414}}
.br tr.hot td{{background:#E8540B}}
.br .act{{display:flex;align-items:center;gap:16px;margin:14px 16px}}
.br .btn{{background:#E8540B;border:2px solid #141414;box-shadow:4px 4px 0 #141414;font-weight:900;font-size:14px;text-transform:uppercase;padding:12px 14px}}
</style>
<div class="ph br">
 {{SB}}
 <div class="mast"><span class="wm">Readiness/Coach</span><span class="mono">10.24 / WK 43 / SAT</span></div>
 <div class="mono kick"><i>■</i> Status: below baseline</div>
 <div class="score"><span class="n">058</span><div class="meta mono"><div>Baseline 68–80</div><div>Δ −14 vs avg</div><div>Low 21 days</div></div></div>
 <h1>Hold the intervals. Run easy.</h1>
 <div class="box"><div class="bh"><span class="mono">01 / Load, min/day</span><span class="mono">▪ Hard</span></div>
  <div class="ch">{br_chart}</div>{weeks("wk")}</div>
 <div class="box" style="margin-top:12px"><div class="bh"><span class="mono">02 / Session</span><span class="mono">07:30</span></div>
  <table><tr class="hot"><td>PLANNED</td><td>Intervals 6 × 3 min</td></tr><tr><td>DIST / TIME</td><td>6.0 mi / 52 min</td></tr><tr><td>REP PACE</td><td>6:34 /mi</td></tr><tr><td>PROPOSED</td><td>Easy 3.2 mi, 9:07–9:39 /mi</td></tr></table></div>
 <div class="act"><span class="btn">Move to Sun →</span><span class="mono" style="text-decoration:underline">Keep today</span></div>
 <div class="box" style="margin-bottom:18px"><div class="bh"><span class="mono">03 / Recovery</span><span class="mono">vs baseline</span></div>
  <table><tr><td>HRV</td><td>41 ms · 48–55</td></tr><tr><td>RESTING HR</td><td>58 bpm · 52–56</td></tr><tr><td>SLEEP</td><td>6h 12m · 7h 06m</td></tr></table></div>
</div>'''

# ============ 5. JAPANESE-MINIMAL ============
jp_chart = chart(W - 34, 110, dict(e='#C9C3B8', m='#8A8378', h='#33302B', bar_w=2.2, gap=0, pstroke='#C9C3B8', pdash='stroke-dasharray="1 2"',
                                  line='#8A8378', lw=.9, dot='#B3392A', dot_r=3, dot_bg='#F4F1EA', ghost='#8A8378'))
JAPN = f'''
<style>
.jp{{background:#F4F1EA;color:#33302B;font-family:"Zen Kaku Gothic New",system-ui,sans-serif;font-weight:400;position:relative}}
.jp .lab{{font-size:10px;letter-spacing:.18em;text-transform:uppercase;color:#8A8378}}
.jp .top{{display:flex;justify-content:space-between;align-items:center;padding:10px 24px 0}}
.jp .seal{{width:26px;height:26px;background:#B3392A;color:#F4F1EA;font-family:"Shippori Mincho",serif;font-size:16px;display:flex;align-items:center;justify-content:center;border-radius:2px}}
.jp .vert{{position:absolute;right:22px;top:118px;writing-mode:vertical-rl;font-family:"Shippori Mincho",serif;font-size:13px;letter-spacing:.35em;color:#8A8378}}
.jp h1{{font-family:"Shippori Mincho",serif;font-weight:400;font-size:31px;line-height:1.35;margin:72px 60px 0 24px}}
.jp .lede{{margin:18px 70px 0 24px;font-size:14px;line-height:1.9;color:#8A8378;font-weight:300}}
.jp .stat{{display:flex;align-items:baseline;gap:14px;margin:52px 24px 0}}
.jp .stat b{{font-family:"Shippori Mincho",serif;font-weight:400;font-size:64px;line-height:1;color:#B3392A}}
.jp .ch{{margin:40px 24px 0 24px}}
.jp .wk{{display:flex;margin:10px 34px 0 24px;font-size:10px;letter-spacing:.12em;color:#8A8378}} .jp .wk span{{flex:1}}
.jp .list{{margin:52px 24px 0}}
.jp .it{{display:grid;grid-template-columns:28px 1fr auto;gap:8px;padding:14px 0;border-top:1px solid rgba(138,131,120,.35);font-size:14px;line-height:1.6}}
.jp .it .no{{font-family:"Shippori Mincho",serif;color:#8A8378}} .jp .it .nt{{color:#8A8378;font-size:13px}}
.jp .cta{{margin:22px 24px 44px;display:flex;gap:26px;align-items:baseline;font-size:14px}}
.jp .cta a{{color:#33302B;text-decoration:none;border-bottom:1px solid #B3392A;padding-bottom:3px}}
.jp .cta span{{color:#8A8378}}
</style>
<div class="ph jp">
 {{SB}}
 <div class="top"><span class="seal">休</span><span class="lab">Saturday · October 24</span></div>
 <div class="vert">十月二十四日</div>
 <h1>A quiet day. The intervals can wait.</h1>
 <p class="lede">Sleep was short and the body is still holding Thursday. Walk, or jog thirty minutes slowly.</p>
 <div class="stat"><b>58</b><span class="lab">Readiness<br>usual 68 — 80</span></div>
 <div class="ch">{jp_chart}</div>{weeks("wk")}
 <div class="list">
  <div class="it"><span class="no">一</span><span>Intervals, six by three minutes</span><span class="nt">Sunday</span></div>
  <div class="it"><span class="no">二</span><span>Easy jog, 3.2 mi</span><span class="nt">9:07–9:39/mi</span></div>
  <div class="it"><span class="no">三</span><span>HRV 41 ms</span><span class="nt">usual 48–55</span></div>
  <div class="it" style="border-bottom:1px solid rgba(138,131,120,.35)"><span class="no">四</span><span>Sleep 6 h 12 m</span><span class="nt">avg 7 h 06 m</span></div>
 </div>
 <div class="cta"><a>Move to Sunday</a><span>Keep today</span></div>
</div>'''

# ============ 6. RETRO-PRINT ============
dots = ('<defs><pattern id="ht" width="3.2" height="3.2" patternUnits="userSpaceOnUse"><circle cx="1.6" cy="1.6" r="1.05" fill="#355E8C"/></pattern>'
        '<pattern id="ht2" width="3.2" height="3.2" patternUnits="userSpaceOnUse"><circle cx="1.6" cy="1.6" r="1.45" fill="#355E8C"/></pattern></defs>')
rp_chart = chart(W - 24, 122, dict(defs=dots, e='url(#ht)', m='url(#ht2)', h='#E4572E', bar_w=7.5, gap=0, pstroke='#21201C', pdash='stroke-dasharray="1.5 1.5"',
                                  line='#21201C', lw=1.5, dot='#E4572E', dot_r=4, dot_bg='#EBE2CF', ghost='#E4572E'))
RISO = f'''
<style>
.rp{{background:#F4EDDE;color:#21201C;font-family:"Newsreader",Georgia,serif;position:relative}}
.rp .mono{{font-family:"IBM Plex Mono",ui-monospace,monospace;font-size:10.5px;letter-spacing:.1em;text-transform:uppercase}}
.rp .top{{display:flex;justify-content:space-between;padding:8px 18px 0;border-bottom:2px solid #21201C;margin:0 0 0;padding-bottom:8px}}
.rp .stamp{{position:absolute;right:16px;top:70px;width:82px;height:82px;border:1.5px dashed #E4572E;border-radius:50%;color:#E4572E;transform:rotate(-8deg);display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;line-height:1.25}}
.rp h1{{font-family:"Anton",Impact,sans-serif;font-weight:400;font-size:60px;line-height:.95;text-transform:uppercase;margin:20px 18px 0;text-shadow:3px 2px 0 #E4572E;letter-spacing:.005em}}
.rp .lede{{font-size:16.5px;line-height:1.55;margin:16px 18px 0 90px}}
.rp .ink{{margin:20px 0 0;background:#EBE2CF;border-top:2px solid #21201C;border-bottom:2px solid #21201C;padding:14px 12px 12px}}
.rp .ink .hd{{display:flex;justify-content:space-between;align-items:end;margin-bottom:10px}}
.rp .fig{{font-family:"Anton",sans-serif;font-size:58px;line-height:.85;color:#E4572E;text-shadow:2px 2px 0 #355E8C}}
.rp .wk{{display:flex;font-family:"IBM Plex Mono",monospace;font-size:10px;letter-spacing:.08em;margin-top:8px}} .rp .wk span{{flex:1}}
.rp .ix{{display:grid;grid-template-columns:46px 1fr;padding:12px 18px;border-bottom:1px solid #21201C}}
.rp .ix .f{{font-family:"Anton",sans-serif;font-size:28px;line-height:1;color:#355E8C}}
.rp .ix b{{font-weight:500;font-size:17px}} .rp .ix p{{margin:2px 0 0;font-size:15px;line-height:1.45}}
.rp .act{{display:flex;align-items:center;gap:18px;padding:16px 18px 22px}}
.rp .btn{{background:#21201C;color:#F4EDDE;font-family:"Anton",sans-serif;font-size:18px;letter-spacing:.03em;text-transform:uppercase;padding:11px 16px}}
</style>
<div class="ph rp">
 {{SB}}
 <div class="top"><span class="mono">Readiness Coach</span><span class="mono">Vol. 43 — Sat Oct 24</span></div>
 <div class="stamp mono" style="font-size:9.5px">Low<br>battery<br>day</div>
 <h1>Move it<br>to Sunday.</h1>
 <p class="lede">Readiness reads 58 this morning, the lowest in three weeks. Today your legs want an easy thirty minutes.</p>
 <div class="ink"><div class="hd"><span class="mono">Four weeks of miles<br><span style="color:#E4572E">■</span> Hard &nbsp;<span style="color:#355E8C">●</span> Easy</span><span class="fig">58</span></div>{rp_chart}{weeks("wk")}</div>
 <div class="ix"><span class="f">01</span><div><b>Intervals → Sunday</b><p>6 × 3 min at 6:34/mi, 2 min jogs. 6.0 mi.</p></div></div>
 <div class="ix"><span class="f">02</span><div><b>Today: easy 3.2 mi</b><p>Conversational, 9:07–9:39/mi.</p></div></div>
 <div class="ix"><span class="f">03</span><div><b>Why</b><p>HRV 41 ms (usual 48–55), resting HR 58, sleep 6h 12m.</p></div></div>
 <div class="act"><span class="btn">Move to Sunday →</span><span class="mono" style="text-decoration:underline">Keep today</span></div>
</div>'''


def sb(color):
    return (f'<div class="sb" style="display:flex;justify-content:space-between;align-items:center;padding:14px 26px 6px;'
            f'font:600 15px -apple-system,system-ui,sans-serif;color:{color}"><span>9:41</span>'
            f'<svg width="54" height="12" viewBox="0 0 54 12"><g fill="{color}"><rect x="0" y="7" width="3" height="5" rx="1"/><rect x="5" y="5" width="3" height="7" rx="1"/>'
            f'<rect x="10" y="2.5" width="3" height="9.5" rx="1"/><rect x="15" y="0" width="3" height="12" rx="1"/></g>'
            f'<rect x="27" y=".5" width="22" height="11" rx="3" fill="none" stroke="{color}" opacity=".45"/><rect x="29" y="2.5" width="16" height="7" rx="1.5" fill="{color}"/></svg></div>')


PHONES = {
    'dark-tech': (DARK, '#F7F7F8', 'dark-tech', 'Instrument'),
    'editorial-minimal': (EDIT, '#1A1A18', 'editorial-minimal', 'Broadsheet'),
    'playful-color': (PLAY, '#101014', 'playful-color', 'Poster'),
    'brutalist-industrial': (BRUT, '#141414', 'brutalist-industrial', 'Spec sheet'),
    'japanese-minimal': (JAPN, '#33302B', 'japanese-minimal', 'Ma'),
    'retro-print': (RISO, '#21201C', 'retro-print', 'Riso'),
}

BASE = ('<style>body{margin:0}.pair{display:flex;flex-wrap:wrap;gap:12px;justify-content:center}'
        '.cell{width:356px;zoom:.96}.cap{font:500 13px var(--font-sans,system-ui);color:var(--muted-foreground,#888);margin:0 0 8px 4px}'
        '.cap b{color:var(--foreground,#111);font-weight:600;margin-right:6px}'
        '.ph{width:356px;border-radius:36px;overflow:hidden;box-shadow:0 0 0 1px rgba(127,127,127,.25),0 12px 40px rgba(0,0,0,.25)}'
        '.ph *{box-sizing:border-box}</style>')

def phone(key):
    html, c, skill, name = PHONES[key]
    return html.replace('{SB}', sb(c))

if __name__ == "__main__":  # writes the other style explorations; not needed for the Poster screens
    for key in PHONES:
        with open(os.path.join(OUT, f'{key}.html'), 'w', encoding='utf-8') as f:
            f.write(f'<!doctype html><html><head><meta charset="utf-8">{FONTS}{BASE}</head><body><div class="pair"><div class="cell">{phone(key)}</div></div></body></html>')

    pairs = [('dark-tech', 'editorial-minimal'), ('brutalist-industrial', 'retro-print'), ('playful-color', 'japanese-minimal')]
    for i, pr in enumerate(pairs, 1):
        cells = "".join(f'<div class="cell"><div class="cap"><b>{PHONES[k][3]}</b>{PHONES[k][2]}</div>{phone(k)}</div>' for k in pr)
        with open(os.path.join(OUT, f'pair{i}.html'), 'w', encoding='utf-8') as f:
            f.write(f'<!doctype html><html><head><meta charset="utf-8">{FONTS}{BASE}</head><body><div class="pair">{cells}</div></body></html>')
    print('ok')
