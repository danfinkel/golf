"""Lists the TrackMan schema behind handicap history and per-hole shots,
so the app can chart handicap over time and show each hole's shots.
Read-only.

Usage:
    python3 tools/list_round_fields.py path/to/token
"""
import sys

from find_handicap_field import base_type, describe, token


def walk(auth, type_name, path, depth, seen):
    if depth > 2 or type_name in seen:
        return
    seen.add(type_name)
    for field in describe(auth, type_name).get("fields") or []:
        inner = base_type(field["type"])
        print(f"{'  ' * depth}{path}.{field['name']}  ({inner.get('name')})")
        if inner.get("kind") in ("OBJECT", "INTERFACE"):
            walk(auth, inner["name"], f"{path}.{field['name']}", depth + 1, seen)


def field_type(auth, type_name, field_name):
    for field in describe(auth, type_name).get("fields") or []:
        if field["name"] == field_name:
            return base_type(field["type"]).get("name")
    return None


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    auth = token(sys.argv[1])
    print("== Handicap ==")
    hcp = field_type(auth, "Me", "hcp")
    if hcp:
        walk(auth, hcp, "me.hcp", 0, set())
    print("\n== Scorecard holes ==")
    card = field_type(auth, "Me", "scorecards")
    # scorecards may be a list of cards or a page with items.
    if card and not field_type(auth, card, "holes"):
        card = field_type(auth, card, "items") or card
    holes = field_type(auth, card, "holes") if card else None
    if holes:
        walk(auth, holes, "scorecard.holes", 0, set())
    else:
        print("No holes field found.")


if __name__ == "__main__":
    main()
