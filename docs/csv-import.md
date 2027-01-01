# Importing your own CSV files

**I have files** on the first screen (**Use my own files** before version 1.2), or Settings > **Data source** >
**My own files** > **Import files**. Pick one CSV or several at once. The app
works out what each file holds from its column names, shows what it found, and
adds it when you tap **Import**. **Save example files** on the same screen
gives you one small file of each kind to copy from.

Column order doesn't matter, extra columns are ignored, and capitals, spaces
and underscores are treated alike (`Ball Speed`, `ball_speed`, `ballSpeed`).

## Practice shots

One row per shot. Needs a club and at least one of carry, total, ball speed
or club speed. The parser accepts the header styles used by TrackMan, Garmin
and Rapsodo exports.

| Data | Column names |
| --- | --- |
| Club | `club`, `club type`, `club name` |
| When | `session date`, or a `date` / `time` per shot |
| Speeds | `club speed`, `ball speed` |
| Distances | `carry` / `carry distance`, `total` / `total distance`, `carry side` / `side carry`, `total side`, `curve`, `max height` / `apex height` |
| Flight | `launch angle`, `launch direction`, `spin rate` / `backspin`, `spin axis` |
| Club delivery | `attack angle`, `club path`, `face angle` / `club face`, `face to path`, `dynamic loft`, `smash factor` |
| Strike | `impact offset`, `impact height` |

- Shots with the same `session date` are one session. With a time per shot, a
  gap of over 3 hours starts a new session; with only a day, each day is one.
- No date column: the app uses a date in the file's name (`2026-10-07`) or
  asks you for the day.

### Garmin Golf (Approach R10)

In the Garmin Golf app, open a practice session, tap the share icon and save
the CSV to Files. The import screen names the file as Garmin Golf's. Units
come from the row under the header, a session's shots stay together, and
club names with commas (which Garmin doesn't quote) are put back together.

- **English only.** Garmin Golf names its columns in the phone's language. The
  app asks for an English export when it can't read them.
- Dates like `05/23/26 08:27:28 AM` are read month first, whatever the
  phone's region. Other dates follow [the usual rule](#units-dates-and-numbers).
- The R10 works out spin when it can't measure it (`Spin Rate Type`). Both are
  imported the same way.
- `Sidespin`, deviation angles, notes and weather are ignored.
- Rounds played in Garmin Golf aren't in this file.

Garmin doesn't document this format. It was checked in December 2026 against 14
real exports from one R10 owner in the US
([jgamblin/golf](https://github.com/jgamblin/golf/tree/main/Data), 1,796
shots, two versions of the columns): every shot was read, with none skipped.
Two things rest on Garmin's forum instead: the
[unquoted commas](https://forums.garmin.com/outdoor-recreation/golf/f/approach-r10/271553/golf-sim-sessions-data-export/1537204)
and [`km/t`](https://forums.garmin.com/outdoor-recreation/golf/f/approach-r10/342270/garmin-r10-csv-data-all-weird).
Positive is taken as right of target.

## Rounds

One row per round. Needs a date and a score.

`date`, `course`, `tee`, `holes played`, `par`, `score`, `net`, `to par`,
`front nine`, `back nine`, `course handicap`, `fairways hit`, `fairways left`,
`fairways right`, `greens hit`, `putts`, `average drive`, `longest drive`,
`max ball speed`, `eagles`, `birdies`, `pars`, `bogeys`, `double bogeys`,
`worse`, `completed`, `round id`

- Fairways hit are shown only when the file also has misses left or right.
- Without `holes played`, 9 or 18 is worked out from the par or the score.

## Holes

One row per hole. Needs a date, a hole number and a score; add `course`,
`par`, `yards`, `stroke index`, `putts` and `gir` if you have them.

A holes file works alone (the app adds up the round) or with a rounds file.
They join on `round id` when both have it, and otherwise on the same date and
course.

## Handicap

`date` and `handicap`. Write a plus handicap as `+1.2`.

## Units, dates and numbers

- Name units in the header (`carry (yds)`, `ball speed [mph]`,
  `avg_drive_yards`) or in a row of units under it. mph, m/s, km/h, yards,
  meters and feet all work. When a column doesn't say, the app guesses from
  the numbers and lets you change it before importing.
- Dates can be `2026-10-03`, `2026-10-03 14:30`, `10/3/2026` or
  `Oct 3, 2026`. For `3/4/2026`, a day over 12 elsewhere in the column settles
  the order; otherwise your phone's region does.
- Semicolon and tab separated files and decimal commas work.

## Importing again, and TrackMan

Importing a file again updates its rounds and sessions without doubling them.
If TrackMan has already synced a round or session (same start time, or same
day, course and score, or same day and number of shots), the synced one is
kept. Switching the data source never deletes anything; **Remove imported
data** deletes only what came from files.

Files from Settings > **Export your data** import the same way; see
[data-export.md](data-export.md).

## What files can't fill in yet

Strokes gained, hole maps and approach proximity need every shot of a round
with its lie and distance to the pin, which these files don't carry.
