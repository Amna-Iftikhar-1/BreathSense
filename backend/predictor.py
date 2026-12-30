import os
import pickle
import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
from features import FEATURES, make_features   # same features as train_hardware.py

# ── HARDWARE MODEL (used for live prediction) ─────────────────────
_hw_path = os.path.join(HERE, "rf_hardware.pkl")
_hw_model = pickle.load(open(_hw_path, "rb")) if os.path.exists(_hw_path) else None

def hardware_model_ready():
    return _hw_model is not None

def predict_hardware(r_alc, r_ace, r_co):
    f = make_features(r_alc, r_ace, r_co)
    x = pd.DataFrame([[f[k] for k in FEATURES]], columns=FEATURES)
    pred = int(_hw_model.predict(x)[0])
    conf = float(max(_hw_model.predict_proba(x)[0]) * 100)
    return {"label": "Diabetic" if pred == 1 else "Non-Diabetic",
            "confidence": round(conf, 1)}

# ── PUBLIC-DATASET MODEL (benchmark only, NOT for live hardware) ───
_model = pickle.load(open(os.path.join(HERE, "rf_model.pkl"), "rb"))
_scaler = pickle.load(open(os.path.join(HERE, "scaler.pkl"), "rb"))

def predict_public(alcohol, acetone, co):
    # Expects dataset-scale values. Order: Alcohol, Acetone, CO
    scaled = _scaler.transform(np.array([[alcohol, acetone, co]]))
    pred = int(_model.predict(scaled)[0])
    conf = float(max(_model.predict_proba(scaled)[0]) * 100)
    return {"label": "Diabetic" if pred == 1 else "Non-Diabetic",
            "confidence": round(conf, 1)}

if __name__ == "__main__":
    print("Hardware model ready:", hardware_model_ready())
    print(predict_public(306.9, 33.4, 48.1))   # typical healthy (dataset scale)
    print(predict_public(134.4, 28.8, 38.7))   # typical diabetic (dataset scale)