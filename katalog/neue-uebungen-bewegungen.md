# Neue Übungen, die eine eigene 3D-Bewegung brauchen

Stand 30.11.2026. Alle IDs sind bereits in LIB_MORE (app.js) registriert und nutzen bis dahin die Vorlage (Spalte Vorlage) als Bewegung. Muskeln: Haupt / Hilfe. Aktivierung kommt aus diesen Muskeln, nicht aus der Vorlage (OWN_MUS in g3d_run.js), außer es gibt einen eigenen ACT-Eintrag.

| ID | Name | Gerät | Vorlage | Muskeln | Bewegung |
|---|---|---|---|---|---|
| declinebench | Negativ-Bankdrücken Langhantel | Langhantel | bbbench | chest / tri, delt | Bank leicht negativ, Beine fixiert. Stange zur unteren Brust. Kontrolliert ablassen, nicht abprallen |
| dbdecline | Negativ-Bankdrücken Kurzhantel | Kurzhantel | dbbench | chest / tri, delt | Bank leicht negativ, Beine fixiert. Hanteln seitlich der unteren Brust. Über der Brust zusammenführen |
| floorpress | Floor Press Kurzhantel | Kurzhantel | dbbench | chest, tri / delt | Auf dem Boden liegen, Knie gebeugt. Ellbogen kurz am Boden ablegen. Schonend für die Schulter |
| inclinefly | Schrägbank-Flys Kurzhantel | Kurzhantel | dbfly | chest / delt | Bank ca. 30°. Arme leicht gebeugt weit öffnen. Über der oberen Brust zusammenführen |
| lowcablefly | Cable Flys von unten | Kabel | cablefly | chest / delt | Rollen unten, Schritt nach vorne. Hände von unten nach oben vor die Brust führen. Langsam zurück |
| highcablefly | Cable Flys von oben | Kabel | cablefly | chest / delt, tri | Rollen oben, leicht vorgebeugt. Hände nach unten vor den Bauch führen. Arme bleiben leicht gebeugt |
| cablepress | Brustpresse am Kabel stehend | Kabel | cablefly | chest / tri, delt | Rollen auf Brusthöhe, Schrittstellung. Griffe nach vorne drücken. Rumpf fest, nicht nach vorne kippen |
| dbpullover | Kurzhantel-Überzug | Kurzhantel | straightarm | chest, lat / tri, abs | Quer oder längs auf der Bank, Hantel mit beiden Händen. Arme leicht gebeugt hinter den Kopf senken. Bis über die Brust zurückziehen |
| inclinepush | Liegestütze erhöht (Hände auf Bank) | Körpergewicht | pushup | chest / tri, delt | Hände auf Bank oder Stange. Körper bleibt eine Linie. Leichter als normale Liegestütze |
| declinepush | Liegestütze mit erhöhten Füßen | Körpergewicht | pushup | chest / delt, tri | Füße auf der Bank. Brust zum Boden, Po nicht hoch. Mehr obere Brust und Schulter |
| kneepush | Liegestütze auf den Knien | Körpergewicht | pushup | chest / tri, delt | Knie am Boden, Hüfte gestreckt. Brust zwischen die Hände. Ganz hochdrücken |
| deadlift | Kreuzheben Langhantel | Langhantel | trapdl | glute, ham, erector / quad, upback, lat, fore | Stange über der Fußmitte, Schienbein nah dran. Rücken gerade, Brust raus. Hüfte und Schultern steigen gleich schnell |
| sumodl | Sumo-Kreuzheben | Langhantel | trapdl | glute, quad, adduct / ham, erector, upback | Breiter Stand, Fußspitzen nach außen. Griff innerhalb der Beine. Knie nach außen drücken |
| rackpull | Rack Pulls | Langhantel | rdl | erector, upback, glute / ham, fore, lat | Stange auf Kniehöhe im Rack. Rücken gerade, Schultern zurück. Hüfte nach vorne strecken |
| pendlay | Pendlay-Rudern | Langhantel | bbrow | upback, lat / bi, rdelt, erector | Oberkörper fast waagerecht. Stange jede Wdh. am Boden ablegen. Explosiv zur unteren Brust |
| invrow | Rudern am Körper (Australian Pull-up) | Körpergewicht | cablerow | upback, lat / bi, rdelt, abs | Unter einer Stange liegen, Körper gerade. Brust zur Stange ziehen. Leichter: Knie beugen |
| ringrow | Rudern am Schlingentrainer | Schlingentrainer | cablerow | upback, lat / bi, rdelt, abs | Schräg nach hinten lehnen, Körper gerade. Griffe zur Brust ziehen. Je flacher, desto schwerer |
| meadows | Meadows-Rudern (Landmine) | Landmine | dbrow | lat, upback / bi, rdelt, fore | Seitlich zur Stange, vorgebeugt. Stangenende mit einer Hand greifen. Ellbogen hoch und nach hinten (einseitig) |
| highrow | High Row Maschine | Maschine | latpull | lat, upback / bi, rdelt | Brust an das Polster. Griffe von oben schräg nach hinten unten ziehen. Langsam zurück |
| latpullmid | Latzug mittelbreiter Griff | Kabel | latpull | lat / bi, upback, rdelt | Stange etwas breiter als schulterbreit, Obergriff. Brust raus, Stange zur oberen Brust. Oben ganz strecken |
| singlelatpull | Latzug einarmig | Kabel | latpull | lat / bi, upback | Griff über dem Kopf, leicht seitlich. Ellbogen zur Hüfte ziehen. Oben ganz dehnen (einseitig) |
| dbshrug | Shrugs Kurzhantel | Kurzhantel | farmer | upback / fore | Arme hängen gestreckt. Schultern gerade nach oben ziehen. Oben 1 s halten, nicht kreisen |
| bbshrug | Shrugs Langhantel | Langhantel | farmer | upback / fore | Stange vor den Oberschenkeln. Schultern zu den Ohren. Langsam senken |
| backextmach | Rückenstrecker Maschine | Maschine | hyperext | erector / glute, ham | Polster am oberen Rücken. Aus der Hüfte nach hinten strecken. Nicht überstrecken |
| superman | Superman (Bauchlage) | Körpergewicht | ytw | erector, glute / upback, ham | Bauchlage, Arme lang nach vorne. Arme und Beine leicht anheben. 2 s halten, Blick zum Boden |
| bbohp | Schulterdrücken Langhantel (Military Press) | Langhantel | dbohp | delt / tri, upback, abs | Stange vor dem Hals auf den Schultern. Kopf kurz nach hinten, Stange gerade hoch. Po und Bauch fest |
| seatdbohp | Kurzhantel-Schulterdrücken sitzend | Kurzhantel | dbohp | delt / tri, upback | Lehne fast senkrecht. Hanteln seitlich auf Ohrhöhe. Nach oben drücken, nicht zusammenschlagen |
| smithohp | Schulterdrücken Multipresse | Multipresse | shouldermach | delt / tri, upback | Bank so, dass die Stange vor dem Gesicht läuft. Bis Kinnhöhe senken. Gleichmäßig drücken |
| pushpress | Push Press | Langhantel | dbohp | delt, quad / tri, glute, upback | Kurz in die Knie. Schwung aus den Beinen nutzen. Über Kopf ganz strecken |
| frontraise | Frontheben Kurzhantel | Kurzhantel | latraise | delt / chest, upback | Arme fast gestreckt. Vorne bis Schulterhöhe heben. Kein Schwung |
| cablefront | Frontheben am Kabel | Kabel | latraise | delt / chest, upback | Rücken zur Rolle, Kabel zwischen den Beinen. Bis Schulterhöhe heben. Langsam ablassen |
| platefront | Frontheben mit Hantelscheibe | Hantelscheibe | latraise | delt / chest, upback | Scheibe seitlich greifen. Bis Augenhöhe heben. Rumpf fest |
| uprightrow | Aufrechtes Rudern | SZ-Stange | latraise | delt, upback / bi | Griff etwas breiter als schulterbreit. Ellbogen führen, bis Brusthöhe. Nur so hoch, wie die Schulter schmerzfrei bleibt |
| cableupright | Aufrechtes Rudern am Kabel | Kabel | latraise | delt, upback / bi | Gerade Stange an der unteren Rolle. Ellbogen nach außen oben. Bis Brusthöhe |
| seatlatraise | Seitheben sitzend | Kurzhantel | latraise | delt / upback | Aufrecht auf der Bankkante. Bis Schulterhöhe heben. Kein Schwung möglich |
| cablerear | Reverse Flys am Kabel | Kabel | facepull | rdelt, upback /  | Kabel über Kreuz, Rollen auf Schulterhöhe. Arme gestreckt nach außen ziehen. Langsam zurück |
| pikepush | Pike Push-ups | Körpergewicht | pushup | delt / tri, upback | Po hoch, Körper wie ein umgedrehtes V. Kopf zwischen die Hände senken. Nach oben drücken |
| extrotdb | Außenrotation Kurzhantel in Seitlage | Kurzhantel | extrot | rdelt / upback | Ellbogen am Körper, 90° gebeugt. Unterarm nach oben drehen. Sehr leichtes Gewicht (einseitig) |
| conccurl | Konzentrationscurls | Kurzhantel | curl | bi / fore | Sitzend, Ellbogen innen am Oberschenkel. Hantel zur Schulter. Oben kurz anspannen (einseitig) |
| spidercurl | Spider Curls | Kurzhantel | preacher | bi / fore | Bauch auf der Schrägbank. Arme hängen senkrecht. Nur der Unterarm bewegt sich |
| ropehammer | Hammer Curls am Seil | Kabel | cablecurl | bi, fore /  | Seil an der unteren Rolle. Daumen zeigen nach oben. Ellbogen bleiben am Körper |
| revcurl | Reverse Curls (Obergriff) | SZ-Stange | bbcurl | fore, bi /  | Obergriff. Ellbogen am Körper. Leichter als normale Curls |
| zottman | Zottman Curls | Kurzhantel | curl | bi, fore /  | Mit Untergriff hochcurlen. Oben in den Obergriff drehen. Langsam ablassen |
| dbpreacher | Scottcurls Kurzhantel einarmig | Kurzhantel | preacher | bi / fore | Oberarm aufs Polster. Fast ganz strecken. Kontrolliert (einseitig) |
| bayesian | Bayesian Curls am Kabel | Kabel | cablecurl | bi / fore | Rücken zur Rolle, Arm hinter dem Körper. Ellbogen bleibt hinten. Voll strecken für die Dehnung (einseitig) |
| wristcurl | Handgelenk-Curls | Kurzhantel | curl | fore /  | Unterarme auf den Oberschenkeln. Nur das Handgelenk bewegen. Volle Bewegung |
| deadhang | Toter Hang (Dead Hang) | Körpergewicht | pullup | lat, fore / upback | An der Stange hängen, Arme gestreckt. Schultern leicht aktiv. Gut für Griffkraft und Schulter |
| closebench | Enges Bankdrücken | Langhantel | bbbench | tri, chest / delt | Griff schulterbreit. Ellbogen nah am Körper. Stange zur unteren Brust |
| diamondpush | Diamant-Liegestütze | Körpergewicht | pushup | tri, chest / delt | Hände unter der Brust, Daumen und Zeigefinger bilden eine Raute. Ellbogen nah am Körper. Körper gerade |
| benchdip | Bankdips | Körpergewicht | dips | tri / chest, delt | Hände hinter dir auf der Bank. Po nah an der Bank senken. Nur so tief, wie die Schulter es mag |
| dbohext | Trizepsdrücken über Kopf Kurzhantel | Kurzhantel | ohext | tri /  | Hantel mit beiden Händen hinter dem Kopf. Ellbogen zeigen nach oben. Ganz strecken |
| trikick | Trizeps-Kickbacks Kurzhantel | Kurzhantel | dbrow | tri /  | Vorgebeugt, Oberarm parallel zum Körper. Unterarm nach hinten strecken. Oberarm bleibt still (einseitig) |
| cablekick | Trizeps-Kickbacks am Kabel | Kabel | pushdown | tri /  | Vorgebeugt, Kabel von unten vorne. Arm nach hinten ganz strecken. Oberarm bleibt am Körper (einseitig) |
| sumosq | Sumo-Kniebeuge | Kurzhantel | gobletsq | quad, glute, adduct / ham | Breiter Stand, Fußspitzen nach außen. Hantel hängt zwischen den Beinen. Knie über die Zehen |
| airsquat | Kniebeuge ohne Gewicht | Körpergewicht | gobletsq | quad, glute / adduct, abs | Füße schulterbreit. Arme nach vorne zum Ausgleich. Fersen bleiben am Boden |
| jumpsq | Sprungkniebeuge | Körpergewicht | gobletsq | quad, glute / calf | Halbe Kniebeuge, dann explosiv springen. Weich landen. Erst bei schmerzfreier Leiste |
| beltsquat | Belt Squat | Maschine | gobletsq | quad, glute / adduct | Gurt um die Hüfte. Oberkörper aufrecht. Entlastet den Rücken |
| sissy | Sissy Squat | Körpergewicht | gobletsq | quad / abs | Festhalten, auf die Zehenballen. Knie nach vorne, Körper lehnt nach hinten. Nur so tief wie schmerzfrei |
| pistol | Pistol Squat (einbeinig) | Körpergewicht | gobletsq | quad, glute / adduct, abs | Ein Bein nach vorne gestreckt. Auf dem Standbein tief gehen. Leichter: auf eine Bank setzen (einseitig) |
| boxsquat | Kniebeuge auf Box | Langhantel | lbsquat | quad, glute / ham, erector | Box hinter dir. Kurz absetzen, nicht entspannen. Aus den Fersen hochdrücken |
| fwdlunge | Ausfallschritt vorwärts | Kurzhantel | lunge | quad, glute / ham, adduct | Großer Schritt nach vorne. Hinteres Knie Richtung Boden. Vom vorderen Fuß zurückdrücken (einseitig) |
| bblunge | Ausfallschritt Langhantel | Langhantel | lunge | quad, glute / ham, adduct, abs | Stange auf dem oberen Rücken. Schritt nach hinten, aufrecht. Knie über dem Fuß (einseitig) |
| curtsy | Curtsy Lunge (Knicks-Ausfallschritt) | Kurzhantel | lunge | glute, quad / adduct | Bein schräg hinter das Standbein setzen. Hüfte bleibt gerade. Nur bei schmerzfreier Leiste (einseitig) |
| cossack | Kosakenkniebeuge | Körpergewicht | latlunge | adduct, quad, glute /  | Sehr breiter Stand. Zu einer Seite tief, anderes Bein gestreckt. Nur so tief wie schmerzfrei (einseitig) |
| boxjump | Box Jumps | Körpergewicht | stepup | quad, glute / calf, ham | Aus dem Stand auf den Kasten springen. Weich landen, ganz aufrichten. Heruntersteigen, nicht springen |
| adductcable | Adduktion am Kabel | Kabel | sideadd | adduct / abs | Manschette am inneren Fuß. Bein vor das Standbein ziehen. Nur mit schmerzfreier Leiste (einseitig) |
| stiffdl | Kreuzheben mit gestreckten Beinen | Langhantel | rdl | ham, glute / erector, fore | Knie fast gestreckt. Stange nah an den Beinen. Rücken bleibt gerade |
| kbdl | Kettlebell-Kreuzheben | Kettlebell | trapdl | glute, ham / quad, erector, fore | Kettlebell zwischen den Füßen. Hüfte nach hinten, Rücken gerade. Aus den Beinen aufrichten |
| kbswing | Kettlebell Swing | Kettlebell | rdl | glute, ham / erector, abs, fore | Hüfte nach hinten schieben. Explosiv mit dem Po nach vorne. Arme nur führen, nicht heben |
| hipthrust1 | Hip Thrust einbeinig | Körpergewicht | hipthrust | glute / ham | Oberer Rücken auf der Bank. Ein Fuß am Boden. Becken bleibt gerade (einseitig) |
| revhyper | Reverse Hyperextension | Maschine | hyperext | glute, erector / ham | Oberkörper auf dem Polster. Beine gestreckt nach hinten oben. Nicht ins Hohlkreuz |
| standcurl | Beinbeuger stehend einbeinig | Maschine | legcurl | ham / calf | Polster über der Ferse. Ferse zum Po. Hüfte bleibt am Polster (einseitig) |
| ghr | Glute Ham Raise | Maschine | nordic | ham, glute / calf, erector | Füße fixiert, Knie hinter dem Polster. Langsam nach vorne senken. Mit den Beinbeugern hochziehen |
| ballcurl | Beinbeuger mit Gymnastikball | Gymnastikball | bridge | ham / glute, abs | Rückenlage, Fersen auf dem Ball. Becken hoch, Ball heranrollen. Langsam wieder strecken |
| donkeykick | Donkey Kicks | Körpergewicht | birddog | glute / ham | Vierfüßlerstand. Gebeugtes Bein nach oben drücken. Kein Hohlkreuz (einseitig) |
| firehydrant | Fire Hydrants | Körpergewicht | birddog | glute /  | Vierfüßlerstand. Gebeugtes Bein seitlich heben. Becken bleibt still (einseitig) |
| cableabd | Abduktion am Kabel stehend | Kabel | sidehip | glute /  | Manschette am äußeren Fuß. Bein seitlich wegführen. Oberkörper bleibt aufrecht (einseitig) |
| frogpump | Frog Pumps | Körpergewicht | bridge | glute / adduct | Fußsohlen zusammen, Knie nach außen. Becken kurz und kräftig heben. Oben anspannen |
| donkeycalf | Donkey Wadenheben | Maschine | calf | calf /  | Vorgebeugt, Hüfte unter dem Polster. Knie fast gestreckt. Volle Bewegung |
| crunch | Crunches | Körpergewicht | curlup | abs / oblique | Rückenlage, Füße aufgestellt. Schultern einrollen, Nacken lang. Langsam zurück |
| situp | Sit-ups | Körpergewicht | curlup | abs / oblique | Füße fixiert oder aufgestellt. Wirbel für Wirbel aufrollen. Kontrolliert ablegen |
| revcrunch | Reverse Crunch | Körpergewicht | deadbug | abs / oblique | Rückenlage, Knie über der Hüfte. Becken zu den Rippen rollen. Langsam senken |
| legraise | Beinheben liegend | Körpergewicht | deadbug | abs / oblique | Hände neben dem Po. Beine gestreckt heben. Unterer Rücken bleibt am Boden |
| hanglegraise | Beinheben hängend | Körpergewicht | kneeraise | abs / oblique, fore | An der Stange hängen. Gestreckte Beine bis 90° heben. Nicht schwingen |
| captain | Knieheben am Dip-Barren | Maschine | kneeraise | abs / oblique | Unterarme auf die Polster, Rücken an die Lehne. Knie zur Brust. Langsam senken |
| toestobar | Toes to Bar | Körpergewicht | kneeraise | abs / lat, oblique, fore | An der Stange hängen. Füße zur Stange heben. Kontrolliert, wenig Schwung |
| russian | Russian Twist | Hantelscheibe | woodchop | oblique / abs | Sitzend, Oberkörper leicht zurück. Von Seite zu Seite drehen. Füße am Boden ist leichter |
| bicycle | Fahrrad-Crunches | Körpergewicht | deadbug | oblique, abs /  | Rückenlage, Hände an den Schläfen. Ellbogen zum gegenüberliegenden Knie. Langsam, nicht reißen |
| mountain | Mountain Climbers | Körpergewicht | plank | abs / delt, quad | Hoher Stütz, Hände unter den Schultern. Knie abwechselnd zur Brust. Hüfte bleibt unten |
| hollow | Hollow Hold | Körpergewicht | deadbug | abs / oblique | Rückenlage, Arme und Beine lang. Schultern und Beine leicht anheben. Unterer Rücken bleibt am Boden |
| vup | V-Ups | Körpergewicht | deadbug | abs / oblique | Rückenlage, Arme über dem Kopf. Hände und Füße gleichzeitig zusammenführen. Kontrolliert ablegen |
| abmach | Bauchmaschine (Crunch) | Maschine | cablecrunch | abs / oblique | Polster an der Brust. Rippen zum Becken rollen. Langsam zurück |
| sidebend | Seitbeugen Kurzhantel | Kurzhantel | farmer | oblique / abs | Hantel in einer Hand. Seitlich nach unten beugen. Mit der anderen Seite hochziehen (einseitig) |
| suitcase | Suitcase Carry (einseitig) | Kurzhantel | farmer | oblique / fore, abs, upback | Schwere Hantel in einer Hand. Aufrecht gehen, nicht zur Seite kippen. Seite wechseln (einseitig) |
| landminerot | Landmine-Rotation | Landmine | woodchop | oblique / abs, delt | Stangenende mit beiden Händen vor der Brust. Mit langen Armen von Hüfte zu Hüfte. Drehung aus dem Rumpf und den Füßen |
| plankreach | Plank mit Schultertippen | Körpergewicht | plank | abs, oblique / delt | Hoher Stütz, Füße etwas breiter. Abwechselnd die Schulter antippen. Hüfte bleibt ruhig |
| thruster | Thruster Kurzhantel | Kurzhantel | gobletsq | quad, delt / glute, tri, abs | Hanteln auf den Schultern. Kniebeuge, dann in einem Zug über Kopf drücken. Gleichmäßiger Rhythmus |
| burpee | Burpees | Körpergewicht | pushup | quad, chest / glute, delt, abs | In den Stütz springen. Füße zurück zu den Händen. Hochspringen, weich landen |
| jumpjack | Hampelmann | Körpergewicht | calf | calf, delt / glute, quad | Locker auf den Fußballen. Arme und Beine gleichzeitig öffnen. Gleichmäßiger Rhythmus |
| jumprope | Seilspringen | Springseil | calf | calf / quad, delt | Kleine Sprünge auf den Fußballen. Seil aus den Handgelenken drehen. Locker atmen |
| battlerope | Battle Ropes | Seil | farmer | delt, abs / quad, fore | Leicht in den Knien. Seile abwechselnd schnell schlagen. Rumpf bleibt fest |
| run | Laufen (Laufband) | Cardiogerät | treadincline | quad, calf / glute, ham | Locker aufrecht. Kurze, schnelle Schritte. Puls ca. 130–160 |
| airbike | Air Bike | Cardiogerät | erg | quad, delt / glute, calf, tri | Arme und Beine arbeiten zusammen. Gut für kurze Intervalle. Aufrecht sitzen |
| skierg | SkiErg | Cardiogerät | straightarm | lat, abs / tri, glute | Griffe von oben nach unten ziehen. Hüfte beugt mit. Gleichmäßiger Rhythmus |
| sledpull | Schlitten ziehen | Schlitten | sled | quad, glute / ham, calf, upback | Seil oder Gurt, rückwärts gehen. Kleine Schritte, Knie gebeugt. Gleichmäßig ziehen |
