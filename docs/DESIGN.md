# Design principles

The current look is **Poster**: a printed training poster, with cream paper, ink type and one big score. Colours and fonts live in [`PosterTheme.swift`](../ios/ReadinessCoach/Views/Poster/PosterTheme.swift), and the mockups in [design/poster](design/poster/README.md). Use the theme's names, not new values. Earlier designs (Aether, editorial and dark) are replaced.

## Look

- Ink on paper. Cobalt marks the main chart block, and tomato what needs attention.
- For text, use `tomatoText` and `cobaltText`. The plain fills are too weak to read at small sizes.
- Archivo Black is for headlines and numbers; Archivo is for everything else.
- One sticker score per screen, tilted 4° at most.
- One hard shadow per screen, on the main button.
- Support light and dark. Dark is charcoal paper, not an inverted page.

## Words and numbers

- Each label names its period, such as "last night" or "7-day average".
- Put a number beside the person's own normal, not a population average.
- Use US units.
- Say what to do in plain words. Do not alarm or diagnose.

## Checking

- Look at empty, calibrating, stale, offline and error states, not only a full day.
- Check the largest text size, VoiceOver labels and Reduce Motion.
- Never let colour alone carry meaning.
