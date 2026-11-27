# dutiva_assistant

The screens every app shares for ADR-0034, "how much each assistant may
do": the first-use question, the suggestions card, the settings section
(the level, doing it without asking, pause, Look now) and the log, "What
[assistant] did", with Undo.

Every rule is the core's (`core/dutiva-core/src/agent.rs`). An app gives
an `AssistantHost` (its workspace: the settings, the proposals and the
calls) and an `AssistantLook` (its assistant's name, how each of its
actions is worded, what may run without asking, and its failure words).
