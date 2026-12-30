# Runnel-Plugin ohne Programm (nur zusammengesetzte Actions). Name und Version kommen aus
# der einzigen Datei <name>/<name>.plugin.yaml (ci/plugin-name.sh).
# Ziele: make test | check | check-sqlserver | check-transfer | dist
NAME       := $(shell bash ci/plugin-name.sh)
VERSION    := $(shell sed -n 's/^version: *\([^ #]*\).*/\1/p' $(NAME)/$(NAME).plugin.yaml)
ARCHIVE    := runnel-plugin-$(NAME)_$(VERSION).zip
# Runnel für die Prüfung mit echtem Runnel, z. B. RUNNEL_BIN=../runnel/bin/runnel
RUNNEL_BIN ?= runnel

.PHONY: test check check-sqlserver check-transfer dist clean

## test: Skripte des Plugins mit Node testen
test:
	node --test test/*.test.js

## check: Plugin in einem Beispielprojekt freigeben, prüfen und ausführen (braucht Runnel)
check:
	RUNNEL=$(RUNNEL_BIN) bash ci/check.sh

## check-sqlserver: backup.sqlserver gegen SQL Server im Container (Docker, Linux)
check-sqlserver:
	RUNNEL=$(RUNNEL_BIN) bash ci/check-sqlserver.sh

## check-transfer: backup.offsite und backup.check-age gegen SFTP, S3, WebDAV und SMB in Containern (Docker, Linux);
## einzelne Server mit TARGETS="sftp smb"
check-transfer:
	RUNNEL=$(RUNNEL_BIN) bash ci/check-transfer.sh $(TARGETS)

## dist: Archiv runnel-plugin-<name>_<version>.zip mit dem Ordner <name>/ und SHA256SUMS;
## prüft, dass nur der Plugin-Ordner mit Plugin-Datei, README und LICENSE darin ist
dist:
	@test -n "$(NAME)" -a -n "$(VERSION)" || (echo "no plugin name or version" && exit 1)
	rm -rf dist && mkdir -p dist/stage
	cp -R $(NAME) dist/stage/$(NAME)
	cp README.md LICENSE dist/stage/$(NAME)/
	cd dist/stage && zip -qrX ../$(ARCHIVE) $(NAME)
	rm -rf dist/stage
	unzip -Z1 dist/$(ARCHIVE) > dist/files.txt
	@! grep -v '^$(NAME)/' dist/files.txt || (echo "files outside $(NAME)/ in the archive" && exit 1)
	@grep -qx '$(NAME)/$(NAME).plugin.yaml' dist/files.txt && grep -qx '$(NAME)/LICENSE' dist/files.txt \
	  && grep -qx '$(NAME)/README.md' dist/files.txt
	rm dist/files.txt
	cd dist && sha256sum $(ARCHIVE) > SHA256SUMS
	@cat dist/SHA256SUMS

clean:
	rm -rf dist bin
