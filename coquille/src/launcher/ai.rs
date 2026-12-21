//! Question to the LOCAL AI from the launcher (mode `ia`, or « Ask the AI » under an application search,
//! like Raycast's « Ask AI » and Spotlight's question to Siri). 29/11/2026.
//!
//! NETWORK contract = the OpenAI-compatible « chat completions » API (`POST <address>/v1/chat/completions`,
//! `"stream": true`, answer in `data: {...}` events then `data: [DONE]`), served by llama-server
//! (llama.cpp, port 8080 by default), Ollama and LM Studio. Nothing is hard-coded on the model side: address and model
//! viennent de `~/.config/coquille/ia.conf` (`adresse = ...`, `modele = ...`), absent ⇒ llama-server local.
//! The transport is `curl` (already declared, no extra Rust library), started ON DEMAND and read by the loop
//! (never a wait): nothing at rest.
//! PURE functions (tested): `setting`, `corps`, `Stream::push`.

use crate::json::{Json, escape};

/// Address of the AI when `ia.conf` says nothing: llama-server on this PC (default port of its doc).
pub const ADDRESS_DEFAULT: &str = "http://127.0.0.1:8080";
/// Question sent at most (characters): beyond, cut (curl's argument stays small).
pub const CAP_QUESTION: usize = 8_000;
/// Answer kept at most (bytes): beyond, reading stops (an AI that loops does not fill the memory).
pub const CAP_REPLY: usize = 64 * 1024;
/// Timeout given to curl: a local AI that no longer answers is REMOTE (no local authority knows it).
pub const DELAY_S: &str = "300";
/// Instruction given to the AI: the user's language, short (the launcher is a glance, not a conversation).
const INSTRUCTION: &str = "Answer in the language of the question, briefly and directly, in plain text without Markdown.";

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Setting {
    pub address: String,
    pub model: String,
}

/// `ia.conf`: lines `key = value`, `#` = comment, unknown keys ignored. Empty ⇒ default values.
pub fn setting(text: &str) -> Setting {
    let mut r = Setting { address: ADDRESS_DEFAULT.into(), model: String::new() };
    for l in text.lines().map(str::trim).filter(|l| !l.starts_with('#')) {
        let Some((key, value)) = l.split_once('=') else { continue };
        let value = value.trim();
        match key.trim() {
            "adresse" if !value.is_empty() => r.address = value.trim_end_matches('/').to_string(),
            "modele" => r.model = value.to_string(),
            _ => {}
        }
    }
    r
}

/// API endpoint (address with or without `/v1`).
pub fn url(r: &Setting) -> String {
    if r.address.ends_with("/v1") { format!("{}/chat/completions", r.address) } else { format!("{}/v1/chat/completions", r.address) }
}

/// JSON body of the request (stream asked). Empty model ⇒ field absent (llama-server serves the one it loaded).
pub fn body(question: &str, model: &str) -> String {
    let q: String = question.trim().chars().take(CAP_QUESTION).collect();
    let model = if model.is_empty() { String::new() } else { format!("\"model\":\"{}\",", escape(model)) };
    format!(
        "{{{model}\"stream\":true,\"messages\":[{{\"role\":\"system\",\"content\":\"{}\"}},{{\"role\":\"user\",\"content\":\"{}\"}}]}}",
        escape(INSTRUCTION),
        escape(&q)
    )
}

/// curl's arguments (without a shell: the question cannot execute anything). `--fail-with-body`: an HTTP error returns
/// its body (the AI's message), and a non-zero exit code.
pub fn argv(r: &Setting, question: &str) -> Vec<String> {
    ["curl", "-sS", "--no-buffer", "--fail-with-body", "--max-time", DELAY_S, "-H", "Content-Type: application/json", "--data-binary"]
        .into_iter()
        .map(String::from)
        .chain([body(question, &r.model), url(r)])
        .collect()
}

/// What the stream brings.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Chunk {
    Text(String),
    End,
    /// The AI answered an error (`{"error": {"message": ...}}`).
    Error(String),
}

/// INCREMENTAL reader of the stream: the bytes arrive cut anywhere (even in the middle of a character).
#[derive(Default)]
pub struct Stream {
    rest: Vec<u8>,
}

impl Stream {
    pub fn push(&mut self, bytes: &[u8]) -> Vec<Chunk> {
        self.rest.extend_from_slice(bytes);
        let mut r = Vec::new();
        while let Some(i) = self.rest.iter().position(|&o| o == b'\n') {
            let line: Vec<u8> = self.rest.drain(..=i).collect();
            r.extend(line_stream(String::from_utf8_lossy(&line).trim()));
        }
        r
    }

    /// End of the pipe: the last line without a newline (error body not cut into events).
    pub fn finish(&mut self) -> Vec<Chunk> {
        let line = String::from_utf8_lossy(&std::mem::take(&mut self.rest)).trim().to_string();
        line_stream(&line).into_iter().collect()
    }
}

fn line_stream(l: &str) -> Option<Chunk> {
    let datum = l.strip_prefix("data:").map(str::trim).unwrap_or(l);
    if datum.is_empty() || l.starts_with(':') {
        return None;
    }
    if datum == "[DONE]" {
        return Some(Chunk::End);
    }
    let j = Json::read(datum).ok()?;
    if let Some(e) = j.field("error") {
        let m = e.field("message").and_then(Json::text).or_else(|| e.text()).unwrap_or("error without a message");
        return Some(Chunk::Error(m.to_string()));
    }
    let choice = j.field("choices")?.list().first()?;
    let t = choice.field("delta").or_else(|| choice.field("message"))?.field("content")?.text()?;
    (!t.is_empty()).then(|| Chunk::Text(t.to_string()))
}

/// Where the question stands.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum StateAi {
    #[default]
    Nothing,
    InProgress,
    Finished,
    Error,
}

/// Question asked and answer received (lives with the mode's data, released on closing).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Exchange {
    pub question: String,
    pub reply: String,
    pub state: StateAi,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn setting_body_and_stream_openai_compatible() {
        assert_eq!(setting(""), Setting { address: ADDRESS_DEFAULT.into(), model: String::new() });
        let r = setting("# IA du PC\nadresse = http://10.0.0.2:11434/v1/\nmodele = qwen3\ninconnu = x");
        assert_eq!(url(&r), "http://10.0.0.2:11434/v1/chat/completions");
        assert_eq!(url(&setting("")), "http://127.0.0.1:8080/v1/chat/completions");

        let c = body("  Dis \"bonjour\"\n  ", "");
        let j = Json::read(&c).expect("JSON valide");
        assert!(j.field("model").is_none(), "empty model: field absent");
        assert_eq!(j.field("stream").and_then(Json::boolean), Some(true));
        assert_eq!(j.field("messages").unwrap().list()[1].field("content").and_then(Json::text), Some("Dis \"bonjour\""));
        assert!(body("x", "qwen3").starts_with("{\"model\":\"qwen3\","));
        let long = Json::read(&body(&"é".repeat(9000), "")).unwrap();
        let q = long.field("messages").unwrap().list()[1].field("content").and_then(Json::text).unwrap().chars().count();
        assert_eq!(q, CAP_QUESTION, "bounded question");

        // Stream cut in the middle of a line AND of a character (é = 2 bytes).
        let raw = "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\"}}]}\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"Paris, \"}}]}\n\n: ping\ndata: {\"choices\":[{\"delta\":{\"content\":\"été\"}}]}\n\ndata: [DONE]\n\n".as_bytes();
        let mut f = Stream::default();
        let mut all = Vec::new();
        for chunk in raw.chunks(7) {
            all.extend(f.push(chunk));
        }
        assert_eq!(all, vec![Chunk::Text("Paris, ".into()), Chunk::Text("été".into()), Chunk::End]);

        let mut f = Stream::default();
        assert!(f.push(b"{\"error\":{\"code\":503,\"message\":\"Loading model\"}}").is_empty());
        assert_eq!(f.finish(), vec![Chunk::Error("Loading model".into())], "error body without a newline");
        assert_eq!(argv(&setting(""), "q").last().map(String::as_str), Some("http://127.0.0.1:8080/v1/chat/completions"));
    }
}
