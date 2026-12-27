# Exporting your data

Settings > **Export your data** writes what the app has stored on your phone
to files, lists what's in each one, and opens the share sheet with **Save or
share**. The files are made on the phone and go only where you send them. A
file with nothing to put in it is left out.

| File | One row per | Can be imported again |
| --- | --- | --- |
| `practice-shots.csv` | practice shot, with everything measured | Yes |
| `rounds.csv` | round, with its score and stats | Yes |
| `holes.csv` | hole played | Yes |
| `round-shots.csv` | shot hit during a round, with lies and distance from the pin | No |
| `handicap.csv` | handicap update | Yes |
| `practice-routines.json` | (JSON) routines, saved drills, graded sessions, target practice distances and which rounds and sessions you starred | No |

- Speeds are in mph, distances in yards, heights in feet and strike location
  in millimeters, as the column names say. Numbers have up to two decimals.
- Times are the phone's local time with its offset from UTC, such as
  `2026-10-03T10:00:00-04:00`.
- `round id` ties rounds, holes and round shots together, and `session id`
  ties practice shots to `practice-routines.json`.
- TrackMan saves each round a second time as a practice session. Those copies
  are left out of `practice-shots.csv`.
- Practice sessions TrackMan has no shots for aren't included, nor are Feed
  posts, your TrackMan sign-in or app settings.

Importing an export on the same phone adds nothing twice. On another phone it
brings back your practice shots, rounds, holes and handicap history. See
[csv-import.md](csv-import.md).
