# homelab-as-code

Documentación real de mi homelab (mini PC GEEKOM IT12, Ubuntu Server,
Docker), con **Terraform gestionando de verdad** al menos una parte de la
infraestructura — no un montaje de demostración, sino la migración
(`terraform import`) de un servicio que ya estaba corriendo en producción.

Esto no es un tutorial ni un despliegue de juguete: son los
`docker-compose.yml` reales de 19 servicios (secretos fuera, vía `.env`),
y **5 incidentes reales que ocurrí y resolví**, documentados como
post-mortems — incluido uno que ocurrió *mientras construía este mismo
repositorio*.

## Arquitectura

Dos diagramas en vez de uno: el primer intento metía todo junto y acababa
con líneas cruzando el ancho entero del dibujo para conectar cosas que no
tenían relación directa. Separar "el homelab en sí" de "el pipeline
gestionado con Terraform" se lee mucho más claro.

### El homelab (18 servicios, docker-compose)

```mermaid
flowchart LR
    subgraph Red["Acceso / red"]
        AdGuard[AdGuard Home - DNS]
        NPM[Nginx Proxy Manager]
        Tailscale
    end

    subgraph Media["Media"]
        Jellyfin
        Bazarr
        Tdarr
        Sonarr --> Prowlarr
        Radarr --> Prowlarr
        Sonarr --> qBittorrent
        Radarr --> qBittorrent
        Prowlarr --> FlareSolverr
        qBittorrent -->|network_mode: container:gluetun| Gluetun
    end

    subgraph Infra["Infraestructura / dominótica"]
        HomeAssistant[Home Assistant]
        Vaultwarden
        Homepage
        UptimeKuma[Uptime Kuma]
        Netdata
        Scrutiny
    end

    AdGuard -.->|DNS .home| NPM
    NPM --> Jellyfin
    NPM --> HomeAssistant
    NPM --> Vaultwarden
```

### El pipeline AEMET (el único gestionado con Terraform)

```mermaid
flowchart LR
    AEMET[AEMET OpenData] -->|extract| Pipeline[aemet-pipeline]
    GH[GitHub Actions] -->|scheduled-run.yml, cada 3h, SQLite efímero| Pipeline

    subgraph TF["Gestionado con Terraform"]
        Ofelia[Ofelia - cron Docker] -->|job-run cada 3h| Pipeline
        Pipeline --> Postgres[(Postgres)]
        Metabase --> Postgres
    end
```

## Los 19 servicios

| Servicio | Rol | Gestión |
|---|---|---|
| [Jellyfin](compose/jellyfin/) | Media server, transcoding HW (VAAPI) | docker-compose |
| [Sonarr](compose/sonarr/) / [Radarr](compose/radarr/) | Automatización de series/películas | docker-compose |
| [Prowlarr](compose/prowlarr/) | Gestor central de indexadores | docker-compose |
| [Bazarr](compose/bazarr/) | Subtítulos automáticos | docker-compose |
| [FlareSolverr](compose/flaresolverr/) | Bypass de Cloudflare para indexadores | docker-compose |
| [qBittorrent](compose/qbittorrent/) | Cliente de descarga (por VPN) | docker-compose |
| [Gluetun](compose/gluetun/) | Gateway VPN (WireGuard/ProtonVPN) | docker-compose |
| [Tdarr](compose/tdarr/) | Recodificación HEVC por GPU | docker-compose |
| [Home Assistant](compose/homeassistant/) | Domótica + dashboard de monitorización | docker-compose |
| [Vaultwarden](compose/vaultwarden/) | Gestor de contraseñas autoalojado | docker-compose |
| [Nginx Proxy Manager](compose/npm/) | Reverse proxy, entrada única | docker-compose |
| [AdGuard Home](compose/adguard/) | DNS + ad-block | docker-compose |
| [Tailscale](compose/tailscale/) | Acceso remoto sin abrir puertos | docker-compose |
| [Homepage](compose/homepage/) | Dashboard central | docker-compose |
| [Uptime Kuma](compose/uptimekuma/) | Monitorización de disponibilidad | docker-compose |
| [Netdata](compose/netdata/) | Métricas de sistema en tiempo real | docker-compose |
| [Scrutiny](compose/scrutiny/) | Salud S.M.A.R.T. de discos | docker-compose |
| **Postgres + Ofelia + Metabase** | Almacenamiento/cron/dashboard del pipeline AEMET | **[Terraform](terraform/)** |
| [aemet-pipeline](compose/aemet-pipeline/) | Pipeline ETL (repo propio) | Terraform (imagen) |

> Los servicios marcados "reconstruido" en su `docker-compose.yml`
> (AdGuard, Home Assistant, NPM, Vaultwarden, Netdata, Scrutiny, Homepage,
> Uptime Kuma, Tailscale) se desplegaron originalmente escribiendo el
> compose directamente en el volumen de Portainer, al que no tengo acceso
> de lectura sin `sudo` — los ficheros aquí reflejan fielmente su
> configuración real (verificada por `docker inspect`), reescritos porque
> no pude copiarlos literalmente.

## Por qué Terraform solo en un servicio

Terraformar los 19 servicios de golpe habría significado arriesgar piezas
críticas (Vaultwarden, la VPN, Home Assistant) por una demostración de
portfolio. En vez de eso, hice algo más honesto y más parecido a cómo
ocurre en un trabajo real: **migrar una pieza concreta ya en producción**
con `terraform import`, verificando en cada paso que no se perdían datos.
El detalle completo — incluidos los gotchas reales del provider que tocó
resolver — está en [`terraform/README.md`](terraform/README.md).

## Incidentes reales (post-mortems)

No son hipotéticos ni de curso — son cosas que pasaron de verdad en este
homelab, con su causa raíz investigada y su corrección aplicada:

1. [Bucle de descargas descontrolado en Sonarr](docs/incidents/01-sonarr-download-loop.md) — 91GB consumidos por un `autoRedownloadFailed` mal combinado con packs de anime que fallaban al importar.
2. [Sobrecalentamiento nocturno del mini PC](docs/incidents/02-jellyfin-thermal.md) — Tdarr era el sospechoso obvio; el culpable real era Jellyfin generando miniaturas por CPU en vez de GPU.
3. [401 en qBittorrent tras Nginx Proxy Manager](docs/incidents/03-qbittorrent-csrf-npm.md) — protección anti-CSRF legítima chocando con un proxy reverso, y un gotcha de expansión de variables de shell al automatizar el fix.
4. ["Acceso denegado" en Samba tras montar Tailscale](docs/incidents/04-samba-tailscale-routing.md) — un subnet router cambiando silenciosamente el origen aparente del tráfico, incluso en la misma LAN.
5. [Contraseña expuesta en texto plano por `terraform plan`](docs/incidents/05-terraform-plan-secret-leak.md) — ocurrido *durante la construcción de este mismo repositorio*; rotación inmediata y cambio de proceso (probar con valores de relleno antes que reales).

## Estructura del repo

```
compose/            # docker-compose.yml + .env.example de los 18 servicios
  <servicio>/
terraform/           # el único servicio gestionado con Terraform
  *.tf
  README.md          # decisiones de diseño y limitaciones del provider
docs/
  incidents/          # los 5 post-mortems
```

## Convenciones (aplicadas en todo el homelab)

- Un stack por servicio, cada uno en su propia carpeta.
- Variables sensibles siempre en `.env`, nunca hardcodeadas — nunca
  subidas a git.
- Contenedores nombrados explícitamente (`container_name`), para
  identificarlos fácil en Portainer/`docker ps`.
- Red Docker dedicada (`homelab`) compartida entre los servicios que
  necesitan hablar entre sí o pasar por el proxy.
- `restart: unless-stopped` en todo lo que deba sobrevivir a un reinicio
  del host.
- Todo lo expuesto hacia fuera pasa por Nginx Proxy Manager — no se
  publican puertos directamente salvo que sea imprescindible.
