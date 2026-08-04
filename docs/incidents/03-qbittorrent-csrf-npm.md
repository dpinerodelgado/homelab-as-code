# Incidente: 401 en qBittorrent al acceder vía Nginx Proxy Manager

**Servicio afectado**: qBittorrent, Nginx Proxy Manager
**Severidad**: Baja (molestia de acceso, no pérdida de datos)
**Estado**: Resuelto

## Resumen

Acceder a qBittorrent desde el enlace "Visit" del panel de NPM (o desde
cualquier sitio que mandara un `Referer`/`Origin` de otro origen)
devolvía **401 Unauthorized**, incluso con las credenciales correctas.
Abrir la misma URL en una pestaña nueva (sin `Referer`) funcionaba sin
problema.

## Detección

Reproducido con `curl`: la misma petición sin cabecera `Referer` devolvía
200; con `Referer: http://192.168.1.66:81/` (el panel de NPM) devolvía
401.

## Causa raíz

La protección **anti-CSRF / anti-DNS-rebinding integrada en qBittorrent**
rechaza peticiones cuyo `Referer`/`Origin` no coincide con su propio host
— un mecanismo de seguridad legítimo, no un bug, que no distingue entre un
ataque real y un proxy reverso legítimo delante suyo.

## Resolución

Limpiar esas cabeceras en el proxy host de NPM antes de que lleguen a
qBittorrent. La primera solución intentada (`proxy_set_header Referer "";`
en el campo "Advanced" a nivel de servidor) **no funcionó**: el bloque
`location /` que genera NPM automáticamente ya trae sus propios
`proxy_set_header` (para websockets), y en Nginx eso **anula la herencia**
de los `proxy_set_header` del scope padre — no se combinan, el hijo más
específico gana entero.

Solución real: sustituir el bloque `location /` completo en "Advanced"
(NPM detecta que el texto contiene `location` y omite el suyo por
defecto):

```nginx
location / {
    proxy_set_header Referer "";
    proxy_set_header Origin "";
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $http_connection;
    proxy_http_version 1.1;
    include conf.d/include/proxy.conf;
}
```

Verificado con 4 escenarios (pestaña nueva, `Referer` del panel NPM, con
barra final, `Origin` propio): los 4 devuelven 200.

## Gotcha adicional (casi un segundo incidente)

Al desplegar este `advanced_config` por script/API en vez de por la UI, si
se escribe sin cuidado (heredoc/curl sin comillas correctas), el **propio
shell expande las variables nginx** (`$http_upgrade`, `$http_connection`)
a vacío antes de que NPM las reciba. Resultado: NPM guarda
`proxy_set_header Upgrade ;` (vacío), nginx falla al generar el `.conf` de
ese host, y **NPM descarta el archivo completo silenciosamente** — a veces
arrastrando también al siguiente host por id. Se resolvió escribiendo el
`advanced_config` con las variables literales (heredoc con comillas que
bloquean la expansión) y verificando siempre después con
`docker exec npm nginx -t` y comprobando que el `.conf` existe.

## Lecciones

- Un proxy reverso no es "transparente" por defecto: algunas apps
  (qBittorrent, en este caso) inspeccionan cabeceras que el proxy puede
  alterar sin darse cuenta, y el fix a veces vive en el proxy, no en la
  app.
- **En Nginx, los bloques `location` no combinan configuración con el
  padre — el más específico reemplaza entero.** Fácil de olvidar cuando
  se edita solo el campo "Advanced" pensando que se añade a lo que ya
  genera la UI.
- Automatizar la escritura de configuración con variables de otro sistema
  (aquí, variables de nginx desde un script bash) es una fuente de bugs
  silenciosos si no se controla la expansión del propio shell.
