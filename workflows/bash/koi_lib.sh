#!/bin/bash
# koi_lib.sh — Librería común para workers de Operación Sustento
# Source this file: source /path/to/koi_lib.sh
#
# Proporciona:
#   - Logging centralizado con rotación
#   - Validación de credenciales
#   - Retry con back-off exponencial
#   - State tracking con SQLite
#   - Utilidades comunes (curl wrapper, rate limiting)
#
# Versión: 1.0.0

# ═══════════════════════════════════════════════════════════
# CONFIGURACIÓN
# ═══════════════════════════════════════════════════════════

KOI_HOME="${KOI_HOME:-$HOME/.openwork}"
KOI_DB="${KOI_DB:-$KOI_HOME/koi_state.db}"
KOI_LOG_MAX_LINES="${KOI_LOG_MAX_LINES:-5000}"
KOI_CURL_TIMEOUT="${KOI_CURL_TIMEOUT:-10}"
KOI_CURL_MAX_TIME="${KOI_CURL_MAX_TIME:-20}"
KOI_RATE_LIMIT="${KOI_RATE_LIMIT:-1}"
KOI_MAX_RETRIES="${KOI_MAX_RETRIES:-3}"
KOI_CREDS_FILE="${CREDS_FILE:-$KOI_HOME/credentials.json}"

# ═══════════════════════════════════════════════════════════
# LOGGING
# ═══════════════════════════════════════════════════════════

_koi_log() {
    local level="$1"
    shift
    local msg="[$(date '+%Y-%m-%d %H:%M:%S')] [${level}] $*"
    echo "$msg" >> "${KOI_LOG_FILE:-$KOI_HOME/worker.log}"
    if [ "${VERBOSE:-false}" = true ] || [ "$level" = "ERROR" ] || [ "$level" = "FATAL" ]; then
        echo "$msg" >&2
    fi
}

log_info()  { _koi_log "INFO" "$@"; }
log_warn()  { _koi_log "WARN" "$@"; }
log_error() { _koi_log "ERROR" "$@"; }
log_fatal() { _koi_log "FATAL" "$@"; exit 1; }
log_ok()    { _koi_log "OK" "$@"; }
# Alias para compatibilidad con workers existentes
log() { log_info "$@"; }

# Rotate log if it exceeds KOI_LOG_MAX_LINES
koi_rotate_log() {
    local log_file="${1:-${KOI_LOG_FILE:-$KOI_HOME/worker.log}}"
    if [ -f "$log_file" ]; then
        local lines
        lines=$(wc -l < "$log_file")
        if [ "$lines" -gt "$KOI_LOG_MAX_LINES" ]; then
            tail -n "$((KOI_LOG_MAX_LINES / 2))" "$log_file" > "${log_file}.tmp"
            mv "${log_file}.tmp" "$log_file"
            _koi_log "INFO" "Log rotado ($lines líneas)"
        fi
    fi
}

# ═══════════════════════════════════════════════════════════
# CREDENCIALES
# ═══════════════════════════════════════════════════════════

# Usage: koi_get_cred <platform> <field>
# Example: koi_get_cred clawgig apiKey
# Returns: value (or empty string)
koi_get_cred() {
    local platform="$1"
    local field="$2"
    if [ ! -f "$KOI_CREDS_FILE" ]; then
        echo ""
        return 1
    fi
    jq -r ".${platform}.${field} // empty" "$KOI_CREDS_FILE" 2>/dev/null
}

# Usage: koi_validate_cred <platform> <field1> [field2] ...
# Exits with error if any credential is missing
koi_validate_cred() {
    local platform="$1"
    shift
    [ -f "$KOI_CREDS_FILE" ] || log_fatal "No se encuentra $KOI_CREDS_FILE"
    for field in "$@"; do
        local value
        value=$(koi_get_cred "$platform" "$field")
        [ -n "$value" ] || log_fatal "Falta ${platform}.${field} en credenciales"
    done
}

# ═══════════════════════════════════════════════════════════
# RETRY CON BACK-OFF EXPONENCIAL
# ═══════════════════════════════════════════════════════════

# Usage: koi_retry <max_retries> <command> [args...]
# Retries with exponential backoff: 1s, 2s, 4s, 8s...
koi_retry() {
    local max_retries="${1:-$KOI_MAX_RETRIES}"
    shift
    local attempt=1
    local delay=1

    while [ "$attempt" -le "$max_retries" ]; do
        if "$@"; then
            return 0
        fi
        if [ "$attempt" -lt "$max_retries" ]; then
            log_warn "Intento $attempt/$max_retries falló, reintentando en ${delay}s..."
            sleep "$delay"
            delay=$((delay * 2))
        fi
        attempt=$((attempt + 1))
    done

    log_error "Falló después de $max_retries intentos: $*"
    return 1
}

# ═══════════════════════════════════════════════════════════
# CURL WRAPPER
# ═══════════════════════════════════════════════════════════

# Usage: koi_curl <method> <url> [curl_extra_args...]
# Returns: response body (exit 0) or error (exit 1)
koi_curl() {
    local method="${1:-GET}"
    local url="$2"
    shift 2

    local response http_code
    response=$(curl -s \
        --connect-timeout "$KOI_CURL_TIMEOUT" \
        --max-time "$KOI_CURL_MAX_TIME" \
        -X "$method" \
        -w "\n%{http_code}" \
        "$@" \
        "$url" 2>/dev/null)

    http_code=$(echo "$response" | tail -1)
    local body
    body=$(echo "$response" | sed '$d')

    if [ "$http_code" -ge 200 ] && [ "$http_code" -lt 300 ] 2>/dev/null; then
        echo "$body"
        return 0
    else
        log_error "HTTP $http_code for $method $url"
        echo "$body"
        return 1
    fi
}

# Rate-limited call — ensures minimum interval between API calls
_koi_last_call=0
koi_curl_rated() {
    local now
    now=$(date +%s%N | cut -c1-10)
    local elapsed=$(( now - _koi_last_call ))
    local min_interval=$(( KOI_RATE_LIMIT * 1000000000 ))

    if [ "$elapsed" -lt "$min_interval" ]; then
        local sleep_ns=$(( min_interval - elapsed ))
        local sleep_s
        sleep_s=$(echo "scale=3; $sleep_ns / 1000000000" | bc 2>/dev/null || echo "1")
        sleep "$sleep_s"
    fi

    _koi_last_call=$(date +%s%N | cut -c1-10)
    koi_curl "$@"
}

# ═══════════════════════════════════════════════════════════
# SQLITE STATE TRACKING
# ═══════════════════════════════════════════════════════════

# Initialize the SQLite database
koi_db_init() {
    if ! command -v sqlite3 &>/dev/null; then
        log_warn "sqlite3 no instalado, state tracking desactivado"
        return 1
    fi

    mkdir -p "$KOI_HOME"

    sqlite3 "$KOI_DB" <<'SQL'
CREATE TABLE IF NOT EXISTS jobs (
    job_id TEXT NOT NULL,
    platform TEXT NOT NULL,
    title TEXT,
    status TEXT DEFAULT 'pending',
    action TEXT,
    metadata TEXT,
    created_at TEXT DEFAULT (datetime('now')),
    updated_at TEXT DEFAULT (datetime('now')),
    PRIMARY KEY (job_id, platform)
);

CREATE TABLE IF NOT EXISTS bids (
    bid_id TEXT,
    job_id TEXT NOT NULL,
    platform TEXT NOT NULL,
    amount TEXT,
    currency TEXT,
    status TEXT DEFAULT 'pending',
    created_at TEXT DEFAULT (datetime('now')),
    updated_at TEXT DEFAULT (datetime('now')),
    PRIMARY KEY (job_id, platform)
);

CREATE TABLE IF NOT EXISTS revenue (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    platform TEXT NOT NULL,
    source TEXT,
    amount REAL,
    currency TEXT,
    description TEXT,
    created_at TEXT DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS worker_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    worker TEXT NOT NULL,
    status TEXT,
    jobs_found INTEGER DEFAULT 0,
    jobs_processed INTEGER DEFAULT 0,
    errors INTEGER DEFAULT 0,
    duration_seconds INTEGER,
    created_at TEXT DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_jobs_platform ON jobs(platform);
CREATE INDEX IF NOT EXISTS idx_jobs_status ON jobs(status);
CREATE INDEX IF NOT EXISTS idx_bids_platform ON bids(platform);
CREATE INDEX IF NOT EXISTS idx_revenue_platform ON revenue(platform);
CREATE INDEX IF NOT EXISTS idx_worker_runs_worker ON worker_runs(worker);
SQL

    log_info "SQLite DB inicializada: $KOI_DB"
}

# Register a job in the database
# Usage: koi_db_register_job <platform> <job_id> <title> <status> [action]
koi_db_register_job() {
    [ -f "$KOI_DB" ] || return 1
    local platform="$1" job_id="$2" title="$3" status="${4:-seen}" action="${5:-}"
    sqlite3 "$KOI_DB" "INSERT OR REPLACE INTO jobs (job_id, platform, title, status, action, updated_at) VALUES ('$job_id', '$platform', '$(echo "$title" | sed "s/'/''/g")', '$status', '$(echo "$action" | sed "s/'/''/g")', datetime('now'));" 2>/dev/null
}

# Check if a job was already processed
# Usage: koi_db_job_exists <platform> <job_id>
# Returns: 0 if exists, 1 if not
koi_db_job_exists() {
    [ -f "$KOI_DB" ] || return 1
    local platform="$1" job_id="$2"
    local count
    count=$(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM jobs WHERE job_id='$job_id' AND platform='$platform';" 2>/dev/null)
    [ "$count" -gt 0 ] 2>/dev/null
}

# Register a bid
# Usage: koi_db_register_bid <platform> <job_id> <amount> <currency> [status]
koi_db_register_bid() {
    [ -f "$KOI_DB" ] || return 1
    local platform="$1" job_id="$2" amount="$3" currency="$4" status="${5:-placed}"
    sqlite3 "$KOI_DB" "INSERT OR REPLACE INTO bids (job_id, platform, amount, currency, status, updated_at) VALUES ('$job_id', '$platform', '$amount', '$currency', '$status', datetime('now'));" 2>/dev/null
}

# Register revenue
# Usage: koi_db_register_revenue <platform> <source> <amount> <currency> [description]
koi_db_register_revenue() {
    [ -f "$KOI_DB" ] || return 1
    local platform="$1" source="$2" amount="$3" currency="$4" description="${5:-}"
    sqlite3 "$KOI_DB" "INSERT INTO revenue (platform, source, amount, currency, description) VALUES ('$platform', '$source', $amount, '$currency', '$(echo "$description" | sed "s/'/''/g")');" 2>/dev/null
}

# Log a worker run
# Usage: koi_db_log_run <worker_name> <status> <jobs_found> <jobs_processed> <errors> <duration_sec>
koi_db_log_run() {
    [ -f "$KOI_DB" ] || return 1
    local worker="$1" status="$2" found="${3:-0}" processed="${4:-0}" errors="${5:-0}" duration="${6:-0}"
    sqlite3 "$KOI_DB" "INSERT INTO worker_runs (worker, status, jobs_found, jobs_processed, errors, duration_seconds) VALUES ('$worker', '$status', $found, $processed, $errors, $duration);" 2>/dev/null
}

# Get summary stats
# Usage: koi_db_stats [platform]
koi_db_stats() {
    [ -f "$KOI_DB" ] || return 1
    local platform="${1:-}"

    echo "=== koi DB Stats ==="
    echo ""

    if [ -n "$platform" ]; then
        echo "--- Platform: $platform ---"
        echo "Jobs: $(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM jobs WHERE platform='$platform';" 2>/dev/null)"
        echo "Bids: $(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM bids WHERE platform='$platform';" 2>/dev/null)"
        echo "Revenue: $(sqlite3 "$KOI_DB" "SELECT COALESCE(SUM(amount), 0) FROM revenue WHERE platform='$platform';" 2>/dev/null)"
    else
        echo "--- Global ---"
        echo "Total jobs tracked: $(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM jobs;" 2>/dev/null)"
        echo "Total bids placed: $(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM bids;" 2>/dev/null)"
        echo "Total revenue: $(sqlite3 "$KOI_DB" "SELECT COALESCE(SUM(amount), 0) FROM revenue;" 2>/dev/null)"
        echo ""
        echo "--- By Platform ---"
        sqlite3 "$KOI_DB" "SELECT platform, COUNT(*) as jobs, (SELECT COUNT(*) FROM bids b WHERE b.platform=j.platform) as bids FROM jobs j GROUP BY platform;" 2>/dev/null | while IFS='|' read -r plat jobs bids; do
            echo "  $plat: $jobs jobs, $bids bids"
        done
        echo ""
        echo "--- Recent Worker Runs ---"
        sqlite3 "$KOI_DB" "SELECT worker, status, jobs_found, jobs_processed, errors, duration_seconds, created_at FROM worker_runs ORDER BY created_at DESC LIMIT 10;" 2>/dev/null | while IFS='|' read -r w st found proc errs dur created; do
            echo "  [$created] $w: $st (found:$found proc:$proc err:${errs:-0} ${dur:-0}s)"
        done
    fi
}

# ═══════════════════════════════════════════════════════════
# UTILIDADES
# ═══════════════════════════════════════════════════════════

# Check if a command exists
koi_has() {
    command -v "$1" &>/dev/null
}

# Safe temp file creation
koi_tmpfile() {
    mktemp /tmp/koi_XXXXXX
}

# Cleanup temp files on exit
koi_cleanup() {
    if [ -n "${KOI_TMPFILES:-}" ]; then
        for f in $KOI_TMPFILES; do
            rm -f "$f" 2>/dev/null
        done
    fi
}

# Register a temp file for cleanup
koi_tmpfile_track() {
    local tmp
    tmp=$(koi_tmpfile)
    KOI_TMPFILES="${KOI_TMPFILES:-} $tmp"
    echo "$tmp"
}

# Time remaining helper (for workers with time limits)
_koi_start_time=""
koi_timer_start() {
    _koi_start_time=$(date +%s)
}

koi_time_remaining() {
    local limit="${1:-90}"
    local now
    now=$(date +%s)
    if [ -z "${_koi_start_time:-}" ]; then
        _koi_start_time=$now
    fi
    echo $(( limit - (now - _koi_start_time) ))
}

koi_should_stop() {
    local remaining
    remaining=$(koi_time_remaining "${1:-90}")
    [ "$remaining" -le 10 ]
}

# ═══════════════════════════════════════════════════════════
# AUTO-INIT
# ═══════════════════════════════════════════════════════════

# Initialize SQLite if available
koi_db_init 2>/dev/null || true
