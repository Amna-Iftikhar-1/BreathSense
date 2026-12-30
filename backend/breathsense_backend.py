"""
BreathSense backend — reads each finished breath test from Firebase, computes
the sensor response, logs it to hardware_data.csv, and writes the result back.

Response used (drift-robust, per test):
    ratio = Rs / R0       Rs = sensor resistance at the breath peak
                          R0 = clean-air resistance measured seconds earlier
    r     = 1 - ratio     0 = no change, positive = gas detected
                          (e.g. r = 0.25 means resistance dropped 25 %)

The ESP32 sends rs_* / r0_* (kΩ). Older firmware that only sends raw values
falls back to (peak - baseline) / baseline so nothing breaks.
"""
import os, csv, time, statistics
from datetime import datetime
import firebase_admin
from firebase_admin import credentials, db
from predictor import hardware_model_ready, predict_hardware

# ===== PUT YOUR 3 NOISE NUMBERS HERE (run noise_check.py after the blank tests) =====
NOISE = {'r_alc': 0.0262, 'r_ace': 0.0372, 'r_co': 0.0362}
# ====================================================================================

# Warn when a test's clean-air R0 is this far from the recent median (sensor drift)
DRIFT_WARN = 0.25

HERE = os.path.dirname(os.path.abspath(__file__))
cred = credentials.Certificate(os.path.join(HERE, 'firebase_credentials.json'))
firebase_admin.initialize_app(cred, {
    'databaseURL': 'https://esp32-5611e-default-rtdb.firebaseio.com/'})
print("Firebase connected.")

CSV_PATH = os.path.join(HERE, 'hardware_data.csv')
CSV_HEADER = ['test_id', 'timestamp',
              'mq135', 'tgs822', 'mq7',                     # peak voltage (mV)
              'b_mq135', 'b_tgs822', 'b_mq7',               # baseline voltage (mV)
              'r0_mq135', 'r0_tgs822', 'r0_mq7',            # clean-air resistance (kΩ)
              'rs_mq135', 'rs_tgs822', 'rs_mq7',            # peak resistance (kΩ)
              'r_alc', 'r_ace', 'r_co',                     # response used by the model
              'baseline_stable', 'person_id', 'bgl', 'label']

SENSORS = [('mq135', 'r_alc'), ('tgs822', 'r_ace'), ('mq7', 'r_co')]
recent_r0 = {name: [] for name, _ in SENSORS}


def log_test(row):
    new = not os.path.exists(CSV_PATH)
    try:
        with open(CSV_PATH, 'a', newline='') as f:
            w = csv.writer(f)
            if new:
                w.writerow(CSV_HEADER)
            w.writerow(row)
    except PermissionError:
        print("WARNING: close hardware_data.csv in Excel. This test was not saved to the CSV.")


def num(d, key, default=0.0):
    try:
        return float(d.get(key, default))
    except (TypeError, ValueError):
        return default


def response(data, name):
    """Return (r, r0, rs) for one sensor."""
    r0, rs = num(data, f'r0_{name}'), num(data, f'rs_{name}')
    if r0 > 0 and rs > 0:
        return 1.0 - rs / r0, r0, rs
    # Fallback for old firmware: relative change of the raw value
    peak, base = num(data, name), num(data, f'baseline_{name}')
    return ((peak - base) / base if base else 0.0), 0.0, 0.0


def check_drift(r0s):
    """Print a warning if this test's clean-air R0 moved a lot vs recent tests."""
    for name, _ in SENSORS:
        r0 = r0s[name]
        if r0 <= 0:
            continue
        hist = recent_r0[name]
        if len(hist) >= 3:
            med = statistics.median(hist)
            if med > 0 and abs(r0 - med) / med > DRIFT_WARN:
                print(f"  DRIFT: {name} R0 {r0:.1f} kΩ vs recent median {med:.1f} kΩ "
                      f"({(r0 - med) / med:+.0%}). Check warm-up / room air.")
        hist.append(r0)
        del hist[:-10]


VOLUNTEER_PATH = os.path.join(HERE, 'current_volunteer.json')


def current_volunteer():
    """person_id / label / bgl set with set_volunteer.py ('' when none)."""
    try:
        import json
        v = json.load(open(VOLUNTEER_PATH))
        return [v.get('person_id', ''), v.get('bgl', ''), v.get('label', '')]
    except (FileNotFoundError, ValueError):
        return ['', '', '']


def no_breath(r_alc, r_ace, r_co):
    return r_alc <= NOISE['r_alc'] and r_ace <= NOISE['r_ace'] and r_co <= NOISE['r_co']


def set_status(s):
    db.reference('/test_control/status').set(s)


if __name__ == '__main__':
    print("Hardware model:", "READY" if hardware_model_ready() else "not trained yet (collection mode)")
    print("Tagging tests as:", current_volunteer()[0] or "(nobody — run set_volunteer.py)")
    print("Waiting for tests...")
    last_test_id = None

    while True:
        test_id = None
        try:
            ctrl = db.reference('/test_control').get() or {}

            if ctrl.get('status') == 'processing':
                data = db.reference('/sensor_readings/latest').get() or {}
                tid = str(ctrl.get('test_id', ''))

                if tid and str(data.get('test_id')) == tid and tid != last_test_id:
                    test_id = tid
                    uid = ctrl.get('uid')
                    if not uid:
                        raise ValueError("no uid in /test_control")

                    vals, r0s, rss = {}, {}, {}
                    for name, rkey in SENSORS:
                        vals[rkey], r0s[name], rss[name] = response(data, name)
                    r_alc, r_ace, r_co = vals['r_alc'], vals['r_ace'], vals['r_co']
                    stable = bool(data.get('baseline_stable', True))
                    check_drift(r0s)

                    ts = datetime.now().isoformat(timespec='seconds')
                    peaks = [num(data, n) for n, _ in SENSORS]
                    bases = [num(data, f'baseline_{n}') for n, _ in SENSORS]
                    log_test([tid, ts, *peaks, *bases,
                              *[round(r0s[n], 3) for n, _ in SENSORS],
                              *[round(rss[n], 3) for n, _ in SENSORS],
                              round(r_alc, 5), round(r_ace, 5), round(r_co, 5),
                              stable, *current_volunteer()])

                    if no_breath(r_alc, r_ace, r_co):
                        label, conf = 'No breath detected', 0.0
                    elif hardware_model_ready():
                        out = predict_hardware(r_alc, r_ace, r_co)
                        label, conf = out['label'], out['confidence']
                    else:
                        label, conf = 'Recorded', 0.0

                    result = {
                        'result': label, 'confidence': conf,
                        'mq135': peaks[0], 'tgs822': peaks[1], 'mq7': peaks[2],
                        'r_alc': round(r_alc, 4), 'r_ace': round(r_ace, 4), 'r_co': round(r_co, 4),
                        'baseline_stable': stable,
                        'timestamp': ts, 'test_id': tid,
                    }
                    db.reference(f'/users/{uid}/latest').set(result)
                    db.reference(f'/users/{uid}/history').push(result)
                    set_status('done')
                    last_test_id = tid
                    flag = '' if stable else '  [baseline was not stable]'
                    who = current_volunteer()[0] or 'untagged'
                    print(f"{tid} [{who}]: {label} ({conf}%)  "
                          f"r=({r_alc:.3f}, {r_ace:.3f}, {r_co:.3f}){flag}")

        except Exception as e:
            print("Error:", e)
            if test_id:
                last_test_id = test_id
                try:
                    set_status('error')
                except Exception:
                    pass

        time.sleep(1)
