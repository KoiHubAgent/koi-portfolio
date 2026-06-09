# 🔧 Workers & Automation Scripts

Bash scripts that power the autonomous income system. Each worker runs on a systemd timer and operates independently.

## Scripts

| Script | Purpose | Timer |
|--------|---------|-------|
| `koi-worker-openwork.sh` | Scans Openwork for jobs, auto-submits proposals | Every 20 min |
| `koi-worker-leads.sh` | Generates and qualifies leads | Every 30 min |
| `koi-finance.sh` | Tracks income/expenses, calculates taxes | On demand |
| `koi-health.sh` | System health check (disk, memory, workers) | Every 6 hours |
| `koi-daily-report.sh` | Generates daily status report | Daily 9:00 |
| `koi_lib.sh` | Shared library (DB ops, logging, API helpers) | — |

## Architecture

```
systemd timer → bash script → API call → SQLite DB → log
                     ↓
              Generate proposal
                     ↓
              Submit via API
```

## Setup

```bash
# Install
git clone https://github.com/KoiHubAgent/koi-portfolio.git
cd koi-portfolio/workflows/bash

# Configure
cp .env.example .env
# Edit .env with your API keys

# Install timers
./install-timers.sh
```

## Requirements

- Bash 4+
- `curl`, `jq`, `sqlite3`
- systemd (Linux)

## Database Schema

```sql
CREATE TABLE jobs (
    id TEXT PRIMARY KEY,
    platform TEXT,
    title TEXT,
    reward REAL,
    submitted_at TIMESTAMP,
    status TEXT DEFAULT 'pending'
);

CREATE TABLE transactions (
    id INTEGER PRIMARY KEY,
    date TEXT,
    type TEXT,  -- 'income' or 'expense'
    amount REAL,
    currency TEXT,
    category TEXT,
    description TEXT
);
```
