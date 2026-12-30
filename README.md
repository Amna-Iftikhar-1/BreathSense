@@ -0,0 +1,99 @@
# BreathSense

**Multi-Biomarker Breath Analysis with AI for Non-Invasive Diabetes Monitoring**

Final Year Project, BS Computer Science (2023–2027), COMSATS University Islamabad, Abbottabad Campus.

BreathSense is a low-cost prototype that screens exhaled breath for patterns associated with diabetes. An ESP32 reads three gas sensors (MQ-135, TGS-822, MQ-7), a Python backend classifies the breath with a Random Forest model, and a Flutter app shows the result and keeps a personal history.

> BreathSense is a screening aid for research use. It is not a medical diagnostic device.

---

## How it works

```
Flutter app ──start──► Firebase Realtime DB ◄──readings── ESP32 + gas sensors
     ▲                        │
     └──────result────────────┤
                              ▼
                     Python backend (Random Forest)
```

1. The user taps **START TEST** in the app.
2. The ESP32 measures a fresh clean-air baseline (R0), waits until it is stable, then records the breath peak (Rs) for 8 seconds.
3. The backend computes the relative response `r = 1 − Rs/R0` for each sensor, rejects tests below the noise floor ("No breath detected"), converts the responses to gas shares and predicts **Diabetic** or **Non-Diabetic** with a confidence score.
4. The app shows the result and saves it to the user's history.

A **data collection mode** lets the team record labelled volunteer samples without the backend.

## Repository structure

| Folder | Contents |
|---|---|
| `app/breathsense/` | Flutter Android app (login, breath test, data collection, history, profile) |
| `firmware/BreathSense_ESP32/` | ESP32 Arduino firmware |
| `backend/` | Python backend, feature code, training and export scripts, trained models, anonymised pilot dataset |
| `docs/` | Thesis and UML diagrams |

## Results

| Dataset | Evaluation | Result |
|---|---|---|
| Public breath dataset (Gudiño-Ochoa et al., 14,512 samples) | Stratified 70/15/15 split, 5-fold CV | 93.7% test accuracy, AUC 0.98 |
| BreathSense pilot dataset (21 volunteers, 55 valid tests) | Leave-one-person-out | 76.2% person-level accuracy, 80% sensitivity |

## Hardware

| Sensor | Target gas | ESP32 pin |
|---|---|---|
| MQ-135 | Alcohol / VOCs | GPIO32 |
| TGS-822 | Acetone | GPIO34 |
| MQ-7 | Carbon monoxide | GPIO35 |

All sensors use a 10 kΩ load resistor and are powered from 5 V.

## Setup

### 1. Firebase
1. Create a Firebase project with **Authentication (e-mail/password)** and **Realtime Database**.
2. Create one user account for the ESP32 device.
3. Download a **service-account key** (Project settings → Service accounts) and save it as `backend/firebase_credentials.json`. **Never commit this file.**

### 2. Firmware (ESP32)
1. Install Arduino IDE 2, the **ESP32 board package 2.0.17** and the **Firebase Arduino Client Library for ESP8266 and ESP32 (4.4.17)** by Mobizt.
2. Open `firmware/BreathSense_ESP32/BreathSense_ESP32.ino`.
3. Fill in `WIFI_SSID`, `WIFI_PASSWORD`, `API_KEY`, `DATABASE_URL`, `USER_EMAIL` and `USER_PASSWORD`.
4. Select **ESP32 Dev Module** and the COM port, then upload.
5. Let the sensors warm up for at least 15 minutes before testing.

### 3. Backend (Python 3)
```bash
cd backend
python -m venv venv
venv\Scripts\activate          # Windows  (Linux/Mac: source venv/bin/activate)
pip install -r requirements.txt
python breathsense_backend.py  # live prediction
```
Other scripts:
- `python export_collection.py`: download all collected tests to `hardware_data.csv`
- `python noise_check.py`: compute the noise floor from blank tests
- `python train_hardware.py`: leave-one-person-out evaluation and training of `rf_hardware.pkl`

### 4. Mobile app (Flutter)
```bash
cd app/breathsense
flutter pub get
flutter run                    # or: flutter build apk --release
```
A ready-to-install APK is available under **Releases**.

## Team

| Name | Registration |
|---|---|
| Amna Iftikhar | CIIT/SP23-BCS-071/ATD |
| Javeria Mehtab | CIIT/SP23-BCS-083/ATD |
| Asadullah Mobeen | CIIT/SP23-BCS-081/ATD |

**Supervisor:** Dr. Nuhman Ul Haq
