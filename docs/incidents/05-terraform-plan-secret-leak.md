# Incidente: contraseña expuesta en texto plano por `terraform plan`

**Servicio afectado**: aemet-postgres (base de datos del proyecto
aemet-data-pipeline)
**Severidad**: Media (credencial expuesta, sin explotación real — entorno
propio, sin acceso externo)
**Estado**: Resuelto, contraseña rotada

## Resumen

Durante la migración del stack `aemet-pipeline` a Terraform (este mismo
repositorio), un `terraform plan` mostró la contraseña real de Postgres
**en texto plano**, pese a que la variable estaba declarada como
`sensitive = true` en `variables.tf`.

## Causa raíz

La combinación de dos cosas produjo el escape de la marca de sensibilidad:

1. Un `lifecycle { ignore_changes = [env] }` en el recurso
   `docker_container.postgres` (necesario porque la imagen añade sus
   propias variables de entorno además de las declaradas — ver
   `terraform/containers.tf`).
2. El recurso necesitaba **reemplazo completo** (destroy + create) por
   otro motivo no relacionado (el bloque `volumes` no se había importado
   correctamente — limitación conocida del provider, ver
   `terraform/README.md`).

Cuando un recurso se reemplaza por completo, Terraform muestra el valor
"deseado" completo del lado de creación — y en esta combinación concreta
(`ignore_changes` + reemplazo forzado), esa visualización **no respetó**
el marcado `sensitive` de la variable. `ignore_changes` solo suprime el
diff de una *modificación*; en un reemplazo, el nuevo valor se muestra
igualmente, sin la protección esperada.

## Impacto

La contraseña quedó visible en la salida de una terminal (no en ningún
sitio público — ni en un log de CI, ni en el repositorio). El riesgo real
era bajo, pero cualquier credencial que se muestra en texto plano por
error debe tratarse como comprometida, no como "seguramente no la vio
nadie".

## Resolución

1. **Rotación inmediata**: `ALTER USER aemet WITH PASSWORD '...'` contra
   la base de datos en marcha (sin recrear el contenedor ni perder datos),
   seguido de actualizar el `.env` real del despliegue.
2. **Resincronización de todo lo que dependía del valor viejo**:
   recreación de `aemet-ofelia` (tiene la contraseña "horneada" en una
   label, no la lee en caliente), actualización de la conexión guardada en
   Metabase (vive en su propia base interna, no en el `.env`), y
   actualización de `terraform.tfvars`.
3. **Cambio de proceso, no solo de valor**: a partir de este incidente,
   cualquier iteración sobre configuración de Terraform que toque
   recursos con variables sensibles se prueba primero con **valores de
   relleno** (no las credenciales reales) hasta confirmar que el plan no
   fuerza ningún reemplazo inesperado. Los valores reales solo se cargan
   para la aplicación final, una vez verificado que no habrá una
   recreación completa que pueda volver a exponerlos.

## Lecciones

- **`sensitive = true` no es una garantía absoluta** en todas las rutas de
  visualización de Terraform — es una mitigación, no un blindaje. Hay
  combinaciones de funcionalidades (aquí, `ignore_changes` + reemplazo
  forzado) donde se puede escapar.
- **Cualquier secreto mostrado por error se rota, no se "vigila"**: no
  hay forma de estar seguro de quién ha podido verlo, así que la única
  respuesta razonable es invalidarlo.
- Iterar sobre infraestructura como código con **valores de prueba
  primero, reales al final** es una práctica barata que habría evitado
  este incidente por completo.
