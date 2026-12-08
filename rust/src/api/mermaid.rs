//! Bounded Mermaid flowchart/sequence parser, ported from `parseMermaid`
//! in `lib/core/render/rich_blocks.dart`. Anything outside the bounds
//! returns an empty string and stays a code fence in Dart.

use std::collections::HashMap;

const MAX_CHARS: usize = 16 * 1024;
const MAX_LINES: usize = 300;
const MAX_LINE_CHARS: usize = 400;

fn is_markup_space(c: char) -> bool {
    matches!(c,
        ' ' | '\t'..='\r' | '\u{a0}' | '\u{1680}' | '\u{2000}'..='\u{200a}'
        | '\u{2028}' | '\u{2029}' | '\u{202f}' | '\u{205f}' | '\u{3000}' | '\u{feff}')
}

fn trim(s: &str) -> &str {
    s.trim_matches(is_markup_space)
}
fn trim_right(s: &str) -> &str {
    s.trim_end_matches(is_markup_space)
}

#[derive(Clone)]
struct Node {
    id: String,
    label: String,
    shape: String,
}

fn node(raw: &str) -> Option<Node> {
    let raw = trim(raw);
    let id_end = raw
        .find(|c: char| !(c.is_ascii_alphanumeric() || c == '_'))
        .unwrap_or(raw.len());
    if id_end == 0 {
        return None;
    }
    let id = &raw[..id_end];
    let rest = &raw[id_end..];
    if rest.is_empty() {
        return Some(Node {
            id: id.into(),
            label: id.into(),
            shape: "round".into(),
        });
    }
    let (open, close, shape) = match rest.chars().next().unwrap() {
        '[' => ('[', ']', "rect"),
        '{' => ('{', '}', "diamond"),
        '(' => ('(', ')', "round"),
        _ => return None,
    };
    let _ = open;
    if !rest.ends_with(close) || rest.len() < 3 {
        return None;
    }
    let label = &rest[1..rest.len() - 1];
    if label.is_empty() || label.contains(close) {
        return None;
    }
    Some(Node {
        id: id.into(),
        label: label.into(),
        shape: shape.into(),
    })
}

fn mermaid_link(line: &str) -> Option<(String, String, Option<String>)> {
    for arrow in ["-->", "---"] {
        let labels = arrow == "-->";
        let mut search = 0;
        while let Some(rel) = line[search..].find(arrow) {
            let at = search + rel;
            if at >= 2 && is_markup_space(line[..at].chars().last().unwrap()) {
                let mut rest = at + arrow.len();
                let mut label = None;
                if labels && line[rest..].starts_with('|') {
                    if let Some(close_rel) = line[rest + 1..].find('|') {
                        let close = rest + 1 + close_rel;
                        if close > rest + 1 {
                            label = Some(line[rest + 1..close].to_string());
                            rest = close + 1;
                        }
                    }
                }
                if rest < line.len()
                    && is_markup_space(line[rest..].chars().next().unwrap())
                {
                    let from = trim_right(&line[..at]);
                    let to = trim(&line[rest..]);
                    if !from.is_empty() && !to.is_empty() {
                        return Some((from.into(), to.into(), label));
                    }
                }
            }
            search = at + 1;
        }
    }
    None
}

fn sequence_message(line: &str) -> Option<(String, String, String)> {
    let n = line.len();
    let token_end = line
        .find(is_markup_space)
        .unwrap_or(n);
    let arrow_at = |at: usize| line[at..].starts_with("->") || line[at..].starts_with("-->>");
    let mut arrow: Option<usize> = None;
    let mut search = 1;
    while search < token_end {
        match line[search..token_end].find('-') {
            Some(rel) => {
                let at = search + rel;
                if arrow_at(at) {
                    arrow = Some(at);
                    break;
                }
                search = at + 1;
            }
            None => break,
        }
    }
    let arrow = match arrow {
        Some(a) => a,
        None => {
            if token_end == 0 {
                return None;
            }
            let mut next = token_end;
            while next < n && is_markup_space(line[next..].chars().next().unwrap()) {
                next += line[next..].chars().next().unwrap().len_utf8();
            }
            if next >= n || !arrow_at(next) {
                return None;
            }
            next
        }
    };
    let from = trim_right(&line[..arrow]);
    if from.is_empty() {
        return None;
    }
    for mark in ["-->>", "->>", "->"] {
        if !line[arrow..].starts_with(mark) {
            continue;
        }
        let mut start = arrow + mark.len();
        while start < n && is_markup_space(line[start..].chars().next().unwrap()) {
            start += line[start..].chars().next().unwrap().len_utf8();
        }
        let mut end = start;
        while end < n && !is_markup_space(line[end..].chars().next().unwrap()) {
            end += line[end..].chars().next().unwrap().len_utf8();
        }
        let mut colon = if start + 1 < end {
            line[start + 1..end].find(':').map(|r| start + 1 + r)
        } else {
            None
        };
        if colon.is_none() {
            let mut c = end;
            while c < n && is_markup_space(line[c..].chars().next().unwrap()) {
                c += line[c..].chars().next().unwrap().len_utf8();
            }
            if c < n && line[c..].starts_with(':') {
                colon = Some(c);
            } else {
                continue;
            }
        }
        let colon = colon.unwrap();
        if end <= start || colon + 1 >= n {
            continue;
        }
        let to = trim_right(&line[start..colon]);
        if to.is_empty() {
            continue;
        }
        return Some((
            from.into(),
            to.into(),
            trim(&line[colon + 1..]).into(),
        ));
    }
    None
}

fn model_json(kind: &str, direction: &str, nodes: &[Node], edges: &[(String, String, Option<String>)]) -> String {
    serde_json::json!({
        "kind": kind,
        "direction": direction,
        "nodes": nodes.iter().map(|n| serde_json::json!({
            "id": n.id, "label": n.label, "shape": n.shape,
        })).collect::<Vec<_>>(),
        "edges": edges.iter().map(|(from, to, label)| serde_json::json!({
            "from": from, "to": to, "label": label,
        })).collect::<Vec<_>>(),
    })
    .to_string()
}

/// Parse a bounded Mermaid diagram to JSON, or "" when it is not one.
/// Mirrors Dart `parseMermaid` (without its memo, which stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn parse_mermaid(source: String) -> String {
    if source.encode_utf16().count() > MAX_CHARS {
        return String::new();
    }
    let lines: Vec<&str> = source
        .split('\n')
        .map(trim)
        .filter(|line| !line.is_empty() && !line.starts_with("%%"))
        .collect();
    if lines.is_empty() || lines.len() > MAX_LINES {
        return String::new();
    }
    let header = lines[0].to_lowercase();
    if header.starts_with("sequencediagram") {
        let mut order: Vec<String> = Vec::new();
        let mut nodes: HashMap<String, Node> = HashMap::new();
        let mut edges = Vec::new();
        for line in &lines[1..] {
            if line.encode_utf16().count() > MAX_LINE_CHARS {
                continue;
            }
            let Some((from, to, label)) = sequence_message(line) else {
                continue;
            };
            for id in [&from, &to] {
                if !nodes.contains_key(id) {
                    order.push(id.clone());
                    nodes.insert(
                        id.clone(),
                        Node {
                            id: id.clone(),
                            label: id.clone(),
                            shape: "actor".into(),
                        },
                    );
                }
            }
            edges.push((from, to, Some(label)));
        }
        if edges.is_empty() {
            return String::new();
        }
        let nodes: Vec<Node> = order.iter().map(|id| nodes[id].clone()).collect();
        return model_json("sequence", "TD", &nodes, &edges);
    }
    if !header.starts_with("flowchart") && !header.starts_with("graph") {
        return String::new();
    }
    let parts: Vec<&str> = header.split(is_markup_space).filter(|p| !p.is_empty()).collect();
    let direction = if parts.len() > 1 {
        parts[1].to_uppercase()
    } else {
        "TD".into()
    };
    let mut order: Vec<String> = Vec::new();
    let mut nodes: HashMap<String, Node> = HashMap::new();
    let mut edges = Vec::new();
    let put = |n: Node, order: &mut Vec<String>, nodes: &mut HashMap<String, Node>| {
        if !nodes.contains_key(&n.id) {
            order.push(n.id.clone());
        }
        nodes.insert(n.id.clone(), n);
    };
    for line in &lines[1..] {
        if line.encode_utf16().count() > MAX_LINE_CHARS {
            continue;
        }
        let Some((from_raw, to_raw, label)) = mermaid_link(line) else {
            if let Some(lone) = node(line) {
                if !nodes.contains_key(&lone.id) {
                    order.push(lone.id.clone());
                    nodes.insert(lone.id.clone(), lone);
                }
            }
            continue;
        };
        let (Some(from), Some(to)) = (node(&from_raw), node(&to_raw)) else {
            continue;
        };
        edges.push((from.id.clone(), to.id.clone(), label));
        put(from, &mut order, &mut nodes);
        put(to, &mut order, &mut nodes);
    }
    if nodes.is_empty() {
        return String::new();
    }
    let nodes: Vec<Node> = order.iter().map(|id| nodes[id].clone()).collect();
    let direction = if direction == "LR" || direction == "RL" {
        direction.as_str()
    } else {
        "TD"
    };
    model_json("flowchart", direction, &nodes, &edges)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(source: &str) -> serde_json::Value {
        serde_json::from_str(&parse_mermaid(source.to_string())).unwrap()
    }

    #[test]
    fn flowchart_with_shapes_and_label() {
        let model = parse("flowchart LR\nA[Start] -->|yes| B{Ok?}\nB{Ok?} --> C(Done)");
        assert_eq!(model["kind"], "flowchart");
        assert_eq!(model["direction"], "LR");
        assert_eq!(model["nodes"][0]["shape"], "rect");
        assert_eq!(model["nodes"][1]["shape"], "diamond");
        assert_eq!(model["edges"][0]["label"], "yes");
    }

    #[test]
    fn sequence() {
        let model = parse("sequenceDiagram\nAlice->>Bob: Hello\nBob-->>Alice: Hi");
        assert_eq!(model["kind"], "sequence");
        assert_eq!(model["edges"].as_array().unwrap().len(), 2);
        assert_eq!(model["nodes"][0]["shape"], "actor");
    }

    #[test]
    fn rejects_non_diagrams_and_bad_arrows() {
        assert_eq!(parse_mermaid("hello".into()), "");
        assert_eq!(parse_mermaid("flowchart TD\nA ---> B".into()), "");
        assert_eq!(parse_mermaid("sequenceDiagram\n".into()), "");
    }
}
