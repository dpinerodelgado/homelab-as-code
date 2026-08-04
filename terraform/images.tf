# keep_locally = true: un `terraform destroy` no debe borrar la imagen del
# disco (podría estar en uso por otra cosa, o simplemente no vale la pena
# tener que re-descargarla si se vuelve a aplicar).
resource "docker_image" "postgres" {
  name         = "postgres:16-alpine"
  keep_locally = true
}

resource "docker_image" "ofelia" {
  name         = "mcuadros/ofelia:latest"
  keep_locally = true
}

resource "docker_image" "metabase" {
  name         = "metabase/metabase:latest"
  keep_locally = true
}
