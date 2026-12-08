/**
 * Where generative AI is switched off (D26) — one list, read by the app
 * (which hides the buttons) and by invest-ai (which refuses the request),
 * so the two can't drift.
 *
 * GenAI stays where it earns its place: Tally's chat, its attachments, and
 * the actions it proposes for the holder's OK. The one-click drafts below
 * gave way to templates, forms and the holder's own words; "Ask Tally"
 * opens the chat with the context instead. Chat may still draft through
 * its own tools — only these direct actions are off.
 *
 * To bring one back, take it off the list.
 */
export const GENAI_OFF: ReadonlySet<string> = new Set([
  "draft-thesis",
  "draft-swot",
  "draft-scan",
  "draft-goal",
  "draft-strategy",
  "news-digest",
]);

export const genaiOn = (action: string) => !GENAI_OFF.has(action);
