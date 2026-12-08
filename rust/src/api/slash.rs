//! Local slash-command suggestion ranking, ported from
//! `ngLocalSlashSuggestions` in `lib/nextgen/data/slash_suggest.dart`.
//!
//! Dart still owns the catalog (which names resolve to something a send
//! would run) and passes candidate rows plus alias rows as JSON; Rust does
//! the dedupe and prefix/alias/contains ranking with the same order and
//! limit. Any failure falls back to the Dart original.

use serde_json::{json, Value};
use std::collections::HashSet;

fn suggestion(name: &str, description: &str, kind: &str) -> Value {
    json!({
        "label": format!("/{name}"),
        "insert": format!("/{name}"),
        "description": description,
        "kind": kind,
    })
}

/// Rank local slash suggestions. Input JSON:
/// `{query, limit, rows: [{name, description, skill, resolvable}],
///   aliases: [{alias, target, description, resolvable}]}`
/// where `description` on an alias row is the resolved command's
/// description (empty when it has none). Output is a JSON array of
/// `{label, insert, description, kind}`.
#[flutter_rust_bridge::frb(sync)]
pub fn rank_local_slash_suggestions(input: String) -> String {
    let Ok(parsed) = serde_json::from_str::<Value>(&input) else {
        return "[]".to_string();
    };
    let query = parsed["query"].as_str().unwrap_or("").to_lowercase();
    let limit = parsed["limit"].as_u64().unwrap_or(60) as usize;

    let mut known: HashSet<String> = HashSet::new();
    let mut rows: Vec<(String, String, bool)> = Vec::new();
    if let Some(list) = parsed["rows"].as_array() {
        for row in list {
            let Some(name) = row["name"].as_str() else {
                continue;
            };
            if !known.insert(name.to_lowercase()) {
                continue;
            }
            // Only what a send would run (Dart catalog.resolve).
            if row["resolvable"].as_bool() != Some(true) {
                continue;
            }
            rows.push((
                name.to_string(),
                row["description"].as_str().unwrap_or("").to_string(),
                row["skill"].as_bool() == Some(true),
            ));
        }
    }

    let mut prefix: Vec<Value> = Vec::new();
    let mut contains: Vec<Value> = Vec::new();
    for (name, description, skill) in &rows {
        let lower = name.to_lowercase();
        let kind = if *skill { "skill" } else { "command" };
        if lower.starts_with(&query) {
            prefix.push(suggestion(name, description, kind));
        } else if lower.contains(&query) {
            contains.push(suggestion(name, description, kind));
        }
    }

    // An alias the user is typing shows as typed, described by its command.
    // Not while browsing a bare `/`.
    let mut aliases: Vec<Value> = Vec::new();
    if !query.is_empty() {
        if let Some(list) = parsed["aliases"].as_array() {
            for row in list {
                let Some(alias) = row["alias"].as_str() else {
                    continue;
                };
                if !alias.starts_with(&query) || known.contains(alias) {
                    continue;
                }
                if row["resolvable"].as_bool() != Some(true) {
                    continue;
                }
                let description = row["description"].as_str().unwrap_or("");
                let description = if description.is_empty() {
                    format!("/{}", row["target"].as_str().unwrap_or(""))
                } else {
                    description.to_string()
                };
                aliases.push(suggestion(alias, &description, "command"));
            }
        }
    }

    let ranked: Vec<Value> = prefix
        .into_iter()
        .chain(aliases)
        .chain(contains)
        .take(limit)
        .collect();
    Value::Array(ranked).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rank(input: Value) -> Value {
        serde_json::from_str(&rank_local_slash_suggestions(input.to_string())).unwrap()
    }

    #[test]
    fn prefix_alias_contains_order_and_dedupe() {
        let out = rank(json!({
            "query": "b",
            "limit": 60,
            "rows": [
                {"name": "bg", "description": "background", "skill": false, "resolvable": true},
                {"name": "BG", "description": "dupe", "skill": false, "resolvable": true},
                {"name": "web", "description": "search", "skill": true, "resolvable": true},
                {"name": "broken", "description": "", "skill": false, "resolvable": false},
                {"name": "help", "description": "", "skill": false, "resolvable": true}
            ],
            "aliases": [
                {"alias": "b", "target": "bg", "description": "", "resolvable": true},
                {"alias": "bg", "target": "bg", "description": "", "resolvable": true},
                {"alias": "zz", "target": "bg", "description": "", "resolvable": true}
            ]
        }));
        let labels: Vec<&str> = out
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v["label"].as_str().unwrap())
            .collect();
        // prefix bg, alias /b (described by target), contains web; broken is
        // unresolvable, help does not contain b.
        assert_eq!(labels, ["/bg", "/b", "/web"]);
        assert_eq!(out[1]["description"], "/bg");
        assert_eq!(out[2]["kind"], "skill");
    }

    #[test]
    fn bare_slash_and_limit() {
        let out = rank(json!({
            "query": "",
            "limit": 2,
            "rows": [
                {"name": "a", "description": "", "skill": false, "resolvable": true},
                {"name": "b", "description": "", "skill": false, "resolvable": true},
                {"name": "c", "description": "", "skill": false, "resolvable": true}
            ],
            "aliases": [
                {"alias": "x", "target": "a", "description": "", "resolvable": true}
            ]
        }));
        assert_eq!(out.as_array().unwrap().len(), 2);
        assert_eq!(out[0]["label"], "/a");
    }
}
