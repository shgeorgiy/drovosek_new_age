"""Rebuild map, start position and initial inventory in data/world.json from a CSV.
Run: python3 tools/import_map.py [path/to/room1.csv]
Only standard Python library is required.
"""
from pathlib import Path
import csv
import json
import sys

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]) if len(sys.argv)>1 else root / 'original' / 'room1.csv'
target = root / 'data' / 'world.json'
data = json.loads(target.read_text(encoding='utf-8'))
lookup = {r['symbol']: key for key, r in data['rules'].items()}
lookup.update({'🧝':'elf','🧝‍♀':'elf','🧑‍🚒':'player','🌲':'pine','🌳':'oak','🌾':'field','🌫':'mist','🪦':'grave','⛪️':'church','🟫':'cleared','🏔':'mountain_snow','⛰':'mountain','⬛️':'void','':'void'})
with source.open(encoding='utf-8-sig', newline='') as f:
    reader = csv.DictReader(f, delimiter=';')
    columns = [c for c in reader.fieldnames if c.isdigit()]
    rows = list(reader)
grid = [[lookup[r[c]] for c in columns] for r in rows]
starts = [(x,y) for y,row in enumerate(grid) for x,t in enumerate(row) if t=='player']
if len(starts)!=1: raise ValueError('Expected exactly one 🧑‍🚒 on the map')
x,y=starts[0]
grid[y][x]='cleared'
data.update(grid=grid, start=[x,y], inventory=[r['equip'] for r in rows if r['equip']], turn=int(rows[0]['Ход']))
target.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
print(f'Imported {len(columns)}×{len(rows)} map; start {x},{y}')
