import { assertEquals } from "jsr:@std/assert";
import { weeklyIdeasProviderTurn } from "./handler.ts";

Deno.test("weekly ideas provider turn is bounded independently of the edge wall", () => {
  const turn = weeklyIdeasProviderTurn({ deadline: 200_000, retriesLeft: 1 }, 100_000, 180_000);
  assertEquals(turn.deadline, 145_000);
  assertEquals(turn.retriesLeft, 1);
});

Deno.test("weekly ideas provider turn respects the batch and outer deadlines", () => {
  const turn = weeklyIdeasProviderTurn({ deadline: 120_000, retriesLeft: 1 }, 100_000, 110_000);
  assertEquals(turn.deadline, 110_000);
});
