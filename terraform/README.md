# Terraform: stack `aemet-pipeline`

Único servicio del homelab gestionado con Terraform en vez de solo
`docker-compose` — una migración *brownfield* deliberada de infraestructura
ya viva (`terraform import`), no un despliegue de juguete desde cero. El
resto del stack (18 servicios más) sigue con `docker-compose` puro: ver
[`../compose/`](../compose/) y la justificación en el README principal.

## Por qué solo este servicio

Terraformar los 19 servicios del homelab de golpe habría significado
arriesgar piezas críticas (Vaultwarden, Home Assistant, el routing de la
VPN) por una demostración de portfolio. En vez de eso: una migración real,
acotada, de un servicio no crítico — exactamente como se abordaría en un
entorno de producción de verdad.

## Decisiones de diseño

- **La red `homelab` es un *data source*, no un recurso gestionado.** La
  comparten otros 16 servicios fuera de este proyecto; si Terraform la
  "poseyera", un `terraform destroy` de este stack se llevaría por delante
  todo lo demás.
- **`prevent_destroy = true` en los volúmenes de datos** (`volumes.tf`).
  No es decorativo: en la migración real, sin este flag, un `terraform
  plan` habría intentado **borrar los volúmenes reales de Postgres y
  Metabase** por una diferencia trivial de labels (ver más abajo). El
  `prevent_destroy` lo frenó a tiempo.
- **Imágenes referenciadas por nombre de tag literal** (`"postgres:16-alpine"`),
  no por `docker_image.X.image_id`: el provider `kreuzwerker/docker` **no
  soporta `terraform import` para el recurso `docker_image`**. Enlazar un
  contenedor a un `docker_image` sin importar fuerza su recreación en cada
  plan (el id es `unknown` hasta el primer apply). Los recursos
  `docker_image` se mantienen igual, solo para garantizar que la imagen
  esté descargada — pero desacoplados de los contenedores.
- **`network_mode` explícito, sin `networks_advanced`.** Contenedores
  creados originalmente por `docker-compose` tienen su red en
  `HostConfig.NetworkMode` directamente; el provider no rellena
  `networks_advanced` al leerlos de vuelta. Declarar ambos a la vez
  producía un diff falso que forzaba recreación.
- **`ignore_changes = [env]`** en los tres contenedores: cada imagen
  inyecta sus propias variables de entorno (`PG_VERSION`, `JAVA_HOME`...)
  que Terraform lee como parte del estado real pero que este código nunca
  declaró. Sin esto, cada plan creía que había que recrear el contenedor
  para "quitarlas". Coste real: cambiar una variable propia (ej.
  `POSTGRES_PASSWORD`) requiere forzar la recreación a mano
  (`terraform apply -replace=docker_container.postgres`).

## Limitación conocida del provider: `terraform import` incompleto

El `terraform import` de `docker_container` en `kreuzwerker/docker` **no
captura completamente los bloques `volumes` y `labels`**. Esto significa
que, tras importar un contenedor ya existente, el primer `plan`/`apply`
casi siempre mostrará "must be replaced" para esos contenedores — no por
un error de configuración, sino porque el import simplemente no trajo esa
parte del estado.

En esta migración, eso se aceptó conscientemente: como los datos viven en
volúmenes con nombre (separados del ciclo de vida del contenedor), un
"reemplazo" del contenedor es solo un reinicio de unos segundos, no
pérdida de datos. Se verificó explícitamente antes de aplicar
(`docker inspect ... OOMKilled`, conteo de filas en la base de datos antes
y después). Después de ese primer `apply`, los planes posteriores quedan
completamente limpios (`0 to add, 0 to change, 0 to destroy`) porque
Terraform ya creó esos contenedores él mismo.

## Uso

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # rellenar con valores reales
terraform init
terraform plan     # revisar SIEMPRE antes de aplicar
terraform apply
```

Recomendación aprendida por las malas (ver
[`../docs/incidents/05-terraform-plan-secret-leak.md`](../docs/incidents/05-terraform-plan-secret-leak.md)):
la primera vez que se itera sobre un cambio de configuración, probar con
valores de relleno en `terraform.tfvars` en vez de los reales, hasta
confirmar que el plan no fuerza una recreación completa inesperada de un
recurso con variables sensibles.
