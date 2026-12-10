"""Saves your latest course rounds shot by shot, with only the fields
strokes gained reads, so a strange number can be traced. Read-only.

Usage (token copied from the portal, as for the other tools):
    python3 tools/export_round_shots.py path/to/token [rounds]

Writes round_shots.json (default: the 5 latest rounds) next to where you
run it.
"""
import json
import sys
import urllib.request

from find_handicap_field import token

URL = "https://api.trackmangolf.com/graphql"
QUERY = """
query CourseRounds($skip: Int, $take: Int) {
  me {
    scorecards(skip: $skip, take: $take) {
      id
      startedAt
      course { displayName }
      teeName
      numberOfHolesPlayed
      isCompleted
      grossScore
      holes {
        holeNumber
        par
        distance
        grossScore
        putts
        greenInRegulation
        shots {
          shotNumber
          club
          launchLie
          finalLie
          total
          measurement { carry total distanceFromPin }
        }
      }
    }
  }
}
"""


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    take = int(sys.argv[2]) if len(sys.argv) == 3 else 5
    body = json.dumps({"operationName": "CourseRounds", "query": QUERY,
                       "variables": {"skip": 0, "take": take}}).encode()
    request = urllib.request.Request(URL + "?fe_query=CourseRounds", data=body, headers={
        "Authorization": token(sys.argv[1]),
        "Content-Type": "application/json",
        "Accept": "application/json",
        "Origin": "https://portal.trackmangolf.com",
        "Referer": "https://portal.trackmangolf.com/",
    })
    payload = json.load(urllib.request.urlopen(request, timeout=60))
    if payload.get("errors"):
        sys.exit("TrackMan refused the query: " + json.dumps(payload["errors"])[:300])
    cards = ((payload.get("data") or {}).get("me") or {}).get("scorecards") or []
    with open("round_shots.json", "w", encoding="utf-8") as handle:
        json.dump(cards, handle, indent=1)
    shots = sum(len(h.get("shots") or []) for c in cards for h in c.get("holes") or [])
    print(f"Wrote {len(cards)} rounds and {shots} shots to round_shots.json")


if __name__ == "__main__":
    main()
