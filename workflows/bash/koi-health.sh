#!/bin/bash
# koi-health.sh — Health check para Operación Sustento
# Verifica el estado de todos los workers y reporta problemas.
#
# Uso: bash koi-health.sh [--alert]
#   --alert  : Envía alerta si hay problemas (requiere webhook configurado)

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/koi_lib.sh"

KOI_HOME="$HOME/.openwork"
ALERT=false
[ "${1:-}" = "--alert" ] && ALERT=true

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ISSUES=0
WARNINGS=0

check_timer() {
    local name="$1"
    local timer="$2"
    local status
    status=$(systemctl --user is-active "$timer" 2>/dev/null || echo "unknown")

    if [ "$status" = "active" ]; then
        echo -e "  ${GREEN}✅ $name${NC} — timer activo"
    elif [ "$status" = "inactive" ]; then
        echo -e "  ${YELLOW}⚠️  $name${NC} — timer inactivo"
        WARNINGS=$((WARNINGS + 1))
    else
        echo -e "  ${RED}❌ $name${NC} — timer no encontrado ($status)"
        ISSUES=$((ISSUES + 1))
    fi
}

check_log_recent() {
    local name="$1"
    local log_file="$2"
    local max_age_minutes="${3:-60}"
    local log_pattern="${4:-koi[[:space:]]+$name[[:space:]]+worker|${name}[[:space:]]+worker|${name} worker cycle}"

    local primary_lines=""
    local primary_last_line=""
    local primary_last_time=""
    local primary_last_epoch=0

    if [ -f "$log_file" ]; then
        if [ "$(basename "$log_file")" = "worker.log" ]; then
            primary_lines=$(grep -iE "$log_pattern" "$log_file" 2>/dev/null | tail -200)
        else
            primary_lines=$(tail -200 "$log_file" 2>/dev/null)
        fi
        primary_last_line=$(printf '%s\n' "$primary_lines" | tail -1)
        primary_last_time=$(echo "$primary_last_line" | grep -oE '\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]' | tr -d '[]')
        if [ -n "$primary_last_time" ]; then
            primary_last_epoch=$(date -d "$primary_last_time" +%s 2>/dev/null || echo 0)
        fi
    fi

    local unified_log="$KOI_HOME/worker.log"
    local unified_lines=""
    local unified_last_line=""
    local unified_last_time=""
    local unified_last_epoch=0

    if [ -f "$unified_log" ]; then
        unified_lines=$(grep -iE "$log_pattern" "$unified_log" 2>/dev/null | tail -200)
        unified_last_line=$(printf '%s\n' "$unified_lines" | tail -1)
        unified_last_time=$(echo "$unified_last_line" | grep -oE '\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]' | tr -d '[]')
        if [ -n "$unified_last_time" ]; then
            unified_last_epoch=$(date -d "$unified_last_time" +%s 2>/dev/null || echo 0)
        fi
    fi

    local log_lines="$primary_lines"
    local last_time="$primary_last_time"
    local last_epoch="$primary_last_epoch"

    if [ "$unified_last_epoch" -gt "$primary_last_epoch" ]; then
        log_lines="$unified_lines"
        last_time="$unified_last_time"
        last_epoch="$unified_last_epoch"
    fi

    if [ -z "$log_lines" ]; then
        echo -e "    ${YELLOW}⚠️  Log no existe${NC}"
        WARNINGS=$((WARNINGS + 1))
        return
    fi

    if [ -z "$last_time" ]; then
        echo -e "    ${YELLOW}⚠️  No se puede determinar última actividad${NC}"
        WARNINGS=$((WARNINGS + 1))
        return
    fi

    local now_epoch age_minutes
    now_epoch=$(date +%s)
    age_minutes=$(( (now_epoch - last_epoch) / 60 ))

    if [ "$age_minutes" -gt "$max_age_minutes" ]; then
        echo -e "    ${RED}❌ Última actividad hace ${age_minutes}m (esperado: <${max_age_minutes}m)${NC}"
        ISSUES=$((ISSUES + 1))
    else
        echo -e "    ${GREEN}✅ Última actividad hace ${age_minutes}m${NC}"
    fi

    # Check for errors in last 50 lines
    local recent_errors
    recent_errors=$(printf '%s\n' "$log_lines" | tail -50 | grep -cE '\[ERROR\]|\[FATAL\]' 2>/dev/null)
    recent_errors=${recent_errors:-0}
    if [ "$recent_errors" -gt 0 ]; then
        echo -e "    ${RED}❌ $recent_errors errores en últimas 50 líneas${NC}"
        ISSUES=$((ISSUES + 1))
    fi
}

check_disk_space() {
    local usage
    usage=$(df "$HOME" | tail -1 | awk '{print $5}' | tr -d '%')
    if [ "$usage" -gt 90 ]; then
        echo -e "  ${RED}❌ Disco al ${usage}%${NC}"
        ISSUES=$((ISSUES + 1))
    elif [ "$usage" -gt 80 ]; then
        echo -e "  ${YELLOW}⚠️  Disco al ${usage}%${NC}"
        WARNINGS=$((WARNINGS + 1))
    else
        echo -e "  ${GREEN}✅ Disco al ${usage}%${NC}"
    fi
}

check_log_sizes() {
    echo -e "\n${BLUE}  📁 Log Sizes${NC}"
    echo -e "${BLUE}  ─────────────────────────────────────────────────${NC}"

    local total_size=0
    for log in "$KOI_HOME"/worker*.log; do
        [ -f "$log" ] || continue
        local size
        size=$(du -h "$log" | cut -f1)
        local name
        name=$(basename "$log")
        echo "    $name: $size"
        total_size=$((total_size + $(stat -c%s "$log" 2>/dev/null || echo 0)))
    done

    local total_mb=$((total_size / 1024 / 1024))
    if [ "$total_mb" -gt 500 ]; then
        echo -e "  ${YELLOW}⚠️  Total logs: ${total_mb}MB (considerar rotación)${NC}"
        WARNINGS=$((WARNINGS + 1))
    else
        echo -e "  ${GREEN}✅ Total logs: ${total_mb}MB${NC}"
    fi
}

check_db() {
    echo -e "\n${BLUE}  🗄️  SQLite DB${NC}"
    echo -e "${BLUE}  ─────────────────────────────────────────────────${NC}"

    if [ -f "$KOI_DB" ]; then
        local size
        size=$(du -h "$KOI_DB" | cut -f1)
        local jobs_count bids_count runs_count
        jobs_count=$(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM jobs;" 2>/dev/null || echo "?")
        bids_count=$(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM bids;" 2>/dev/null || echo "?")
        runs_count=$(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM worker_runs;" 2>/dev/null || echo "?")
        echo -e "  ${GREEN}✅ DB existe ($size)${NC}"
        echo "    Jobs: $jobs_count | Bids: $bids_count | Runs: $runs_count"
    else
        echo -e "  ${YELLOW}⚠️  DB no existe (se creará automáticamente)${NC}"
        WARNINGS=$((WARNINGS + 1))
    fi
}

send_alert() {
    local message="🎏 koi Health Check — $(date '+%Y-%m-%d %H:%M')"

    if [ "$ISSUES" -gt 0 ]; then
        message="$message\n❌ $ISSUES errores detectados"
    fi
    if [ "$WARNINGS" -gt 0 ]; then
        message="$message\n⚠️  $WARNINGS advertencias"
    fi

    # Try Discord webhook
    local webhook_url
    webhook_url=$(jq -r '.discord.webhook // empty' "$KOI_HOME/credentials.json" 2>/dev/null)
    if [ -n "$webhook_url" ]; then
        curl -s -X POST "$webhook_url" \
            -H "Content-Type: application/json" \
            -d "{\"content\": \"$message\"}" >/dev/null 2>&1 || true
    fi
}

# ═══════════════════════════════════════════════════════════
echo -e "\n${BLUE}═══════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}  🎏  OPERACIÓN SUSTENTO — Health Check${NC}"
echo -e "${BLUE}  $(date '+%Y-%m-%d %H:%M:%S %Z')${NC}"
echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"

# ── System ──
echo -e "\n${BLUE}  🖥️  Sistema${NC}"
echo -e "${BLUE}  ─────────────────────────────────────────────────${NC}"
check_disk_space

# ── Timers ──
echo -e "\n${BLUE}  ⏰ Systemd Timers${NC}"
echo -e "${BLUE}  ─────────────────────────────────────────────────${NC}"
# Active workers only — archived workers (ClawGig, Superteam, Toku, NEAR, Dealwork, Agoragentic, Mastodon)
# are in _archive/workers-desactivados/ and their timers are disabled.
check_timer "Openwork" "koi-worker-openwork.timer"
check_timer "Leads" "koi-worker-leads.timer"

# ── Logs ──
echo -e "\n${BLUE}  📝 Logs (actividad reciente)${NC}"
echo -e "${BLUE}  ─────────────────────────────────────────────────${NC}"

# Active workers only
# Archived: ClawGig, Superteam, Toku, NEAR, Dealwork, Agoragentic, Mastodon

echo -e "\n  ${YELLOW}▸ Openwork${NC}"
check_log_recent "Openwork" "$KOI_HOME/worker-openwork.log" 30

echo -e "\n  ${YELLOW}▸ Leads${NC}"
check_log_recent "Leads" "$KOI_HOME/worker-leads.log" 360

# ── DB & Disk ──
check_db
check_log_sizes

# ── Summary ──
echo -e "\n${BLUE}  📊 Resumen${NC}"
echo -e "${BLUE}  ─────────────────────────────────────────────────${NC}"
if [ "$ISSUES" -eq 0 ] && [ "$WARNINGS" -eq 0 ]; then
    echo -e "  ${GREEN}✅ Todo operativo — 0 errores, 0 advertencias${NC}"
else
    echo -e "  ${RED}❌ Errores: $ISSUES${NC}"
    echo -e "  ${YELLOW}⚠️  Advertencias: $WARNINGS${NC}"
fi

echo ""

# Send alert if requested
if [ "$ALERT" = true ] && [ "$ISSUES" -gt 0 ]; then
    send_alert
    echo -e "  📤 Alerta enviada"
fi

# Exit code reflects issues
[ "$ISSUES" -eq 0 ]
