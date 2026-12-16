# Änderungen

## v0.1.0 (unveröffentlicht)

### Neu

- `backup.folder`: Ordner oder Dateien als ZIP oder TAR.GZ mit Datum und Uhrzeit im Namen sichern
  (`<prefix>-yyyyMMdd-HHmmss.zip`).
- `backup.rotate`: alte Sicherungen eines Ordners löschen und Generationen behalten (`keepLast`, `daily`, `weekly`,
  `monthly`, `yearly`), mit `dryRun`. Andere Dateien im Ordner bleiben unberührt, die neueste Sicherung bleibt immer.
- `backup.sqlserver`: SQL-Server-Datenbank mit Prüfsummen in `<prefix>-yyyyMMdd-HHmmss.bak` sichern und mit
  `RESTORE VERIFYONLY` prüfen; Optionen `copyOnly` und `compression`. `backup.rotate` räumt die Dateien auf, wenn
  Runnel den Ordner erreicht.
- Braucht Runnel 1.1 oder neuer (Plugins ohne Programm).
