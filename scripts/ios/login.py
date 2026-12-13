"""Celado: meldet das Testkonto an, BEVOR der Agent startet. So sieht der Agent nie
E-Mail oder Passwort. Liest TESTER_EMAIL / TESTER_PASSWORD aus der Umgebung, findet
die Felder über den Bedienungshilfen-Baum (AXe) und tippt mit `axe type`.
Gibt nie die Werte aus. Aufruf: python3 scripts/ios/login.py"""
import json, os, subprocess, sys, time

UDID = os.environ["UDID"]
MAIL, PW = os.environ.get("TESTER_EMAIL", ""), os.environ.get("TESTER_PASSWORD", "")


def axe(*a, inp=None):
    return subprocess.run(["axe", *a, "--udid", UDID], capture_output=True, text=True, timeout=60)


def elements():
    try:
        tree = json.loads(axe("describe-ui").stdout)
    except json.JSONDecodeError:
        return []
    out = []

    def walk(n):
        if isinstance(n, list):
            for c in n:
                walk(c)
        elif isinstance(n, dict):
            f = n.get("frame") or {}
            texts = " ".join(str(n.get(k) or "") for k in ("AXLabel", "AXValue", "title", "AXPlaceholderValue", "placeholder"))
            if f.get("width", 0) > 0:
                out.append((texts, n.get("type") or n.get("role_description") or "", f))
            walk(n.get("children") or [])
    walk(tree)
    return out


def find(word, kinds=("Field", "TextArea", "Button")):
    for texts, kind, f in elements():
        if word.lower() in texts.lower() and any(k in kind for k in kinds):
            return round(f["x"] + f["width"] / 2), round(f["y"] + f["height"] / 2)
    return None


def tap_type(word, value):
    pos = find(word, ("Field", "TextArea"))
    if not pos:
        return False
    axe("tap", "-x", str(pos[0]), "-y", str(pos[1])); time.sleep(1)
    r = axe("type", value)
    time.sleep(1)
    return r.returncode == 0


if not (MAIL and PW):
    print("Kein Testkonto (Secrets TESTER_EMAIL/TESTER_PASSWORD): Agent registriert sich selbst"); sys.exit(0)
for _ in range(10):          # bis zu 20 s auf den Anmeldebildschirm warten
    if find("Anmelden", ("Button",)) and find("Passwort", ("Field",)):
        break
    time.sleep(2)
else:
    print("Kein Anmeldebildschirm gefunden (schon angemeldet?)"); sys.exit(0)
ok = tap_type("E-Mail", MAIL) and tap_type("Passwort", PW)
btn = find("Anmelden", ("Button",))
if ok and btn:
    axe("tap", "-x", str(btn[0]), "-y", str(btn[1])); time.sleep(8)
still = find("Anmelden", ("Button",)) and find("Passwort", ("Field",))
print("Testkonto angemeldet" if ok and btn and not still else "Anmeldung mit dem Testkonto hat nicht geklappt (der Agent meldet es als Befund)")
