"""Assigns each inventory lot in productInventory.csv to a warehouse zone.

Recently received lots (expiring furthest out within a part) are more likely to still be on the
receiving dock; the most humidity-sensitive parts are more likely to have been moved into the
climate room. A fixed seed makes the result identical on every run.

Usage: python3 tools/generate_lot_zones.py <dataset dir> > data/lot-zones.csv
"""
import csv
import random
import sys

rng = random.Random(1211)
limits = {}
with open("data/humidity-limits.csv", newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        limits[row["productId"]] = int(row["maxHumidity"])

with open(f"{sys.argv[1]}/productInventory.csv", newline="", encoding="utf-8-sig") as f:
    lots = sorted(csv.DictReader(f), key=lambda r: (r["ProductId"], r["ExpirationDate"], r["id"]))

out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow(["lotUid", "productId", "zone"])
by_part = {}
for lot in lots:
    by_part.setdefault(lot["ProductId"], []).append(lot)
for part, part_lots in by_part.items():
    sensitive = limits.get(part, 80) <= 65
    for i, lot in enumerate(part_lots):
        newest = i >= len(part_lots) - 2
        weights = {"DOCK": 4 if newest else 1, "NORTH": 2, "MAIN": 5, "CLIMATE": 2 if sensitive else 0}
        zones, w = zip(*weights.items())
        out.writerow([lot["id"], part, rng.choices(zones, w)[0]])
