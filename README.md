# Automatische Git Backups zu einem Offsite Server

*Basierend auf dem Blog-Post: [Automatische Git Backups zu einem Offsite Server](https://blog.admin-intelligence.de/automatische-git-backups-zu-einem-offsite-server/)*

Als zusätzliches Sicherheitsnetz für Git-Projekte wurde dieses erweiterte Bash-Skript entwickelt, das in regelmäßigen Abständen alle Projekte von einem GitLab-Server abruft und lokal speichert.

## Funktionsweise

Unsere bisherige Lösung bestand darin, jedes einzelne Projekt im Crontab zu registrieren, welche dann täglich mittels 'git clone' aktualisiert wurden. Dabei sind leider einige Projekte durch das Raster gefallen.

Um die manuelle Arbeit zu eliminieren und solche Fehler in Zukunft zu verhindern, setzen wir einen API-Endpunkt ein, der alle Projekte abruft. Danach können wir diese durch einen iterativen Prozess klonen.

Das Skript bietet folgende Funktionen:
- Automatisches Abrufen aller GitLab-Repositories über die API mit Pagination
- Klonen neuer Repositories und Pull-Updates für bestehende
- Intelligentes Branch-Management mit Default-Branch-Checkout und Fallback-Strategien
- Zwei separate Logging-Systeme (Runtime + detaillierte Git-Operationen)
- Robuste Fehlerbehandlung mit Root-User-Schutz und API-Validierung
- Temporäre Dateien-Management mit automatischer Bereinigung
- Fast-forward Pull mit Fallback auf reguläre Merge-Strategien

## Disclaimer

Wir nutzen GitLab als unsere Plattform. Allerdings bieten auch andere Dienste wie Bitbucket, GitHub etc. vergleichbare APIs an, die in diesem Kontext verwendet werden können. Das Skript muss entsprechend angepasst werden, um mit diesen anderen Plattformen kompatibel zu sein.

- [Bitbucket REST API Documentation](https://developer.atlassian.com/bitbucket/api/2/reference/)
- [GitHub REST API Documentation](https://docs.github.com/en/rest/)

## Voraussetzungen

- Bash (Version 4.0 oder höher)
- Git
- curl
- jq (JSON-Parser)

```bash
# Ubuntu/Debian
sudo apt-get install git curl jq

# CentOS/RHEL/Fedora  
sudo yum install git curl jq

# macOS (mit Homebrew)
brew install git curl jq
```

## Installation

```bash
git clone <repository-url>
cd gitclone
chmod +x gitclone.sh
```

## Impersonation Token erstellen

Zuerst navigieren wir zum Administrationsbereich und erstellen dort einen Benutzer speziell für Git-Clone-Aufgaben.

Nachdem der Benutzer angelegt wurde, hinterlegen wir den SSH-Schlüssel dieses Benutzers, um später per SSH pullen zu können. Anschließend erstellen wir ein Impersonation-Token:

1. Navigieren Sie zu **GitLab → Benutzereinstellungen → Access Tokens**
2. Erstellen Sie einen neuen Token mit folgenden Berechtigungen:
   - `read_api`
   - `read_repository`
3. Kopieren Sie den Token für die Konfiguration

## Konfiguration

Erstellen Sie eine `.env`-Datei im Projektverzeichnis:

```bash
# GitLab API Endpoint (ohne abschließenden Slash)
GITLAB_API=https://gitlab.com/api/v4

# GitLab Private Token  
PRIVATE_TOKEN=glpat-xxxxxxxxxxxxxxxxxxxx
```

**Wichtig:** Das Skript erwartet diese exakten Variablennamen und validiert deren Existenz beim Start.

## Verwendung

```bash
./gitclone.sh
```

Das Skript kann auch als spezifischer Benutzer ausgeführt werden:

```bash
su gitclone -c 'bash ./gitclone.sh'
```

### Automatisierung mit Cron

```bash
crontab -e

# Täglich um 3:00 Uhr ausführen
0 3 * * * cd /pfad/zum/gitclone && ./gitclone.sh
```

## Projektstruktur

```
gitclone/
├── gitclone.sh           # Hauptskript
├── .env                  # Konfigurationsdatei (nicht versioniert)
├── gitclone.log          # Detaillierte Git-Operations-Logs
├── runtime.log           # Kompakte Runtime-Übersicht
├── response.json.XXXXXX  # Temporäre API-Response-Datei (wird automatisch gelöscht)
└── repositories/         # Geklonte Repositories (wird automatisch erstellt)
    ├── gruppe_projekt1/
    ├── gruppe_projekt2/
    └── ...
```

**Repository-Namenskonvention:** `path_with_namespace` wird zu Filesystem-kompatiblen Namen konvertiert (z.B. `gruppe/projekt` → `gruppe_projekt`).

## Logging

Das Skript erstellt zwei separate Log-Dateien:

**Runtime Log (`runtime.log`)**
- Kompakte Übersicht mit Zeitstempeln
- Wird bei jedem Start überschrieben
- Ideal für Monitoring und schnelle Statusprüfung

**Git Operations Log (`gitclone.log`)**  
- Detaillierte Git-Command-Ausgaben mit vollständigen Fehlermeldungen
- Wird bei jedem Start überschrieben
- Enthält komplette Trace-Informationen für Debugging

Beispiel Runtime-Log:
```
[2025-10-06 15:30:15] Script started.
[2025-10-06 15:30:16] Fetching repositories from GitLab...
[2025-10-06 15:30:17] Fetching page 1 from GitLab API (up to 100 projects per page)...
[2025-10-06 15:30:18] Processing: gruppe/awesome-project (local: gruppe_awesome-project)...
[2025-10-06 15:30:19] Successfully cloned gruppe/awesome-project to ./repositories/gruppe_awesome-project.
```

## Erweiterte Konfiguration

### Anpassbare Variablen (im Skript)

```bash
# Konfigurierbare Konstanten:
readonly API_PER_PAGE=100              # Max. Repositories pro API-Request (GitLab-Limit)
readonly LOGFILE="./gitclone.log"      # Detaillierte Git-Operations
readonly RUNTIME_LOGFILE="./runtime.log" # Kompakte Runtime-Übersicht  
readonly REPO_FOLDER="./repositories"   # Zielverzeichnis für Repositories
```

### Self-Hosted GitLab

```bash
# .env für On-Premise Installation
GITLAB_API=https://ihre-gitlab-instanz.com/api/v4
PRIVATE_TOKEN=ihr-access-token
```

**API-Parameter:** Das Skript verwendet `membership=false&simple=true` für optimale Performance.

## Fehlerbehandlung

### Häufige Probleme

**API-Authentifizierungsfehler**
```
ERROR: Failed to fetch projects from GitLab API
```
Überprüfen Sie Access Token und API-Endpoint in der `.env`-Datei.

**Root-User-Problem** 
```
ERROR: This script should not be run as root
```
Skript als normaler Benutzer ausführen.

**SSH-Authentifizierung**
```
ERROR: Cloning repository failed
```
SSH-Keys konfigurieren:
```bash
ssh-keygen -t ed25519 -C "ihre-email@example.com"
cat ~/.ssh/id_ed25519.pub
# Öffentlichen Schlüssel zu GitLab hinzufügen
```

## Performance-Tipps

Für große Repository-Mengen:

- **Shallow Clones** für reine Backups: `--depth 1`
- **Selektive Synchronisation** für spezifische Gruppen
- **Parallele Verarbeitung** mit GNU Parallel

Beispiel Shallow Clone:
```bash
# Im Skript anpassen:
git clone --depth 1 "$git_url" "$repo_path"
```

## Abschließende Gedanken

Das Impersonation Token ist nur maximal ein Jahr gültig. Hier ist es notwendig sich eine Erinnerung zu stellen, damit man es rechtzeitig austauschen kann.

### Sicherheitshinweise

- `.env`-Datei nie in Versionskontrolle committen
- Access Tokens regelmäßig erneuern
- Nur notwendige Token-Berechtigungen verwenden

---

## Benötigen Sie Hilfe?

Nehmen Sie Kontakt auf, wir helfen Ihnen gerne:

**ADMIN INTELLIGENCE GmbH**  
Telefon: +49 731 388 62810

Unsere Servicezeiten:  
Montag bis Freitag von 08:30 Uhr – 17:30 Uhr

**Autor:** Julian Billinger - Projektleiter Entwicklung, Lead Dev

## Lizenz

Dieses Projekt steht unter der MIT-Lizenz. Siehe [LICENSE](LICENSE) für Details.

---

*© 2025 ADMIN INTELLIGENCE GmbH*