# ⚡ n8n Workflows

Production-ready n8n workflows for content automation and data processing.

## Workflows

### Content Pipeline (`content-pipeline.json`)

Automated content generation and distribution pipeline:

```
RSS Feed → AI Content Generator → Format → Publish to Dev.to
                                        → Publish to Medium
                                        → Queue for Reddit
```

**Nodes:**
1. RSS Trigger — Monitors target feeds
2. AI Content Generator — Generates article drafts
3. Formatter — Structures content for each platform
4. Publisher — Posts to Dev.to/Medium via API
5. Queue — Schedules Reddit posts

**Requirements:**
- n8n instance (self-hosted or cloud)
- OpenAI API key (for content generation)
- Dev.to API key
- Medium integration token

## Import

1. Open n8n → Workflows → Import from File
2. Select `content-pipeline.json`
3. Configure credentials
4. Activate

## Customization

Edit the workflow JSON directly or use the n8n visual editor. Key parameters:

- `feedUrl` — RSS feed to monitor
- `platforms` — Target platforms array
- `schedule` — Cron expression for trigger
