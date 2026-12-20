# Vitals design brief

Product direction: [Marat Vakilov](https://github.com/Marat-ctrl).

- **Keep the menu bar compact.** The background should follow the visible readings, with no wide gutters on either side. Keep the text legible rather than shrinking it to save space.
- **Keep the CPU reading steady.** Opening or closing the panel must not replace a valid reading with a dash. Before the first reading, show the pulse icon, not a made-up percentage.
- **A simple black icon.** Use a white pulse on black, with no shine, gradients, or decorative effects.
- **Use as little as possible in the background.** Collect only the readings displayed in the menu bar when the panel is closed. The closed, icon-only state should not poll for metrics.
- **One installed copy.** Check that an update replaces the previous copy and leaves only one Vitals in the macOS app launcher.
