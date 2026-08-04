# Nombres exactos de los volúmenes ya existentes (creados originalmente
# por `docker compose` en aemet-data-pipeline) — necesario para que el
# `terraform import` los vincule a estos recursos sin recrearlos.
#
# ignore_changes = [labels]: docker-compose les añade sus propias labels
# de bookkeeping (com.docker.compose.config-hash, .project, .version...)
# que este Terraform no declara. El provider trata cualquier diferencia
# en "labels" de un volumen como un cambio que fuerza sustitución
# (destroy + create) — sin este ignore_changes, el primer `terraform
# plan` real intentó BORRAR estos dos volúmenes de datos reales por esa
# única diferencia. prevent_destroy lo frenó a tiempo (ver README), pero
# la causa raíz se arregla aquí: no tiene sentido que Terraform intente
# reconciliar labels que pertenecen a otra herramienta.
resource "docker_volume" "postgres_data" {
  name = "aemet-pipeline_aemet_postgres_data"

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [labels]
  }
}

resource "docker_volume" "metabase_data" {
  name = "aemet-pipeline_aemet_metabase_data"

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [labels]
  }
}
