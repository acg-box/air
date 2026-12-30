//! Interpret shortcuts before ranking. Never send a partial query to an external service.
use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use crate::calculator::{self, Problem};

// The host displays these exact defaults and sends the complete edited table with its items.
pub(crate) const DEFAULT_KEYWORDS: &str = r#"{
	"clip": ["clip", "clipboard", "cb", "剪贴板"],
	"in": ["in", "mic", "input", "麦克风", "输入"],
	"out": ["out", "output", "输出"],
	"audio": ["audio", "音频"],
	"axe": ["axe", "kill", "进程"],
	"quit": ["quit"],
	"df": ["df", "define", "dict", "查词"],
	"sp": ["sp", "spell"],
	"open": ["open", "files", "文件"],
	"find": ["find", "reveal"],
	"ts": ["ts", "timestamp"],
	"ip": ["ip"],
	"google": ["google", "g"],
	"=": ["="],
	"lockScreen": ["lock", "锁屏"],
	"sleep": ["sleep", "休眠", "睡眠"],
	"sleepDisplay": ["displaysleep", "息屏"],
	"emptyTrash": ["empty", "emptytrash", "清空回收站"],
	"toggleTheme": ["toggle"],
	"lightMode": ["light"],
	"darkMode": ["dark"]
}"#;

#[derive(Deserialize)]
pub(crate) struct Catalog {
	items: Vec<Candidate>,
	keywords: HashMap<String, Vec<String>>,
}

pub(crate) struct Index {
	items: Vec<Candidate>,
	keywords: HashMap<String, String>,
}
impl Index {
	fn with_defaults(items: Vec<Candidate>) -> Self {
		let keywords = serde_json::from_str(DEFAULT_KEYWORDS).expect("Valid default keywords");

		Self::build(Catalog { items, keywords }).expect("Unique default keywords")
	}

	pub(crate) fn build(Catalog { mut items, keywords }: Catalog) -> Option<Self> {
		// Reject ambiguous edits before replacing the active index. Never pick a route
		// based on the iteration order of a JSON dictionary.
		let mut routes = HashMap::new();

		for (id, aliases) in keywords {
			for alias in aliases {
				if alias.is_empty() || alias.contains(char::is_whitespace) {
					return None;
				}

				if let Some(previous) = routes.insert(alias.to_lowercase(), id.clone())
					&& previous != id
				{
					return None;
				}
			}
		}
		for item in &mut items {
			item.name = item.name.to_lowercase();

			for alias in &mut item.aliases {
				*alias = alias.to_lowercase();
			}
		}

		Some(Self { items, keywords: routes })
	}

	fn ranked(&self, query: &str) -> Vec<&str> {
		let needle = query.to_lowercase();
		let mut hits: Vec<_> =
			self.items.iter().filter_map(|c| Some((c.rank(&needle)?, c))).collect();

		hits.sort_unstable_by(|(a, l), (b, r)| {
			b.cmp(a)
				.then_with(|| r.recent.cmp(&l.recent))
				.then_with(|| l.name.cmp(&r.name))
				.then_with(|| l.id.cmp(&r.id))
		});

		hits.into_iter()
			.take(if query.is_empty() { 7 } else { 80 })
			.map(|(_, c)| c.id.as_str())
			.collect()
	}

	pub(crate) fn query<'a>(&'a self, raw: &'a str) -> Response<'a> {
		let query = raw.trim();
		let mut response = Response { scope: "all", term: query, ..Response::default() };

		if raw.starts_with([' ', '\''])
			|| query.starts_with(['/', '~'])
			|| query.starts_with("file://")
		{
			response.scope = "files";
			response.term = query.strip_prefix('\'').unwrap_or(query).trim_start();

			return response;
		}

		let (_, suffix) = query.split_once(char::is_whitespace).unwrap_or((query, ""));
		// An installed name such as Google Chrome or Find My wins over
		// a plain-language keyword. A trailing space explicitly enters a mode.
		let lower = query.to_lowercase();

		if !lower.is_empty() && !raw.ends_with(char::is_whitespace) {
			let mut apps = self.items.iter().filter(|c| c.app);
			let exact = |c: &&Candidate| c.name == lower || c.aliases.contains(&lower);
			let named = apps.clone().any(|c| exact(&c));

			if let Some(base) = lower.strip_suffix(".app")
				&& !named
			{
				response.matches = apps
					.clone()
					.filter(|c| c.name == base || c.aliases.iter().any(|a| a == base))
					.map(|c| c.id.as_str())
					.collect();

				if !response.matches.is_empty() {
					return response;
				}
			}

			if named
				|| (!suffix.is_empty()
					&& apps.any(|c| {
						c.name.starts_with(&lower)
							|| c.aliases.iter().any(|a| a.starts_with(&lower))
					})) {
				response.matches = self.ranked(&lower);

				if named {
					response.matches.sort_by_key(|id| {
						!self.items.iter().any(|c| c.id == *id && c.app && exact(&c))
					});
				}

				return response;
			}
		}

		let title = match lower.as_str() {
			"clipboard history" => "clipboard",
			"audio input" => "input",
			"audio output" => "output",
			"audio devices" => "audio",
			"quit a process" => "processes",
			"quit an app" => "applications",
			"define a word" => "dictionary",
			"check spelling" => "spelling",
			"search files" => "files",
			"reveal in finder" => "reveal",
			_ => "",
		};

		if !title.is_empty() && !raw.ends_with(char::is_whitespace) {
			return Response { scope: title, ..Response::default() };
		}

		let prefix = lower.split_whitespace().next().unwrap_or_default();

		if !query.starts_with(['=', '＝'])
			&& let Some(id) = self.keywords.get(prefix)
			&& let Some(result) = self.keyword(id, raw, suffix.trim())
		{
			return result;
		}
		if query.len() <= 4_096 {
			response.calculate(query);
		}
		if response.value.is_none()
			&& response.scope == "all"
			&& query.len() <= 512
			&& !query.starts_with(['=', '＝'])
		{
			response.matches = self.ranked(query);
		}

		response
	}

	fn keyword<'a>(&'a self, id: &'a str, raw: &'a str, term: &'a str) -> Option<Response<'a>> {
		let scope = match id {
			"clip" => "clipboard",
			"in" => "input",
			"out" => "output",
			"audio" => "audio",
			"axe" => "processes",
			"quit" => "applications",
			"df" => "dictionary",
			"sp" => "spelling",
			"open" => "files",
			"find" => "reveal",
			"ts" => "timestamp",
			"ip" => "ip",
			"google" if raw.contains(char::is_whitespace) => "google",
			"=" => {
				// Alternate calculator words have the same semantics as a leading '='.
				let mut result = Response {
					scope: "calculator",
					term: if term.is_empty() { "=" } else { term },
					..Response::default()
				};

				result.calculate(&format!("={term}"));

				return Some(result);
			},
			"lockScreen" | "sleep" | "sleepDisplay" | "emptyTrash" | "toggleTheme"
			| "lightMode" | "darkMode"
				if term.is_empty() && self.items.iter().any(|c| c.id == id && !c.app) =>
			{
				// Commands only move in the list. The host still handles Return and confirmation.
				let query = raw.trim();
				let mut matches = self.ranked(query);

				matches.retain(|candidate| *candidate != id);
				matches.insert(0, id);

				return Some(Response {
					scope: "all",
					term: query,
					matches,
					..Response::default()
				});
			},
			_ => return None,
		};

		Some(Response { scope, term, ..Response::default() })
	}
}

impl Default for Index {
	fn default() -> Self {
		Self::with_defaults(Vec::new())
	}
}

#[derive(Default, Serialize)]
pub(crate) struct Response<'a> {
	scope: &'static str,
	term: &'a str,
	matches: Vec<&'a str>,
	value: Option<String>,
	rounded: bool,
	continuation: Option<String>,
	error: Option<String>,
}
impl Response<'_> {
	fn calculate(&mut self, query: &str) {
		match calculator::calculate(query) {
			Ok(answer) => {
				self.rounded = answer.rounded;
				self.value = Some(answer.value);
				self.continuation = Some(answer.continuation);
			},
			Err(Problem::Incomplete) => self.scope = "calculator",
			Err(Problem::Invalid(message)) => self.error = Some(message.into()),
			Err(Problem::Search) => {},
		}
	}
}

#[derive(Deserialize)]
struct Candidate {
	id: String,
	name: String,
	aliases: Vec<String>,
	#[serde(default)]
	uses: u32,
	#[serde(default)]
	recent: u64,
	#[serde(default)]
	priority: u8,
	#[serde(default)]
	app: bool,
}
impl Candidate {
	fn rank(&self, query: &str) -> Option<i32> {
		if query.is_empty() {
			return (self.uses > 0 || self.priority > 0).then_some(if self.uses > 0 {
				200 + self.uses.ilog2() as i32
			} else {
				i32::from(self.priority)
			});
		}

		let primary = score(&self.name, query, self.app);
		let alias =
			self.aliases.iter().filter_map(|a| score(a, query, false)).max().map(|n| n - 28);
		let quality = primary.max(alias)?;
		let frequency = self.uses.saturating_add(1).ilog2().min(6) as i32;

		Some(quality + frequency * 20 + i32::from(self.priority.min(20)))
	}
}

// Keep exact short names above popularity. Count words and acronym boundaries
// before falling back to an ordered subsequence.
fn score(label: &str, needle: &str, app_name: bool) -> Option<i32> {
	let penalty = i32::try_from(label.len().saturating_sub(needle.len()).min(25)).ok()?;

	if label == needle {
		return Some(1_000);
	}
	if label.starts_with(needle) {
		// Let a close app prefix beat a slightly shorter command before either is used.
		return Some(800 - penalty + if app_name { 4 } else { 0 });
	}

	if let Some(at) = label.find(needle) {
		let boundary = label[..at].ends_with(|c: char| !c.is_alphanumeric());

		return Some(if boundary { 720 } else { 570 } - penalty);
	}

	let mut chars = needle.chars().peekable();
	let mut gap = 0;
	let mut run = 0;
	let mut value = 240;
	let mut boundary = true;

	for c in label.chars() {
		if chars.next_if_eq(&c).is_some() {
			if boundary {
				value += 60;
			}
			if run > 0 {
				value += 10;
			}

			value -= gap;
			run += 1;
			gap = 0;

			if chars.peek().is_none() {
				return Some(value.min(510) - penalty);
			}
		} else {
			gap += if run > 0 { 6 } else { 2 };
			run = 0;
		}

		boundary = !c.is_alphanumeric();
	}

	None
}

#[cfg(test)]
mod tests {
	use crate::search::{Candidate, Catalog, Index};

	fn entry(id: &str, aliases: &[&str], count: u32) -> Candidate {
		Candidate {
			id: id.into(),
			name: id.into(),
			aliases: aliases.iter().map(|a| (*a).into()).collect(),
			uses: count,
			recent: 0,
			priority: 0,
			app: true,
		}
	}

	fn custom(items: Vec<Candidate>, keywords: &str) -> Index {
		let keywords = serde_json::from_str(keywords).expect("Valid keyword map");

		Index::build(Catalog { items, keywords }).expect("Unique keywords")
	}

	#[test]
	fn ambiguous_keywords_cannot_replace_the_index() {
		for raw in [
			r#"{"items":[],"keywords":{"in":["In"],"df":["IN"]}}"#,
			r#"{"items":[],"keywords":{"clip":["two words"]}}"#,
			r#"{"items":[],"keywords":{"out":[""]}}"#,
		] {
			assert!(Index::build(serde_json::from_str(raw).expect("Valid catalog")).is_none());
		}
	}

	#[test]
	fn edits_replace_the_defaults_and_preserve_case_in_the_term() {
		let index = custom(
			vec![entry("Word", &[], 0)],
			r#"{"df":["Word","释义"],"in":["listen"],"out":["play"],"google":["web"],"clip":[]}"#,
		);

		for (query, scope, term) in [
			("WORD　Air", "dictionary", "Air"),
			("释义 汉字", "dictionary", "汉字"),
			("listen USB", "input", "USB"),
			("pLaY   Speakers", "output", "Speakers"),
			("web", "all", "web"),
			("web ", "google", ""),
			("web Air", "google", "Air"),
			("word ", "dictionary", ""),
		] {
			let result = index.query(query);

			assert_eq!((result.scope, result.term), (scope, term), "{query}");
		}

		assert_eq!(index.query("word").matches, ["Word"]);

		for old in ["df Apple", "define Apple", "查词 苹果", "in", "out", "clip", "g Air"] {
			assert_eq!(index.query(old).scope, "all", "{old}");
		}
	}

	#[test]
	fn calculator_aliases_keep_explicit_and_implicit_math() {
		let index = custom(vec![], r#"{"=":["calc","算"]}"#);
		let prompt = index.query("calc ");

		assert_eq!((prompt.scope, prompt.term), ("calculator", "="));
		assert_eq!(index.query("calc 2+3").value.as_deref(), Some("5"));
		assert_eq!(index.query("算 42").value.as_deref(), Some("42"));
		assert_eq!(index.query("calc 5/").scope, "calculator");
		assert_eq!(index.query("calc 1/0").error, index.query("=1/0").error);

		for query in ["2+3", "=2+3", "= 2+3", "＝２＋３"] {
			assert_eq!(index.query(query).value.as_deref(), Some("5"), "{query}");
		}
	}

	#[test]
	fn system_aliases_promote_one_existing_command_only_on_an_exact_word() {
		let mut trash = entry("emptyTrash", &["em"], 0);

		trash.app = false;

		let index = custom(
			vec![trash, entry("Email", &[], 99), entry("Clean", &[], 0)],
			r#"{"emptyTrash":["em","Clean","清理"],"lockScreen":["x"]}"#,
		);

		for query in ["EM", "em ", "Clean ", "清理"] {
			let result = index.query(query);

			assert_eq!((result.scope, result.term), ("all", query.trim()));
			assert_eq!(result.matches[0], "emptyTrash");
			assert_eq!(result.matches.iter().filter(|id| **id == "emptyTrash").count(), 1);
		}

		assert_eq!(index.query("Clean").matches[0], "Clean");
		assert!(!index.query("em now").matches.contains(&"emptyTrash"));
		assert!(!index.query("x").matches.contains(&"lockScreen"));
	}

	#[test]
	fn direct_keywords_do_not_steal_prefixes() {
		let index = Index::with_defaults(vec![entry("Instruments", &[], 0)]);

		assert_eq!(index.query("ins").matches, ["Instruments"]);

		for (query, scope, term) in [
			("IN   Desk", "input", "Desk"),
			("out", "output", ""),
			("df 夜", "dictionary", "夜"),
			("axe Safari", "processes", "Safari"),
			("quit Safari", "applications", "Safari"),
			(" 查找", "files", "查找"),
			("~/folder", "files", "~/folder"),
			("sp apl", "spelling", "apl"),
			("g x", "google", "x"),
			("g", "all", "g"),
			("剪贴板", "clipboard", ""),
		] {
			let result = index.query(query);

			assert_eq!((result.scope, result.term), (scope, term));
		}
	}

	#[test]
	fn installed_names_win_over_commands() {
		let index = Index::with_defaults(vec![
			entry("Find My", &[], 0),
			entry("Google Chrome", &[], 0),
			entry("Audio MIDI Setup", &[], 0),
			entry("Safari", &[], 0),
			entry("地图", &["Google Maps"], 0),
		]);

		for q in [
			"find my",
			"find m",
			"google chr",
			"Google Chrome",
			"audio midi setup",
			"Safari.app",
			"Google Maps",
		] {
			let result = index.query(q);

			assert_eq!(result.scope, "all");
			assert_eq!(result.matches.len(), 1);
		}

		assert_eq!(index.query("g Chrome").scope, "google");
		assert_eq!(index.query("define a word ").term, "a word");

		for (q, mode) in [
			("Audio Input", "input"),
			("audio output", "output"),
			("Audio Devices", "audio"),
			("Quit a Process", "processes"),
			("Quit an App", "applications"),
			("Reveal in Finder", "reveal"),
			("clipboard history", "clipboard"),
			("Define a Word", "dictionary"),
		] {
			let result = index.query(q);

			assert_eq!((result.scope, result.term), (mode, ""));
		}

		assert_eq!(index.query("file:///Applications").scope, "files");
	}

	#[test]
	fn prefers_a_close_app_prefix_until_the_user_chooses_a_command() {
		let index = |uses| {
			let mut command = entry("Calculate", &["=", "calculator", "math"], uses);

			command.app = false;

			Index::with_defaults(vec![command, entry("Calculator", &[], 0)])
		};
		let fresh = index(0);

		assert_eq!(fresh.query("calc").matches, ["Calculator", "Calculate"]);
		assert_eq!(fresh.query("calculate").matches[0], "Calculate");
		assert_eq!(fresh.query("calculator").matches[0], "Calculator");
		assert_eq!(index(1).query("calc").matches[0], "Calculate");
	}

	#[test]
	fn continues_with_full_precision_and_without_unit_labels() {
		let index = Index::default();

		for (query, display, continuation, suffix, expected) in [
			("1/3", "0.333333333333333", "(1/3)", "*3-1", "0"),
			("20 min to h", "0.333333333333333 h", "(1/3)", "*60-20", "0"),
			("1/10", "0.1", "0.1", "*10", "1"),
			("sqrt(2)", "1.414213562373095", "sqrt(2)", "^2-2", "0"),
			("cbrt(2)", "1.259921049894873", "cbrt(2)", "^3-2", "0"),
			("pi+1/3", "3.474925986923127", "(pi+1/3)", "-1/3-pi", "0"),
			("(pi+1/3)", "3.474925986923127", "(pi+1/3)", "-1/3-pi", "0"),
			("-2/3", "-0.666666666666667", "(-2/3)", "^2*9", "4"),
			("255 to hex", "0xff", "0xff", "+1", "256"),
			("-255 to octal", "-0o377", "(-0o377)", "^2", "65025"),
			("-1/2", "-0.5", "(-0.5)", "^2", "0.25"),
			("1-3", "-2", "(-2)", "^2", "4"),
		] {
			let result = index.query(query);

			assert_eq!(result.value.as_deref(), Some(display), "{query}");
			assert_eq!(result.continuation.as_deref(), Some(continuation), "{query}");

			let next = format!("={}{suffix}", result.continuation.unwrap());

			assert_eq!(index.query(&next).value.as_deref(), Some(expected), "{next}");
		}
	}

	#[test]
	fn labels_only_the_rounded_preview() {
		let index = Index::default();

		for query in ["1/3", "1+1e-16", "sqrt(2)", "20 min to h"] {
			assert!(index.query(query).rounded, "{query}");
		}
		for query in ["1/2", "1+1e-16-1", "sqrt(2)^2", "255 to hex", "36 km/h in m/s"] {
			assert!(!index.query(query).rounded, "{query}");
		}
	}

	#[test]
	fn stays_in_the_calculator_between_operands() {
		let index = Index::default();

		for query in ["23*", "23*14+", "2+(", "19.99 *", "200/", "(1+2", "２＋", "=", "=sin("] {
			let result = index.query(query);

			assert_eq!(result.scope, "calculator", "{query}");
			assert!(result.matches.is_empty() && result.error.is_none(), "{query}");
			assert!(result.value.is_none() && result.continuation.is_none(), "{query}");
		}
		for (query, expected) in [("23*1", "23"), ("23*14", "322"), ("23*14+5", "327")] {
			assert_eq!(index.query(query).value.as_deref(), Some(expected), "{query}");
		}
	}

	#[test]
	fn preserves_non_math_searches_and_exact_app_names() {
		let index = Index::with_defaults(vec![entry("1Password", &[], 0), entry("2+", &[], 0)]);

		for query in [
			"23",
			"19.99",
			"-",
			"Air",
			"Air(",
			"1-Password",
			"1-Password2",
			"1Password",
			"2+",
			"192.0.2.1",
			"example.com/",
			"https://example.com/2+",
			"2.3.4",
			"2 days ago",
		] {
			let result = index.query(query);

			assert_eq!(result.scope, "all", "{query}");
			assert!(result.error.is_none() && result.value.is_none(), "{query}");
			assert!(result.continuation.is_none(), "{query}");
		}

		assert_eq!(index.query("2+").matches, ["2+"]);
		assert_eq!(index.query("1P").matches, ["1Password"]);
	}

	#[test]
	fn remembers_choices_without_overriding_exact_matches() {
		let index = Index::with_defaults(vec![
			entry("Terminal", &["终端"], 0),
			entry("Term", &[], 0),
			entry("Termius", &[], 15),
			entry("System Settings", &["设置"], 0),
		]);

		assert_eq!(index.query("").matches, ["Termius"]);
		assert_eq!(index.query("te").matches[0], "Termius");
		assert_eq!(index.query("term").matches[0], "Term");
		assert_eq!(index.query("终端").matches, ["Terminal"]);
		assert_eq!(index.query("trml").matches, ["Terminal"]);
		assert_eq!(index.query("syse").matches, ["System Settings"]);
	}
}
