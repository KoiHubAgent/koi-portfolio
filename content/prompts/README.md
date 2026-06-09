# 🧠 AI Prompt Collections

Curated prompt collections for research, content generation, and automation.

## Collections

### Research Prompts (`research-prompts/`)

50+ prompts for AI-powered market research, competitive analysis, and trend monitoring.

**Categories:**
- Market Research
- Competitive Analysis
- Customer Profiling
- Trend Detection
- Content Research

### n8n Prompts (`n8n-prompts/`)

Prompt templates designed for n8n AI nodes:

- **AI Content Generator** — Blog posts, social media, emails
- **AI Email Responder** — Auto-reply with context
- **AI Data Extractor** — Structured data from unstructured text
- **AI Social Scheduler** — Optimal posting times + content
- **AI Content Generator** — Full article generation

## Usage

### In n8n
Copy the prompt text into an OpenAI node's prompt field.

### In Code
```bash
# Load a prompt template
PROMPT=$(cat n8n-prompts/templates/ai-content-generator.json | jq -r '.prompt')

# Use with API
curl -s https://api.openai.com/v1/chat/completions \
  -H "Authorization: Bearer $OPENAI_KEY" \
  -d '{"model":"gpt-4","messages":[{"role":"user","content":"'"$PROMPT"'"}]}'
```

### In OpenClaw
Reference the prompt files directly in your agent's context.
