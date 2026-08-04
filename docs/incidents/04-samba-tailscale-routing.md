# Incidente: "Acceso denegado" en Samba tras montar Tailscale

**Servicio afectado**: Samba, Tailscale
**Severidad**: Media (bloqueaba la transferencia de archivos desde Windows)
**Estado**: Resuelto

## Resumen

Tras desplegar Tailscale como subnet router (`--advertise-routes=
192.168.1.0/24`) con `accept-routes` activado en el cliente Windows,
Samba empezó a rechazar conexiones desde el propio Windows **estando en
casa, en la misma red LAN** — con el mensaje "Acceso denegado" (error 5),
no "contraseña incorrecta".

## Detección

El log de Samba (`/var/log/samba/log.<hostname>`, legible sin sudo) fue
la pista decisiva:

```
allow_access: Denied connection from 172.20.0.2
```

172.20.0.2 no es la IP LAN de Windows (`192.168.1.46`) — es la IP interna
del contenedor de Tailscale.

## Causa raíz

Con `accept-routes` activado en el cliente Windows, Windows empezó a
enrutar **todo** el tráfico hacia `192.168.1.66` a través del túnel de
Tailscale — incluso estando en la misma red local, sin necesidad real de
túnel. El contenedor de Tailscale hace SNAT sobre ese tráfico, así que
Samba lo veía llegar desde `172.20.0.2`, que no está en su
`hosts allow = 192.168.1.0/24 127.0.0.1`.

No era un problema de contraseña: se verificó con
`smbclient //192.168.1.66/datos -U vasill -c 'ls'` desde el propio host
que las credenciales eran correctas (con la salvedad de que
`smbclient -L` **no sirve para esto**, solo lista recursos y puede pasar
como invitado sin validar contraseña de verdad).

## Resolución

En el cliente Windows: `tailscale set --accept-routes=false` — el tráfico
local vuelve a salir por Ethernet directo (origen `192.168.1.46`,
permitido por `hosts allow`).

**Efecto secundario aceptado**: estando *fuera* de casa, hay que usar la
IP de Tailscale del mini PC (`100.113.8.43`) en vez de `192.168.1.66`
para llegar a él — puesto que ya no hay routing automático de la subred
completa desde el cliente Windows.

**Alternativa no aplicada** (si en el futuro se quiere `accept-routes`
activo para acceso remoto a toda la LAN sin este problema): añadir el
rango del contenedor de Tailscale (`172.20.0.0/16`) a `hosts allow` en
`smb.conf`. Se descartó por ahora porque requiere sudo y el fix aplicado
ya cubre el caso de uso real.

## Lecciones

- **Un VPN/subnet router puede cambiar silenciosamente el origen aparente
  del tráfico local**, incluso sin salir nunca de la LAN — cualquier
  servicio con control de acceso por IP (Samba en este caso, pero
  aplicable a cualquier otro) puede verse afectado igual.
- El mensaje de error importa: "Acceso denegado" (permisos/origen) es una
  categoría de fallo distinta a "contraseña incorrecta" — confundirlas
  lleva a depurar en la dirección equivocada.
- Verificar autenticación real (`smbclient` conectando a un recurso
  concreto) en vez de solo listado (`smbclient -L`, que puede dar un
  falso positivo de "funciona" vía invitado).
