"""
Train the device-specific model from volunteer tests in hardware_data.csv
and save it as rf_hardware.pkl (picked up by the backend on its next start).

  python train_hardware.py

What it does
  1. Keeps tagged volunteer rows (label 0/1), drops BLANK and untagged rows.
     Tests whose baseline did not fully stabilise are KEPT (Rs/R0 is still
     measured against that test's own baseline). Use --stable-only to drop them.
  2. Drops tests below the noise floor (no real exhale), if NOISE is set.
  3. Evaluates with leave-one-person-out cross-validation: each volunteer is
     predicted by a model trained only on the other volunteers. This is the honest
     number for "a new person walks in".
  4. Reports test-level and person-level (majority vote) results.
  5. Trains the final model on all rows and saves rf_hardware.pkl.
  6. Saves response_by_group.png (box plot for the report).
"""
import os, pickle, sys
import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import LeaveOneGroupOut
from sklearn.metrics import confusion_matrix

HERE = os.path.dirname(os.path.abspath(__file__))
CSV_PATH = os.path.join(HERE, 'hardware_data.csv')
MODEL_PATH = os.path.join(HERE, 'rf_hardware.pkl')
from features import FEATURES, LABELS, add_features   # same as predictor.py
RAW = ['r_alc', 'r_ace', 'r_co']
MIN_PEOPLE_PER_GROUP = 5



def read_noise():
    """Read NOISE from breathsense_backend.py without importing it (no Firebase)."""
    import ast
    try:
        src = open(os.path.join(HERE, 'breathsense_backend.py'), encoding='utf-8').read()
        for node in ast.parse(src).body:
            if isinstance(node, ast.Assign) and getattr(node.targets[0], 'id', '') == 'NOISE':
                return ast.literal_eval(node.value)
    except Exception:
        pass
    return {'r_alc': 0.0, 'r_ace': 0.0, 'r_co': 0.0}


# Same noise floor as the backend (rows at/below it are not real breaths)
NOISE = read_noise()


def make_model():
    # Small, shallow forest: with tens of people, deep trees just memorise them
    return RandomForestClassifier(n_estimators=300, max_depth=4, min_samples_leaf=3,
                                  class_weight='balanced', random_state=42)


def metrics(y_true, y_pred):
    tn, fp, fn, tp = confusion_matrix(y_true, y_pred, labels=[0, 1]).ravel()
    acc = (tp + tn) / max(tp + tn + fp + fn, 1)
    sens = tp / (tp + fn) if (tp + fn) else float('nan')
    spec = tn / (tn + fp) if (tn + fp) else float('nan')
    return acc, sens, spec, (tn, fp, fn, tp)


def main():
    if not os.path.exists(CSV_PATH):
        sys.exit("hardware_data.csv not found. Run some tests first.")

    df = pd.read_csv(CSV_PATH)
    df['person_id'] = df['person_id'].astype(str).str.strip()
    df['label'] = pd.to_numeric(df['label'], errors='coerce')

    total = len(df)
    df = df[df['label'].isin([0, 1]) & (df['person_id'] != 'BLANK') & (df['person_id'] != 'nan')]
    unstable = 0
    if 'baseline_stable' in df.columns:
        is_unstable = df['baseline_stable'].astype(str).str.lower() == 'false'
        unstable = int(is_unstable.sum())
        if '--stable-only' in sys.argv:
            df = df[~is_unstable]
            print(f"--stable-only: dropped {unstable} tests with unstable baseline")
        else:
            print(f"Note: {unstable} volunteer tests had a baseline that did not fully stabilise (kept).")
    noise_mask = ((df['r_alc'] <= NOISE['r_alc']) & (df['r_ace'] <= NOISE['r_ace'])
                  & (df['r_co'] <= NOISE['r_co']))
    df = df[~noise_mask].dropna(subset=RAW)
    df = add_features(df)
    df['label'] = df['label'].astype(int)

    people = df.groupby('person_id')['label'].first()
    n_d, n_h = int((people == 1).sum()), int((people == 0).sum())
    print(f"Rows in CSV: {total}  |  usable volunteer tests: {len(df)}")
    print(f"Volunteers: {n_d} diabetic, {n_h} healthy  "
          f"({len(df) / max(len(people), 1):.1f} tests per person)")

    if min(n_d, n_h) < 2:
        sys.exit("Need at least 2 people in each group to evaluate. Collect more data.")
    if min(n_d, n_h) < MIN_PEOPLE_PER_GROUP:
        print(f"WARNING: fewer than {MIN_PEOPLE_PER_GROUP} people in a group. "
              "Treat the results below as a pilot, not a performance claim.")

    # ── Group means (the most robust evidence with small data) ──────────────
    print("\nMean raw response by group (r = 1 - Rs/R0):")
    print(df.groupby('label')[RAW].mean().round(4).rename(index={0: 'healthy', 1: 'diabetic'}))
    print("\nMean feature (share of total response) by group:")
    print(df.groupby('label')[FEATURES].mean().round(3).rename(index={0: 'healthy', 1: 'diabetic'}))

    # ── Person-grouped cross-validation ─────────────────────────────────────
    X, y, groups = df[FEATURES].values, df['label'].values, df['person_id'].values
    # Leave-one-person-out: each person is tested by a model that never saw them
    cv = LeaveOneGroupOut()
    pred = np.zeros_like(y)
    for tr, te in cv.split(X, y, groups):
        m = make_model().fit(X[tr], y[tr])
        pred[te] = m.predict(X[te])

    acc, sens, spec, cm = metrics(y, pred)
    print("\nLeave-one-person-out CV — per TEST:")
    print(f"  accuracy {acc:.1%} | sensitivity {sens:.1%} | specificity {spec:.1%}  "
          f"(TN={cm[0]} FP={cm[1]} FN={cm[2]} TP={cm[3]})")

    per_person = (pd.DataFrame({'p': groups, 'y': y, 'pred': pred})
                  .groupby('p').agg(y=('y', 'first'), pred=('pred', lambda s: int(s.mean() >= 0.5))))
    acc_p, sens_p, spec_p, cm_p = metrics(per_person['y'], per_person['pred'])
    print("Per PERSON (majority vote of their tests):")
    print(f"  accuracy {acc_p:.1%} | sensitivity {sens_p:.1%} | specificity {spec_p:.1%}  "
          f"(TN={cm_p[0]} FP={cm_p[1]} FN={cm_p[2]} TP={cm_p[3]})")

    # ── Final model on all data ─────────────────────────────────────────────
    final = make_model().fit(df[FEATURES], df['label'])
    pickle.dump(final, open(MODEL_PATH, 'wb'))
    imp = {f: round(float(v), 3) for f, v in zip(FEATURES, final.feature_importances_)}
    print(f"\nSaved {os.path.basename(MODEL_PATH)}  |  feature importance: {imp}")
    print("Restart breathsense_backend.py to switch from 'Recorded' to live prediction.")

    # ── Box plot for the report ─────────────────────────────────────────────
    try:
        import matplotlib
        matplotlib.use('Agg')
        import matplotlib.pyplot as plt
        names = LABELS
        fig, axes = plt.subplots(1, 3, figsize=(10, 3.4))
        for ax, f in zip(axes, FEATURES):
            ax.boxplot([df[df.label == 0][f], df[df.label == 1][f]], widths=0.55)
            ax.set_xticks([1, 2])
            ax.set_xticklabels(['Healthy', 'Diabetic'])
            ax.set_title(names[f], fontsize=10)
            ax.set_ylabel('share of total response' if f == FEATURES[0] else '')
            ax.grid(axis='y', alpha=0.3)
        fig.suptitle(f'Breath response by group — {n_h} healthy, {n_d} diabetic volunteers',
                     fontsize=11)
        fig.tight_layout()
        out = os.path.join(HERE, 'response_by_group.png')
        fig.savefig(out, dpi=150)
        print("Saved", os.path.basename(out))
    except ImportError:
        print("(matplotlib not installed — skipped the box plot)")


if __name__ == '__main__':
    main()
