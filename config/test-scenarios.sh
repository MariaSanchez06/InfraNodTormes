#!/bin/bash
# test-scenarios.sh - Escenarios de prueba para InfraNod Tormes
# Permite provocar y recuperar cada tipo de alerta

set -euo pipefail

# Colores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # Sin color

GRAFANA_URL="http://localhost:3000"
PROMETHEUS_URL="http://localhost:9090"
WAIT_ALERT=60  # segundos para que la alerta se active (15s scrape + 30s for: + margen)

# ─────────────────────────────────────────────
# UTILIDADES
# ─────────────────────────────────────────────
header() {
    echo ""
    echo -e "${BOLD}${CYAN}════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${CYAN}  $1${NC}"
    echo -e "${BOLD}${CYAN}════════════════════════════════════════════${NC}"
    echo ""
}

step() { echo -e "  ${BLUE}▶${NC} $1"; }
ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
warn() { echo -e "  ${YELLOW}⚠${NC} $1"; }
err()  { echo -e "  ${RED}✗${NC} $1"; }
info() { echo -e "  ${CYAN}ℹ${NC} $1"; }

wait_with_bar() {
    local seconds=$1
    local msg="${2:-Esperando...}"
    echo -ne "  ${YELLOW}⏳${NC} $msg ["
    for ((i=0; i<seconds; i++)); do
        echo -n "."
        sleep 1
    done
    echo "] listo"
}


check_active_alerts() {
    curl -s "${PROMETHEUS_URL}/api/v1/alerts" 2>/dev/null \
        | python3 -c "
import sys, json
d = json.load(sys.stdin)
alerts = [a for a in d['data']['alerts'] if a['state'] == 'firing']
if alerts:
    for a in alerts:
        print(f\"  [{a['labels'].get('severity','?').upper()}] {a['labels']['alertname']}\")
else:
    print('  Ninguna alerta activa')
" 2>/dev/null || echo "  (No se pudo consultar Prometheus)"
}

show_before_after() {
    local action=$1
    echo ""
    echo -e "  ${BOLD}ANTES:${NC}"
    echo "  ─────────────────────────────"
    check_active_alerts
    echo ""
    echo -e "  ${BOLD}ACCIÓN:${NC} $action"
    echo ""
}

# ─────────────────────────────────────────────
# VERIFICACIÓN PREVIA
# ─────────────────────────────────────────────
preflight_check() {
    header "Verificación del entorno"

    if ! docker info > /dev/null 2>&1; then
        err "Docker no está disponible. Ejecutar como usuario con acceso a Docker."
        exit 1
    fi
    ok "Docker disponible"

    if [ -z "$(docker compose -f "$(dirname "$0")/../docker-compose.yml" ps -q --status running 2>/dev/null)" ]; then
        err "Ningún contenedor activo. Ejecutar primero: docker compose up -d"
        exit 1
    fi
    ok "Stack Docker Compose activo"

    if curl -sf "${PROMETHEUS_URL}/-/healthy" > /dev/null 2>&1; then
        ok "Prometheus accesible en ${PROMETHEUS_URL}"
    else
        warn "Prometheus no responde en ${PROMETHEUS_URL}"
    fi

    if curl -sf "${GRAFANA_URL}/api/health" > /dev/null 2>&1; then
        ok "Grafana accesible en ${GRAFANA_URL}"
    else
        warn "Grafana no responde en ${GRAFANA_URL}"
    fi
    echo ""
}

# ─────────────────────────────────────────────
# ESCENARIO 1: Parar DHCP Server
# ─────────────────────────────────────────────
scenario_dhcp_down() {
    header "Escenario 1: DHCP Server caído"

    show_before_after "docker compose stop dhcp-server dhcp-exporter"

    step "Parando servicio DHCP..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" stop dhcp-server dhcp-exporter
    ok "Contenedores dhcp-server y dhcp-exporter parados"

    wait_with_bar $WAIT_ALERT "Esperando que Prometheus detecte el fallo (${WAIT_ALERT}s)"

    echo ""
    echo -e "  ${BOLD}DESPUÉS:${NC}"
    echo "  ─────────────────────────────"
    check_active_alerts

    echo ""
    info "Ver en Grafana: ${GRAFANA_URL}/d/infranod-overview"
    info "Ver en Prometheus: ${PROMETHEUS_URL}/alerts"
    echo ""
    read -rp "  Presiona Enter para RECUPERAR el servicio DHCP..."

    step "Reiniciando servicio DHCP..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" start dhcp-server dhcp-exporter
    ok "Servicio DHCP recuperado"
    wait_with_bar 20 "Esperando que el servicio vuelva a estar operativo"
    ok "DHCP ONLINE"
}

# ─────────────────────────────────────────────
# ESCENARIO 2: Parar DNS Server
# ─────────────────────────────────────────────
scenario_dns_down() {
    header "Escenario 2: DNS Server caído"

    show_before_after "docker compose stop dns-server dns-exporter"

    step "Parando servicio DNS..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" stop dns-server dns-exporter
    ok "Contenedores dns-server y dns-exporter parados"

    wait_with_bar $WAIT_ALERT "Esperando que Prometheus detecte el fallo (${WAIT_ALERT}s)"

    echo ""
    echo -e "  ${BOLD}DESPUÉS:${NC}"
    echo "  ─────────────────────────────"
    check_active_alerts

    echo ""
    info "Los clientes ya no pueden resolver nombres DNS"
    info "Ver alerta en: ${PROMETHEUS_URL}/alerts"
    echo ""
    read -rp "  Presiona Enter para RECUPERAR el servicio DNS..."

    step "Reiniciando servicio DNS..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" start dns-server dns-exporter
    ok "Servicio DNS recuperado"
    wait_with_bar 20 "Esperando que el servicio vuelva a estar operativo"
    ok "DNS ONLINE"
}

# ─────────────────────────────────────────────
# ESCENARIO 3: Parar Mail Server
# ─────────────────────────────────────────────
scenario_mail_down() {
    header "Escenario 3: Mail Server caído"

    show_before_after "docker compose stop mail-server mail-exporter"

    step "Parando servicio Mail..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" stop mail-server mail-exporter
    ok "Contenedores mail-server y mail-exporter parados"

    wait_with_bar $WAIT_ALERT "Esperando que Prometheus detecte el fallo (${WAIT_ALERT}s)"

    echo ""
    echo -e "  ${BOLD}DESPUÉS:${NC}"
    echo "  ─────────────────────────────"
    check_active_alerts

    echo ""
    info "SMTP (25) e IMAP (143) no disponibles"
    info "Ver alerta en: ${PROMETHEUS_URL}/alerts"
    echo ""
    read -rp "  Presiona Enter para RECUPERAR el servicio Mail..."

    step "Reiniciando servicio Mail..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" start mail-server mail-exporter
    ok "Servicio Mail recuperado"
    wait_with_bar 30 "Esperando que Postfix y Dovecot inicien"
    ok "Mail ONLINE"
}

# ─────────────────────────────────────────────
# ESCENARIO 4: Saturar CPU
# ─────────────────────────────────────────────
scenario_cpu_stress() {
    header "Escenario 4: Saturación de CPU"

    show_before_after "Ejecutar stress-ng en dns-server durante 3 minutos"

    step "Comprobando si stress-ng está disponible en dns-server..."
    if ! docker exec dns-server which stress-ng > /dev/null 2>&1; then
        step "Instalando stress-ng en dns-server..."
        docker exec dns-server sh -c "apk add --no-cache stress-ng 2>/dev/null || apt-get install -y stress-ng 2>/dev/null || true"
    fi

    step "Lanzando stress de CPU en dns-server (3 minutos)..."
    # Lanzar en background dentro del contenedor
    docker exec -d dns-server sh -c "stress-ng --cpu 0 --timeout 180 2>/dev/null || yes > /dev/null &"
    ok "Proceso de stress CPU iniciado (3 minutos)"

    wait_with_bar 90 "Esperando que CPU supere umbral y Prometheus genere alerta (90s)"

    echo ""
    echo -e "  ${BOLD}DESPUÉS:${NC}"
    echo "  ─────────────────────────────"
    check_active_alerts

    echo ""
    info "Métrica CPU en: ${PROMETHEUS_URL}/graph?g0.expr=(1-rate(node_cpu_seconds_total{mode='idle',job='dns-server'}[2m]))*100"
    echo ""

    # El stress se para solo a los 3 min, pero ofrecemos detenerlo antes
    read -rp "  Presiona Enter para DETENER el stress de CPU..."
    docker exec dns-server sh -c "pkill stress-ng 2>/dev/null; pkill yes 2>/dev/null; true"
    ok "Stress CPU detenido"
    wait_with_bar 15 "Esperando que la alerta se resuelva"
    ok "CPU normalizada"
}

# ─────────────────────────────────────────────
# ESCENARIO 5: Llenar disco
# ─────────────────────────────────────────────
scenario_disk_fill() {
    header "Escenario 5: Llenado de disco"

    # Calcular cuántos MB hacen falta para bajar del umbral del 35% en el host
    TOTAL_KB=$(df / | awk 'NR==2 {print $2}')
    AVAIL_KB=$(df / | awk 'NR==2 {print $4}')
    THRESHOLD_KB=$(awk "BEGIN {printf \"%d\", $TOTAL_KB * 0.20}")
    FILL_KB=$(( AVAIL_KB - THRESHOLD_KB + 524288 ))  # +512 MB para cruzar el umbral del 20% con margen

    if [ "$FILL_KB" -le 0 ]; then
        warn "El disco del host ya tiene menos del 20% libre. La alerta EspacioDiscoCritico debería disparar sola."
        warn "Comprueba en Prometheus: node_filesystem_avail_bytes / node_filesystem_size_bytes"
        return
    fi

    FILL_MB=$(( FILL_KB / 1024 ))
    warn "Este escenario creará un archivo de ${FILL_MB} MB en el contenedor mail-server"
    warn "Se eliminará automáticamente al recuperar"
    echo ""
    read -rp "  ¿Continuar? (s/N): " confirm
    if [[ "${confirm,,}" != "s" ]]; then
        info "Escenario cancelado"
        return
    fi

    show_before_after "Crear archivo de ${FILL_MB} MB en /tmp dentro de mail-server"

    step "Creando archivo de prueba de ${FILL_MB} MB en mail-server..."
    docker exec mail-server sh -c "dd if=/dev/zero of=/tmp/fill_test.img bs=1M count=${FILL_MB} 2>&1" || true
    ok "Archivo de prueba creado"

    wait_with_bar 30 "Esperando métricas de disco actualizadas"

    echo ""
    echo -e "  ${BOLD}DESPUÉS (disco):${NC}"
    docker exec mail-server df -h / 2>/dev/null | head -2 || true
    check_active_alerts

    echo ""
    read -rp "  Presiona Enter para LIBERAR el espacio..."
    docker exec mail-server rm -f /tmp/fill_test.img
    ok "Archivo eliminado, disco liberado"
    wait_with_bar 20 "Esperando que la alerta se resuelva"
    ok "Disco normalizado"
}

# ─────────────────────────────────────────────
# ESCENARIO 6: Parar todos los servicios
# ─────────────────────────────────────────────
scenario_all_down() {
    header "Escenario 6: Apagón total de servicios de red"

    warn "Este escenario para DHCP, DNS y Mail simultáneamente"
    echo ""
    read -rp "  ¿Continuar? (s/N): " confirm
    if [[ "${confirm,,}" != "s" ]]; then
        info "Escenario cancelado"
        return
    fi

    show_before_after "Parar dhcp-server, dns-server, mail-server"

    step "Parando todos los servicios de red..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" stop \
        dhcp-server dhcp-exporter \
        dns-server dns-exporter \
        mail-server mail-exporter
    ok "Todos los servicios de red parados"

    wait_with_bar $WAIT_ALERT "Esperando múltiples alertas (${WAIT_ALERT}s)"

    echo ""
    echo -e "  ${BOLD}DESPUÉS:${NC}"
    check_active_alerts

    echo ""
    info "Dashboard Overview mostrará todos los servicios en ROJO"
    info "Ver en: ${GRAFANA_URL}/d/infranod-overview"
    echo ""
    read -rp "  Presiona Enter para RECUPERAR todos los servicios..."

    step "Reiniciando todos los servicios..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" start \
        dhcp-server dhcp-exporter \
        dns-server dns-exporter \
        mail-server mail-exporter
    ok "Servicios iniciados"
    wait_with_bar 40 "Esperando que todos los servicios estén operativos"
    ok "Todos los servicios ONLINE"
}

# ─────────────────────────────────────────────
# ESCENARIO 7: Recuperación completa
# ─────────────────────────────────────────────
scenario_recover_all() {
    header "Recuperación completa del stack"

    step "Reiniciando todos los contenedores..."
    docker compose -f "$(dirname "$0")/../docker-compose.yml" restart
    ok "Stack reiniciado"

    wait_with_bar 40 "Esperando que todos los servicios estén listos"

    echo ""
    echo -e "  ${BOLD}Estado final:${NC}"
    docker compose -f "$(dirname "$0")/../docker-compose.yml" ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}"
    echo ""
    ok "Recuperación completa finalizada"
    info "Grafana: ${GRAFANA_URL} (admin/admin)"
    info "Prometheus: ${PROMETHEUS_URL}"
}

# ─────────────────────────────────────────────
# MENÚ PRINCIPAL
# ─────────────────────────────────────────────
show_menu() {
    clear
    echo ""
    echo -e "${BOLD}${CYAN}"
    echo "  ╔══════════════════════════════════════════════╗"
    echo "  ║    InfraNod Tormes - Escenarios de Prueba    ║"
    echo "  ╚══════════════════════════════════════════════╝"
    echo -e "${NC}"
    echo -e "  ${BOLD}Escenarios disponibles:${NC}"
    echo ""
    echo "  [1] Parar DHCP Server         → Alerta: ServicioDHCPCaido"
    echo "  [2] Parar DNS Server          → Alerta: ServicioDNSCaido"
    echo "  [3] Parar Mail Server         → Alerta: ServicioMailCaido"
    echo "  [4] Saturar CPU               → Alerta: CPUAltaCritica"
    echo "  [5] Llenar disco              → Alerta: EspacioDiscoCritico"
    echo "  [6] Apagón total de servicios → Múltiples alertas"
    echo "  [7] Recuperar todo el stack"
    echo "  [0] Salir"
    echo ""
    echo -e "  ${CYAN}Grafana:    ${GRAFANA_URL}${NC}"
    echo -e "  ${CYAN}Prometheus: ${PROMETHEUS_URL}/alerts${NC}"
    echo ""
}

# ─────────────────────────────────────────────
# EJECUCIÓN
# ─────────────────────────────────────────────

# Si se pasa un argumento, ejecutar directamente
if [[ $# -gt 0 ]]; then
    preflight_check
    case "$1" in
        dhcp)   scenario_dhcp_down ;;
        dns)    scenario_dns_down ;;
        mail)   scenario_mail_down ;;
        cpu)    scenario_cpu_stress ;;
        disk)   scenario_disk_fill ;;
        all)    scenario_all_down ;;
        recover) scenario_recover_all ;;
        *)
            echo "Uso: $0 [dhcp|dns|mail|cpu|disk|all|recover]"
            exit 1
            ;;
    esac
    exit 0
fi

# Modo interactivo
preflight_check

while true; do
    show_menu
    read -rp "  Selecciona un escenario [0-7]: " choice
    case "$choice" in
        1) scenario_dhcp_down ;;
        2) scenario_dns_down ;;
        3) scenario_mail_down ;;
        4) scenario_cpu_stress ;;
        5) scenario_disk_fill ;;
        6) scenario_all_down ;;
        7) scenario_recover_all ;;
        0)
            echo ""
            echo -e "  ${GREEN}Saliendo...${NC}"
            echo ""
            exit 0
            ;;
        *)
            warn "Opción no válida"
            ;;
    esac
    echo ""
    read -rp "  Presiona Enter para volver al menú..."
done
