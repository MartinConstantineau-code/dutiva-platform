//! Local-assistant facade records shared by `dutiva-core` and its binding adapters.
//!
//! These are the records for a model on the device or the person's own
//! model. The streamed `AssistantEvent` stays in the core because both
//! binding adapters intentionally expose it as a flat FFI record.

/// The person's own model, as kept (the key never leaves the vault
/// through this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnModel {
    /// The `OpenAI`-style base address, e.g. `http://localhost:11434/v1`
    /// or `https://openrouter.ai/api/v1`.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key (or a private server's token) is kept for it.
    pub has_key: bool,
    /// A cloud provider (a public `https` address): what the person types
    /// goes to it, under its terms.
    pub cloud: bool,
}

/// One line of a turn: `system`, `user` or `assistant`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// Something a local model proposed with a reply: it applies only on the
/// person's say.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalProposal {
    /// The reply it came with.
    pub message_id: String,
    /// Its place among that reply's proposals.
    pub index: u32,
    /// `memory` (a fact to keep) or `watch` (a symbol to watch).
    pub kind: String,
    /// The fact, or the symbol.
    pub value: String,
    /// `open`, `kept` or `dismissed`.
    pub state: String,
}

/// A turn built for a model on this device (or the person's own).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AssistantTurn {
    /// `turn` (run the model on `lines`, then file its answer) or
    /// `crisis` (no model runs: show the crisis card, and `safety_reply`
    /// when there is one).
    pub kind: String,
    /// A crisis turn about someone else being hurt: 911 first.
    pub others: bool,
    /// The thread the person's words were filed in; none for a crisis
    /// turn of a product without a fixed reply (nothing is kept).
    pub thread_id: Option<String>,
    /// The person's words as filed.
    pub message_id: Option<String>,
    /// The fixed reply's id, filed with a crisis turn.
    pub reply_id: Option<String>,
    /// The assistant's rules and context first, then the conversation's
    /// last turns, then the person's words. Empty for a crisis turn.
    pub lines: Vec<ChatLine>,
    /// The product's fixed safety reply to a crisis turn, as filed.
    pub safety_reply: Option<String>,
}

/// A reply as filed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AssistantReply {
    /// Its thread.
    pub thread_id: String,
    /// The reply's id.
    pub message_id: String,
    /// The reply as kept: a reasoning model's working dropped, its
    /// proposal lines lifted out.
    pub text: String,
    /// What it proposed, each open.
    pub proposals: Vec<LocalProposal>,
}
