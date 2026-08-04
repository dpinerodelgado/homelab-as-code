terraform {
  required_version = ">= 1.5"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}

# El provider se conecta al socket local de Docker: Terraform corre en el
# propio mini PC (por SSH), no en remoto — evita tener que exponer el API
# de Docker por red (que sería un puerto más que asegurar innecesariamente).
provider "docker" {}
