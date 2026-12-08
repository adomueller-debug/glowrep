# Trainiert die Übungserkennung (Phase 4) auf Microsoft RecoFit und schreibt ../exercise-model.json
# und ../../ExerciseModel.swift. Braucht data/fused (siehe README), numpy und scikit-learn.
# python3 train.py        -> Kreuzvalidierung nach Personen + Modell schreiben
import numpy as np, json, os, re, random
from sklearn.model_selection import GroupKFold
from sklearn.preprocessing import StandardScaler
from sklearn.linear_model import LogisticRegression
HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(HERE, 'data', 'fused')
FAM={
 'Two-arm Dumbbell Curl (both arms, not alternating)':'curl','Bicep Curl':'curl','Biceps Curl (band)':'curl','Alternating Dumbbell Curl':'curl',
 'Shoulder Press (dumbbell)':'ohpress','Squat Rack Shoulder Press':'ohpress',
 'Chest Press (rack)':'chestpress',
 'Pushup (knee or foot variation)':'pushup','Pushups':'pushup',
 'Lateral Raise':'latraise','Seated Back Fly':'rearfly',
 'Overhead Triceps Extension':'tricext','Triceps extension (lying down)':'skull',
 'Triceps Kickback (knee on bench)':'kickback',
 'Dumbbell Row (knee on bench)':'row','Lawnmower':'row',
 'Band Pull-Down Row':'pulldown',
 'Squat':'squat','Squat (arms in front of body, parallel to ground)':'squat','Squat (hands behind head)':'squat','Squat (kettlebell / goblet)':'squat','Dumbbell Squat (hands at side)':'squat',
 'Wall Ball':'wallball','Squat Jump':'jumpsquat',
 'Lunge (alternating both legs, weight optional)':'lunge','Walking lunge':'lunge',
 'Dumbbell Deadlift Row':'deadlift','Kettlebell Swing':'kbswing',
 'Sit-up (hands positioned behind head)':'situp','Sit-ups':'situp','Butterfly Sit-up':'situp','Crunch':'crunch','V-up':'vup',
 'Russian Twist':'russian','Dip':'dip','Burpee':'burpee','Jumping Jacks':'jumpjack','Medicine Ball Slam':'slam',
}
def smooth(x,w):
    if w<2: return x
    return np.convolve(np.pad(x,(w//2,w-1-w//2),mode='edge'),np.ones(w)/w,mode='valid')
def acf(x):
    x=x-x.mean(); n=len(x); f=np.fft.rfft(x,2*n); r=np.fft.irfft(f*np.conj(f))[:n]; return r/r[0] if r[0]>0 else r
NAMES=[]
def feats(d, xs=1.0):
    # d: N x 10 (t, ax..az, rx..rz, gx..gz) in Apple-Konvention (Schwerkraft zeigt zur Erde), x = Richtung Hand
    n=len(d)//5; X=d[:n*5,1:].reshape(n,5,9).mean(1)
    a=X[:,0:3].copy(); w=X[:,3:6].copy(); g=X[:,6:9].copy()
    a[:,0]*=xs; g[:,0]*=xs; w[:,1:]*=xs  # Spiegelung der x-Achse (Rotation: Pseudovektor)
    gx=g[:,0]; gyz=np.hypot(g[:,1],g[:,2]); ax=a[:,0]; ayz=np.hypot(a[:,1],a[:,2]); am=np.linalg.norm(a,axis=1)
    rx=np.abs(w[:,0]); ryz=np.hypot(w[:,1],w[:,2])
    # Hauptrichtung der Lageänderung
    Z=g-g.mean(0); u,s,vt=np.linalg.svd(Z,full_matrices=False); p=smooth(Z@vt[0],3)
    r=acf(p); lo,hi=10,min(80,len(p)//2); L=lo+int(np.argmax(r[lo:hi])) if hi>lo else 20; rh=r[L] if hi>lo else 0
    v=vt[0]*np.sign(vt[0][0]+1e-9)
    # Zeitverlauf: Elevation Hand vs. Höhenbewegung (vertikale Beschleunigung)
    av=np.sum(a*g,axis=1)  # Beschleunigung entlang der Schwerkraft
    f=[gx.mean(),gx.std(),np.percentile(gx,10),np.percentile(gx,90),gyz.mean(),gyz.std(),
       np.abs(ax).mean(),ax.std(),ayz.mean(),ayz.std(),am.mean(),am.std(),np.percentile(am,90),
       rx.mean(),ryz.mean(),rx.mean()/(rx.mean()+ryz.mean()+1e-6),w[:,0].std(),
       abs(v[0]),s[0]/(s.sum()+1e-9),L/10.0,rh,av.std(),np.abs(av).mean()/(am.mean()+1e-6),
       np.corrcoef(gx,av)[0,1] if gx.std()>1e-6 and av.std()>1e-6 else 0,
       np.corrcoef(gx,rx)[0,1] if gx.std()>1e-6 and rx.std()>1e-6 else 0,
       (np.percentile(gx,90)-np.percentile(gx,10))]
    return np.nan_to_num(np.array(f,dtype=np.float64))

def load():
    rows = []; rng = random.Random(1)
    for f in sorted(os.listdir(D)):
        if not f.endswith('.json'): continue
        m = json.load(open(os.path.join(D, f))); a = np.fromfile(os.path.join(D, f[:-5] + '.bin'), dtype=np.float32).reshape(-1, 10)
        for l in m['labels']:
            if l['start'] is None or l['end'] is None or l['end'] - l['start'] < 4: continue
            fam = FAM.get(re.sub(r' \((label spans both arms|right arm|left arm)\)', '', l['name']))
            if fam is None: continue
            i0, i1 = np.searchsorted(a[:, 0], [l['start'], l['end']])
            if i1 - i0 < 300: continue
            d = a[i0:i1].astype(np.float64).copy(); d[:, 1:4] *= -1; d[:, 7:10] *= -1  # RecoFit -> Apple-Konvention
            crops = [(0, len(d))]
            for _ in range(3):
                L = int(rng.uniform(10, 25) * 50)
                if len(d) > L + 50: st = rng.randrange(0, len(d) - L); crops.append((st, st + L))
            for i, (s0, s1) in enumerate(crops): rows.append((feats(d[s0:s1]), fam, m['subj'], i == 0))
    X = np.array([r[0] for r in rows]); y = np.array([r[1] for r in rows]); g = np.array([r[2] for r in rows]); full = np.array([r[3] for r in rows])
    return X, y, g, full

if __name__ == '__main__':
    X, y, g, full = load(); print('Beispiele', X.shape, 'Familien', len(set(y)))
    rng = random.Random(0); t1 = t3 = pl = n = 0
    for tr, te in GroupKFold(5).split(X, y, g):
        sc = StandardScaler().fit(X[tr]); m = LogisticRegression(max_iter=4000).fit(sc.transform(X[tr]), y[tr])
        P = m.predict_proba(sc.transform(X[te])); cl = list(m.classes_)
        for p, yt, f in zip(P, y[te], full[te]):
            if not f: continue
            o = np.argsort(-p); n += 1; t1 += cl[o[0]] == yt; t3 += yt in [cl[i] for i in o[:3]]
            cand = [yt] + rng.sample([c for c in cl if c != yt], 5); pl += max(cand, key=lambda c: p[cl.index(c)]) == yt
    print('Neue Personen: richtig %.1f %%, unter den ersten 3: %.1f %%, Auswahl aus 6 Plan-Übungen: %.1f %%' % (t1 / n * 100, t3 / n * 100, pl / n * 100))
    sc = StandardScaler().fit(X); m = LogisticRegression(max_iter=4000).fit(sc.transform(X), y)
    model = dict(classes=list(map(str, m.classes_)), mean=sc.mean_.round(6).tolist(), scale=sc.scale_.round(6).tolist(),
                 coef=m.coef_.round(5).tolist(), intercept=m.intercept_.round(5).tolist())
    json.dump(model, open(os.path.join(HERE, '..', 'exercise-model.json'), 'w'))
    arr = lambda v: '[' + ', '.join('%g' % x for x in v) + ']'
    sw = ['// Automatisch erzeugt von tests/recofit/train.py (Microsoft RecoFit). Nicht von Hand ändern.',
          '// Logistische Regression: Merkmale aus ExerciseClassifier.features -> Übungs-Familie.', '',
          'enum ExerciseModel {',
          '    static let classes = [' + ', '.join('"%s"' % c for c in model['classes']) + ']',
          '    static let mean: [Double] = ' + arr(model['mean']),
          '    static let scale: [Double] = ' + arr(model['scale']),
          '    static let intercept: [Double] = ' + arr(model['intercept']),
          '    static let coef: [[Double]] = [']
    sw += ['        ' + arr(r) + ',' for r in model['coef']]
    sw += ['    ]', '}', '']
    open(os.path.join(HERE, '..', '..', 'ExerciseModel.swift'), 'w').write('\n'.join(sw))
    print('Modell geschrieben:', len(model['classes']), 'Familien,', len(model['mean']), 'Merkmale')
