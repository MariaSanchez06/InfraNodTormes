#!/bin/sh
# trafficgen.sh - Generador de tráfico real para InfraNod Tormes
# Ejecuta consultas DNS, solicitudes de correo y actividad de red
# desde los contenedores cliente

set -e

CLIENT_ID="${CLIENT_ID:-0}"
DNS_SERVER="${DNS_SERVER:-192.168.100.20}"
MAIL_SERVER="${MAIL_SERVER:-192.168.100.30}"
LOG_FILE="/var/log/trafficgen-cliente${CLIENT_ID}.log"

# Intervalos (segundos)
DNS_INTERVAL=30
STATUS_INTERVAL=60

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [cliente-${CLIENT_ID}] $1" | tee -a "$LOG_FILE"
}

# ─────────────────────────────────────────────
# FUNCIÓN: Consultas DNS
# ─────────────────────────────────────────────
dns_queries() {
    DOMAINS="google.com cloudflare.com grafana.tormes.local dns.tormes.local mail.tormes.local prometheus.tormes.local dhcp.tormes.local"

    for domain in $DOMAINS; do
        if nslookup "$domain" "$DNS_SERVER" > /dev/null 2>&1; then
            log "[DNS] OK - Resuelto: $domain"
        else
            log "[DNS] FALLO - No resolvio: $domain"
        fi
        sleep 2
    done
}

# ─────────────────────────────────────────────
# FUNCIÓN: Envío de correo SMTP (telnet manual)
# ─────────────────────────────────────────────
send_mail() {
    FROM="cliente${CLIENT_ID}@tormes.local"
    TO="admin@tormes.local"
    SUBJECT="Monitor InfraNod - Cliente ${CLIENT_ID} - $(date '+%H:%M:%S')"
    BODY="Prueba automatica de correo desde cliente-${CLIENT_ID}. Sistema operativo correctamente."

    # Intentar conexión SMTP via netcat / busybox nc
    if nc -z -w 3 "$MAIL_SERVER" 25 2>/dev/null; then
        # Enviar correo via SMTP raw
        if {
            sleep 1
            printf "EHLO cliente-${CLIENT_ID}.tormes.local\r\n"
            sleep 0.5
            printf "MAIL FROM:<%s>\r\n" "$FROM"
            sleep 0.5
            printf "RCPT TO:<%s>\r\n" "$TO"
            sleep 0.5
            printf "DATA\r\n"
            sleep 0.5
            printf "From: %s\r\nTo: %s\r\nSubject: %s\r\nDate: %s\r\n\r\n%s\r\n.\r\n" \
                "$FROM" "$TO" "$SUBJECT" "$(date -R)" "$BODY"
            sleep 0.5
            printf "QUIT\r\n"
            sleep 1
        } | nc -w 5 "$MAIL_SERVER" 25 > /dev/null 2>&1; then
            log "[MAIL] OK - Correo enviado a $TO desde $FROM"
        else
            log "[MAIL] FALLO - Error al enviar correo"
        fi
    else
        log "[MAIL] FALLO - Puerto 25 no accesible en $MAIL_SERVER"
    fi
}

# ─────────────────────────────────────────────
# FUNCIÓN: Verificación de servicios
# ─────────────────────────────────────────────
check_services() {
    # DHCP: Comprobar si el servidor DHCP responde (ping)
    if ping -c 1 -W 2 192.168.100.10 > /dev/null 2>&1; then
        log "[DHCP] PING OK - 192.168.100.10 accesible"
    else
        log "[DHCP] PING FALLO - 192.168.100.10 no responde"
    fi

    # DNS: Puerto 53
    if nc -z -w 2 "$DNS_SERVER" 53 2>/dev/null; then
        log "[DNS] TCP OK - Puerto 53 accesible en $DNS_SERVER"
    else
        log "[DNS] TCP FALLO - Puerto 53 no accesible"
    fi

    # Mail: Puerto 25
    if nc -z -w 2 "$MAIL_SERVER" 25 2>/dev/null; then
        log "[MAIL] TCP OK - Puerto 25 accesible en $MAIL_SERVER"
    else
        log "[MAIL] TCP FALLO - Puerto 25 no accesible"
    fi

    # Mail: Puerto 143 IMAP
    if nc -z -w 2 "$MAIL_SERVER" 143 2>/dev/null; then
        log "[IMAP] TCP OK - Puerto 143 accesible"
    else
        log "[IMAP] TCP FALLO - Puerto 143 no accesible"
    fi
}

# ─────────────────────────────────────────────
# FUNCIÓN: Generar algo de carga de red
# ─────────────────────────────────────────────
network_activity() {
    # Descarga ligera para generar tráfico medible
    wget -q -O /dev/null "http://prometheus:9090/-/healthy" 2>/dev/null \
        && log "[HTTP] OK - Prometheus accesible" \
        || log "[HTTP] FALLO - Prometheus no responde"

    wget -q -O /dev/null "http://grafana:3000/api/health" 2>/dev/null \
        && log "[HTTP] OK - Grafana accesible" \
        || log "[HTTP] FALLO - Grafana no responde"
}

# ─────────────────────────────────────────────
# BUCLE PRINCIPAL - Temporizadores independientes
# ─────────────────────────────────────────────
log "=== Iniciando generador de trafico - Cliente ${CLIENT_ID} ==="
log "DNS Server: $DNS_SERVER | Mail Server: $MAIL_SERVER"

# Contadores para decidir cuándo ejecutar cada función
DNS_COUNT=0
STATUS_COUNT=0
TICK=10  # cada tick son 10 segundos

while true; do
    DNS_COUNT=$((DNS_COUNT + TICK))
    STATUS_COUNT=$((STATUS_COUNT + TICK))

    # Consultas DNS cada DNS_INTERVAL segundos
    if [ $DNS_COUNT -ge $DNS_INTERVAL ]; then
        dns_queries
        DNS_COUNT=0
    fi

    # Estado general cada STATUS_INTERVAL segundos
    if [ $STATUS_COUNT -ge $STATUS_INTERVAL ]; then
        check_services
        network_activity
        STATUS_COUNT=0
    fi

    sleep $TICK
done
