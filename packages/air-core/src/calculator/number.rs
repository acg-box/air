//! Keep quotients and roots exact between keystrokes without unbounded integer arithmetic.

use std::ops::Neg;

use num_integer::Roots as _;
use num_rational::Ratio;
use num_traits::{CheckedAdd as _, CheckedDiv as _, CheckedMul as _, CheckedSub as _};
use rust_decimal::Decimal;

use crate::calculator::{self, Answer, Evaluation, RANGE};

type Fraction = Ratio<i128>;

#[derive(Clone, Copy)]
enum Form {
	Rational(Fraction),
	Root(Fraction, u32),
	// Keep overflowed branches in decimal arithmetic so that a rounded
	// result cannot cancel against an unrounded fraction.
	Decimal,
}

#[derive(Clone, Copy)]
pub(super) struct Number {
	pub(super) decimal: Decimal,
	form: Form,
}
impl Number {
	pub(super) fn answer(self, expression: Option<&str>) -> Answer {
		let value = calculator::display(self.decimal);
		let full = self.decimal.normalize().to_string();
		let rounded = value != full;

		match self.form {
			Form::Rational(x) if x != ratio(self.decimal) =>
				Answer::new(value, x.to_string(), true),
			Form::Rational(_) => Answer::new(value, full, rounded),
			Form::Root(..) | Form::Decimal => {
				let root = matches!(self.form, Form::Root(..));

				if (root || !self.decimal.is_integer())
					&& let Some(continuation) = expression.and_then(calculator::group)
				{
					return Answer { value, continuation, rounded: root || rounded };
				}

				Answer::new(value, full, root || rounded)
			},
		}
	}

	pub(super) fn apply(self, op: u8, other: impl Into<Self>) -> Evaluation<Self> {
		let other = other.into();

		if op == b'^' && !other.is_integer() {
			if let Form::Rational(power) = other.form
				&& self.decimal >= Decimal::ZERO
				&& *power.numer() == 1
			{
				match *power.denom() {
					2 => return self.function("sqrt"),
					3 => return self.function("cbrt"),
					_ => {},
				}
			}

			return calculator::fractional_power(self.decimal, other.decimal).map(Self::from);
		}

		match (self.form, other.form) {
			// Both parts must fit the decimal parser when Tab inserts the fraction.
			(Form::Rational(a), Form::Rational(b)) => {
				if let Some(x) = exact(op, a, b)
					&& x.numer().unsigned_abs() <= Decimal::MAX.mantissa() as u128
					&& *x.denom() <= Decimal::MAX.mantissa()
				{
					return Self::rational(x);
				}
			},
			(Form::Root(x, degree), Form::Rational(n))
				if op == b'^' && n.is_integer() && n.to_integer() % i128::from(degree) == 0 =>
			{
				let power = n / i128::from(degree);

				return Self::rational(x)?.apply(b'^', Self::rational(power)?);
			},
			(Form::Root(a, 2), Form::Root(b, 2)) if op == b'*' && a == b => {
				let negative = self.decimal.is_sign_negative() != other.decimal.is_sign_negative();

				return Self::rational(if negative { -a } else { a });
			},
			_ => {},
		}

		Ok(Self {
			decimal: calculator::binary(op, self.decimal, other.decimal)?,
			form: Form::Decimal,
		})
	}

	pub(super) fn function(self, name: &str) -> Evaluation<Self> {
		let x = match self.form {
			Form::Rational(x) => x,
			_ => ratio(self.decimal),
		};
		let rounded = match name {
			"" => return Ok(self),
			"abs" => return Ok(if self.decimal.is_sign_negative() { -self } else { self }),
			"floor" => x.floor(),
			"ceil" => x.ceil(),
			"trunc" => x.trunc(),
			// Near and rint break ties toward the even integer.
			"rint" | "near" if *x.denom() == 2 && x.to_integer() % 2 == 0 => x.trunc(),
			"round" | "rint" | "near" => x.round(),
			"sqrt" | "cbrt" => {
				let decimal = calculator::scientific(name, self.decimal)?;
				let degree = if name == "sqrt" { 2 } else { 3 };
				let n = x.numer().nth_root(degree);
				let d = x.denom().nth_root(degree);

				if n.pow(degree) == *x.numer() && d.pow(degree) == *x.denom() {
					return Self::rational(Fraction::new(n, d));
				}

				return Ok(Self { decimal, form: Form::Root(x, degree) });
			},
			_ => return calculator::scientific(name, self.decimal).map(Self::from),
		};

		Self::rational(rounded)
	}

	pub(super) fn is_integer(self) -> bool {
		match self.form {
			Form::Rational(x) => x.is_integer(),
			Form::Root(..) => false,
			Form::Decimal => self.decimal.is_integer(),
		}
	}

	fn rational(x: Fraction) -> Evaluation<Self> {
		let numerator = Decimal::try_from_i128_with_scale(*x.numer(), 0).map_err(|_| RANGE)?;
		let denominator = Decimal::try_from_i128_with_scale(*x.denom(), 0).map_err(|_| RANGE)?;
		let decimal = numerator.checked_div(denominator).ok_or(RANGE)?;

		if decimal.is_zero() && !numerator.is_zero() {
			return Err(RANGE);
		}

		Ok(Self { decimal, form: Form::Rational(x) })
	}
}

impl Neg for Number {
	type Output = Self;

	fn neg(self) -> Self {
		let form = match self.form {
			Form::Rational(x) => Form::Rational(-x),
			Form::Root(x, 3) => Form::Root(-x, 3),
			other => other,
		};

		Self { decimal: -self.decimal, form }
	}
}

impl From<Decimal> for Number {
	fn from(decimal: Decimal) -> Self {
		Self { decimal, form: Form::Rational(ratio(decimal)) }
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
