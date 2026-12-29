//! Bounded, offline arithmetic for the launcher's live preview.

mod number;

use std::borrow::Cow;

use rust_decimal::{Decimal, MathematicalOps, prelude::FromPrimitive as _};

use self::number::Number;

type Evaluation<T> = Result<T, Problem>;

const RANGE: Problem =
	Problem::Invalid("Number out of range. Use fewer digits or a smaller exponent.");
const DIV_ZERO: Problem = Problem::Invalid("Cannot divide by zero.");
const CURRENCIES: [char; 4] = ['$', '€', '£', '¥'];
const SYNTAX: Problem = Problem::Invalid("Check the operators and parentheses.");

#[derive(Debug)]
pub(crate) enum Problem {
	Search,
	Incomplete,
	Invalid(&'static str),
}

pub(crate) struct Answer {
	pub(crate) value: String,
	pub(crate) rounded: bool,
	pub(crate) continuation: String,
}
impl Answer {
	// Tab must insert one operand. A following power binds more tightly than a sign or division.
	fn new(value: String, continuation: String, rounded: bool) -> Self {
		let continuation = if continuation.starts_with('-') || continuation.contains('/') {
			format!("({continuation})")
		} else {
			continuation
		};

		Self { value, continuation, rounded }
	}
}

struct Parser<'a> {
	rest: &'a str,
	calculating: bool,
}
impl<'a> Parser<'a> {
	fn preview(&mut self) -> Evaluation<Answer> {
		let source = self.rest;
		let (value, _) = self.expression(0, 0)?;

		if self.rest.is_empty() {
			return if self.calculating {
				Ok(value.answer(Some(source)))
			} else {
				Err(Problem::Search)
			};
		}
		if self.rest.starts_with(')') {
			return Err(SYNTAX);
		}

		convert(value, self.rest)
	}

	// The second result is true for a standalone percent. Addition and subtraction
	// apply it to the left operand, e.g. 200 + 10% = 220.
	fn expression(&mut self, minimum: u8, depth: u8) -> Evaluation<(Number, bool)> {
		if depth >= 32 {
			return Err(Problem::Invalid("Simplify the nested expression."));
		}

		self.rest = self.rest.trim_start();

		let (mut left, mut percent) = match self.rest.as_bytes().first() {
			Some(sign @ (b'+' | b'-')) => {
				self.rest = &self.rest[1..];

				let (value, percent) = self.expression(3, depth + 1)?;

				(if *sign == b'-' { -value } else { value }, percent)
			},
			_ => (self.atom(depth)?, false),
		};

		loop {
			self.rest = self.rest.trim_start();

			let Some(&op) = self.rest.as_bytes().first() else { break };
			let (operator, precedence, length) = match op {
				b'+' | b'-' => (op, 1, 1),
				b'*' if self.rest.starts_with("**") => (b'^', 4, 2),
				b'*' | b'/' => (op, 2, 1),
				b'x' | b'X' => (b'*', 2, 1),
				b'(' if !percent => (b'*', 2, 0),
				b'^' => (op, 4, 1),
				// A following operand makes % the remainder operator.
				b'%' if self.rest[1..]
					.trim_start()
					.starts_with(|c: char| c.is_ascii_digit() || matches!(c, '.' | '(')) =>
					(op, 2, 1),
				b'%' if !percent => {
					self.rest = &self.rest[1..];
					self.calculating = true;
					left = left.apply(b'/', Decimal::ONE_HUNDRED)?;
					percent = true;

					continue;
				},
				b'o' if percent && self.rest.starts_with("of ") => (b'*', 2, 2),
				b'o' if percent && self.rest.starts_with("off ") => (b'o', 2, 3),
				_ if self.rest.starts_with("pi") || self.rest.starts_with('π') => (b'*', 2, 0),
				_ => break,
			};

			if precedence < minimum {
				break;
			}

			self.calculating = true;
			self.rest = &self.rest[length..];

			// Powers associate to the right. Unary minus binds below them.
			let next = if operator == b'^' { precedence } else { precedence + 1 };
			let (mut right, relative) = self.expression(next, depth + 1)?;

			if relative && matches!(operator, b'+' | b'-') {
				right = left.apply(b'*', right)?;
			}

			left = left.apply(operator, right)?;
			percent = false;
		}

		Ok((left, percent))
	}

	fn atom(&mut self, depth: u8) -> Evaluation<Number> {
		if let Some(rest) = self.rest.strip_prefix('π') {
			self.rest = rest;
			self.calculating = true;

			return Ok(Decimal::PI.into());
		}
		if let Some(rest) = self.rest.strip_prefix(CURRENCIES) {
			self.rest = rest.trim_start();
		}

		if self.rest.is_empty() {
			return Err(Problem::Incomplete);
		}
		if self.rest.starts_with(|c: char| c.is_ascii_digit() || c == '.') {
			return self.number().map(Number::from);
		}

		let name = self.take_while(|c| c.is_ascii_alphanumeric()).to_ascii_lowercase();

		match name.as_str() {
			"pi" => return Ok(Decimal::PI.into()),
			"tau" => return Ok(Decimal::TWO_PI.into()),
			"e" => return Ok(Decimal::E.into()),
			_ => {},
		}

		let Some(rest) = self.rest.trim_start().strip_prefix('(') else {
			return if self.rest.is_empty() {
				// A trailing unknown name can be a search such as "1-Password2".
				self.calculating = false;

				Err(Problem::Incomplete)
			} else if self.calculating && self.rest.starts_with([')', '*', '/', '^', '%']) {
				Err(SYNTAX)
			} else {
				Err(Problem::Search)
			};
		};

		self.rest = rest;
		self.calculating = true;

		let (value, _) = self.expression(0, depth + 1)?;

		self.rest = self.rest.strip_prefix(')').ok_or(if self.rest.is_empty() {
			Problem::Incomplete
		} else {
			SYNTAX
		})?;

		value.function(&name)
	}

	fn take_while(&mut self, predicate: impl Fn(char) -> bool) -> &'a str {
		let original = self.rest;

		self.rest = original.trim_start_matches(predicate);

		&original[..original.len() - self.rest.len()]
	}

	fn number(&mut self) -> Evaluation<Decimal> {
		let start = self.rest;

		for (prefix, base) in [("0x", 16), ("0o", 8), ("0b", 2)] {
			if start.get(..2).is_some_and(|s| s.eq_ignore_ascii_case(prefix)) {
				self.rest = &start[2..];
				self.calculating = true;

				let digits = self.take_while(|c| c.is_digit(base));

				if digits.is_empty() {
					return Err(if self.rest.is_empty() { Problem::Incomplete } else { SYNTAX });
				}
				if self.rest.starts_with(|c: char| c.is_ascii_alphanumeric()) {
					return Err(Problem::Invalid("Check the digits for this number base."));
				}

				let n = i128::from_str_radix(digits, base).map_err(|_| RANGE)?;

				return Decimal::try_from_i128_with_scale(n, 0).map_err(|_| RANGE);
			}
		}

		let integer = self.take_while(|c| c.is_ascii_digit());

		while let Some(rest) = self.rest.strip_prefix(',') {
			self.rest = rest;

			let group = self.take_while(|c| c.is_ascii_digit());

			if group.len() < 3 && self.rest.is_empty() {
				return Err(Problem::Incomplete);
			}
			if !(1..=3).contains(&integer.len()) || group.len() != 3 {
				return Err(Problem::Invalid("Use commas between groups of three digits."));
			}
		}

		if let Some(rest) = self.rest.strip_prefix('.') {
			self.rest = rest;

			if self.take_while(|c| c.is_ascii_digit()).is_empty() && integer.is_empty() {
				return Err(Problem::Incomplete);
			}
		}

		let scientific = self.rest.starts_with(['e', 'E']);

		if scientific {
			self.rest = &self.rest[1..];
			self.rest = self.rest.strip_prefix(['+', '-']).unwrap_or(self.rest);

			if self.take_while(|c| c.is_ascii_digit()).is_empty() {
				return Err(if self.rest.is_empty() {
					Problem::Incomplete
				} else {
					Problem::Search
				});
			}

			self.calculating = true;
		}

		let number = start[..start.len() - self.rest.len()].replace(',', "");

		if scientific {
			Decimal::from_scientific(&number)
		} else {
			Decimal::from_str_exact(&number)
		}
		.map_err(|_| RANGE)
	}
}

/// Keep the value for the next expression separate from the rounded preview.
pub(crate) fn calculate(query: &str) -> Evaluation<Answer> {
	let query = query.trim();
	let explicit = query.starts_with(['=', '＝']);

	if query.len() > 1_024 {
		return if explicit {
			Err(Problem::Invalid("Use a shorter expression."))
		} else {
			Err(Problem::Search)
		};
	}

	let input = normalize(query);
	let query = input.strip_prefix('=').unwrap_or(&input);
	let query = query.strip_suffix('=').unwrap_or(query).trim();

	if !explicit
		&& (query.bytes().all(|b| b.is_ascii_digit())
			|| !query.contains(|c: char| {
				c.is_ascii_digit() || matches!(c, 'π' | '(' | '+' | '-' | '*' | '/' | '^')
			})) {
		return Err(Problem::Search);
	}

	let mut symbols = query.chars().filter(|c| CURRENCIES.contains(c));

	if let Some(first) = symbols.next()
		&& symbols.any(|c| c != first)
	{
		return Err(Problem::Search);
	}

	let mut parser = Parser { rest: query, calculating: explicit };

	match parser.preview() {
		Err(Problem::Search) if explicit => Err(Problem::Invalid("Check the expression.")),
		// Wait for a numeric operand before treating an opening parenthesis as math.
		Err(Problem::Incomplete)
			if !explicit
				&& (!parser.calculating
					|| !query.contains(|c: char| c.is_ascii_digit() || c == 'π')) =>
			Err(Problem::Search),
		other => other,
	}
}

// Accept pasted math symbols and full-width input from East Asian keyboards.
fn normalize(query: &str) -> Cow<'_, str> {
	if query.is_ascii() {
		return Cow::Borrowed(query);
	}

	query
		.chars()
		.map(|c| match c {
			'！'..='～' => char::from((c as u32 - 0xFEE0) as u8),
			'−' => '-',
			'×' => '*',
			'÷' => '/',
			'￥' => '¥',
			_ => c,
		})
		.collect()
}

// Reuse existing outer parentheses on repeated Tab. Check a new group against
// the same length and depth limits as typed input.
fn group(source: &str) -> Option<String> {
	if source.len() + 3 > 1_024 {
		return None;
	}

	let mut parser = Parser { rest: source, calculating: true };

	if parser.atom(0).is_ok() && parser.rest.is_empty() {
		return Some(source.to_owned());
	}

	parser.rest = source;

	parser.expression(0, 1).ok()?;

	Some(format!("({source})"))
}

fn fractional_power(base: Decimal, exponent: Decimal) -> Evaluation<Decimal> {
	if base < Decimal::ZERO {
		return Err(Problem::Invalid("Use a nonnegative base for a fractional power."));
	}
	if base.is_zero() && exponent < Decimal::ZERO {
		return Err(DIV_ZERO);
	}

	let result = Decimal::from_f64(base.as_f64().powf(exponent.as_f64())).ok_or(RANGE)?;

	if result.is_zero() && !base.is_zero() {
		return Err(RANGE);
	}

	Ok(result)
}

fn binary(op: u8, left: Decimal, right: Decimal) -> Evaluation<Decimal> {
	let result = match op {
		b'+' => left.checked_add(right),
		b'-' => left.checked_sub(right),
		b'*' => left.checked_mul(right),
		b'/' | b'%' if right.is_zero() => return Err(DIV_ZERO),
		b'/' => left.checked_div(right),
		b'%' => left.checked_rem(right),
		// Discount, e.g. 20% off 90 = 72.
		b'o' => Decimal::ONE.checked_sub(left).and_then(|x| x.checked_mul(right)),
		b'^' if left.is_zero() && right < Decimal::ZERO => return Err(DIV_ZERO),
		b'^' => left.checked_powi(right.as_i128().try_into().map_err(|_| RANGE)?),
		_ => return Err(SYNTAX),
	}
	.ok_or(RANGE)?;

	if matches!(op, b'*' | b'/' | b'^') && result.is_zero() && !left.is_zero() && !right.is_zero() {
		return Err(RANGE);
	}

	Ok(result)
}

// Reducing a rounded multiple of π can leave a tiny residual. Scale the
// tolerance with the angle and cap it at the displayed decimal precision.
fn trig_component(angle: Decimal, value: Option<Decimal>) -> Evaluation<Decimal> {
	let value = value.ok_or(RANGE)?;
	let tolerance = (angle.abs() * Decimal::new(1, 27)).min(Decimal::new(1, 15));

	if value.abs() <= tolerance {
		return Ok(Decimal::ZERO);
	}

	Ok(value)
}

fn scientific(name: &str, x: Decimal) -> Evaluation<Decimal> {
	let real = Problem::Invalid("This function is undefined for that value.");

	match name {
		"sin" => trig_component(x, x.checked_sin()),
		"cos" => trig_component(x, x.checked_cos()),
		"tan" => trig_component(x, x.checked_sin())?
			.checked_div(trig_component(x, x.checked_cos())?)
			.ok_or(real),
		// Preserve exact quadrant boundaries before converting to binary floats.
		"asin" if x.abs() == Decimal::ONE => Ok(x * Decimal::HALF_PI),
		"acos" if x.is_zero() => Ok(Decimal::HALF_PI),
		"acos" if x == Decimal::NEGATIVE_ONE => Ok(Decimal::PI),
		"atan" if x.abs() == Decimal::ONE => Ok(x * Decimal::QUARTER_PI),
		"dtor" => binary(b'*', binary(b'/', x, Decimal::from(180))?, Decimal::PI),
		"rtod" => binary(b'*', binary(b'/', x, Decimal::PI)?, Decimal::from(180)),
		"asin" | "acos" if x.abs() > Decimal::ONE => Err(real),
		"acosh" if x < Decimal::ONE => Err(real),
		"atanh" if x.abs() >= Decimal::ONE => Err(real),
		"sqrt" if x < Decimal::ZERO =>
			Err(Problem::Invalid("Square roots require a nonnegative number.")),
		"ln" | "log" | "log2" | "log10" if x <= Decimal::ZERO =>
			Err(Problem::Invalid("Logarithms require a positive number.")),
		_ => {
			let operation = match name {
				"sqrt" => f64::sqrt,
				"cbrt" => f64::cbrt,
				"ln" => f64::ln,
				"log" | "log10" => f64::log10,
				"log2" => f64::log2,
				"exp" => f64::exp,
				"asin" => f64::asin,
				"acos" => f64::acos,
				"atan" => f64::atan,
				"sinh" => f64::sinh,
				"cosh" => f64::cosh,
				"tanh" => f64::tanh,
				"asinh" => f64::asinh,
				"acosh" => f64::acosh,
				"atanh" => f64::atanh,
				_ => return Err(Problem::Search),
			};
			let result = operation(x.as_f64());

			if result.is_nan() {
				return Err(real);
			}

			let decimal = Decimal::from_f64(result).ok_or(RANGE)?;

			if decimal.is_zero() && (name == "exp" || result != 0.0) {
				return Err(RANGE);
			}

			Ok(decimal)
		},
	}
}

// Leave large integers intact and preserve significant digits in very small fractions.
fn display(value: Decimal) -> String {
	let digits = value.mantissa().unsigned_abs().checked_ilog10().unwrap_or(0) + 1;

	value.round_dp(15 + value.scale().saturating_sub(digits)).normalize().to_string()
}

fn convert(value: Number, suffix: &str) -> Evaluation<Answer> {
	let mut words = suffix.split_whitespace();
	let from = words.next().ok_or(Problem::Search)?;
	let connector = matches!(from, "to" | "in");
	let next = words.next().ok_or(Problem::Search)?;

	if connector && words.clone().next().is_none() {
		let n = value.decimal.as_i128().unsigned_abs();
		let digits = match next {
			"hex" | "hexadecimal" => format!("0x{n:x}"),
			"bin" | "binary" => format!("0b{n:b}"),
			"oct" | "octal" => format!("0o{n:o}"),
			"dec" | "decimal" => n.to_string(),
			_ => return Err(Problem::Search),
		};

		if !value.is_integer() {
			return Err(Problem::Invalid("Use a whole number for base conversion."));
		}

		let value = if value.decimal < Decimal::ZERO { format!("-{digits}") } else { digits };

		return Ok(Answer::new(value.clone(), value, false));
	}
	if !matches!(next, "to" | "in") {
		return Err(Problem::Search);
	}

	let to = words.next().ok_or(Problem::Incomplete)?;

	if words.next().is_some() {
		return Err(Problem::Search);
	}

	let (source, factor) = unit(from).ok_or(Problem::Search)?;
	let (target, divisor) = unit(to).ok_or(Problem::Search)?;

	if source != target {
		return Err(Problem::Invalid("Choose units of the same type."));
	}

	let result = match (from, to) {
		("c" | "C" | "°C", "f" | "F" | "°F") =>
			value.apply(b'*', Decimal::new(18, 1))?.apply(b'+', Decimal::from(32))?,
		("f" | "F" | "°F", "c" | "C" | "°C") =>
			value.apply(b'-', Decimal::from(32))?.apply(b'/', Decimal::new(18, 1))?,
		_ if factor == divisor => value,
		_ => value.apply(b'*', factor)?.apply(b'/', divisor)?,
	};
	let mut answer = result.answer(None);

	answer.value.push(' ');
	answer.value.push_str(to);

	Ok(answer)
}

fn unit(name: &str) -> Option<(&'static str, Decimal)> {
	let (class, amount, scale) = match name {
		"m" | "meter" | "meters" => ("length", 1, 0),
		"cm" => ("length", 1, 2),
		"mm" => ("length", 1, 3),
		"km" => ("length", 1_000, 0),
		"in" | "inch" | "inches" => ("length", 254, 4),
		"ft" | "foot" | "feet" => ("length", 3_048, 4),
		"mi" | "mile" | "miles" => ("length", 1_609_344, 3),
		// Use metres per hour so the factors are exact finite decimals.
		"mph" | "mi/h" => ("speed", 1_609_344, 3),
		"km/h" | "kph" | "kmh" => ("speed", 1_000, 0),
		"m/s" | "mps" => ("speed", 3_600, 0),
		"g" => ("mass", 1, 0),
		"kg" => ("mass", 1_000, 0),
		"lb" | "lbs" => ("mass", 45_359_237, 5),
		"oz" => ("mass", 28_349_523_125, 9),
		"ms" => ("time", 1, 3),
		"s" | "sec" | "second" | "seconds" => ("time", 1, 0),
		"min" | "mins" | "minute" | "minutes" => ("time", 60, 0),
		"h" | "hr" | "hour" | "hours" => ("time", 3_600, 0),
		"d" | "day" | "days" => ("time", 86_400, 0),
		"B" | "bytes" => ("bytes", 1, 0),
		"kB" | "KB" => ("bytes", 1_000, 0),
		"MB" => ("bytes", 1_000_000, 0),
		"GB" => ("bytes", 1_000_000_000, 0),
		"TB" => ("bytes", 1_000_000_000_000, 0),
		"KiB" => ("bytes", 1_024, 0),
		"MiB" => ("bytes", 1_048_576, 0),
		"GiB" => ("bytes", 1_073_741_824, 0),
		"TiB" => ("bytes", 1_099_511_627_776, 0),
		"c" | "C" | "°C" | "f" | "F" | "°F" => ("temperature", 1, 0),
		_ => return None,
	};

	Some((class, Decimal::new(amount, scale)))
}

#[cfg(test)]
mod tests {
	use crate::calculator::{self, Problem};

	fn check(cases: &[(&str, &str)]) {
		for (query, expected) in cases {
			assert_eq!(calculator::calculate(query).unwrap().value, *expected, "{query}");
		}
	}

	fn check_invalid(query: &str) {
		assert!(matches!(calculator::calculate(query), Err(Problem::Invalid(_))), "{query}");
	}

	#[test]
	fn respects_precedence_and_handles_pasted_prices() {
		check(&[
			("  = 2 + 3 * 4 ", "14"),
			("＝（１，２００＋￥５０）＊２", "2500"),
			("０．１＋０．２", "0.3"),
			("(2+3) × 4 ÷ 2=", "10"),
			("2(-3+5)", "4"),
			("2**3^2", "512"),
			("−2^2", "-4"),
			("(-2)^2", "4"),
			("2^-3", "0.125"),
			("1,250,000 x 3", "3750000"),
			("$19.99 - $19.98", "0.01"),
			("0.1 + 0.2 - 0.3", "0"),
			("1.2e-6 * 1000", "0.0012"),
			("-.5 + 1", "0.5"),
			("1/3", "0.333333333333333"),
			("2^64-1", "18446744073709551615"),
			("1e-28", "0.0000000000000000000000000001"),
		]);
	}

	#[test]
	fn preserves_repeating_fractions_without_zeroing_small_values() {
		check(&[
			("1/3*3-1", "0"),
			("1/7*7-1", "0"),
			("1/3+2/3-1", "0"),
			("-(2/3)*3+2", "0"),
			("abs(-2/3)*3-2", "0"),
			("3^-1*3-1", "0"),
			("(1/3)^2*9-1", "0"),
			("1/3+50%", "0.5"),
			("1/3*3 to hex", "0x1"),
			("0.9999999999999999999999999999-1", "-0.0000000000000000000000000001"),
			("1/3*3-1+1e-28", "0.0000000000000000000000000001"),
			("(1/11+1e-28-1/11)*1e28", "1"),
			("pi+1/3-1/3-pi", "0"),
			("4^.5/3*3-2", "0"),
			("sqrt(2)^2-2", "0"),
			("sqrt(2)*sqrt(2)-2", "0"),
			("sqrt(2)*(-sqrt(2))+2", "0"),
			("sqrt(2)^-2", "0.5"),
			("sqrt(4/9)*3", "2"),
			("sqrt(1/3)^2*3-1", "0"),
			("sqrt(2)^2-2+1e-28", "0.0000000000000000000000000001"),
			("(2^.5)^2-2", "0"),
			("cbrt(-2)^3+2", "0"),
			("(-cbrt(2))^3+2", "0"),
			("cbrt(1/27)*3", "1"),
			("1+1e-16-1", "0.0000000000000001"),
			("60 mph to km/h", "96.56064 km/h"),
			("60 mph to kph", "96.56064 kph"),
			("36 km/h in m/s", "10 m/s"),
			("1 m/s to km/h", "3.6 km/h"),
			("floor((3e28-1)/3e28)", "0"),
			("ceil((1-3e28)/3e28)", "0"),
			("trunc((1-3e28)/3e28)", "0"),
			("round((3e28-1)/6e28)", "0"),
			("near((3e28+1)/6e28)", "1"),
			("near(2.5)+rint(-3.5)", "-2"),
			("round(-2.5)", "-3"),
		]);

		assert!(matches!(
			calculator::calculate("1/(1/3*3-1)"),
			Err(Problem::Invalid("Cannot divide by zero."))
		));
	}

	#[test]
	fn distinguishes_discounts_and_remainders() {
		check(&[
			("25%", "0.25"),
			("200 + 10% + 10%", "242"),
			("２００＋１０％", "220"),
			("200 - 10%", "180"),
			("200 * 10%", "20"),
			("200 / 10%", "2000"),
			("15% of 80", "12"),
			("15% off $80", "68"),
			("=20 % 3", "2"),
		]);
	}

	#[test]
	fn supports_advanced_functions_and_constants() {
		check(&[
			("=sqrt(81)+abs(-4)", "13"),
			("log(1000)+log2(8)+ln(e)", "7"),
			("sin(π/2)", "1"),
			("tan(pi/4)", "1"),
			("cos(dtor(180))", "-1"),
			("rtod(pi/2)", "90"),
			("ceil(1.2)+floor(3.2)+round(-1.5)", "3"),
			("2pi", "6.283185307179586"),
		]);
	}

	#[test]
	fn rejects_tangent_poles_without_hiding_nearby_finite_values() {
		for angle in [
			"3*pi/2",
			"-3*pi/2",
			"5*pi/2",
			"1000001*pi/2",
			"dtor(270)",
			"asin(1)",
			"acos(0)",
			"atan(1)*2",
		] {
			check_invalid(&format!("tan({angle})"));
		}

		check(&[
			("sin(3*pi)", "0"),
			("cos(dtor(270))", "0"),
			("tan(5*pi)", "0"),
			("tan(1e-28)", "0.0000000000000000000000000001"),
			("tan(pi/2-1e-18)", "1000000000000000000"),
			("tan(pi/2+1e-18)", "-1000000000000000000"),
			("tan(pi/2-1e-25)", "10000000000000000000000000"),
		]);
	}

	#[test]
	fn converts_bases_and_offline_units() {
		check(&[
			("0xff + 0b11 + 0o10", "266"),
			("255 to hex", "0xff"),
			("0Xff to binary", "0b11111111"),
			("-255 to octal", "-0o377"),
			("0xffffffffffffffff to decimal", "18446744073709551615"),
			("1 in to cm", "2.54 cm"),
			("3 mi in ft", "15840 ft"),
			("90 minutes to h", "1.5 h"),
			("2GB in KiB", "1953125 KiB"),
			("16 oz in lb", "1 lb"),
			("-40°C to °F", "-40 °F"),
			("32 F to C", "0 C"),
		]);
	}

	#[test]
	fn leaves_searches_and_unfinished_expressions_alone() {
		for term in [
			"",
			"Air",
			"e",
			"pi",
			"123",
			"iTerm2",
			"1Password",
			"3D Viewer",
			"2.3.4",
			"192.0.2.1",
			"计算器",
			"https://example.com?q=",
			"5.5 to work",
			"$1 + €1",
			"=",
			"=sqrt",
			"2+",
			"-",
			"(1+2",
			"=sin(",
			"1e-",
			"0x",
			"2*(",
			"1,23",
			"1 in to",
			"20% of",
		] {
			assert!(
				matches!(calculator::calculate(term), Err(Problem::Search | Problem::Incomplete)),
				"{term}"
			);
		}
	}

	#[test]
	fn rejects_invalid_math_without_panicking_or_emitting_nonfinite_values() {
		for query in [
			"1/0",
			"1/(1-1)",
			"5%0",
			"0^-1",
			"1+*3",
			"2+2)",
			"asin(2)",
			"acosh(0)",
			"atanh(1)",
			"log(-1)",
			"sqrt(-9)",
			"1/(sqrt(2)^2-2)",
			"tan(pi/2)",
			"(-1)^.5",
			"(-2)^((3e28-1)/3e28)",
			"1/(4^.5/3*3-2)",
			"0^-.5",
			"1,2+1",
			"0b12",
			"1 kg in m",
			"1.5 to hex",
			"1e29",
			"1e-29",
			"1e-28 / 10",
			"2^9999999999999999999999",
			"exp(1000000)",
			"exp(-1000000)",
		] {
			check_invalid(query);
		}

		check_invalid(&format!("={}1", "(".repeat(40)));
		check_invalid(&format!("={}1", "-".repeat(40)));
		check_invalid(&format!("={}1", "1^".repeat(40)));
		check_invalid(&format!("={}1", "1+".repeat(512)));
	}
}
