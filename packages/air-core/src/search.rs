//! Interpret shortcuts before ranking. Never send a partial query to an external service.
use serde::{Deserialize, Serialize};

use crate::calculator::{self, Problem};

#[derive(Deserialize)]
pub(crate) struct Candidate {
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

#[derive(Default)]
pub(crate) struct Index(Vec<Candidate>);
impl Index {
	pub(crate) fn build(mut items: Vec<Candidate>) -> Self {
		for item in &mut items {
			item.name = item.name.to_lowercase();

			for alias in &mut item.aliases {
				*alias = alias.to_lowercase();
			}
		}

		Self(items)
	}

	fn ranked(&self, query: &str) -> Vec<&str> {
		let needle = query.to_lowercase();
		let mut hits: Vec<_> = self.0.iter().filter_map(|c| Some((c.rank(&needle)?, c))).collect();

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

		let (prefix, suffix) = query.split_once(char::is_whitespace).unwrap_or((query, ""));
		// An installed name such as Google Chrome or Find My wins over
		// a plain-language keyword. A trailing space explicitly enters a mode.
		let lower = query.to_lowercase();

		if !lower.is_empty() && !raw.ends_with(char::is_whitespace) {
			let mut apps = self.0.iter().filter(|c| c.app);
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
						!self.0.iter().any(|c| c.id == *id && c.app && exact(&c))
					});
				}

				return response;
			}
		}

		let title = match lower.as_str() {
			"clipboard history" => "clipboard",
			"audio input" => "input",
			"audio output" => "output",
			"quit a process" => "processes",
			"define a word" => "dictionary",
			"check spelling" => "spelling",
			"search files" => "files",
			_ => "",
		};

		if !title.is_empty() {
			return Response { scope: title, ..Response::default() };
		}

		let mode = match prefix.to_lowercase().as_str() {
			"clip" | "clipboard" | "cb" | "剪贴板" => "clipboard",
			"in" | "mic" | "input" | "麦克风" | "输入" => "input",
			"out" | "output" | "输出" => "output",
			"audio" | "音频" => "audio",
			"axe" | "kill" | "进程" => "processes",
			"quit" => "applications",
			"df" | "define" | "dict" | "查词" => "dictionary",
			"sp" | "spell" => "spelling",
			"open" | "files" | "文件" => "files",
			"find" | "reveal" => "reveal",
			"ts" | "timestamp" => "timestamp",
			"ip" => "ip",
			"google" if raw.contains(char::is_whitespace) => "google",
			"g" if raw.contains(char::is_whitespace) => "google",
			_ => "",
		};

		if !mode.is_empty() {
			response.scope = mode;
			response.term = suffix.trim();

			return response;
		}
		if query.len() <= 4_096 {
			match calculator::calculate(query) {
				Ok(answer) => {
					response.rounded = answer.rounded;
					response.value = Some(answer.value);
					response.continuation = Some(answer.continuation);

					return response;
				},
				Err(Problem::Incomplete) => {
					response.scope = "calculator";

					return response;
				},
				Err(Problem::Invalid(message)) => response.error = Some(message.into()),
				Err(Problem::Search) => {},
			}
		}
		if query.len() <= 512 && !query.starts_with(['=', '＝']) {
			response.matches = self.ranked(query);
		}

		response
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
	use crate::search::{Candidate, Index};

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

	#[test]
	fn direct_keywords_do_not_steal_prefixes() {
		let index = Index::build(vec![entry("Instruments", &[], 0)]);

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
		let index = Index::build(vec![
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

		for (q, mode) in [
			("Audio Input", "input"),
			("audio output", "output"),
			("Quit a Process", "processes"),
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

			Index::build(vec![command, entry("Calculator", &[], 0)])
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
		let index = Index::build(vec![entry("1Password", &[], 0), entry("2+", &[], 0)]);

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
		let index = Index::build(vec![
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
