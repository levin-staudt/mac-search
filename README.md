<div align="center">
  <img src="docs/images/icon.png" width="100" alt="">
  <h1>Mac Search</h1>
  <p>Drücke <kbd>⌥</kbd> <kbd>Leertaste</kbd> und tippe einen App-Namen oder eine Rechnung ein.<br>Mit <kbd>↩</kbd> öffnest du die App oder kopierst das Ergebnis.</p>
  <a href="https://github.com/levin-staudt/mac-search/releases/latest/download/Mac-Search.zip"><img src="docs/images/download.svg" width="258" height="46" alt="Mac Search für macOS herunterladen (ZIP)"></a>
  <p>macOS 14 oder neuer · Apple Silicon und Intel · Deutsch<br>
    <a href="https://github.com/levin-staudt/mac-search/releases/latest">Release und Prüfsumme</a> ·
    <a href="#installation">Installation</a> ·
    <a href="https://github.com/levin-staudt/mac-search/issues">Feedback</a>
  </p>
</div>

![Mac Search in der hellen und dunklen Ansicht. Die Suche nach „ka“ findet Karten, Kalender und Kontakte. Die Rechnung 250 × 12 % ergibt 30.](docs/images/mac-search.png)

## Installation

1. [Mac-Search.zip herunterladen](https://github.com/levin-staudt/mac-search/releases/latest/download/Mac-Search.zip), entpacken und **Mac Search** in den Ordner **Programme** ziehen.
2. Öffne Mac Search und entscheide, ob die App bei jeder Anmeldung starten soll. Unter **Einstellungen → Allgemein** kannst du das später ändern.
3. Über die **Lupe** in der Menüleiste kannst du die Suche öffnen, die App-Liste neu laden oder die Einstellungen aufrufen. Mac Search hat kein Dock-Symbol.

> [!IMPORTANT]
> Die App ist lokal signiert und nicht von Apple notarisiert. Falls macOS den ersten Start blockiert, lies [Apples Hinweise zum sicheren Öffnen von Apps](https://support.apple.com/de-de/102445). Alternativ kannst du Mac Search [aus dem Quellcode bauen](#selbst-bauen).

## Suchen und rechnen

| Eingabe | Aktion |
| --- | --- |
| ⌥ Leertaste (Standard) | Suche ein- oder ausblenden |
| ↑ und ↓ | Treffer auswählen |
| ↩ oder Klick | App öffnen oder Ergebnis kopieren |
| ⌘K oder Rechtsklick | Aktionen für einen App-Treffer |
| ⌘⌫ | Dateiauswahl für die Deinstallation öffnen |
| Esc | Suche schließen |
| ⌘, | Tastenkürzel ändern |

Der Rechner akzeptiert Punkt und Komma als Dezimalzeichen, Klammern, die vier Grundrechenarten, ganzzahlige Potenzen mit `^` und Prozentwerte. Zum Beispiel ergeben `(12,5 + 2.5) * 2` und `250 * 12%` jeweils 30. Das Prozentzeichen teilt den vorangehenden Wert durch 100. Die Eingabe ist auf 256 Zeichen begrenzt.

## Eigenes Tastenkürzel

Öffne die Einstellungen mit **⌘,**. Klicke neben **Eigenes Tastenkürzel** auf **Aufnehmen …** und drücke die gewünschte Kombination. Verwende ⌘, ⌥ oder ⌃ mit einer weiteren Taste, optional zusätzlich ⇧. Die Funktionstasten F1 bis F20 gehen auch allein, sofern macOS sie an die App weitergibt. Esc oder ein Fensterwechsel bricht die Aufnahme ab.

Mac Search speichert das neue Kürzel erst nach erfolgreicher Registrierung. Die vier Voreinstellungen bleiben über **Suche öffnen** erreichbar. Manche Systemkürzel fängt macOS ab, bevor sie das Aufnahmefeld erreichen.

## Apps deinstallieren

Öffne **Einstellungen → Berechtigungen → App-Verwaltung öffnen …**. Aktiviere in macOS unter **Datenschutz & Sicherheit → App-Verwaltung** den Eintrag **Mac Search**. Fehlt der Eintrag, füge die installierte App mit **+** aus „Programme“ hinzu. Starte Mac Search neu, wenn macOS dich dazu auffordert. [Mehr zu den macOS-Berechtigungen](https://support.apple.com/de-de/guide/mac-help/mchl211c911f/mac)

1. App suchen und über **Aktionen → App deinstallieren …** die Vorschau öffnen.
2. Pfade und Größen prüfen. Mit ↑ und ↓ zwischen den Einträgen wechseln und mit der Leertaste Häkchen ändern. Per Rechtsklick lässt sich ein Eintrag im Finder zeigen. Der Filter ändert nur die Anzeige. Ausgeblendete Häkchen bleiben wirksam.
3. Mit ↩ die Bestätigung öffnen. **In den Papierkorb** oder ⌘⌫ verschiebt nur die Auswahl. Esc bricht ab. Wenn die App noch läuft, beende sie vor dem nächsten Versuch.

Mac Search prüft erst beim Öffnen dieser Ansicht das App-Paket und typische Orte in `~/Library`. Dazu gehören Application Support, Caches, Preferences und ByHost, Containers, Application Scripts, Logs, WebKit, Cookies, HTTPStorages, LaunchAgents und Saved Application State. Die Größen sind logische Dateigrößen. Ein Strich steht für eine unbekannte Größe.

Einträge mit exakter Bundle-ID der App oder ihrer erkannten Erweiterungen sind vorausgewählt. Ordner, deren Name lediglich zum App-Dateinamen passt, musst du selbst auswählen. **App-Daten können persönliche Inhalte enthalten.** Bei einer zweiten erkannten Installation derselben App wird nur das ausgewählte App-Paket angeboten. Die App lässt sich auch abwählen, um nur bestimmte Daten zu entfernen.

Die Funktion ist auf Drittanbieter-Apps in `/Applications` und `~/Applications` begrenzt. Apple-Apps, symbolische Links, gemeinsam genutzte Gruppencontainer, Schlüsselbund, Systemdienste und Dateien anderer Benutzer bleiben unberührt. Für geschützte oder ungewöhnliche Installationen kann das Deinstallationsprogramm des Herstellers nötig sein. Bei Apps, die einem anderen Benutzer oder dem System gehören, beauftragt Mac Search nach deiner Bestätigung den Finder. Erlaube dazu bei Nachfrage unter **Datenschutz & Sicherheit → Automation → Mac Search** den Zugriff auf den Finder. Dieser kann zusätzlich ein Administratorpasswort anfordern. Scheitert das direkte Verschieben bei einer anderen App, kannst du **Über Finder versuchen …** wählen und die Auswahl erneut bestätigen. Scheitert dieser Schritt, bleiben die ausgewählten App-Daten erhalten. Über **Zurück zur Auswahl** kannst du es erneut versuchen. Der Papierkorb wird nicht geleert.

## Suche und lokale Daten

Beim Start liest Mac Search `/Applications`, `~/Applications`, `/System/Applications` und `/System/Library/CoreServices/Applications` im Hintergrund ein. Den Finder erfasst Mac Search direkt unter `/System/Library/CoreServices/Finder.app`. Bei relevanten Änderungen in den ersten beiden Ordnern aktualisiert Mac Search die App-Liste über FSEvents. Die Liste der System-Apps bleibt dabei im Arbeitsspeicher. Eine manuelle Aktualisierung über die Menüleiste liest den gesamten App-Katalog neu ein.

Die Suche berücksichtigt den lokalisierten Namen, den Dateinamen, Anfangsbuchstaben und Buchstabenfolgen. Mac Search speichert das gewählte Kürzel und bis zu zwölf zuletzt darüber geöffnete App-Pfade lokal in UserDefaults. Suchbegriffe und Rechnungen werden nicht gespeichert. Die Suche und der Rechner funktionieren vollständig offline.

## Updates

Unter **Einstellungen → Updates** kannst du jederzeit **Nach Updates suchen …** wählen. Mac Search prüft standardmäßig alle 24 Stunden die neueste stabile Version auf GitHub. Du kannst diese tägliche Abfrage ausschalten. Weder deine App-Liste noch deine Eingaben werden dabei übertragen.

Ist ein Update verfügbar, siehst du einen Hinweis im Menü der Lupe. Schließe eine offene Deinstallationsansicht vor dem Neustart.

Ab Version **1.2.0** kannst du neue Versionen unter **Einstellungen → Updates → Installieren und neu starten** direkt übernehmen. Die App lädt das ZIP und die zugehörige Signatur von GitHub, prüft sie vor dem Entpacken und ersetzt die bisherige App. Falls die neue Version nicht startet, versucht der Updater, die vorherige Version wiederherzustellen. Die Einstellungen bleiben erhalten.

Die Installation benötigt Schreibzugriff auf den Ordner der App. Wenn du noch eine ältere Version verwendest, beende sie und ersetze sie einmalig durch den aktuellen Download in „Programme“. Eine Deinstallation ist nicht nötig. macOS kann erneut nach Berechtigungen fragen.

## Selbst bauen

Du brauchst Xcode 26 oder neuer. Mac Search nutzt keine externen Paketabhängigkeiten.

```sh
./script/build_and_run.sh --verify
```

Der Befehl baut und signiert `dist/Mac Search.app` lokal, startet sie und prüft, ob der Prozess läuft.

Das Suchfenster folgt dem Erscheinungsbild von macOS. Ab macOS 26 verwendet es Liquid Glass, auf älteren Systemen das Popover-Material von AppKit. Das App-Icon lässt sich in Icon Composer unter `Resources/AppIcon.icon` bearbeiten. Der Build kompiliert die Ebenen und das kompatible ICNS-Icon mit `actool`.

- `swift test` prüft Tastenkürzel, Rechenregeln, Suchreihenfolge, App-Erkennung, die Schutzprüfungen der Deinstallation, die Erstabfrage und die Update-Suche.
- `swiftc -O Sources/LauncherCore/AppIndex.swift script/benchmark.swift -o .build/benchmark && .build/benchmark` misst nach dem ersten Build die Suchlogik für den lokalen App-Bestand. Der einmalige Verzeichnisscan und das Zeichnen des Fensters sind nicht Teil der Messung.
- `./script/build_and_run.sh --build` erstellt das App-Bundle ohne Start.
- `CONFIGURATION=debug ./script/build_and_run.sh` startet einen Debug-Build.
- `./script/build_and_run.sh --debug` öffnet LLDB.
- `./script/build_and_run.sh --logs` startet die App und zeigt die Prozesslogs.

Mit `./script/package.sh` erstellst du ein universelles ZIP für Apple Silicon und Intel. Der Build ist lokal signiert und nicht notarisiert.

<details>
<summary><strong>Signierte Updates veröffentlichen</strong></summary>

1. Erhöhe die Versions- und Buildnummer in <code>Resources/Info.plist</code>. Führe <code>swift test</code> aus.
2. Erzeuge auf dem Signier-Mac mit <code>./script/package.sh --signed</code> das ZIP, die Ed25519-Signatur und die Prüfsumme.
3. Veröffentliche <code>Mac-Search.zip</code>, <code>Mac-Search.zip.sig</code> und <code>Mac-Search.zip.sha256</code> unverändert im selben stabilen GitHub-Release. Der Tag entspricht der Version mit vorangestelltem <code>v</code>.

Der private Schlüssel bleibt im Schlüsselbund. Für einen eigenen Fork die Repository-Adressen in <code>UpdateRelease.swift</code> sowie den Schlüsselbund-Dienst in <code>script/sign-update.swift</code> ändern. Vor dem ersten Build mit <code>swift script/sign-update.swift --setup</code> einen Schlüssel erzeugen und die öffentliche Ausgabe in <code>Resources/UpdatePublicKey.txt</code> übernehmen. Bereits installierte Apps akzeptieren nur ihren bisherigen Prüfschlüssel. Die Update-Signatur ersetzt keine Apple-Notarisierung.

</details>
