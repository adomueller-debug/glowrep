Emil-Kowalski-Skills: https://github.com/emilkowalski/skills @ 51a843f (2026-12-27), MIT (EMIL-KOWALSKI-LICENSE.txt).
Übernommen: alle 17 Skills. Umbenannt: `apple-design` heißt hier `apple-motion` (Wunsch von Jonas), `prototype` heißt `emil-prototype`, weil es den Namen schon gab. Verweise sind angepasst.
Der HIG-Skill von dickwu heißt `apple-look`.

Fast alle Skills sind fürs Web geschrieben (Ausnahme: `write-swift`). Für celado (SwiftUI) gilt:
- Regeln übernehmen, Code nicht. CSS, die Bibliothek Motion, Base UI, Sonner und Expo gibt es hier nicht.
- Dämpfung 1,0 und Response 0,3–0,4 = `.smooth(duration: 0.3…0.4)`. Dämpfung 0,8 = `.spring(duration: 0.3…0.4, bounce: 0.2)`, nur nach Ziehen oder Wischen.
- `prefers-reduced-motion` = `accessibilityReduceMotion`: Bewegung durch Überblenden ersetzen, nicht alles streichen.
- `transform-origin` am Auslöser = `matchedTransitionSource` mit `.navigationTransition(.zoom)`.
- Entscheidungen in `docs/wissen/stand.md` gehen vor.
