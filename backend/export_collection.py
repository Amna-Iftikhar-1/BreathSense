"""
Download every test saved in Firebase (/collection) into hardware_data.csv,
so noise_check.py and train_hardware.py can use data collected anywhere —
e.g. by a teammate at the hospital with only the hardware and the app.

  python export_collection.py

- /collection/{test_id}/sensor  <- written by the ESP32 (all tests, both modes)
- /collection/{test_id}/meta    <- written by the app in Data collection mode
                                   (person_id, label, bgl — no names)
Tests without meta are kept but untagged (training ignores them).
The previous hardware_data.csv is kept as hardware_data_backup.csv.
"""
import csv, os, shutil
from breathsense_backend import CSV_HEADER, CSV_PATH, SENSORS, response, num, db

rows, tagged, skipped, bad = [], 0, 0, []


def readings_valid(sensor):
    """The ESP32 pin can only read 0-3300 mV. A value outside that range
    (or a baseline of ~0) means a loose wire or a glitch -> not a real test."""
    for name, _ in SENSORS:
        for key in (name, f'baseline_{name}'):
            v = num(sensor, key)
            if v is None or v < 50 or v > 3400:
                return False
    return True

data = db.reference('/collection').get() or {}

for tid, entry in sorted(data.items()):
    sensor = (entry or {}).get('sensor')
    if not sensor:
        skipped += 1            # test started but never finished
        continue
    meta = entry.get('meta') or {}
    if not readings_valid(sensor):
        bad.append(f"{tid} ({meta.get('person_id', '?')})")
        continue

    vals, r0s, rss = {}, {}, {}
    for name, rkey in SENSORS:
        vals[rkey], r0s[name], rss[name] = response(sensor, name)

    pid = str(meta.get('person_id', '')).strip()
    tagged += bool(pid)
    rows.append([
        tid, sensor.get('timestamp', ''),
        *[num(sensor, n) for n, _ in SENSORS],
        *[num(sensor, f'baseline_{n}') for n, _ in SENSORS],
        *[round(r0s[n], 3) for n, _ in SENSORS],
        *[round(rss[n], 3) for n, _ in SENSORS],
        round(vals['r_alc'], 5), round(vals['r_ace'], 5), round(vals['r_co'], 5),
        bool(sensor.get('baseline_stable', True)),
        pid, meta.get('bgl', ''), meta.get('label', ''),
    ])

if os.path.exists(CSV_PATH):
    shutil.copy(CSV_PATH, CSV_PATH.replace('.csv', '_backup.csv'))

with open(CSV_PATH, 'w', newline='') as f:
    w = csv.writer(f)
    w.writerow(CSV_HEADER)
    w.writerows(rows)

people = {r[-3] for r in rows if r[-3] and r[-3] != 'BLANK'}
blanks = sum(1 for r in rows if r[-3] == 'BLANK')
print(f"Saved {len(rows)} tests to {os.path.basename(CSV_PATH)} "
      f"({tagged} tagged: {len(people)} volunteers, {blanks} blank tests; "
      f"{skipped} unfinished tests skipped)")
if bad:
    print(f"Skipped {len(bad)} test(s) with impossible sensor values (loose wire/glitch): "
          + ", ".join(bad) + "  -> repeat those tests if needed")
print("Next: python noise_check.py   then   python train_hardware.py")
