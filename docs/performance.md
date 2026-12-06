# Performance

Nachtlicht lives in the menu bar all day, so it must cost almost nothing while
idle. The numbers below are **recorded, not enforced**: no test or CI job fails
on them. Run the script, paste the row, and judge a regression by eye.

## Pass marks

| Metric | Pass |
|---|---|
| Mean CPU, stable state | below 0.5 % |
| Wake-ups, stable state | fewer than 1 per second |
| Resident memory (max) | below 100 MB |

A row is `PASS` only when all three hold.

## How to run

Start the app, bring it into the state of the row you want, leave it alone,
then run:

```sh
scripts/measure.sh --label "standard idle"                       # Nachtlicht
scripts/measure.sh --extended --label "Extended idle"            # NachtlichtExtended
scripts/measure.sh --seconds 300 --label "Extended, ambient on" --extended
```

Defaults: 120 seconds, process `Nachtlicht`. `--process NAME` samples another
process name. The script prints one Markdown row; it never starts or stops the
app.

How it measures:

- It samples with `top -l <N+1> -s 1` once a second and drops the first sample,
  because `top`'s first CPU value covers the whole process life, not one second.
- `top`'s `idlew` column is a cumulative count (checked on macOS 26). The script
  takes the count at the dropped first sample as the baseline and divides the
  growth by the sampling time.
- `top`'s `idlew` counts only package idle wake-ups, so it may undercount
  (a 10 Hz timer loop read about 3.6 per second). When the `top` figure is
  close to the mark of 1 per second, repeat the run with `sudo` to get the
  `powermetrics` figure for the wake-up column.
- With `sudo scripts/measure.sh ...`, wake-ups come from `powermetrics
  --samplers tasks` instead, and the row says `(powermetrics)`. That path needs
  root and its column parsing has not been verified on a real run; compare it
  with the raw `powermetrics` output the first time. If `powermetrics` shows no
  row for the process, the script warns on stderr and falls back to `top`,
  marking the row `(top idlew, powermetrics found no rows)`.

## Stable states

Each row needs a state that does not change while sampling. Do not touch the
menu bar, the popover or the keyboard shortcuts during a run.

| Row | State |
|---|---|
| Standard idle | Standard app running, popover closed, filter on at a fixed warmth, no schedule transition due during the run. |
| Extended idle | Extended app running, popover closed, filter on at a fixed warmth, ambient and flicker reduction off. |
| Extended, ambient on | Extended app, ambient sensing on, room light steady (do not move the Mac or change the lighting). |
| Extended, pinned | Extended app with auto-brightness turned off in System Settings and the backlight pinned by Nachtlicht. |

## Results

Fill in one row per run. Add the Mac model and macOS version in the notes.

| Row | Mean CPU % | Max CPU % | Wake-ups/s | Max RSS MB | Result |
|---|---|---|---|---|---|
| | | | | | |

Notes (Mac, macOS, build, date):
