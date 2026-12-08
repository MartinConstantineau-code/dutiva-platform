import { assert, assertEquals } from "jsr:@std/assert";
import { DEPTH_MAX_SENTENCES, DEPTH_VOICE, isDepthAsk } from "./depth.ts";
import { chatSystemPrompt } from "./chat.ts";
import { MAX_TOKENS } from "./limits.ts";
import { voiceIssues, VOICE_MAX_SENTENCES } from "./plainVoice.ts";

Deno.test("isDepthAsk: analysis asks in English and French", () => {
  for (const t of [
    "Critically analyze my portfolio",
    "Analyse my portfolio",
    "Can you review my holdings?",
    "Explain why AMD is off track",
    "Compare MSFT and AMAT",
    "Give me a deep dive on my risk",
    "How is my portfolio doing?",
    "Analyse mon portefeuille de façon critique",
    "Peux-tu évaluer mes placements?",
    "Explique-moi pourquoi AMD est hors piste",
    "Fais le bilan de mon portefeuille",
  ]) {
    assert(isDepthAsk(t), t);
  }
});

Deno.test("isDepthAsk: quick questions keep the short voice", () => {
  for (const t of [
    "What's AMD's price?",
    "Add AAPL to my watchlist",
    "How much cash do I have?",
    "Remember that I'm saving for a house",
    "Quel est le prix de MSFT?",
    "Ajoute AAPL à ma liste",
  ]) {
    assertEquals(isDepthAsk(t), false, t);
  }
});

Deno.test("depth mode rides between the register and the tool block", () => {
  const tools = "TOOLS: quote, news";
  const deep = chatSystemPrompt(false, tools, true);
  assert(deep.includes(DEPTH_VOICE));
  assert(deep.endsWith(tools));
  assertEquals(chatSystemPrompt(false, tools), chatSystemPrompt(false, tools, false));
  assert(!chatSystemPrompt(true, tools).includes("DEPTH"));
});

Deno.test("depth mode keeps the beginner voice and the advice register", () => {
  assert(DEPTH_VOICE.includes("under 15 words"));
  assert(DEPTH_VOICE.includes("never a directive to buy or sell"));
  assert(DEPTH_VOICE.includes("never invent a figure"));
});

Deno.test("depth cap is bigger, and the voice check counts to the depth ceiling", () => {
  assert(MAX_TOKENS.chatDeep > MAX_TOKENS.chat);
  const twelve = Array.from({ length: 12 }, (_, i) => `Point ${i + 1} is short.`).join(" ");
  assert(voiceIssues(twelve).includes("too_many_sentences"));
  assertEquals(voiceIssues(twelve, DEPTH_MAX_SENTENCES), []);
  assert(DEPTH_MAX_SENTENCES > VOICE_MAX_SENTENCES);
});
