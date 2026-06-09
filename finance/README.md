# 💰 Finance Tracker

CSV-based financial tracking system for solopreneurs and autonomous agents.

## `koi-finance.sh`

Complete income/expense tracking with:

- **Register transactions**: Income and expenses in any currency
- **Balance**: Total by currency and category
- **Tax estimation**: Calculated automatically
- **Reinvestment analysis**: 40% growth / 30% operations / 30% reserve
- **Gumroad integration**: Pull sales data via API
- **Reports**: Weekly, monthly, yearly

## Usage

```bash
# Add income
./koi-finance.sh ingreso --amount 99 --currency USD --category gumroad --description "AI Agent Template sale"

# Add expense
./koi-finance.sh gasto --amount 25 --currency USD --category tools --description "API subscription"

# View balance
./koi-finance.sh balance

# Tax estimate
./koi-finance.sh impuestos

# Full report
./koi-finance.sh reporte

# Sync with Gumroad
./koi-finance.sh gumroad
```

## Data Format

CSV ledger (`finance/ledger.csv`):

```csv
date,type,amount,currency,category,description
2026-05-16,income,19.00,USD,gumroad,Research Prompt Pack
2026-05-16,expense,25.00,USD,tools,API key purchase
```
