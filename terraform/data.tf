# La red "homelab" es compartida por otros ~16 servicios que no forman
# parte de este proyecto. Se referencia como dato de solo lectura, nunca
# como recurso gestionado: si Terraform "poseyera" esta red, un
# `terraform destroy` de este stack se llevaría por delante todo lo demás
# que la usa. Sigue creándose fuera de Terraform (`docker network create
# homelab`), igual que hasta ahora.
data "docker_network" "homelab" {
  name = "homelab"
}

# Igual que la red: esta imagen la construye y posee el repo
# aemet-data-pipeline (vía `docker compose build pipeline`), no este
# proyecto. Se referencia como dato de solo lectura para que Ofelia pueda
# lanzarla, sin que Terraform intente "pull-earla" de un registro donde no
# existe ni reconstruirla por su cuenta.
data "docker_image" "pipeline" {
  name = "aemet-pipeline:latest"
}
