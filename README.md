# plugin-backup – Sicherung und Aufbewahrung für Runnel

Offizielles [Runnel](https://github.com/runnelhq/runnel)-Plugin: sichert Ordner mit Datum und Uhrzeit im Namen und
sichert SQL-Server-Datenbanken und räumt alte Sicherungen nach Generationen auf – für die Aufgaben, die sonst Skripte mit `robocopy` und
`forfiles … del` in der Aufgabenplanung erledigen. Das Plugin hat **kein Programm**: Es besteht nur aus
[zusammengesetzten Actions](https://github.com/runnelhq/runnel/blob/main/docs/dev/PLUGINS.md#zusammengesetzte-actions)
in YAML und einem Skript; im Editor lässt sich jeder Schritt nachlesen.

| | |
|---|---|
| Namensraum | `backup` |
| Actions | `backup.folder`, `backup.sqlserver`, `backup.rotate`, `backup.check-age`, `backup.verify`, `backup.offsite`, `backup.check-space` |
| Runnel | ab 1.2 (`requires: ">=1.2"`) |
| Lizenz | MIT |

**Stand:** v0.1.0. Geplant: Prüfsummen ([Issues](https://github.com/runnelhq/plugin-backup/issues)).

## Installieren

Das Plugin ist der Ordner `backup/` mit der Datei `backup.plugin.yaml`. Er gehört in ein Runnel-Projekt, Vorschlag
`plugins/backup/`. Beispiel unter Windows mit dem Projekt `D:\flows`:

1. Von den [Releases](https://github.com/runnelhq/plugin-backup/releases) `runnel-plugin-backup_<version>.zip` und
   `SHA256SUMS` laden und vergleichen: `Get-FileHash .\runnel-plugin-backup_0.1.0.zip -Algorithm SHA256`. Es gibt nur
   ein Archiv für alle Systeme, weil kein Programm darin ist.
   Wer mehr Sicherheit will, prüft zusätzlich die Herkunft mit der GitHub-CLI:
   `gh attestation verify runnel-plugin-backup_0.1.0.zip --repo runnelhq/plugin-backup`. Eine SBOM gibt es nicht: Das
   Plugin hat keine Abhängigkeiten, nur eigene YAML-Dateien und ein Skript.
2. Nach `D:\flows\plugins\` entpacken, sodass `D:\flows\plugins\backup\backup.plugin.yaml` entsteht. Daneben liegen
   `README.md` (diese Anleitung, im Editor lesbar) und `LICENSE`.
3. Freigeben: `runnel plugins trust D:\flows` (für den Windows-Dienst zusätzlich `--service` in einer Konsole „als
   Administrator“).

Bei der Freigabe zeigt Runnel, was die Bausteine nutzen:

```text
Plugin backup 0.1.0 (namespace backup)
  program: – (composite actions only)
  uses:    archive.create (!), archive.extract (!), backup.select, core.check, core.log, core.script (!), core.start, db.execute, file.delete (!), file.list (!), file.mkdir (!), system.disk, transfer.delete, transfer.list, transfer.mkdir, transfer.upload
  hosts:   host from the caller
  (!) runs programs or code or works with files
```

Das Plugin arbeitet mit Dateien und löscht Sicherungen. Mit einem Server spricht es nur über eine Connection, die der
Workflow übergibt (`backup.sqlserver`, `backup.offsite` und mit `connection` auch `backup.check-age`); feste Adressen
hat es nicht („host from the caller“). Jede Änderung im Ordner hebt die
Freigabe auf.

## Bausteine

### `backup.folder` – Ordner sichern

Packt einen Ordner oder Dateien in ein Archiv `<prefix>-yyyyMMdd-HHmmss.zip` (bzw. `.tar.gz`) im Zielordner; die Zeit
ist die lokale Zeit des Laufs.

| Feld | | |
|---|---|---|
| `source` | Pflicht | Ordner oder Dateien, relativ zum Projektordner oder absolut; Platzhalter im Namen, z. B. `data/*.csv` |
| `target` | Pflicht | Ordner für die Sicherungen; wird angelegt |
| `prefix` | `backup` | Anfang des Namens: Buchstaben, Ziffern, `_`, `.` und `-` |
| `format` | `zip` | `zip` oder `tar.gz` |

Output: `path`, `name`, `size`, `count`.

### `backup.sqlserver` – SQL-Server-Datenbank sichern

Sichert eine Datenbank mit `BACKUP DATABASE … WITH CHECKSUM` in `<prefix>-yyyyMMdd-HHmmss.bak` und prüft die Datei
danach mit `RESTORE VERIFYONLY`. Das ersetzt die Wartungspläne, die SQL Server Express mangels SQL Server Agent nicht hat.

| Feld | | |
|---|---|---|
| `connection` | Pflicht | Connection vom Typ `sqlserver`; der Login braucht das Recht zu sichern (`db_backupoperator` oder `sysadmin`) |
| `database` | Pflicht | Name der Datenbank |
| `folder` | Pflicht | Ordner **auf dem Rechner des SQL Servers**, beschreibbar für dessen Dienstkonto, z. B. `D:\Backup\SQL` oder `\\nas\backup\sql` |
| `prefix` | Name der Datenbank | Anfang des Dateinamens: Buchstaben, Ziffern, `_`, `.` und `-` |
| `copyOnly` | `false` | Sicherung „nur kopieren“, lässt die Kette der differenziellen und Protokollsicherungen unberührt |
| `compression` | `false` | komprimieren; nicht in SQL Server Express |
| `verify` | `true` | Datei danach mit `RESTORE VERIFYONLY` prüfen |

Output: `path` (auf dem Rechner des SQL Servers), `name`.

- **Die Datei schreibt SQL Server selbst,** nicht Runnel. Läuft Runnel auf einem anderen Rechner, ist eine Freigabe
  (`\\nas\backup\sql`) am einfachsten: SQL Server schreibt dorthin, und `backup.rotate` räumt denselben Ordner auf.
- **Zeit:** Große Datenbanken brauchen `timeout` am Schritt, z. B. `timeout: 3h`; es gilt für Sicherung und Prüfung
  zusammen.
- Datenbank und Pfad gehen als Parameter ins SQL, nie als Text.

```yaml
  - id: erp
    type: backup.sqlserver
    timeout: 2h
    with:
      connection: erp-db
      database: ERP
      folder: \\nas\backup\sql
  - id: rotate
    type: backup.rotate
    with:
      folder: \\nas\backup\sql
      prefix: ERP
```

### `backup.rotate` – alte Sicherungen löschen

Behält Generationen und löscht den Rest. Eine Sicherung bleibt, wenn **eine** der Regeln sie behält:

| Feld | Standard | Behält |
|---|---|---|
| `keepLast` | 0 | die neuesten n Sicherungen |
| `daily` | 7 | die neueste Sicherung jedes der letzten n Tage, an denen es eine gibt |
| `weekly` | 4 | … jeder der letzten n Wochen (ISO-Wochen, ab Montag) |
| `monthly` | 12 | … jedes der letzten n Monate |
| `yearly` | 0 | … jedes der letzten n Jahre |
| `dryRun` | `false` | `true`: nur melden, nichts löschen |

Dazu `folder` (Pflicht) und `prefix` (Standard `backup`, wie bei `backup.folder`). Output: `kept`, `removed`
(mit `dryRun` die, die gelöscht würden), `ignored`.

- **Nur eigene Dateien:** Berücksichtigt werden nur Namen nach dem Muster `<prefix>-yyyyMMdd-HHmmss.<endung>` und die
  zugehörige `.sha256`. Alles andere im Ordner bleibt unberührt und steht unter `ignored`.
- **Die neueste Sicherung bleibt immer**, auch wenn alle Werte 0 sind.
- **Die Zeit kommt aus dem Namen,** nicht aus dem Änderungsdatum der Datei; Kopieren oder Hochladen ändert also nichts.
- Tage, Wochen oder Monate ohne Sicherung zählen nicht: `daily: 7` behält immer sieben Tage mit Sicherung.

**Beispiel:** jede Nacht eine Sicherung, `daily: 7`, `weekly: 4`, `monthly: 12` → etwa 20 Sicherungen: die letzten
sieben Tage, dazu der letzte Tag der zwei bis drei Wochen davor, die die Tage noch nicht abdecken, und der letzte Tag
der elf Monate davor.

### `backup.check-age` – fehlende Sicherungen bemerken

Schlägt fehl, wenn die neueste Sicherung in einem Ordner älter ist als `maxAge` oder es keine gibt. Gedacht für einen
Workflow am Morgen, dessen Fehler-Workflow (`settings.onError`) eine Mail schickt – so fällt eine ausgefallene
Sicherung auf, bevor man sie braucht.

| Feld | | |
|---|---|---|
| `folder` | Pflicht | Ordner mit den Sicherungen |
| `prefix` | `backup` | wie bei `backup.folder` bzw. `backup.sqlserver` |
| `maxAge` | `26h` | höchstes Alter der neuesten Sicherung, z. B. `26h` bei einer Sicherung jede Nacht, `8d` bei einer je Woche; Einheiten `d`, `h`, `m`, `s` |

Output: `newest`, `time`, `age` (z. B. `5h12m`). Die Meldung nennt die Sicherung und ihr Alter:
`the newest backup with prefix "data" in backups, data-20261214-020000.zip, is 2d5h old; at most 1d2h is allowed`.
Die Zeit kommt aus dem Namen; ein Wechsel zwischen Sommer- und Winterzeit zählt in echten Stunden.

Mit `connection` (SFTP, FTPS, FTP, Windows-Freigabe über SMB, WebDAV, S3, SharePoint, OneDrive oder ein Ordner über
`local`) prüft der Baustein einen Ordner auf einem Server, z. B. den
von `backup.offsite`.

### `backup.check-space` – Platz vor der Sicherung prüfen

Schlägt fehl, wenn im Ordner der Sicherungen weniger Platz frei ist als `minFree` oder `minPercentFree`. Vor
`backup.folder` oder `backup.sqlserver` gesetzt, bricht der Lauf früh mit klarer Meldung ab, statt mitten im Schreiben
an einem vollen Laufwerk zu scheitern. Gemessen wird mit `system.disk` der Platz, der dem Konto des Laufs zur
Verfügung steht.

| Feld | | |
|---|---|---|
| `folder` | Pflicht | Ordner, Laufwerk oder Freigabe der Sicherungen, wird bei Bedarf angelegt, z. B. `D:\backup` oder `\\nas\backup` |
| `minFree` | leer | mindestens frei, z. B. `20GB` oder `500MB`; Einheiten `B`, `KB`, `MB`, `GB`, `TB` zur Basis 1024 |
| `minPercentFree` | 0 | mindestens frei in Prozent der Größe |

Mindestens eine der beiden Grenzen ist nötig. Output: `free`, `total` (Bytes), `percentFree`. Die Meldung nennt beides:
`only 3.2 GB (4.1 %) free in D:\backup; at least 20 GB are needed`. Für `backup.sqlserver` hilft der Baustein nur,
wenn Runnel den Zielordner selbst erreicht, z. B. als Freigabe – geprüft wird der Platz aus Sicht von Runnel.

### `backup.verify` – Sicherung probeweise entpacken

Entpackt eine Sicherung von `backup.folder` (`.zip`, `.tar.gz`, `.tgz`, `.tar`) in einen Unterordner
`<name>.verify` von `workFolder`, zählt die Dateien und löscht den Unterordner wieder – auch, wenn das Entpacken
scheitert. Andere Dateien in `workFolder` bleiben unberührt. Schlägt fehl, wenn die Sicherung beschädigt ist.
Für `.bak` von SQL Server prüft `backup.sqlserver` selbst (`verify`, `RESTORE VERIFYONLY`).

| Feld | | |
|---|---|---|
| `path` | Pflicht | die Sicherung, z. B. `{{ results.backup.output.path }}` |
| `workFolder` | Pflicht | Ordner mit Platz für die entpackte Sicherung |

Output: `name`, `files` (Anzahl der Dateien). Grenzen: höchstens 100 GB entpackt und 1.000.000 Einträge.

### `backup.offsite` – Sicherung auf einen Server kopieren

Lädt eine Sicherung über eine Connection des Aufrufers hoch (SFTP, FTPS, FTP, Windows-Freigabe über SMB, WebDAV wie Nextcloud, S3-Bucket,
SharePoint oder OneDrive über `m365`, oder ein Ordner über `local`),
vergleicht die Größe auf dem Server mit der lokalen und räumt dort nach denselben Regeln auf wie `backup.rotate`. Der
Präfix kommt aus dem Namen der Sicherung; auf dem Server löscht der Baustein nur Dateien dieses Musters (und ihre
`.sha256`), die neueste bleibt immer. Eine Sicherung, die es auf dem Server schon gibt, wird nicht ersetzt.

| Feld | | |
|---|---|---|
| `path` | Pflicht | die Sicherung, z. B. `{{ results.backup.output.path }}`; Name `<prefix>-yyyyMMdd-HHmmss.<endung>` |
| `connection` | Pflicht | Connection des Servers (`sftp`, `ftps`, `ftp`, `smb`, `webdav`, `s3`, `m365`, `local`) |
| `folder` | Pflicht | Ordner auf dem Server mit `/`, wird bei Bedarf angelegt |
| `rotate` | `true` | `false`: nur hochladen, nichts löschen |
| `keepLast`, `daily`, `weekly`, `monthly`, `yearly` | 0, 7, 4, 12, 0 | wie bei `backup.rotate`, für den Server |

Output: `path` (auf dem Server), `size`, `kept`, `removed`. Zugangsdaten stehen nur in der Connection
(`${secret:…}`); `runnel plugins` zeigt dafür „host from the caller“.

**Ohne Server entwickeln:** Eine Connection vom Typ `local` (Runnel 1.2) ist ein Ordner, den Runnel wie einen Server
behandelt. Ein Workflow mit `backup.offsite` läuft damit in der Entwicklung gegen einen Ordner; für die Produktion
bekommt die Connection gleichen Namens den Typ `sftp`, `smb` oder `s3`, oder eine Variable je Environment wählt die
Connection. Anmeldung, Rechte und Eigenheiten eines Servers bildet `local` nicht nach – vor der Produktion einmal gegen
den echten Server laufen lassen.

## Beispiel

[`example/workflows/nightly.workflow.yaml`](example/workflows/nightly.workflow.yaml) prüft den freien Platz, sichert `data/` nach `backups/`, kopiert
die Sicherung über die Connection `offsite` (im Beispiel ein Ordner über `local`) und räumt danach auf, aber nur, wenn
sich die neue Sicherung entpacken lässt:

```yaml
actions:
  - id: start
    type: core.start
  - id: space
    type: backup.check-space
    with:
      folder: backups
      minFree: 100MB
  - id: backup
    type: backup.folder
    with:
      source: data
      target: backups
      prefix: data
  - id: verify
    type: backup.verify
    with:
      path: "{{ results.backup.output.path }}"
      workFolder: temp
  - id: offsite
    type: backup.offsite
    with:
      path: "{{ results.backup.output.path }}"
      connection: offsite
      folder: data/
  - id: rotate
    type: backup.rotate
    with:
      folder: backups
      prefix: data
```

[`example/workflows/morning.workflow.yaml`](example/workflows/morning.workflow.yaml) prüft am Morgen mit
`backup.check-age`, ob die Sicherung der Nacht da ist.

Mit einem Trigger vom Typ `cron` (`schedule: "0 2 * * *"`) läuft das unter `runnel serve` jede Nacht, im Windows-Dienst auch ohne angemeldeten
Benutzer.

## Entwickeln

```bash
make test                                # Regeln der Aufbewahrung (node --test)
make check RUNNEL_BIN=$(ci/get-runnel.sh 1.2.0)         # mit echtem Runnel
make check-sqlserver RUNNEL_BIN=…        # backup.sqlserver gegen SQL Server im Container (Docker)
make check-transfer RUNNEL_BIN=…         # backup.offsite gegen SFTP, S3, WebDAV und SMB in Containern (Docker)
make dist                                # Release-Archiv
```

Regeln für Beiträge: [AGENTS.md](AGENTS.md). Der Ordner `backup/` ist das Plugin selbst; alles andere im Repository
(Tests, Beispiel, CI) gehört nicht ins Archiv und nicht in den Hash der Freigabe. Makefile und Skripte lesen den Namen
aus `backup/backup.plugin.yaml`; das Repository taugt so als Vorbild für weitere Plugins ohne Programm.
