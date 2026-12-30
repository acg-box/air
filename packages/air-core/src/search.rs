//! Interpret shortcuts before ranking. Never send a partial query to an external service.
use std::{
	collections::{HashMap, HashSet},
	iter,
	sync::LazyLock,
};

use serde::{Deserialize, Serialize};

use crate::calculator::{self, Problem};

// The host displays these exact defaults and sends the complete edited table with its items.
pub(crate) const DEFAULT_KEYWORDS: &str = r#"{
	"clip": "clip",
	"in": "in",
	"out": "out",
	"audio": "audio",
	"axe": "axe",
	"quit": "quit",
	"df": "define",
	"sp": "spell",
	"open": "open",
	"find": "find",
	"ts": "timestamp",
	"ip": "ip",
	"google": "google",
	"=": "=",
	"lockScreen": "lock",
	"sleep": "sleep",
	"sleepDisplay": "displaysleep",
	"emptyTrash": "empty",
	"toggleTheme": "toggle",
	"lightMode": "light",
	"darkMode": "dark"
}"#;

// Leave room between match classes for frequency and recency to order peers.
// A title or word prefix outranks initials, followed by a substring or loose subsequence.
const NAME_PREFIX: i32 = 1_500;
const WORD_PREFIX: i32 = 1_280;

static DEFAULTS: LazyLock<HashMap<String, String>> =
	LazyLock::new(|| serde_json::from_str(DEFAULT_KEYWORDS).expect("Valid default keywords"));

#[derive(Deserialize)]
pub(crate) struct Catalog {
	items: Vec<Candidate>,
	keywords: HashMap<String, String>,
}

pub(crate) struct Index {
	items: Vec<Candidate>,
	keywords: HashMap<String, String>,
}
impl Index {
	fn with_defaults(items: Vec<Candidate>) -> Self {
		Self::build(Catalog { items, keywords: DEFAULTS.clone() }).expect("Unique default keywords")
	}

	pub(crate) fn build(Catalog { mut items, mut keywords }: Catalog) -> Option<Self> {
		let mut seen = HashSet::new();

		for (id, word) in &mut keywords {
			word.make_ascii_lowercase();

			if !(id == "=" && word == "=")
				&& (word.len() > 32
					|| !word.starts_with(|c: char| c.is_ascii_alphabetic())
					|| !word.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-')))
			{
				return None;
			}
			if !seen.insert(word.as_str()) {
				return None;
			}
		}
		for item in &mut items {
			for word in &mut item.pinyin {
				word.make_ascii_lowercase();
			}
			for name in iter::once(&mut item.name).chain(&mut item.aliases) {
				if let Some(initials) = initials(name) {
					item.initials.push(initials);
				}

				*name = name.to_lowercase();
			}
		}

		Some(Self { items, keywords })
	}

	fn ranked(&self, query: &str) -> Vec<&str> {
		let needle = query.to_lowercase();
		let mut hits: Vec<_> = self
			.items
			.iter()
			.filter_map(|c| {
				let keyword = if c.app { None } else { self.keywords.get(&c.id) };

				Some((c.rank(&needle, keyword.map(String::as_str))?, c))
			})
			.collect();

		hits.sort_unstable_by(|(a, l), (b, r)| {
			b.cmp(a)
				.then_with(|| r.recent.cmp(&l.recent))
				.then_with(|| l.name.cmp(&r.name))
				.then_with(|| l.id.cmp(&r.id))
		});

		// The host applies the user's row limit to the empty query.
		hits.into_iter().take(80).map(|(_, c)| c.id.as_str()).collect()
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
		let lower = query.to_lowercase();
		let prefix = lower.split_whitespace().next().unwrap_or_default();
		let exact = self.keywords.iter().find(|(_, word)| *word == prefix);
		let custom = exact.is_some_and(|(id, word)| DEFAULTS.get(id) != Some(word));

		// An installed name such as Google Chrome or Find My wins over
		// a plain-language keyword. A trailing space explicitly enters a mode.
		if !lower.is_empty() && !raw.ends_with(char::is_whitespace) {
			let mut apps = self.items.iter().filter(|c| c.app);
			let same_name = |c: &Candidate| c.name == lower || c.aliases.contains(&lower);
			let named = apps.clone().any(same_name);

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

			let starts = |name: &String| {
				name.starts_with(&lower)
					|| (exact.is_none() && prefix.len() > 1 && word_prefixes(name, &lower))
			};

			if named
				|| (!custom
					&& !suffix.is_empty()
					&& apps.any(|c| starts(&c.name) || c.aliases.iter().any(starts)))
			{
				response.matches = self.ranked(&lower);

				if named {
					response.matches.sort_by_key(|id| {
						!self.items.iter().any(|c| c.id == *id && c.app && same_name(c))
					});
				}

				return response;
			}
		}
		// A custom keyword keeps its argument even when the two words form a search alias.
		// A translated title can also carry its English name in the searchable labels.
		if !custom
			&& !suffix.is_empty()
			&& !raw.ends_with(char::is_whitespace)
			&& let Some(item) = self
				.items
				.iter()
				.find(|c| !c.app && (c.name == lower || c.aliases.contains(&lower)))
		{
			if self.keywords.contains_key(&item.id)
				&& let Some(scope) = mode(&item.id)
			{
				return Response { scope, ..Response::default() };
			}

			response.matches = self.ranked(&lower);

			return response;
		}

		let explicit = query.starts_with(['=', '＝']);

		if !explicit
			&& let Some((id, _)) = exact
			&& let Some(result) = self.keyword(id, raw, suffix.trim())
		{
			return result;
		}
		if query.len() <= 4_096 {
			response.calculate(query);
		}
		if explicit || response.value.is_some() || response.scope == "calculator" {
			return response;
		}
		if exact.is_none()
			&& response.error.is_none()
			&& raw.contains(char::is_whitespace)
			&& let Some(id) = self.abbreviation(prefix)
			&& let Some(result) = self.keyword(id, raw, suffix.trim())
		{
			return result;
		}
		if query.len() <= 512 {
			response.matches = self.ranked(&lower);
		}

		response
	}

	// A space can complete an unambiguous shorthand. With no space, only rank the results.
	fn abbreviation(&self, prefix: &str) -> Option<&str> {
		if prefix.is_empty() || !prefix.bytes().all(|b| b.is_ascii_lowercase()) {
			return None;
		}

		let mut best = 0;
		let mut unique = None;

		for (id, word) in &self.keywords {
			let strength = shorthand(word, prefix);

			if strength > best {
				unique = Some(id.as_str());
				best = strength;
			} else if strength == best {
				unique = None;
			}
		}

		// Only web search accepts a unique single initial. Never complete a system action.
		unique.filter(|id| {
			(prefix.len() > 1 || *id == "google") && (mode(id).is_some() || *id == "=")
		})
	}

	fn keyword<'a>(&'a self, id: &'a str, raw: &'a str, term: &'a str) -> Option<Response<'a>> {
		match id {
			"google" if !raw.contains(char::is_whitespace) => None,
			"=" => {
				// Alternate calculator words have the same semantics as a leading '='.
				let mut result = Response {
					scope: "calculator",
					term: if term.is_empty() { "=" } else { term },
					..Response::default()
				};

				result.calculate(&format!("={term}"));

				Some(result)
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

				Some(Response { scope: "all", term: query, matches, ..Response::default() })
			},
			_ => Some(Response { scope: mode(id)?, term, ..Response::default() }),
		}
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
	pinyin: Vec<String>,
	#[serde(skip)]
	initials: Vec<String>,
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
	fn rank(&self, query: &str, keyword: Option<&str>) -> Option<i32> {
		if query.is_empty() {
			return (self.uses > 0 || self.priority > 0).then_some(if self.uses > 0 {
				200 + self.uses.ilog2() as i32
			} else {
				i32::from(self.priority)
			});
		}

		// An app's alternate names include the original bundle name. A
		// command synonym gets a small penalty that learning can overcome.
		let title = if self.app { NAME_PREFIX + 4 } else { NAME_PREFIX };
		let primary = score(&self.name, query, title);
		let alias = self
			.aliases
			.iter()
			// Pinyin spellings and their initials are generated search aids.
			// Scattered letters in them can match unrelated app names.
			.chain(self.pinyin.iter().filter(|word| word.starts_with(query)))
			.filter_map(|a| score(a, query, title))
			.max()
			.map(|n| if self.app { n } else { n - 28 });
		let letters = self
			.initials
			.iter()
			.filter(|s| query.len() > 1 && s.starts_with(query))
			.map(|s| if s == query { 1_080 } else { 1_040 })
			.max();
		let command = keyword.and_then(|word| {
			if query.len() >= 2 && word.starts_with(query) {
				score(word, query, NAME_PREFIX).map(|n| n + 12)
			} else if shorthand(word, query) == 2 {
				Some(810 - i32::try_from(word.len()).ok()?)
			} else {
				score(word, query, NAME_PREFIX)
			}
		});
		// A built-in's default priority does not count as a learned preference
		// for its synonyms.
		let direct =
			primary.max(letters).max(command).map(|n| n + i32::from(self.priority.min(20)));
		let quality = direct.max(alias)?;
		let frequency = self.uses.saturating_add(1).ilog2().min(6) as i32;

		Some(quality + frequency * 20)
	}
}

fn mode(id: &str) -> Option<&'static str> {
	Some(match id {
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
		"google" => "google",
		_ => return None,
	})
}

// Prefer a contiguous start over skipped letters. Short vowel fragments are often
// ordinary words in a phrase. Keep them in search instead of redirecting that phrase.
fn shorthand(word: &str, needle: &str) -> u8 {
	if needle.is_empty()
		|| word.len() <= needle.len()
		|| word.as_bytes().first() != needle.as_bytes().first()
	{
		return 0;
	}
	if needle.len() == 1 {
		return 1;
	}

	let vowel = |b: u8| matches!(b, b'a' | b'e' | b'i' | b'o' | b'u');
	let consonants = !needle.bytes().any(vowel);

	if word.starts_with(needle) {
		return if consonants
			|| (needle.len() >= 3
				&& (!needle.ends_with(['a', 'e', 'i', 'o', 'u'])
					|| needle.len() * 3 >= word.len() * 2))
		{
			3
		} else {
			0
		};
	}
	if !consonants {
		return 0;
	}

	let mut letters = word.bytes().take(needle.len() * 2 + 1);

	if needle.bytes().all(|b| letters.any(|letter| letter == b)) { 2 } else { 0 }
}

// Index initials once, before case folding removes camel-case boundaries.
fn initials(label: &str) -> Option<String> {
	let mut previous = ' ';
	let mut result = String::new();

	for c in label.chars() {
		if c.is_alphanumeric()
			&& (!previous.is_alphanumeric() || (c.is_uppercase() && previous.is_lowercase()))
		{
			result.extend(c.to_lowercase());
		}

		previous = c;
	}

	result.chars().nth(1).map(|_| result)
}

// Match "vis stu" to "Visual Studio Code" before treating it as a loose subsequence.
fn word_prefixes(label: &str, query: &str) -> bool {
	if !query.contains(char::is_whitespace) {
		return false;
	}

	let mut words = label.split_whitespace();

	query.split_whitespace().all(|part| words.next().is_some_and(|word| word.starts_with(part)))
}

fn score(label: &str, needle: &str, prefix: i32) -> Option<i32> {
	let penalty = i32::try_from(label.len().saturating_sub(needle.len()).min(25)).ok()?;

	if label == needle {
		return Some(1_800);
	}
	if label.starts_with(needle) {
		return Some(prefix - penalty);
	}
	if word_prefixes(label, needle) {
		return Some(WORD_PREFIX - penalty);
	}

	if let Some(at) = label.find(needle) {
		let boundary = label[..at].ends_with(|c: char| !c.is_alphanumeric());

		return Some(if boundary { WORD_PREFIX } else { 570 } - penalty);
	}

	let mut chars = needle.chars().peekable();
	let mut gap = 0;
	let mut run = 0;
	let mut value = 240;
	let mut boundary = true;
	let mut started = false;

	for c in label.chars() {
		// Start a loose abbreviation at a word boundary. A continuous
		// substring is still allowed anywhere by the check above.
		if (started || boundary) && chars.next_if_eq(&c).is_some() {
			started = true;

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
				return Some(value.min(360) - penalty);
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
			pinyin: Vec::new(),
			initials: Vec::new(),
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

	fn command(id: &str, title: &str, aliases: &[&str]) -> Candidate {
		Candidate { app: false, name: title.into(), ..entry(id, aliases, 0) }
	}

	#[test]
	fn accepts_one_distinct_english_keyword_per_action() {
		for raw in [
			r#"{"in":"In","df":"IN"}"#,
			r#"{"clip":"two words"}"#,
			r#"{"out":""}"#,
			r#"{"df":"查词"}"#,
			r#"{"axe":"="}"#,
			r#"{"df":"123word"}"#,
			r#"{"in":"-mic"}"#,
			r#"{"in":"abcdefghijklmnopqrstuvwxyz1234567"}"#,
		] {
			let keywords = serde_json::from_str(raw).expect("Valid keyword table");

			assert!(Index::build(Catalog { items: vec![], keywords }).is_none(), "{raw}");
		}

		assert!(
			serde_json::from_str::<Catalog>(r#"{"items":[],"keywords":{"df":["df","define"]}}"#)
				.is_err()
		);

		let index = custom(vec![], r#"{"df":"Word_2-test"}"#);

		assert_eq!(index.query("word_2-test 词语").scope, "dictionary");
	}

	#[test]
	fn edits_replace_the_defaults_and_preserve_case_in_the_term() {
		let index = custom(
			vec![entry("Word", &[], 0)],
			r#"{"df":"Word","in":"listen","out":"play","google":"web"}"#,
		);

		for (query, scope, term) in [
			("WORD　Air", "dictionary", "Air"),
			("word 汉字", "dictionary", "汉字"),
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

		let moved = custom(vec![], r#"{"df":"lookup","in":"df","out":"google","google":"search"}"#);

		assert_eq!(moved.query("df").scope, "input");
		assert_eq!(moved.query("google desk").scope, "output");
		assert_eq!(moved.query("g result").scope, "all");
	}

	#[test]
	fn calculator_keyword_keeps_explicit_and_implicit_math() {
		let index = custom(vec![], r#"{"=":"calc"}"#);
		let prompt = index.query("calc ");

		assert_eq!((prompt.scope, prompt.term), ("calculator", "="));
		assert_eq!(index.query("calc 2+3").value.as_deref(), Some("5"));
		assert_eq!(index.query("calc 42").value.as_deref(), Some("42"));
		assert_eq!(index.query("calc 5/").scope, "calculator");
		assert_eq!(index.query("calc 1/0").error, index.query("=1/0").error);

		for query in ["2+3", "=2+3", "= 2+3", "＝２＋３"] {
			assert_eq!(index.query(query).value.as_deref(), Some("5"), "{query}");
		}
	}

	#[test]
	fn system_words_only_promote_an_existing_command() {
		let index = custom(
			vec![command("emptyTrash", "Empty Trash", &["clean"]), entry("Clean", &[], 0)],
			r#"{"emptyTrash":"Clean","lockScreen":"x"}"#,
		);

		for query in ["clean ", "Clean "] {
			let result = index.query(query);

			assert_eq!((result.scope, result.term), ("all", query.trim()));
			assert_eq!(result.matches[0], "emptyTrash");
			assert_eq!(result.matches.iter().filter(|id| **id == "emptyTrash").count(), 1);
		}

		assert_eq!(index.query("Clean").matches[0], "Clean");
		assert!(!index.query("clean now").matches.contains(&"emptyTrash"));
		assert!(!index.query("x").matches.contains(&"lockScreen"));
	}

	#[test]
	fn custom_keywords_keep_arguments_that_complete_a_search_label() {
		let index = custom(
			vec![
				command("google", "Search Google", &["Web Search"]),
				command("in", "Audio Input", &["Sound Input"]),
				command("df", "Define a Word", &[]),
				entry("Sound Input Utility", &[], 0),
			],
			r#"{"df":"sound","google":"web","in":"in"}"#,
		);

		for (query, scope, term) in [
			("web Search", "google", "Search"),
			("sound input", "dictionary", "input"),
			("sound Input Ut", "dictionary", "Input Ut"),
		] {
			let result = index.query(query);

			assert_eq!((result.scope, result.term), (scope, term), "{query}");
		}

		assert_eq!(index.query("Sound Input Utility").matches[0], "Sound Input Utility");
	}

	#[test]
	fn ranks_short_forms_without_entering_a_tool_until_space() {
		let index = Index::with_defaults(vec![
			command("df", "Define a Word", &["define"]),
			command("emptyTrash", "Empty Trash", &["empty"]),
			command("sleep", "Sleep Mac", &["sleep"]),
			entry("PDF Expert", &[], 90),
			entry("Emacs", &[], 0),
			entry("Instruments", &[], 0),
		]);

		for (query, first) in [
			("df", "df"),
			("DF", "df"),
			("em", "emptyTrash"),
			("em ", "emptyTrash"),
			("sl ", "sleep"),
			("ins", "Instruments"),
		] {
			let result = index.query(query);

			assert_eq!(result.scope, "all", "{query}");
			assert_eq!(result.matches.first().copied(), Some(first), "{query}");
		}
		for (query, scope, term) in [
			("IN   Desk", "input", "Desk"),
			("out", "output", ""),
			("define", "dictionary", ""),
			("df ", "dictionary", ""),
			("df 夜", "dictionary", "夜"),
			("df Apple", "dictionary", "Apple"),
			("dfn apple", "dictionary", "apple"),
			("def APPLE", "dictionary", "APPLE"),
			("axe Safari", "processes", "Safari"),
			("quit Safari", "applications", "Safari"),
			(" 查找", "files", "查找"),
			("~/folder", "files", "~/folder"),
			("sp apl", "spelling", "apl"),
			("ts 1700000000", "timestamp", "1700000000"),
			("g x", "google", "x"),
			("g", "all", "g"),
		] {
			let result = index.query(query);

			assert_eq!((result.scope, result.term), (scope, term), "{query}");
		}
	}

	#[test]
	fn avoids_unrelated_phrases_formulas_and_ambiguous_shorthand() {
		let index = Index::default();

		for query in [
			"a walk",
			"to sleep",
			"go home",
			"time flies",
			"on hold",
			"as usual",
			"or not",
			"is this",
			"she said",
			"do things",
			"instruments",
			"查词 air",
			"剪贴板",
			"mic desk",
			"dict Air",
			"cb copy",
			"kill process",
			"reveal path",
			"ff apple",
		] {
			assert_eq!(index.query(query).scope, "all", "{query}");
		}

		let ambiguous = custom(
			vec![],
			r#"{"df":"define","out":"draft","in":"gather","google":"google","sp":"single"}"#,
		);

		assert_eq!(ambiguous.query("df apple").scope, "all");
		assert_eq!(ambiguous.query("g apple").scope, "all");
		assert_eq!(ambiguous.query("sin (0)").value.as_deref(), Some("0"));
	}

	#[test]
	fn installed_names_win_over_commands() {
		let index = Index::with_defaults(vec![
			entry("Find My", &[], 0),
			entry("Google Chrome", &[], 0),
			entry("Audio MIDI Setup", &[], 0),
			entry("Safari", &[], 0),
			entry("地图", &["Google Maps"], 0),
			entry("Define", &["DF"], 0),
			command("df", "Define a Word", &["define"]),
		]);

		for (q, id) in [
			("find my", "Find My"),
			("find m", "Find My"),
			("google chr", "Google Chrome"),
			("goog chr", "Google Chrome"),
			("Google Chrome", "Google Chrome"),
			("audio midi setup", "Audio MIDI Setup"),
			("Safari.app", "Safari"),
			("Google Maps", "地图"),
			("define", "Define"),
			("df", "Define"),
		] {
			let result = index.query(q);

			assert_eq!(result.scope, "all");
			assert_eq!(result.matches[0], id);
		}

		assert_eq!(index.query("g Chrome").scope, "google");
		assert_eq!(index.query("define a word ").term, "a word");
		assert_eq!(index.query("df ").scope, "dictionary");
		assert_eq!(index.query("file:///Applications").scope, "files");
	}

	#[test]
	fn displayed_titles_are_not_hidden_keywords() {
		let index = Index::with_defaults(vec![
			command("in", "音频输入", &["in", "Audio Input"]),
			command("out", "Audio Output", &["out"]),
			command("audio", "Audio Devices", &["audio"]),
			command("axe", "Quit a Process", &["axe"]),
			command("quit", "Quit an App", &["quit"]),
			command("find", "Reveal in Finder", &["find"]),
			command("clip", "Clipboard History", &["clip"]),
			command("df", "Define a Word", &["define"]),
			command("settings", "Air Settings", &["preferences", "Audio Settings"]),
		]);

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

			assert_eq!((result.scope, result.term), (mode, ""), "{q}");
		}

		assert_eq!(index.query("Audio Settings").matches[0], "settings");
		assert_eq!(index.query("preferences").matches[0], "settings");
		assert_eq!(index.query("preferences customize").scope, "all");
		assert_eq!(index.query("音频输入 usb").scope, "all");
	}

	#[test]
	fn names_prefer_prefixes_then_initials_before_scattered_letters() {
		let index = Index::with_defaults(vec![
			entry("Visual Studio Code", &[], 0),
			entry("VSC Tools", &[], 0),
			entry("Vista Cloud", &[], 100),
			entry("System Settings", &[], 0),
			entry("SystemSettings", &[], 0),
			entry("Safari", &[], 0),
			entry("Safari Technology Preview", &[], 0),
		]);

		assert_eq!(index.query("vsc").matches, ["VSC Tools", "Visual Studio Code", "Vista Cloud"]);
		assert_eq!(index.query("ss").matches[..2], ["System Settings", "SystemSettings"]);
		assert_eq!(index.query("saf").matches[0], "Safari");
		assert_eq!(index.query("sfr").matches[0], "Safari");
		assert_eq!(index.query("stp").matches[0], "Safari Technology Preview");
	}

	#[test]
	fn weak_interior_matches_do_not_pollute_app_prefixes() {
		for title in ["Passwords", "密码", "密碼"] {
			let mut clip = command("clip", "Clipboard History", &[]);

			clip.uses = 1_000_000;
			clip.priority = 20;

			let index = Index::with_defaults(vec![clip, entry(title, &["Passwords"], 0)]);

			for prefix in ["pa", "PAS", "pas", "pass"] {
				assert_eq!(index.query(prefix).matches, [title]);
			}

			assert_eq!(index.query("ch").matches[0], "clip");
			assert_eq!(index.query("clp").matches[0], "clip");
			assert_eq!(index.query("ipb").matches[0], "clip");
			assert_eq!(index.query("clip").scope, "clipboard");
		}

		let edited = custom(
			vec![command("clip", "Clipboard History", &[]), entry("Passwords", &[], 0)],
			r#"{"clip":"paste"}"#,
		);

		assert_eq!(edited.query("pas").matches[0], "clip");
		assert_eq!(edited.query("paste hello").scope, "clipboard");
	}

	#[test]
	fn sparse_queries_start_at_words_and_do_not_guess_through_pinyin() {
		let mut voice = entry("VoiceOver Utility", &[], 0);

		voice.pinyin = vec!["pangbaishiyonggongju".into(), "pbsygj".into()];

		let index = Index::with_defaults(vec![
			voice,
			entry("Passwords", &[], 0),
			command("emptyTrash", "Empty Trash", &["trash"]),
			entry("Apple Pay Service", &[], 0),
			entry("Local IP Addresses", &[], 0),
		]);

		assert_eq!(index.query("pas").matches, ["Passwords", "Apple Pay Service"]);
		assert_eq!(index.query("pang").matches, ["VoiceOver Utility"]);
		assert_eq!(index.query("pbsygj").matches, ["VoiceOver Utility"]);
		assert_eq!(index.query("trs").matches, ["emptyTrash"]);
		assert_eq!(index.query("rash").matches, ["emptyTrash"]);
	}

	#[test]
	fn learning_can_promote_a_close_synonym_but_not_displace_an_exact_app() {
		for (uses, launches, first) in
			[(0, 0, "Monitor"), (1, 0, "Monitor"), (10, 0, "in"), (10, 10, "Monitor")]
		{
			let mut sound = command("in", "Audio Input", &["microphone"]);

			sound.uses = uses;
			sound.priority = 18;

			let index = Index::with_defaults(vec![
				sound,
				entry("Monitor", &["Microphone Monitor"], launches),
			]);

			assert_eq!(index.query("mic").matches[0], first);
			assert_eq!(index.query("microphone").matches[0], "in");
			assert_eq!(index.query("Microphone Monitor").matches[0], "Monitor");
		}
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
