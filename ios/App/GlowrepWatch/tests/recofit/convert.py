# Microsoft RecoFit (.mat) -> data/raw/sNN_R.bin (float32: t, ax, ay, az [g, mit Schwerkraft], gx, gy, gz [deg/s])
#                           + data/sNN_R.json (Beschriftungen: Übung, Start, Ende, Wiederholungen)
# Aufruf: python3 convert.py exercise_data.50.0000_multionly.mat
import scipy.io as sio, numpy as np, json, os, sys
m = sio.loadmat(sys.argv[1], squeeze_me=True, struct_as_record=False)
here = os.path.dirname(os.path.abspath(__file__))
os.makedirs(os.path.join(here, 'data', 'raw'), exist_ok=True)
n = 0
for si, subj in enumerate(m['subject_data']):
    recs = subj if isinstance(subj, np.ndarray) else [subj]
    for ri, r in enumerate(recs):
        if not hasattr(r, 'data'): continue
        A = r.data.accelDataMatrix; G = r.data.gyroDataMatrix
        if A is None or len(A) < 1000: continue
        k = min(len(A), len(G))
        name = f's{si:02d}_{ri}'
        np.hstack([A[:k], G[:k, 1:]]).astype(np.float32).tofile(os.path.join(here, 'data', 'raw', name + '.bin'))
        def num(x):
            try: return float(x)
            except Exception: return None
        lab = [{'name': str(row[0]), 'start': num(row[1]), 'end': num(row[2]), 'reps': num(row[4]) if len(row) > 4 else None}
               for row in map(list, r.activityStartMatrix)]
        json.dump({'labels': lab, 'arm': str(r.masterToken), 'subj': int(r.subjectID)}, open(os.path.join(here, 'data', name + '.json'), 'w'))
        n += 1
print('Trainings:', n)
