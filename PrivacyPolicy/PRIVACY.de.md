# Datenschutzerklärung

Diese Erklärung gilt für MacGlanz von Ilia Bulychov, als Direktdownload und als Mac-App-Store-Version.

## Wir erheben nichts

MacGlanz hat **keine Analyse, keine Telemetrie, keine Konten und keine Werbung** und stellt **keine Netzwerkverbindungen** her. Nichts über dich oder deine Dateien wird an uns oder andere gesendet. Wenn du in den macOS-Systemeinstellungen das Teilen mit App-Entwicklern aktiviert hast, kann Apple dem Entwickler Absturzberichte weitergeben; Apple erfasst sie, nicht die App.

## Was auf deinem Mac gespeichert wird und wie lange

| Was | Datei oder Ordner | Wie lange |
|---|---|---|
| Verlauf der Bereinigungen: Pfade, Größen und Ort im Papierkorb, für das Widerrufen | `history.json` | 90 Tage; ältere Einträge werden bei der nächsten Bereinigung entfernt |
| Aktivitätsprotokoll: Scans, Bereinigungen, Widerrufen, geänderte Einstellungen und weitere Aktionen, gegebenenfalls mit Dateipfaden | `audit.jsonl` | 90 Tage; ältere Einträge werden beim Start der App entfernt |
| Momentaufnahmen nach einem Smart-Scan für die Ansicht „Änderungen“: Pfade und Größen von bis zu 100.000 größten Dateien | `snapshots/` | Die zwei neuesten, die letzte jedes Tages für 30 Tage, dann eine pro Woche für 12 Wochen |
| Ausnahmen: die ausgeschlossenen Pfade | `ignore.json` | Bis du sie in den Einstellungen entfernst |
| Einstellungen wie Sprache und Zeitplan | Einstellungsdatei | Bis du sie löschst |

## Mac-App-Store-Version

Alles oben Genannte liegt im eigenen Container der App: `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Application Support/dev.aistra.macglanz/`, die Einstellungen in `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Preferences/`.

Die App liest nur ihren Container und die Ordner, die du wählst. Für jeden gewählten Ordner speichert sie den Namen und ein Security-Scoped Bookmark (`folder-grants.json`), damit die Wahl einen Neustart übersteht. Entfernst du einen Ordner unter Einstellungen → Ordner, wird das Bookmark gelöscht.

Alles löschen: App beenden, in den Papierkorb legen und `~/Library/Containers/dev.aistra.macglanz.mas/` löschen (im Finder: Gehe zu → Gehe zu Ordner).

## Direktdownload

Die oben genannten Dateien liegen in `~/Library/Application Support/dev.aistra.macglanz/`, die Einstellungen in `~/Library/Preferences/dev.aistra.macglanz.plist`.

| Was | Datei oder Ordner | Wie lange |
|---|---|---|
| Von `macglanz-cli` und `macglanz-mcp` gespeicherte Scanberichte | `reports/` | 90 Tage; ältere werden entfernt, wenn ein neuer gespeichert wird |
| Anfragen von KI-Assistenten, deine Antworten und erlaubte Richtlinien | `mcp-pending.json`, `mcp-decisions.json`, `agent-policies.json` | Eine Anfrage, bis sie beantwortet oder ersetzt wird; die letzten 100 Antworten; Richtlinien, bis du sie widerrufst |

Der Festplattenvollzugriff ist optional. Damit liest die App Caches und Protokolle; abschalten kannst du ihn unter Systemeinstellungen → Datenschutz & Sicherheit → Festplattenvollzugriff. MacGlanz liest außerdem Browserdaten und die Liste der App-Berechtigungen auf deinem Mac, um sie anzuzeigen; das bleibt auf deinem Mac.

### Alles löschen

1. Deaktiviere in den Einstellungen den Start des Menüleisten-Agenten beim Anmelden. Falls du mit dem Befehlszeilenwerkzeug einen Zeitplan angelegt hast, führe `macglanz-cli schedule remove` aus.
2. Beende MacGlanz und lege es in den Papierkorb.
3. Lösche den Ordner `~/Library/Application Support/dev.aistra.macglanz/` und die Datei `~/Library/Preferences/dev.aistra.macglanz.plist`.
4. Entferne MacGlanz in den Systemeinstellungen aus dem Festplattenvollzugriff.

## Außerhalb der App

Dateien im Papierkorb bleiben dort, bis er geleert wird. Exportierte Berichte bleiben dort, wo du sie gesichert hast. Links zu dieser Erklärung, zu GitHub und, nur im Direktdownload, zu Buy Me a Coffee öffnet dein Browser, wenn du sie anklickst; diese Websites haben eigene Datenschutzerklärungen.

Fragen: support@macglanz.com — [GitHub](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov
