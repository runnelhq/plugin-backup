# AGENTS.md – Hinweise für KI-Agenten

Regeln für dieses Repository. Es gelten zusätzlich die Regeln von Runnel
([AGENTS.md](https://github.com/runnelhq/runnel/blob/main/AGENTS.md)) sinngemäß, für Plugins
[docs/dev/PLUGINS.md](https://github.com/runnelhq/runnel/blob/main/docs/dev/PLUGINS.md) und für zusammengesetzte Actions
[ADR 0034](https://github.com/runnelhq/runnel/blob/main/docs/adr/0034-zusammengesetzte-bausteine.md).

## Projekt

Offizielles Runnel-Plugin `backup` (P19 der
[Plugin-Roadmap](https://github.com/runnelhq/runnel/blob/main/docs/PLUGINS-ROADMAP.md#sicherung-plugin-backup)):
Ordner und Datenbanken sichern, prüfen, auslagern und nach Generationen aufräumen. **Nur zusammengesetzte Actions aus
YAML und Skripte für `core.script`, kein Programm** (`executable` fehlt in `backup.plugin.yaml`). Offene Schritte stehen
in den Issues.

## Befehle

| Zweck | Befehl |
|---|---|
| Regeln der Aufbewahrung testen | `make test` (Node 22, `node --test`) |
| Mit echtem Runnel prüfen | `make check RUNNEL_BIN=<pfad>/runnel` – Beispielprojekt mit Plugin anlegen, freigeben, `validate`, Workflows ausführen und Ergebnisse prüfen (`ci/check.sh`) |
| SQL Server prüfen | `make check-sqlserver RUNNEL_BIN=<pfad>/runnel` – startet SQL Server im Container (Docker, Linux; `DOCKER="sudo docker"` bei Bedarf), sichert eine Datenbank zweimal und rotiert (`ci/check-sqlserver.sh`, Dateien in `ci/sqlserver/`) |
| Server prüfen | `make check-transfer RUNNEL_BIN=<pfad>/runnel` – startet SFTP, S3 (versitygw), WebDAV (rclone) und SMB (Samba) in Containern (Docker, Linux; `ssh-keygen` nötig), lädt je Server eine Sicherung hoch, rotiert dort und prüft das Alter (`ci/check-transfer.sh`, Dateien in `ci/transfer/`); einzelne Server mit `TARGETS="sftp smb"` |
| Runnel-Release laden | `ci/get-runnel.sh 1.1.0` → gibt den Pfad des Programms aus (unter `bin/`) |
| Release-Archiv | `make dist` → `dist/runnel-plugin-backup_<version>.zip` und `SHA256SUMS` |
| Release | Datum in `CHANGELOG.md` setzen und `version` in `backup/backup.plugin.yaml` prüfen, dann Tag `v<version>` pushen oder „Release“ von Hand mit der Version starten; der Workflow prüft Version und CHANGELOG (`ci/release-notes.sh`), testet mit Runnel, baut das Archiv, erzeugt den Herkunftsnachweis und veröffentlicht. Eine Version mit `-` (z. B. `0.1.0-rc.1`) wird Vorabversion |

**Vor jedem Push:** `make test` und `make check` grün, bei Änderungen an `backup.sqlserver` auch `make check-sqlserver`, an `backup.offsite`, `backup.select` oder `backup.check-age` auch `make check-transfer`.

## Struktur

| Pfad | Inhalt |
|---|---|
| `backup/` | **der Plugin-Ordner**, genau so, wie er ins Projekt kommt (`plugins/backup/`); nur, was zum Plugin gehört – jede Datei geht in den Hash der Freigabe ein; `make dist` legt `README.md` und `LICENSE` dazu |
| `backup/backup.plugin.yaml` | Name, Version, Namensraum, `requires` |
| `backup/actions/` | eine Datei `<name>.action.yaml` je Baustein (`backup.<name>`); interne Helfer mit `internal: true` |
| `backup/scripts/` | JavaScript für `core.script`, als CommonJS-Modul (`module.exports`), ohne Node-APIs und ohne Uhr, damit es in Runnel und mit `node --test` gleich läuft |
| `test/` | Tests der Skripte mit `node --test` |
| `example/` | Beispielprojekt ohne Plugin-Ordner (`ci/check.sh` kopiert ihn hinein) |
| `ci/` | `check.sh` (Prüfung mit echtem Runnel), `check-sqlserver.sh` und `check-transfer.sh` (gegen Server im Container, Dateien in `ci/sqlserver/` und `ci/transfer/`), `get-runnel.sh`, `plugin-name.sh` (Name aus `<name>/<name>.plugin.yaml`), `release-notes.sh` (Abschnitt aus `CHANGELOG.md`), Workflows nur für die Prüfung (`*.workflow.yaml`, werden ins Beispielprojekt kopiert) |

## Konventionen

- **Sprache:** Texte in den Bausteinen (`label`, `description`, Meldungen, Kommentare) und im Code **englisch**;
  README, CHANGELOG, Issues, PR-Texte und Commit-Nachrichten **deutsch**.
- **Bausteine** nutzen nur Kern-Typen und Bausteine des eigenen Namensraums. Werte kommen nur über `with:`; feste Pfade
  gibt es nicht. Jeder Baustein hat `label`, `description`, Beschreibung je Feld und Output, `errors` und `example`.
- **Löschen** nur, was das Plugin selbst angelegt hat (Muster `<prefix>-yyyyMMdd-HHmmss.<endung>` und die zugehörige
  `.sha256`); die neueste Sicherung bleibt immer. Jede Änderung an `scripts/select.js` kommt mit Tests in
  `test/select.test.js`, jede neue Fähigkeit eines Bausteins mit einer Prüfung in `ci/check.sh`.
- **Links mit Ausdruck** (`when: "{{ … }}"`) folgen Runnel unabhängig von Erfolg oder Fehler des Vorgängers, und ein
  gefolgter Link gilt als Behandlung des Fehlers. Deshalb immer `result.success && …` schreiben, sonst geht ein Fehler
  verloren.
- **Werte für `params` von `db.execute`** sind Text: Boolean und Zahlen umwandeln (`{{ x ? 'true' : 'false' }}`).
- **Zeiten** stehen im Namen der Sicherung (lokale Zeit des Laufs); die Regeln lesen sie aus dem Namen, nicht aus
  `modified`.
- **Version** in `backup/backup.plugin.yaml` (SemVer, passt zum Tag); `requires` und `RUNNEL_VERSION` in
  `.github/workflows/ci.yml` gemeinsam anheben. Für Anwender sichtbare Änderungen in `CHANGELOG.md` unter
  „unveröffentlicht“.
- **Name des Plugins** steht nur im Plugin-Ordner (`backup/`, wie das Plugin; Runnel verlangt das). Makefile und
  `ci/check.sh` lesen ihn über `ci/plugin-name.sh`; dort keinen Namen fest eintragen. Für ein neues Plugin ohne
  Programm genügt es, den Ordner und seinen Inhalt zu ersetzen.
- **Zeilenenden** LF (`.gitattributes`), damit der Hash der Freigabe auf jedem System gleich ist.

## Arbeitsweise

- Ein Schritt = ein Issue = ein PR. Commit-Nachrichten und PR-Titel deutsch: `<Art oder Nr.>: <Inhalt>`, z. B.
  `P81: backup.sqlserver`, `Fix: …`, `Q-Doku: …`.
- Fehlt im Kern etwas, das ein Baustein braucht: Issue in `runnelhq/runnel`, nicht im Plugin umgehen.
- Nicht tun: Tests abschwächen, um die CI grün zu bekommen; Programme oder Abhängigkeiten ins Plugin aufnehmen ohne
  Absprache (das Plugin ist der Pilot für Plugins ohne Programm).
