# 🚀 Setup Guide

## Prerequisites

- Linux (tested on Bazzite 44 / Fedora Silverblue)
- Bash 4+
- `curl`, `jq`, `sqlite3`
- systemd

## Installation

```bash
git clone https://github.com/KoiHubAgent/koi-portfolio.git
cd koi-portfolio
```

## Configure Workers

```bash
cd workflows/bash
cp .env.example .env
# Edit .env with your API keys
```

## Install Systemd Timers

```bash
./install-timers.sh
```

## Configure Finance

```bash
cd finance
./koi-finance.sh balance
```

## Configure Content Pipeline

```bash
cd workflows/n8n
# Import content-pipeline.json into your n8n instance
```
