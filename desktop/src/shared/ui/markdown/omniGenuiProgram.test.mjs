import assert from "node:assert/strict";
import test from "node:test";

import {
  openUiDigest,
  openUiProgramFromTags,
  parseOpenUiProgram,
  visibleMessageBody,
} from "./omniGenuiProgram.ts";

const program = `
root = Stack([summary, costs])
summary = Card("Fuel budget", "The Q3 fuel budget is 2400 GBP.")
costs = Table("Budget", ["item", "GBP"], [["fuel", 2400]])
`;

test("parses omni@1.0.0 tags and falls back when the program is not one", async () => {
  const node = parseOpenUiProgram(program);
  assert.equal(node?.name, "Stack");
  const card = node?.props.children?.[0];
  assert.equal(card.name, "Card");
  assert.equal(card.props.title, "Fuel budget");
  assert.equal(parseOpenUiProgram("hello there"), null);

  const digest = await openUiDigest(program);
  assert.match(digest, /^sha256:[0-9a-f]{64}$/);
  const tags = openUiProgramFromTags([
    ["ui", "openui-lang", "omni@1.0.0"],
    ["ui-program", program],
    ["ui-digest", digest],
  ]);
  assert.equal(tags?.digest, digest);
  assert.equal(openUiProgramFromTags([["ui", "other", "omni@1.0.0"]]), null);
});

test("mneme label is hidden without ids and on the viewer's own message", () => {
  const cited = visibleMessageBody(
    "Answer\n\n— recalled from Mneme: #12",
    false,
  );
  assert.equal(cited.showMneme, true);
  assert.equal(cited.body, "Answer");
  assert.equal(
    visibleMessageBody("Answer\n\n— recalled from Mneme:", false).showMneme,
    false,
  );
  assert.equal(
    visibleMessageBody("Answer\n\n— recalled from Mneme: #12", true).showMneme,
    false,
  );
});
