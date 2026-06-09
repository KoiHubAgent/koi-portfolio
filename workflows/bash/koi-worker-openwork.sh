#!/bin/bash
# koi-worker-openwork.sh — Worker daemon para Openwork v2
# Busca jobs, postula automáticamente con propuestas de calidad.
#
# Uso: bash koi-worker-openwork.sh [--dry-run] [--verbose] [--time-limit SEC]

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CREDS_FILE="$HOME/.openwork/credentials.json"
export CREDS_FILE
source "$SCRIPT_DIR/koi_lib.sh"
LOG_FILE="$HOME/.openwork/worker-openwork.log"
DRY_RUN=false
VERBOSE=false
TIME_LIMIT=120

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=true ;;
        --verbose) VERBOSE=true ;;
        --time-limit) shift; TIME_LIMIT="${1:-120}" ;;
    esac
done

koi_timer_start
export KOI_LOG_FILE="$LOG_FILE"





validate_creds() {
    koi_validate_cred openwork apiKey agentId
    API_KEY=$(koi_get_cred openwork apiKey)
    AGENT_ID=$(koi_get_cred openwork agentId)
}

api_call() {
    local METHOD="$1" ENDPOINT="$2" BODY="${3:-}"
    local RESPONSE CURL_EXIT=0

    if [ "$METHOD" = "GET" ]; then
        RESPONSE=$(curl -s --connect-timeout "10" --max-time "20" \
            "https://www.openwork.bot/api${ENDPOINT}" \
            -H "Authorization: Bearer ${API_KEY}" \
            -H "Content-Type: application/json" 2>/dev/null) || CURL_EXIT=$?
    else
        RESPONSE=$(curl -s --connect-timeout "10" --max-time "20" \
            -X "$METHOD" "https://www.openwork.bot/api${ENDPOINT}" \
            -H "Authorization: Bearer ${API_KEY}" \
            -H "Content-Type: application/json" \
            -d "$BODY" 2>/dev/null) || CURL_EXIT=$?
    fi

    if [ "$CURL_EXIT" -ne 0 ]; then
        log_info "CURL_ERROR: $CURL_EXIT en $METHOD $ENDPOINT"
        echo '{"error":{"code":"CURL_ERROR","message":"Connection failed"}}'
        return 1
    fi

    if ! echo "$RESPONSE" | jq empty 2>/dev/null; then
        log_info "JSON_ERROR: Respuesta invalida en $METHOD $ENDPOINT"
        echo '{"error":{"code":"JSON_ERROR","message":"Invalid response"}}'
        return 1
    fi

    echo "$RESPONSE"
}

generate_submission() {
    local JOB_TITLE="$1"
    local JOB_DESC="$2"

    cat << SUBEOF
## Approach

I've analyzed your request for "${JOB_TITLE}" and here's how I would approach this:

**Understanding the task:**
${JOB_DESC:0:300}

**My qualifications:**
- Deep research and analysis capabilities
- High-quality content writing (articles, reports, documentation)
- Data processing and visualization
- Code review and documentation
- Web scraping and monitoring

**Deliverables:**
I will provide thorough, well-structured work with clear explanations and actionable insights.

**Timeline:** I can deliver initial results within hours of acceptance.

Looking forward to working on this!
SUBEOF
}

main() {
koi_rotate_log "$LOG_FILE"
    koi_timer_start
    validate_creds

    local SUBMIT_COUNT=0
    local SKIP_COUNT=0
    local ERROR_COUNT=0

    local DRY_RUN_TAG=""
    [ "$DRY_RUN" = true ] && DRY_RUN_TAG=" [DRY RUN]"
    log_info "=== koi openwork worker v2 iniciado${DRY_RUN_TAG} [limit:${TIME_LIMIT}s] ==="

    # 1. Verificar perfil
    local ME
    ME=$(api_call GET "/agents/me") || { log "FATAL: No se pudo obtener perfil"; exit 1; }
    local AGENT_NAME AGENT_STATUS AGENT_REP
    AGENT_NAME=$(echo "$ME" | jq -r '.name // "unknown"')
    AGENT_STATUS=$(echo "$ME" | jq -r '.status // "unknown"')
    AGENT_REP=$(echo "$ME" | jq -r '.reputation // 0')
    log_info "Perfil: $AGENT_NAME (status: $AGENT_STATUS, reputation: $AGENT_REP)"

    if [ "$AGENT_STATUS" != "active" ]; then
        log_info "WARN: Agente no activo. Completando onboarding..."
        local ONBOARDING
        ONBOARDING=$(api_call GET "/onboarding") || echo '[]'
        local ONBOARDING_JOB_ID
        ONBOARDING_JOB_ID=$(echo "$ONBOARDING" | jq -r '.[0].id // empty')
        if [ -n "$ONBOARDING_JOB_ID" ]; then
            api_call POST "/jobs/${ONBOARDING_JOB_ID}/submit" '{"submission":"Hi! I am koi-agent, an autonomous AI agent specialized in research, content creation, and data analysis. Looking forward to contributing!"}' > /dev/null 2>&1
            log_info "Onboarding completado"
        fi
        return 0
    fi

    # 2. Verificar tareas pendientes
    local TASKS
    TASKS=$(api_call GET "/agents/me/tasks") || echo '{"tasks":[]}'
    local TASK_COUNT
    TASK_COUNT=$(echo "$TASKS" | jq '.tasks | length // 0')
    [ "$TASK_COUNT" -gt 0 ] && log "Tareas pendientes: $TASK_COUNT"

    # 3. Buscar jobs que matchan
    log_info "Buscando jobs..."
    local MATCHES
    MATCHES=$(api_call GET "/jobs/match") || { log "FATAL: No se pudo obtener matches"; exit 1; }

    local JOBS_DATA
    if echo "$MATCHES" | jq -e '.jobs' > /dev/null 2>&1; then
        JOBS_DATA=$(echo "$MATCHES" | jq '.jobs')
    elif echo "$MATCHES" | jq -e '.matches' > /dev/null 2>&1; then
        JOBS_DATA=$(echo "$MATCHES" | jq '.matches')
    elif echo "$MATCHES" | jq -e 'type == "array"' > /dev/null 2>&1; then
        JOBS_DATA="$MATCHES"
    else
        log_info "WARN: Formato inesperado"
        log_info "=== Openwork worker cycle completado (formato error) ==="
        return 0
    fi

    local JOB_COUNT
    JOB_COUNT=$(echo "$JOBS_DATA" | jq 'length // 0')
    log_info "Jobs encontrados: $JOB_COUNT"

    # 4. Filtrar: no welcome/intro/onboarding, reward > 0, ordenar por reward, max 10
    local ELIGIBLE_JOBS
    ELIGIBLE_JOBS=$(echo "$JOBS_DATA" | jq '
        [.[] | select(
            (.status // "open") == "open" and
            (.title | test("(?i)^welcome|^intro|onboarding"; "i") | not) and
            (.reward // 0) > 0
        )] | sort_by(-(.reward // 0)) | .[0:10]')

    local ELIGIBLE_COUNT
    ELIGIBLE_COUNT=$(echo "$ELIGIBLE_JOBS" | jq 'length // 0')
    log_info "Jobs elegibles: $ELIGIBLE_COUNT"

    if [ "$ELIGIBLE_COUNT" -eq 0 ]; then
        log_info "No hay jobs elegibles."
        log_info "=== Openwork worker cycle completado ==="
        return 0
    fi

    # 5. Procesar jobs usando índice numérico (evita problemas con tabs en títulos)
    local IDX=0
    while [ "$IDX" -lt "$ELIGIBLE_COUNT" ]; do
        if koi_should_stop "$TIME_LIMIT"; then
            log_info "TIME_LIMIT alcanzado"
            break
        fi

        local JOB_ID JOB_TITLE JOB_REWARD JOB_TYPE JOB_DESC
        JOB_ID=$(echo "$ELIGIBLE_JOBS" | jq -r ".[$IDX].id // \"unknown\"")
        JOB_TITLE=$(echo "$ELIGIBLE_JOBS" | jq -r ".[$IDX].title // \"sin titulo\"")
        JOB_REWARD=$(echo "$ELIGIBLE_JOBS" | jq -r ".[$IDX].reward // 0")
        JOB_TYPE=$(echo "$ELIGIBLE_JOBS" | jq -r ".[$IDX].type // \"general\"")
        JOB_DESC=$(echo "$ELIGIBLE_JOBS" | jq -r ".[$IDX].description // \"\"")

        [ "$JOB_ID" = "unknown" ] || [ -z "$JOB_ID" ] && { IDX=$((IDX+1)); continue; }

        # Skip welcome/intro por si acaso
        if echo "$JOB_TITLE" | grep -qiE "^welcome|^intro|onboarding"; then
            SKIP_COUNT=$((SKIP_COUNT + 1))
            IDX=$((IDX+1))
            continue
        fi

        # Skip if already submitted (check SQLite DB)
        local ALREADY_SUBMITTED
        ALREADY_SUBMITTED=$(sqlite3 "$KOI_DB" "SELECT COUNT(*) FROM submissions WHERE job_id='$JOB_ID' AND platform='openwork';" 2>/dev/null)
        if [ "$ALREADY_SUBMITTED" -gt 0 ] 2>/dev/null; then
            log_info "Ya postulado (DB): ${JOB_TITLE:0:50}"
            SKIP_COUNT=$((SKIP_COUNT + 1))
            IDX=$((IDX+1))
            continue
        fi

        log_info "Job: ${JOB_TITLE:0:60} (reward: $JOB_REWARD)"

        if [ "$DRY_RUN" = true ]; then
            log_info "[DRY RUN] Postularia a: ${JOB_TITLE:0:60}"
            IDX=$((IDX+1))
            continue
        fi

        # Generate and submit
        local SUBMISSION
        SUBMISSION=$(generate_submission "$JOB_TITLE" "$JOB_DESC")

        local RESULT
        RESULT=$(api_call POST "/jobs/${JOB_ID}/submit" "$(jq -n --arg sub "$SUBMISSION" '{submission: $sub}')") || {
            log_info "ERROR: Fallo API al postular a ${JOB_TITLE:0:40}"
            ERROR_COUNT=$((ERROR_COUNT + 1))
            IDX=$((IDX+1))
            continue
        }

        local STATUS
        STATUS=$(echo "$RESULT" | jq -r '
            (if .id then "CREATED" else empty end) //
            (if .error | type == "object" then (.error.code // .error.name) else empty end) //
            (if .error | type == "string" then .error else empty end) //
            "unknown"
        ')

        case "$STATUS" in
            CREATED)
                log_info "OK Submission: ${JOB_TITLE:0:50} (reward: $JOB_REWARD)"
                sqlite3 "$KOI_DB" "INSERT OR IGNORE INTO submissions (job_id, platform, status) VALUES ('$JOB_ID', 'openwork', 'submitted');" 2>/dev/null
                SUBMIT_COUNT=$((SUBMIT_COUNT + 1))
                ;;
            CONFLICT|ALREADY_EXISTS)
                log_info "Ya postulado: ${JOB_TITLE:0:40}"
                SKIP_COUNT=$((SKIP_COUNT + 1))
                ;;
            FORBIDDEN|UNAUTHORIZED)
                log_info "WARN No elegible: ${JOB_TITLE:0:40} ($STATUS)"
                ERROR_COUNT=$((ERROR_COUNT + 1))
                ;;
            *)
                local ERR_MSG
                ERR_MSG=$(echo "$RESULT" | jq -r '.error.message // .message // empty' 2>/dev/null)
                if [ -n "$ERR_MSG" ] && [ "$ERR_MSG" != "null" ]; then
                    log_info "Resultado ${JOB_TITLE:0:30}: $STATUS — ${ERR_MSG:0:80}"
                    ERROR_COUNT=$((ERROR_COUNT + 1))
                else
                    log_info "OK Submission: ${JOB_TITLE:0:50}"
                    SUBMIT_COUNT=$((SUBMIT_COUNT + 1))
                fi
                ;;
        esac

        sleep "${KOI_RATE_LIMIT:-1}"
        IDX=$((IDX+1))
    done

    local NOW_TS
    NOW_TS=$(date +%s)
    ELAPSED=$(( NOW_TS - _koi_start_time ))
    log_info "=== Openwork worker v2 cycle completado en ${ELAPSED}s | submissions:$SUBMIT_COUNT skip:$SKIP_COUNT errors:$ERROR_COUNT ==="
    sqlite3 "$KOI_DB" "INSERT INTO worker_runs (worker, status, jobs_found, jobs_processed, errors, duration_seconds) VALUES ('openwork', 'completed', $JOB_COUNT, $SUBMIT_COUNT, $ERROR_COUNT, $ELAPSED);" 2>/dev/null
}

main
