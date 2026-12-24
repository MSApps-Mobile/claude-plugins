---
name: x-insights
description: >
  Analyze X (Twitter) posts that the user supplies, for insights. Use this skill when the user
  pastes tweets or attaches an export and asks to "analyze these tweets", "get X insights from
  these posts", "analyze this X community", "what themes are in these posts", "community
  analysis on X", or wants to understand tone, engagement patterns, or topics in posts they
  provide. Works only on text and files the user provides.
---

# X Insights — Analyze X (Twitter) Posts You Provide

Analyze posts the user pastes or exports to extract actionable insights about communities, trends, engagement patterns, and content performance.

## Input

This skill works only on material the user provides:

- Posts pasted into the conversation
- A file the user exported and attached (for example CSV, JSON, or text)

It does not collect posts from X. Do not fetch them with any tool, connector, browser, or search. If the user has not provided any posts, ask them to paste or attach some.

## Workflow

### Step 1: Clarify the Goal

Determine what the user wants to learn. Common use cases:

- **Community analysis**: What a community talks about, its tone, and popular topics
- **Trend review**: Which themes stand out across the supplied posts
- **Account analysis**: One account's content, engagement, and posting patterns
- **Topic research**: How a specific subject is being discussed
- **Engagement analysis**: Which types of posts get the most engagement

Then ask for the posts if they are not already there. Engagement counts and dates make the analysis stronger, so ask the user to include them when they have them.

### Step 2: Analyze the Posts

Structure the analysis around these dimensions as relevant:

**Content Analysis:**
- What topics/themes appear most frequently?
- What questions are people asking?
- What problems or pain points are mentioned?
- What solutions or tools are being discussed?

**Tone & Voice Analysis:**
- What's the overall tone? (technical, casual, enthusiastic, skeptical, etc.)
- How do people communicate in this community? (short takes, long threads, questions, declarations)
- What language patterns are common? (jargon, abbreviations, emojis)
- What's the balance between sharing vs. asking vs. commenting?

**Engagement Patterns** (only where the supplied data includes the numbers):
- Which posts get the most likes, retweets, and replies?
- What post formats perform best? (text only, with images, threads, polls)
- What times/days seem to have higher engagement?
- What makes a post resonate in this community?

**Trend Identification** (within the supplied time range):
- Which topics are gaining momentum?
- Are there emerging conversations or debates?
- What recent events or launches are driving discussion?
- Which topics appear to be declining?

**Key Accounts & Voices:**
- Who are the most active participants?
- Who gets the most engagement?
- Are there clear thought leaders or influencers?

### Step 3: Present Insights

Tailor the depth to the user's request:

- **Quick scan**: 3-5 bullet point summary of key takeaways
- **Standard analysis**: Structured report covering the most relevant dimensions above
- **Deep dive**: Comprehensive analysis with specific examples, quotes (attributed), and data points

Always include:
1. A summary of what was analyzed (number of posts, accounts, time range) and its limits
2. The key insights relevant to the user's goal
3. Actionable recommendations based on the findings

## Tips for Better Results

- 50-200 posts is usually enough for community analysis
- Replies and quote posts show tone better than original posts alone
- Say when the sample is too small to support a conclusion
