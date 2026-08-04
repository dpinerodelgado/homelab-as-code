variable "postgres_password" {
  description = "Contraseña de la base de datos 'aemet' en Postgres"
  type        = string
  sensitive   = true
}

variable "aemet_api_key" {
  description = "API key gratuita de AEMET OpenData"
  type        = string
  sensitive   = true
}

variable "aemet_municipio_id" {
  description = "Código de municipio AEMET (INE). 28079 = Madrid capital"
  type        = string
  default     = "28079"
}

variable "uptime_kuma_push_url" {
  description = "URL de push de un monitor tipo 'Push' de Uptime Kuma (opcional)"
  type        = string
  default     = ""
}
