#!/bin/sh
set -eu

# Render only startup settings; preserve all Nginx request variables.
if [ -z "${NGINX_LOCAL_RESOLVERS:-}" ]; then
    NGINX_LOCAL_RESOLVERS=$(awk 'BEGIN { ORS=" " } $1 == "nameserver" { if ($2 ~ /:/) print "[" $2 "]"; else print $2 }' /etc/resolv.conf)
    NGINX_LOCAL_RESOLVERS=${NGINX_LOCAL_RESOLVERS% }
fi
if [ -z "$NGINX_LOCAL_RESOLVERS" ]; then
    printf '%s\n' 'No DNS resolvers found in /etc/resolv.conf.' >&2
    exit 1
fi
export NGINX_LOCAL_RESOLVERS

NGINX_SSL_KEY_LOGGING=''
# Presence enables logging, even if the value is empty or "0".
if [ "${SSL_KEY_LOGGING+x}" = x ]; then
    # Keep files created during log rotation private as well.
    umask 077
    mkdir -p /logs
    touch /logs/ssl.log
    chmod 600 /logs/ssl.log
    NGINX_SSL_KEY_LOGGING='include /etc/nginx/templates/ssl-keylog.conf;'
fi
export NGINX_SSL_KEY_LOGGING

# Capsule-патч: access-лог nginx выключен по умолчанию (весь LAN-трафик =
# десятки тысяч строк/сутки в docker logs). NGINX_ACCESS_LOG=1 возвращает его.
# Внимание: значение по умолчанию — явный off, а не пустая строка: без
# директивы nginx включает дефолтный combined-лог (в официальном образе
# access.log — симлинк на /dev/stdout).
NGINX_ACCESS_LOG_STREAM='access_log off;'
NGINX_ACCESS_LOG_HTTP='access_log off;'
if [ "${NGINX_ACCESS_LOG:-0}" != "0" ]; then
    NGINX_ACCESS_LOG_STREAM='access_log /dev/stdout tls_connection;'
    NGINX_ACCESS_LOG_HTTP='access_log /dev/stdout request_url;'
fi
export NGINX_ACCESS_LOG_STREAM NGINX_ACCESS_LOG_HTTP

envsubst '${NGINX_LOCAL_RESOLVERS} ${NGINX_SSL_KEY_LOGGING} ${NGINX_ACCESS_LOG_STREAM} ${NGINX_ACCESS_LOG_HTTP}' \
    < /etc/nginx/templates/nginx.conf.template \
    > /etc/nginx/nginx.conf

/app/generate.sh
nginx -t
exec nginx -g 'daemon off;'
