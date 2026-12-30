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
- `backup.check-age`: schlägt fehl, wenn die neueste Sicherung eines Ordners älter ist als `maxAge` (z. B. `26h`) oder
  fehlt, mit einer Meldung für einen Fehler-Workflow.
- `backup.verify`: Sicherung probeweise in einen Arbeitsordner entpacken und wieder löschen; schlägt fehl, wenn sie
  beschädigt ist.
- `backup.offsite`: Sicherung über eine Connection (SFTP, FTPS, FTP, Windows-Freigabe über SMB, WebDAV, S3, SharePoint oder OneDrive) auf einen Server laden,
  Größe dort prüfen und auf dem Server Generationen behalten wie `backup.rotate`.
- `backup.check-age` prüft mit `connection` auch einen Ordner auf einem Server.
- `backup.offsite`, `backup.select` und `backup.check-age` nehmen auch eine Connection vom Typ `local` (ein Ordner, den
  Runnel wie einen Server behandelt), z. B. zum Entwickeln ohne Server.
- `backup.check-space`: schlägt vor der Sicherung fehl, wenn im Ordner weniger Platz frei ist als `minFree` (z. B.
  `20GB`) oder `minPercentFree`, mit einer Meldung, die freien und nötigen Platz nennt.
- Das Archiv enthält die Anleitung (`backup/README.md`), im Editor lesbar.
- Braucht Runnel 1.2 oder neuer.
