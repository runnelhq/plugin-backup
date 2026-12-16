# plugin-backup – Sicherung und Aufbewahrung für Runnel

Offizielles [Runnel](https://github.com/runnelhq/runnel)-Plugin: sichert Ordner mit Datum und Uhrzeit im Namen und
räumt alte Sicherungen nach Generationen auf – für die Aufgaben, die sonst Skripte mit `robocopy` und
`forfiles … del` in der Aufgabenplanung erledigen. Das Plugin hat **kein Programm**: Es besteht nur aus
[zusammengesetzten Actions](https://github.com/runnelhq/runnel/blob/main/docs/dev/PLUGINS.md#zusammengesetzte-actions)
in YAML und einem Skript; im Editor lässt sich jeder Schritt nachlesen.

| | |
|---|---|
| Namensraum | `backup` |
| Actions | `backup.folder`, `backup.rotate` |
| Runnel | ab 1.1 (`requires: ">=1.1"`; Plugins ohne Programm) |
| Lizenz | MIT |

**Stand:** v0.1.0 in Arbeit (lokale Ordner). Geplant: SQL Server sichern, Prüfsummen und Probe-Entpacken, auf einen
Server auslagern, Alter der neuesten Sicherung überwachen ([Issues](https://github.com/runnelhq/plugin-backup/issues)).

## Installieren

Das Plugin ist der Ordner `backup/` mit der Datei `backup.plugin.yaml`. Er gehört in ein Runnel-Projekt, Vorschlag
`plugins/backup/`. Beispiel unter Windows mit dem Projekt `D:\flows`:

1. Von den [Releases](https://github.com/runnelhq/plugin-backup/releases) `runnel-plugin-backup_<version>.zip` und
   `SHA256SUMS` laden und vergleichen: `Get-FileHash .\runnel-plugin-backup_0.1.0.zip -Algorithm SHA256`. Es gibt nur
   ein Archiv für alle Systeme, weil kein Programm darin ist.
   Wer mehr Sicherheit will, prüft zusätzlich die Herkunft mit der GitHub-CLI:
   `gh attestation verify runnel-plugin-backup_0.1.0.zip --repo runnelhq/plugin-backup`. Eine SBOM gibt es nicht: Das
   Plugin hat keine Abhängigkeiten, nur eigene YAML-Dateien und ein Skript.
2. Nach `D:\flows\plugins\` entpacken, sodass `D:\flows\plugins\backup\backup.plugin.yaml` entsteht.
3. Freigeben: `runnel plugins trust D:\flows` (für den Windows-Dienst zusätzlich `--service` in einer Konsole „als
   Administrator“).

Vor der Freigabe zeigt Runnel, was die Bausteine nutzen:

```text
Composite actions of backup (read from their files):
  uses:    archive.create (!), backup.select, core.log, core.script (!), core.start, file.delete (!), file.list (!), file.mkdir (!)
  hosts:   none
  (!) runs programs or code or works with files
```

Das Plugin arbeitet mit Dateien und löscht Sicherungen; es spricht mit keinem Server. Jede Änderung im Ordner hebt die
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

## Beispiel

[`example/workflows/nightly.workflow.yaml`](example/workflows/nightly.workflow.yaml) sichert `data/` nach `backups/` und
räumt danach auf:

```yaml
actions:
  - id: start
    type: core.start
  - id: backup
    type: backup.folder
    with:
      source: data
      target: backups
      prefix: data
  - id: rotate
    type: backup.rotate
    with:
      folder: backups
      prefix: data
```

Mit einem Trigger vom Typ `cron` (`schedule: "0 2 * * *"`) läuft das unter `runnel serve` jede Nacht, im Windows-Dienst auch ohne angemeldeten
Benutzer.

## Entwickeln

```bash
make test                                # Regeln der Aufbewahrung (node --test)
make check RUNNEL_BIN=$(ci/get-runnel.sh 1.1.0-alpha.2)   # mit echtem Runnel
make dist                                # Release-Archiv
```

Regeln für Beiträge: [AGENTS.md](AGENTS.md). Der Ordner `backup/` ist das Plugin selbst; alles andere im Repository
(Tests, Beispiel, CI) gehört nicht ins Archiv und nicht in den Hash der Freigabe. Makefile und Skripte lesen den Namen
aus `backup/backup.plugin.yaml`; das Repository taugt so als Vorbild für weitere Plugins ohne Programm.
