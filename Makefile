# Runnel-Plugin "backup" (nur zusammengesetzte Actions, ohne Programm).
# Ziele: make test | check | dist
VERSION    := $(shell sed -n 's/^version: *\([^ #]*\).*/\1/p' backup/backup.plugin.yaml)
# Runnel für die Prüfung mit echtem Runnel, z. B. RUNNEL_BIN=../runnel/bin/runnel
RUNNEL_BIN ?= runnel

.PHONY: test check dist clean

## test: Regeln der Aufbewahrung (backup/scripts/select.js) mit Node testen
test:
	node --test test/*.test.js

## check: Plugin in einem Beispielprojekt freigeben, prüfen und ausführen (braucht Runnel)
check:
	RUNNEL=$(RUNNEL_BIN) bash ci/check.sh

## dist: Archiv runnel-plugin-backup_<version>.zip mit dem Ordner backup/ und SHA256SUMS
dist:
	rm -rf dist && mkdir -p dist/stage
	cp -R backup dist/stage/backup
	cp LICENSE dist/stage/backup/
	cd dist/stage && zip -qrX ../runnel-plugin-backup_$(VERSION).zip backup
	rm -rf dist/stage
	cd dist && sha256sum runnel-plugin-backup_$(VERSION).zip > SHA256SUMS
	@cat dist/SHA256SUMS

clean:
	rm -rf dist bin
