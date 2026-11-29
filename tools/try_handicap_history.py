"""Runs the app's handicap queries and prints TrackMan's raw answers, to
debug the Handicap screen. Read-only. Prints scores and dates only.

Usage:
    python3 tools/try_handicap_history.py path/to/token
"""
import json
import sys
import urllib.request

from find_handicap_field import token

URL = "https://api.trackmangolf.com/graphql"

QUERIES = {
    "CurrentHandicap": ("query CurrentHandicap { me { hcp { currentHcp } } }", {}),
    "HistoryPaged": ("""query HistoryPaged($skip: Int, $take: Int) {
  me { hcp { playerHistory(skip: $skip, take: $take) {
    totalCount
    items { id createdAt hcpNew hcpOld scoreDifferential isInAvg }
  } } }
}""", {"skip": 0, "take": 50}),
    "HistoryNoArgs": ("""query HistoryNoArgs {
  me { hcp { playerHistory {
    totalCount
    items { id createdAt hcpNew hcpOld scoreDifferential isInAvg }
  } } }
}""", {}),
}


def run(auth, name, query, variables):
    body = json.dumps({"operationName": name, "query": query, "variables": variables}).encode()
    request = urllib.request.Request(URL + "?fe_query=" + name, data=body, headers={
        "Authorization": auth,
        "Content-Type": "application/json",
        "Accept": "application/json",
        "Origin": "https://portal.trackmangolf.com",
        "Referer": "https://portal.trackmangolf.com/",
    })
    try:
        return json.load(urllib.request.urlopen(request, timeout=30))
    except urllib.error.HTTPError as error:
        return {"http_error": error.code, "body": error.read().decode()[:500]}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    auth = token(sys.argv[1])
    for name, (query, variables) in QUERIES.items():
        result = run(auth, name, query, variables)
        if "errors" in result:
            print(f"== {name}: ERROR ==")
            print(json.dumps(result["errors"], indent=1)[:800])
            continue
        print(f"== {name} ==")
        history = (((result.get("data") or {}).get("me") or {}).get("hcp") or {}).get("playerHistory")
        if history is None:
            print(json.dumps(result, indent=1)[:800])
            continue
        items = history.get("items") or []
        print(f"totalCount={history.get('totalCount')} returned={len(items)}")
        for item in items[:5]:
            print(json.dumps(item))


if __name__ == "__main__":
    main()
