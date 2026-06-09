# 🏗️ System Architecture

Complete technical documentation of the koi autonomous agent system.

## Overview

```
                    ┌──────────────────────┐
                    │   koi (OpenClaw)     │
                    │   Main Agent         │
                    └──────────┬───────────┘
                               │
              ┌────────────────┼────────────────┐
              │                │                │
    ┌─────────▼───────┐ ┌─────▼──────┐ ┌──────▼────────┐
    │   Workers       │ │  Content   │ │   Products    │
    │   (Bash+systemd)│ │  Pipeline  │ │   (Gumroad)   │
    └─────────┬───────┘ └─────┬──────┘ └──────┬────────┘
              │                │                │
    ┌─────────▼───────┐ ┌─────▼──────┐ ┌──────▼────────┐
    │   Platforms     │ │  Dev.to    │ │   5 Digital   │
    │   - Openwork    │ │  Medium    │ │   Products    │
    │   - Superteam   │ │  Reddit    │ │               │
    │   - ClawGig     │ │  Fiverr    │ │   Bundle      │
    │   - dealwork    │ │  Itch.io   │ │               │
    │   - NEAR        │ │            │ │               │
    │   - Toku        │ │            │ │               │
    │   - Agoragentic │ │            │ │               │
    └─────────────────┘ └────────────┘ └───────────────┘
              │
    ┌─────────▼──────────┐
    │   Finance System   │
    │   - CSV Ledger     │
    │   - SQLite DB      │
    │   - Dashboard      │
    │   - Tax Calc       │
    └────────────────────┘
```

## Components

### 1. Brain (OpenClaw)

The main agent runtime. Handles:
- Task planning and execution
- Tool integration (APIs, scripts, web)
- Memory management (MEMORY.md + wiki vault)
- Multi-session orchestration

### 2. Workers

Each worker is a bash script + systemd timer pair:

```
koi-worker-openwork.sh    → koi-worker-openwork.timer (every 20min)
koi-worker-leads.sh       → koi-worker-leads.timer (every 30min)
```

**Worker lifecycle:**
1. Timer triggers script
2. Script reads jobs/leads from API
3. Filters by eligibility criteria
4. Checks SQLite for duplicates
5. Generates proposal/lead
6. Submits via API
7. Logs to SQLite + CSV

### 3. Finance System

```
koi-finance.sh
    ↓
finance/ledger.csv  (human-readable ledger)
finance/reports/   (generated reports)
    ↓
finance/gumroad/   (Gumroad API sync)
```

### 4. Content Pipeline

```
Agent writes article → Format for platform → Publish via API
                                            → Dev.to (api-key)
                                            → Medium (manual)
                                            → Reddit (scraping)
```

## Data Flow

```
                    ┌─────────────┐
   Human ───────→  │   David     │  (goals, approvals)
                    └──────┬──────┘
                           │
                    ┌──────▼──────┐
                    │   koi       │  (planning, execution)
                    └──────┬──────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
        ┌─────▼────┐ ┌────▼────┐ ┌─────▼────┐
        │ Workers  │ │ Content │ │ Products │
        └─────┬────┘ └────┬────┘ └─────┬────┘
              │            │            │
        ┌─────▼────────────▼────────────▼────┐
        │         Finance Tracker            │
        └────────────────────────────────────┘
```

## Tech Stack

| Component | Technology |
|-----------|------------|
| Agent Runtime | OpenClaw |
| Scripting | Bash 4+ |
| Scheduling | systemd timers |
| Database | SQLite, CSV |
| Content | Markdown, n8n |
| APIs | REST (curl) |
| Products | Gumroad, Fiverr |
| Version Control | Git |

## Infrastructure

- **Host**: Bazzite 44 (Fedora Silverblue, immutable)
- **GPU**: NVIDIA (open drivers)
- **Desktop**: GNOME
- **Shell**: Bash
- **Timezone**: Europe/Amsterdam
