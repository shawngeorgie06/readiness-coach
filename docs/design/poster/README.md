# Poster redesign mockups

Static HTML mockups of the iOS app in the "Poster" style chosen on the Doop canvas
(https://doop.design/c/wRQ_SnZj_t). They are design references, not shipped code.

| Screen | File | Screenshot |
| --- | --- | --- |
| Today tab, Train tab | `health.html` | `screenshots/1-today-train.png` |
| Recovery tab | `recovery.html` | `screenshots/2-recovery.png` |
| Sleep tab | `sleep.html` | `screenshots/3-sleep.png` |
| Train after "Move to Sunday" / "Keep it today" | `train_states.html` | `screenshots/4-train-states.png` |
| History, pushed from Today's chart | `history.html` | `screenshots/5-history.png` |

Tabs follow the app: Today, Recovery, Sleep, Train. History is a pushed screen, so Today stays selected.

## Style

- Colors: cream `#FDF6EC`, ink `#101014`, cobalt `#2E4BFF`, tomato `#FF4D2E`.
- Type: Archivo Black for headlines and numbers, Archivo for everything else.
- One sticker score per screen, tilted 4° or less. One hard shadow per screen, on the main button.
- US units only.

## Data

Every screen shows the same mock day, Saturday, Oct 24: readiness 58, sleep 6h 12m, HRV 41 ms (usual 48–55),
resting heart rate 58 bpm (usual 52–56), bed by 10:45 PM. The 28-day readiness and sleep series live in
`health.py` and every screen derives its numbers from them, so the screens agree with each other.

Values that need backend work before they can be real:

- Recovery: the pillar score (44), yesterday's heart-rate range, the "nights of 7 hours or more" pattern,
  and the cause attribution in the summary.
- History: daily load/strain, the sleep-versus-readiness comparison, days per band, the 4-week average,
  and the 1W / 3M / 1Y ranges (only 4W is drawn).
- Sleep averages differ by window: Today's "average 7h 06m" and History's "7h 18m before this week"
  cover different nights, so labels must name the window.

## Regenerating

```sh
cd docs/design/poster
for f in health.py train_states.py sleep.py recovery.py history.py; do python3 "$f"; done
```

`gen.py` holds shared helpers (status bar, fonts, base layout). Run it directly only if you want the
original style explorations; importing it writes nothing.
