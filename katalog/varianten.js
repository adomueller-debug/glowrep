/* ---------- variant families (v31): same exercise, different attachment / grip / equipment ----------
   Every variant stays its own exercise id, so history, records and goals are kept per variant. [name, label of the choice, [[id, variant label], ...]] (first = standard) */
const FAMS = [
  ['Latzug', 'Griff', [['latpull', 'Breite Stange'], ['latpullmid', 'Mittelbreite Stange'], ['latclose', 'Enger V-Griff'], ['latpullug', 'Untergriff'], ['singlelatpull', 'Einarmig'], ['latpullmach', 'Maschine']]],
  ['Klimmzüge', 'Griff', [['pullup', 'Obergriff'], ['chinup', 'Untergriff'], ['neutralpull', 'Neutralgriff'], ['assistpull', 'Assistiert (Maschine)']]],
  ['Rudern am Kabel', 'Aufsatz', [['seatedrow', 'Sitzend, V-Griff'], ['wideseatedrow', 'Sitzend, breite Stange'], ['cablerow1', 'Halbkniend, einarmig'], ['rowmach', 'Maschine']]],
  ['Rudern vorgebeugt', 'Gerät', [['bbrow', 'Langhantel, Obergriff'], ['ugbbrow', 'Langhantel, Untergriff'], ['pendlay', 'Langhantel vom Boden (Pendlay)'], ['tbarrow', 'T-Bar'], ['meadows', 'Landmine einarmig (Meadows)'], ['dbrow', 'Kurzhantel einarmig'], ['csrow', 'Kurzhantel brustgestützt'], ['sealrow', 'Kurzhantel auf hoher Bank (Seal Row)']]],
  ['Kreuzheben', 'Art', [['deadlift', 'Klassisch, Langhantel'], ['rdl', 'Rumänisch, Langhantel'], ['dbrdl', 'Rumänisch, Kurzhantel'], ['slrdl', 'Rumänisch, einbeinig'], ['stiffdl', 'Gestreckte Beine'], ['sumodl', 'Sumo'], ['trapdl', 'Trap Bar'], ['kbdl', 'Kettlebell'], ['rackpull', 'Rack Pull (ab Knie)']]],
  ['Shrugs', 'Gerät', [['dbshrug', 'Kurzhantel'], ['bbshrug', 'Langhantel']]],
  ['Rückenstrecken', 'Gerät', [['hyperext', 'Hyperextension-Bank'], ['backextmach', 'Maschine']]],
  ['Bankdrücken', 'Gerät', [['bbbench', 'Langhantel'], ['dbbench', 'Kurzhantel'], ['smithbench', 'Multipresse'], ['chestpress', 'Maschine'], ['cablepress', 'Kabel stehend'], ['floorpress', 'Kurzhantel am Boden'], ['squeezepress', 'Kurzhantel zusammengedrückt'], ['closebench', 'Langhantel, enger Griff']]],
  ['Schrägbankdrücken', 'Gerät', [['bbincline', 'Langhantel'], ['incline', 'Kurzhantel'], ['smithincline', 'Multipresse'], ['inclinemach', 'Maschine']]],
  ['Negativ-Bankdrücken', 'Gerät', [['declinebench', 'Langhantel'], ['dbdecline', 'Kurzhantel']]],
  ['Flys', 'Gerät', [['pecdeck', 'Butterfly-Maschine'], ['dbfly', 'Kurzhantel flach'], ['inclinefly', 'Kurzhantel schräg'], ['cablefly', 'Kabel mittig'], ['highcablefly', 'Kabel von oben'], ['lowcablefly', 'Kabel von unten']]],
  ['Liegestütze', 'Art', [['pushup', 'Normal'], ['kneepush', 'Auf den Knien'], ['inclinepush', 'Hände erhöht'], ['declinepush', 'Füße erhöht'], ['diamondpush', 'Enger Griff (Diamant)']]],
  ['Dips', 'Gerät', [['dips', 'Barren'], ['assistdip', 'Assistiert (Maschine)'], ['dipmach', 'Dip-Maschine'], ['benchdip', 'An der Bank']]],
  ['Schulterdrücken', 'Gerät', [['dbohp', 'Kurzhantel stehend'], ['seatdbohp', 'Kurzhantel sitzend'], ['arnold', 'Arnold Press'], ['bbohp', 'Langhantel'], ['smithohp', 'Multipresse'], ['shouldermach', 'Maschine'], ['landmine', 'Landmine halbkniend']]],
  ['Seitheben', 'Gerät', [['latraise', 'Kurzhantel stehend'], ['seatlatraise', 'Kurzhantel sitzend'], ['cablelat', 'Kabel'], ['latraisemach', 'Maschine']]],
  ['Frontheben', 'Gerät', [['frontraise', 'Kurzhantel'], ['cablefront', 'Kabel'], ['platefront', 'Hantelscheibe']]],
  ['Aufrechtes Rudern', 'Gerät', [['uprightrow', 'SZ-Stange'], ['cableupright', 'Kabel']]],
  ['Hintere Schulter', 'Gerät', [['reversefly', 'Reverse-Butterfly-Maschine'], ['cablerear', 'Kabel über Kreuz'], ['reardelt', 'Kurzhantel vorgebeugt']]],
  ['Bizeps-Curls', 'Gerät', [['curl', 'Kurzhantel'], ['bbcurl', 'Langhantel'], ['ezcurl', 'SZ-Stange'], ['cablecurl', 'Kabel'], ['bayesian', 'Kabel, Arm hinter dem Körper'], ['inclinecurl', 'Kurzhantel auf der Schrägbank'], ['conccurl', 'Kurzhantel sitzend (Konzentration)']]],
  ['Scottcurls', 'Gerät', [['preacher', 'SZ-Stange'], ['dbpreacher', 'Kurzhantel einarmig'], ['curlmach', 'Maschine'], ['spidercurl', 'Bauchlage auf der Schrägbank (Spider)']]],
  ['Hammer- und Reverse-Curls', 'Griff', [['hammer', 'Hammergriff, Kurzhantel'], ['ropehammer', 'Hammergriff, Seil'], ['revcurl', 'Obergriff (Reverse)'], ['zottman', 'Wechselgriff (Zottman)']]],
  ['Trizepsdrücken am Kabel', 'Aufsatz', [['pushdown', 'Stange'], ['ropepush', 'Seil'], ['onearmpush', 'Einarmig']]],
  ['Trizeps über Kopf', 'Gerät', [['ohext', 'Kabel'], ['dbohext', 'Kurzhantel'], ['trimach', 'Maschine']]],
  ['French Press', 'Gerät', [['skull', 'SZ-Stange'], ['dbskull', 'Kurzhantel']]],
  ['Trizeps-Kickbacks', 'Gerät', [['trikick', 'Kurzhantel'], ['cablekick', 'Kabel']]],
  ['Kniebeuge', 'Art', [['lbsquat', 'Langhantel'], ['frontsquat', 'Langhantel vorne (Front)'], ['gobletsq', 'Kurzhantel (Goblet)'], ['gobletslow', 'Goblet, 3 s ablassen'], ['sumosq', 'Sumo, Kurzhantel'], ['boxsquat', 'Auf Box'], ['smithsquat', 'Multipresse'], ['hacksquat', 'Hackenschmidt-Maschine'], ['pendulumsq', 'Pendel-Maschine'], ['beltsquat', 'Belt Squat'], ['hackslide', 'Multipresse, Füße weit vorne'], ['airsquat', 'Ohne Gewicht']]],
  ['Beinpresse', 'Art', [['legpress', 'Beidbeinig'], ['legpress1', 'Einbeinig']]],
  ['Beinstrecker', 'Art', [['legext', 'Beidbeinig'], ['legext1', 'Einbeinig']]],
  ['Ausfallschritte', 'Art', [['lunge', 'Rückwärts'], ['fwdlunge', 'Vorwärts'], ['walklunge', 'Gehend'], ['bblunge', 'Langhantel'], ['latlunge', 'Seitlich'], ['curtsy', 'Über Kreuz (Curtsy)']]],
  ['Split Squat', 'Art', [['splitsquat', 'Hinterer Fuß am Boden'], ['bss', 'Hinterer Fuß auf der Bank (Bulgarian)']]],
  ['Hip Thrust', 'Gerät', [['hipthrust', 'Langhantel'], ['glutemach', 'Maschine'], ['smiththrust', 'Multipresse'], ['hipthrust1', 'Einbeinig']]],
  ['Glute Bridge', 'Art', [['bridge', 'Körpergewicht'], ['glutebridge1', 'Einbeinig'], ['bbbridge', 'Langhantel']]],
  ['Beinbeuger', 'Gerät', [['legcurl', 'Maschine liegend'], ['seatedcurl', 'Maschine sitzend'], ['standcurl', 'Maschine stehend, einbeinig'], ['ballcurl', 'Gymnastikball']]],
  ['Glute Kickback', 'Gerät', [['kickback', 'Kabel'], ['kickbackmach', 'Maschine']]],
  ['Abduktion', 'Gerät', [['abductor', 'Maschine'], ['cableabd', 'Kabel stehend']]],
  ['Wadenheben', 'Gerät', [['calf', 'Stehend'], ['seatedcalf', 'Sitzend'], ['presscalf', 'An der Beinpresse'], ['smithcalf', 'Multipresse'], ['calf1', 'Einbeinig, Kurzhantel'], ['donkeycalf', 'Vorgebeugt (Donkey)']]],
  ['Crunch', 'Gerät', [['crunch', 'Boden'], ['cablecrunch', 'Kabel kniend'], ['abmach', 'Maschine']]],
  ['Beinheben', 'Art', [['kneeraise', 'Hängend, Knie angezogen'], ['hanglegraise', 'Hängend, Beine gestreckt'], ['toestobar', 'Hängend, bis zur Stange'], ['captain', 'Am Dip-Barren'], ['legraise', 'Liegend']]],
  ['Carry', 'Art', [['farmer', 'Beidseitig (Farmer)'], ['suitcase', 'Einseitig (Suitcase)']]],
  ['Rumpfrotation', 'Gerät', [['woodchop', 'Kabel (Holzhacker)'], ['landminerot', 'Landmine'], ['russian', 'Sitzend mit Scheibe (Russian Twist)']]],
  ['Schlitten', 'Richtung', [['sled', 'Schieben'], ['sledpull', 'Ziehen']]],
  ['Laufband', 'Art', [['treadincline', 'Bergauf gehen'], ['run', 'Laufen']]]];
const FAM_OF = {}; FAMS.forEach((f, i) => f[2].forEach(([id]) => { if (EX[id]) FAM_OF[id] = i; }));
const famOf = id => { const i = FAM_OF[id] ?? FAM_OF[likeOf(id)]; return i == null ? null : FAMS[i]; };
const famVars = id => { const f = famOf(id); return f ? f[2].filter(([v]) => EX[v] && TRACK[v]) : []; };
const varLabel = id => { const v = famVars(id).find(x => x[0] === id); return v ? v[1] : ''; };
// picker lists: one row per family (the variant in use, else the standard one); variants are chosen in the exercise sheet
function famCollapse(list, keep) {
  const out = [], seen = {};
  list.forEach(id => { const i = FAM_OF[id]; if (i == null) { out.push(id); return; } if (seen[i] == null) { seen[i] = out.length; out.push(id); } else if (keep.has(id) && !keep.has(out[seen[i]])) out[seen[i]] = id; });
  return out;
}
const famRowName = (id, collapsed) => { const f = collapsed && famOf(id); return f && famVars(id).length > 1 ? f[0] : EX[id].n; };
const famRowCap = (id, collapsed) => { const f = collapsed && famOf(id), n = f ? famVars(id).length : 0; return n > 1 ? `${catsOf(id).join(' · ') || groupOf(id)} · ${n} Varianten` : capOf(id); };
function varSelHTML(id, attr) {
  const vs = famVars(id); if (vs.length < 2) return '';
  return `<label class="var-sel"><span class="var-k">${esc(famOf(id)[1])}</span><select ${attr} aria-label="${esc(famOf(id)[1])} wählen">${vs.map(([v, l]) => `<option value="${v}"${v === id ? ' selected' : ''}>${esc(l)}</option>`).join('')}</select><span class="var-v">${esc(varLabel(id))}</span>${CHEV_DOWN}</label>`;
}
