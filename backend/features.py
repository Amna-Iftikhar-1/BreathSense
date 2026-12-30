"""
Features used by the device model (shared by train_hardware.py and predictor.py
so training and live prediction always compute them the same way).

A stronger / wetter breath raises all three sensors together, so the raw
responses mostly measure HOW HARD someone exhaled. Dividing each response by
the total keeps the breath "fingerprint" (which gas dominates) and cancels
breath strength.
"""
FEATURES = ['ace_share', 'alc_share', 'co_share']
LABELS = {'ace_share': 'TGS-822 share (acetone)', 'alc_share': 'MQ-135 share (alcohol)',
          'co_share': 'MQ-7 share (CO)'}


def make_features(r_alc, r_ace, r_co):
    total = max(r_alc, 0) + max(r_ace, 0) + max(r_co, 0) + 1e-6
    return {'ace_share': max(r_ace, 0) / total,
            'alc_share': max(r_alc, 0) / total,
            'co_share': max(r_co, 0) / total}


def add_features(df):
    """Add the feature columns to a DataFrame that has r_alc, r_ace, r_co."""
    rows = [make_features(a, b, c) for a, b, c in zip(df['r_alc'], df['r_ace'], df['r_co'])]
    for f in FEATURES:
        df[f] = [r[f] for r in rows]
    return df
