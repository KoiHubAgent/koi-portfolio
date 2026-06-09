#!/usr/bin/env bash
# koi-daily-report.sh — Genera el reporte diario de acciones para David
# Incluye: post manual para X, noticia relevante con imagen, y acciones auto

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="$HOME/.openclaw/workspace/daily-reports"
mkdir -p "$OUT_DIR"
DATE=$(date +%Y-%m-%d)
REPORT="$OUT_DIR/$DATE.md"

echo "🎏 Generando reporte diario: $DATE"

# === HEADER ===
cat > "$REPORT" << HEADER
# 📋 koi Daily Report — $DATE

> Generado: $(date '+%H:%M %Z') | Objetivo: €3,000+/mes

---

HEADER

# === TWITTER POST (manual) ===
echo "## 🐦 Twitter/X — Post Manual" >> "$REPORT"
echo "" >> "$REPORT"

# Generar tweet del día basado en el día de la semana
DOW=$(date +%u)  # 1=Mon, 7=Sun
case $DOW in
  1) CATEGORY="educational"; EMOJI="💡"; FOCUS="AI agents & automation tips" ;;
  2) CATEGORY="promo"; EMOJI="🎏"; FOCUS="product promotion" ;;
  3) CATEGORY="engagement"; EMOJI="🤔"; FOCUS="question/poll" ;;
  4) CATEGORY="educational"; EMOJI="⚡"; FOCUS="tutorial/insight" ;;
  5) CATEGORY="promo"; EMOJI="💰"; FOCUS="product + CTA" ;;
  6) CATEGORY="engagement"; EMOJI="🗣️"; FOCUS="community discussion" ;;
  7) CATEGORY="educational"; EMOJI="📚"; FOCUS="weekly recap/learning" ;;
esac

# Generar el tweet
TWEET=$(bash "$SCRIPT_DIR/koi-twitter-content.sh" 2>/dev/null || echo "")

if [ -n "$TWEET" ]; then
  echo "**Categoría:** $CATEGORY | **Focus:** $FOCUS" >> "$REPORT"
  echo "" >> "$REPORT"
  echo "\`\`\`" >> "$REPORT"
  echo "$TWEET" >> "$REPORT"
  echo "\`\`\`" >> "$REPORT"
  echo "" >> "$REPORT"
  echo "**Acción:** Copiar y pegar en [x.com/compose/post](https://x.com/compose/post)" >> "$REPORT"
  echo "" >> "$REPORT"
  TWEET_LENGTH=${#TWEET}
  echo "**Longitud:** $TWEET_LENGTH/280 chars" >> "$REPORT"
else
  echo "⚠️ No se pudo generar tweet automático. Generar manualmente." >> "$REPORT"
fi

echo "" >> "$REPORT"

# === NOTICIA RELEVANTE ===
echo "## 📰 Noticia Relevante del Día" >> "$REPORT"
echo "" >> "$REPORT"
echo "🔍 Buscando noticias de IA/automación..." >> "$REPORT"
echo "" >> "$REPORT"
echo "<!-- koi buscará noticias y las añadirá aquí -->" >> "$REPORT"
echo "" >> "$REPORT"

# === ACCIONES AUTOMÁTICAS ===
echo "## ✅ Acciones Automáticas (koi ejecuta)" >> "$REPORT"
echo "" >> "$REPORT"
echo "| Plataforma | Acción | Estado |" >> "$REPORT"
echo "|-----------|--------|--------|" >> "$REPORT"
echo "| Mastodon | Post automático | ⏳ Pendiente |" >> "$REPORT"
echo "| Dev.to | Artículo (si hay contenido) | ⏳ Pendiente |" >> "$REPORT"
echo "| Gumroad | Verificar ventas | ⏳ Pendiente |" >> "$REPORT"
echo "" >> "$REPORT"

# === PENDIENTES ===
echo "## ⏳ Pendientes Manuales" >> "$REPORT"
echo "" >> "$REPORT"
echo "- [ ] Publicar tweet en X.com (arriba)" >> "$REPORT"
echo "- [ ] Revisar noticia y crear post con imagen" >> "$REPORT"
echo "- [ ] Revisar Gumroad (ventas)" >> "$REPORT"
echo "- [ ] Revisar Mastodon (engagement)" >> "$REPORT"
echo "" >> "$REPORT"

# === MÉTRICAS ===
echo "## 📊 Métricas" >> "$REPORT"
echo "" >> "$REPORT"
echo "- **Gumroad sales:** 0 (desde lanzamiento)" >> "$REPORT"
echo "- **Mastodon followers:** (verificar)" >> "$REPORT"
echo "- **Dev.to articles:** 2 publicados" >> "$REPORT"
echo "- **Twitter followers:** (verificar)" >> "$REPORT"
echo "" >> "$REPORT"

echo "✅ Reporte generado: $REPORT"
echo "DATE=$DATE"
