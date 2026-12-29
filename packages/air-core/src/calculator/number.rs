//! Keep quotients exact between keystrokes without unbounded integer arithmetic.

use std::ops::Neg;

use num_rational::Ratio;
use num_traits::{CheckedAdd as _, CheckedDiv as _, CheckedMul as _, CheckedSub as _};
use rust_decimal::Decimal;

use crate::calculator::{self, Answer, Evaluation, RANGE};

type Fraction = Ratio<i128>;

#[derive(Clone, Copy)]
pub(super) struct Number {
	pub(super) decimal: Decimal,
	// None means an intermediate exceeded the fraction limit. Keep this branch in decimal
	// arithmetic so that a rounded result cannot cancel against an unrounded fraction.
	exact: Option<Fraction>,
}
impl Number {
	pub(super) fn answer(self, expression: Option<&str>) -> Answer {
		// A plain decimal would restart exact arithmetic after Tab. Keep the original
		// calculation editable if a fraction exceeded the bound.
		if self.exact.is_none()
			&& !self.decimal.is_integer()
			&& let Some(source) = expression
			&& let Some(continuation) = calculator::group(source)
		{
			return Answer { value: calculator::display(self.decimal), continuation };
		}

		let continuation = match self.exact {
			Some(fraction) if fraction != ratio(self.decimal) => fraction.to_string(),
			_ => self.decimal.normalize().to_string(),
		};

		Answer::new(calculator::display(self.decimal), continuation)
	}

	pub(super) fn apply(self, op: u8, other: impl Into<Self>) -> Evaluation<Self> {
		let other = other.into();

		if op == b'^' && !other.is_integer() {
			return calculator::fractional_power(self.decimal, other.decimal).map(Self::from);
		}

		// Keep both parts small enough for the expression parser to read back on Tab.
		if let (Some(left), Some(right)) = (self.exact, other.exact)
			&& let Some(fraction) = exact(op, left, right)
			&& let Ok(numerator) = Decimal::try_from_i128_with_scale(*fraction.numer(), 0)
			&& let Ok(denominator) = Decimal::try_from_i128_with_scale(*fraction.denom(), 0)
		{
			let decimal = numerator.checked_div(denominator).ok_or(RANGE)?;

			if decimal.is_zero() && !numerator.is_zero() {
				return Err(RANGE);
			}

			return Ok(Self { decimal, exact: Some(fraction) });
		}

		Ok(Self { decimal: calculator::binary(op, self.decimal, other.decimal)?, exact: None })
	}

	pub(super) fn function(self, name: &str) -> Evaluation<Self> {
		let x = self.exact.unwrap_or_else(|| ratio(self.decimal));
		let rounded = match name {
			"" => return Ok(self),
			"abs" => return Ok(if self.decimal.is_sign_negative() { -self } else { self }),
			"floor" => x.floor(),
			"ceil" => x.ceil(),
			"trunc" => x.trunc(),
			// Near and rint break ties toward the even integer.
			"rint" | "near" if *x.denom() == 2 && x.to_integer() % 2 == 0 => x.trunc(),
			"round" | "rint" | "near" => x.round(),
			_ => return calculator::scientific(name, self.decimal).map(Self::from),
		};

		Decimal::try_from_i128_with_scale(rounded.to_integer(), 0)
			.map(Self::from)
			.map_err(|_| RANGE)
	}

	pub(super) fn is_integer(self) -> bool {
		self.exact.map_or_else(|| self.decimal.is_integer(), |fraction| fraction.is_integer())
	}
}

impl Neg for Number {
	type Output = Self;

	fn neg(self) -> Self {
		Self { decimal: -self.decimal, exact: self.exact.map(Neg::neg) }
	}
}

impl From<Decimal> for Number {
	fn from(decimal: Decimal) -> Self {
		Self { decimal, exact: Some(ratio(decimal)) }
	}
}

fn ratio(value: Decimal) -> Fraction {
	Fraction::new(value.mantissa(), 10_i128.pow(value.scale()))
}

fn exact(op: u8, left: Fraction, right: Fraction) -> Option<Fraction> {
	match op {
		b'+' => left.checked_add(&right),
		b'-' => left.checked_sub(&right),
		b'*' => left.checked_mul(&right),
		b'/' => left.checked_div(&right),
		b'%' => left.checked_sub(&left.checked_div(&right)?.trunc().checked_mul(&right)?),
		b'o' => Fraction::from_integer(1).checked_sub(&left)?.checked_mul(&right),
		b'^' if right.is_integer() => {
			let power = right.to_integer();
			let base = if power < 0 { Fraction::from_integer(1).checked_div(&left)? } else { left };

			num_traits::checked_pow(base, power.unsigned_abs().try_into().ok()?)
		},
		_ => None,
	}
}
