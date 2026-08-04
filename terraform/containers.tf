resource "docker_container" "postgres" {
  name = "aemet-postgres"

  # Nombre de tag directo, no docker_image.postgres.image_id: el provider
  # no soporta "import" de docker_image (ver README), así que enlazar el
  # contenedor a un recurso sin importar fuerza su recreación en cada
  # plan mientras ese id sea "known after apply". El recurso docker_image
  # se mantiene igualmente para garantizar que la imagen esté descargada.
  image   = "postgres:16-alpine"
  restart = "unless-stopped"

  env = [
    "POSTGRES_USER=aemet",
    "POSTGRES_PASSWORD=${var.postgres_password}",
    "POSTGRES_DB=aemet",
  ]

  # Solo "network_mode", sin "networks_advanced": docker-compose creó
  # este contenedor con `--network homelab` directo (HostConfig.NetworkMode
  # = "homelab"), no vía adjuntar-endpoint-después. El provider no rellena
  # "networks_advanced" al leer un contenedor así — declararlo igualmente
  # aparecía como un bloque nuevo a añadir y forzaba recrear el contenedor.
  network_mode = data.docker_network.homelab.name

  volumes {
    volume_name    = docker_volume.postgres_data.name
    container_path = "/var/lib/postgresql/data"
  }

  # La imagen postgres:16-alpine añade sus propias variables (PG_VERSION,
  # PGDATA, LANG...) desde su propio Dockerfile; Terraform las lee como
  # parte del "env" real del contenedor, pero yo solo declaro las 3 mías.
  # Sin ignore_changes, cada plan cree que hay que recrear el contenedor
  # para "quitar" variables que en realidad pone la imagen, no yo. El
  # coste real: si cambio POSTGRES_PASSWORD aquí, hace falta forzar la
  # recreación a mano (`terraform apply -replace=docker_container.postgres`).
  lifecycle {
    ignore_changes = [env]
  }
}

# No tiene "restart": Ofelia lo lanza como contenedor efímero (job-run)
# cada 3 horas y lo borra al terminar. Este recurso solo existe para
# describir la imagen que Ofelia debe usar (ver docker_container.ofelia);
# no hay un contenedor "pipeline" corriendo en segundo plano de verdad.

resource "docker_container" "ofelia" {
  name    = "aemet-ofelia"
  image   = "mcuadros/ofelia:latest"
  restart = "unless-stopped"
  command = ["daemon", "--docker"]

  network_mode = data.docker_network.homelab.name

  volumes {
    host_path      = "/var/run/docker.sock"
    container_path = "/var/run/docker.sock"
    read_only      = true
  }

  labels {
    label = "ofelia.job-run.aemet-pipeline.schedule"
    value = "0 0 */3 * * *"
  }

  labels {
    label = "ofelia.job-run.aemet-pipeline.image"
    value = data.docker_image.pipeline.name
  }

  labels {
    label = "ofelia.job-run.aemet-pipeline.network"
    value = data.docker_network.homelab.name
  }

  labels {
    label = "ofelia.job-run.aemet-pipeline.delete"
    value = "true"
  }

  # Formato JSON-array de strings "CLAVE=valor", tal y como lo espera
  # Ofelia para las labels de tipo "environment".
  labels {
    label = "ofelia.job-run.aemet-pipeline.environment"
    value = jsonencode([
      "AEMET_API_KEY=${var.aemet_api_key}",
      "AEMET_MUNICIPIO_ID=${var.aemet_municipio_id}",
      "DATABASE_URL=postgresql+psycopg2://aemet:${var.postgres_password}@aemet-postgres:5432/aemet",
      "UPTIME_KUMA_PUSH_URL=${var.uptime_kuma_push_url}",
    ])
  }

  depends_on = [docker_container.postgres]

  lifecycle {
    ignore_changes = [env]
  }
}

resource "docker_container" "metabase" {
  name    = "aemet-metabase"
  image   = "metabase/metabase:latest"
  restart = "unless-stopped"

  # 1,5GB, no el mem_limit de 768m/1024m que probamos primero: en el
  # despliegue real (ver README del proyecto 1) esos dos se quedaban
  # pegados al límite durante el arranque. Verificado por SSH con
  # `docker stats` + `docker inspect ... OOMKilled` en cada iteración.
  memory = 1536
  # Docker calcula esto solo como 2x memory si no se declara — se hace
  # explícito para que el plan quede exactamente a cero diferencias.
  memory_swap = 3072

  env = [
    "JAVA_OPTS=-Xmx512m",
    "MB_JETTY_MAXTHREADS=8",
    # Sin esto, la cuenta de admin y la conexión a Postgres viven en la
    # capa efímera del contenedor: cualquier recreación (como esta misma
    # migración a Terraform) las borraría sin aviso. Detectado antes de
    # empezar este proyecto precisamente por eso.
    "MB_DB_FILE=/metabase-data/metabase.db",
  ]

  network_mode = data.docker_network.homelab.name

  volumes {
    volume_name    = docker_volume.metabase_data.name
    container_path = "/metabase-data"
  }

  ports {
    internal = 3000
    external = 3010
  }

  depends_on = [docker_container.postgres]

  lifecycle {
    ignore_changes = [env, ports]
  }
}
