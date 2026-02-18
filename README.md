# Nextcloud All-in-One

Docker-based Nextcloud installation with PostgreSQL, Redis, Collabora, Talk HPB, and Notify Push.

## Included Components

- Nextcloud 32.0.5 (Apache)
- PostgreSQL 17
- Redis 7.4
- Collabora Online (Office documents)
- Talk High Performance Backend
- Notify Push
- Cron jobs

## Automatically Installed Apps

Richdocuments, Talk, Calendar, Contacts, Mail, Deck, Notify_push, Tasks, Notes

## Quick Start

```bash
# Run as root
sudo ./install.sh
```

The script asks for the domain and automatically creates:
- `.env` with all passwords
- `credentials.txt` with access data
- Docker network and containers

## Manual Installation

1. Install Docker and Docker Compose
2. Create `.env` file (see template)
3. Create Docker network `newt_default`: `docker network create newt_default`
4. Start containers: `docker compose up -d`

## Important Commands

```bash
# Container status
docker compose ps

# View logs
docker logs nextcloud
docker compose logs -f

# OCC commands
docker exec -u www-data nextcloud php occ status
docker exec -u www-data nextcloud php occ db:add-missing-indices

# User management
docker exec -u www-data nextcloud php occ user:add --display-name='Name' username
docker exec -u www-data nextcloud php occ group:add groupname

# Update
docker compose pull
docker compose up -d
```

## Reverse Proxy Configuration

- Nextcloud: Port 80
- Collabora: Port 9980
- Talk HPB: Port 8081
- Notify Push: Port 7867 (path: /push)

Firewall: Open port 3478 TCP/UDP for TURN server.

## Uninstallation

```bash
sudo ./uninstall.sh
```

Removes all containers and volumes. Data in the storage path remains.

## Files

- `install.sh` - Installation script
- `docker-compose.yml` - Container definitions
- `hsts.conf` - Apache HSTS headers
- `opcache.ini` - PHP OPcache configuration
- `php-tuning.ini` - PHP performance tuning

## System Requirements

- Debian/Ubuntu or RHEL/Rocky/Alma Linux
- Root access
- Internet connection
