//! Revision-owned nutrition. Units are thousandths; display never changes stored values.
use super::{Ingredient, Rational, Result, error};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const MAX_BYTES: usize = 1024;
pub const MAX_VALUE: u64 = 9_000_000_000_000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Source {
    Site,
    Ai,
    Cook,
}
impl Source {
    pub fn label(self) -> &'static str {
        match self {
            Self::Site => "From site",
            Self::Ai => "AI estimate",
            Self::Cook => "Entered manually",
        }
    }
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Basis {
    Recipe,
    Portion,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Values {
    #[serde(deserialize_with = "nullable")]
    pub kcal: Option<u64>,
    #[serde(deserialize_with = "nullable")]
    pub protein_g: Option<u64>,
    #[serde(deserialize_with = "nullable")]
    pub carbs_g: Option<u64>,
    #[serde(deserialize_with = "nullable")]
    pub fat_g: Option<u64>,
    #[serde(deserialize_with = "nullable")]
    pub fiber_g: Option<u64>,
    #[serde(deserialize_with = "nullable")]
    pub sodium_mg: Option<u64>,
}
fn nullable<'de, D: serde::Deserializer<'de>>(d: D) -> std::result::Result<Option<u64>, D::Error> {
    Option::deserialize(d)
}
impl Values {
    pub fn array(&self) -> [Option<u64>; 6] {
        [
            self.kcal,
            self.protein_g,
            self.carbs_g,
            self.fat_g,
            self.fiber_g,
            self.sodium_mg,
        ]
    }
    pub fn from_array(v: [Option<u64>; 6]) -> Self {
        Self {
            kcal: v[0],
            protein_g: v[1],
            carbs_g: v[2],
            fat_g: v[3],
            fiber_g: v[4],
            sodium_mg: v[5],
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Nutrition {
    pub v: u32,
    pub source: Source,
    pub basis: Basis,
    pub servings: Option<String>,
    pub values: Values,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub portion_label: Option<String>,
    pub input_digest: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub model: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub thinking: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub estimated_at: Option<String>,
}

/// Canonical positive integer, decimal or reduced improper fraction. No ranges,
/// separators, whitespace, exponent notation or ingredient quantity snapping.
pub fn serving_count(s: &str) -> Result<Rational> {
    if s.len() > 40 || s.is_empty() {
        return Err(error("Invalid nutrition serving count."));
    }
    let integer = |s: &str| -> Result<u128> {
        if s.is_empty()
            || !s.bytes().all(|b| b.is_ascii_digit())
            || (s.len() > 1 && s.starts_with('0'))
        {
            return Err(error("Invalid nutrition serving count."));
        }
        s.parse()
            .map_err(|_| error("Invalid nutrition serving count."))
    };
    if let Some((n, d)) = s.split_once('/') {
        let (n, d) = (integer(n)?, integer(d)?);
        let r = Rational::new(n, d)?;
        if r.numerator() as u128 != n || r.denominator() as u128 != d || d == 1 {
            return Err(error("Use a canonical nutrition serving count."));
        }
        Ok(r)
    } else if let Some((n, f)) = s.split_once('.') {
        if f.is_empty()
            || f.len() > 12
            || f.ends_with('0')
            || !f.bytes().all(|b| b.is_ascii_digit())
        {
            return Err(error("Invalid nutrition serving count."));
        }
        let d = 10u128.pow(f.len() as u32);
        Rational::new(
            integer(n)?
                .checked_mul(d)
                .and_then(|v| v.checked_add(f.parse::<u128>().ok()?))
                .ok_or_else(|| error("Nutrition arithmetic overflow."))?,
            d,
        )
    } else {
        Rational::new(integer(s)?, 1)
    }
}

/// Sorted multiset: duplicate ingredients still count. Optional flags, headings,
/// directions, servings and all other recipe fields deliberately do not enter it.
pub fn input_digest(ingredients: &[Ingredient]) -> String {
    let mut tuples: Vec<_> = ingredients
        .iter()
        .map(|i| {
            serde_json::to_string(&(
                i.amount,
                super::model::normalize_name(&i.unit),
                super::model::normalize_name(&i.name),
                super::model::normalize_name(&i.prep_note),
            ))
            .expect("ingredient tuple")
        })
        .collect();
    tuples.sort_unstable();
    let bytes = serde_json::to_vec(&("cookdex-nutrition-ingredients-v1", tuples))
        .expect("ingredient digest");
    format!("{:x}", Sha256::digest(bytes))
}

impl Nutrition {
    pub fn validate(&self) -> Result<()> {
        if self.v != 1 {
            return Err(error("Unsupported nutrition version."));
        }
        let values = self.values.array();
        if values.iter().all(Option::is_none) || values.iter().flatten().any(|&n| n > MAX_VALUE) {
            return Err(error("Invalid nutrition values."));
        }
        if self.input_digest.len() != 64
            || !self
                .input_digest
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        {
            return Err(error("Invalid nutrition input digest."));
        }
        if let Some(s) = &self.servings {
            serving_count(s)?;
        }
        if self.basis == Basis::Portion && self.servings.is_some() {
            return Err(error("A source portion needs an unknown batch yield."));
        }
        if self.basis == Basis::Portion && self.source != Source::Site {
            return Err(error(
                "Only site nutrition can have an unconfirmed portion basis.",
            ));
        }
        if let Some(s) = &self.portion_label {
            super::model::field(s, 160)?;
            if s.trim().is_empty() {
                return Err(error("Omit an unknown portion label."));
            }
        }
        if self.source != Source::Ai
            && (self.model.is_some() || self.thinking.is_some() || self.estimated_at.is_some())
        {
            return Err(error("Only AI estimates carry model details."));
        }
        if let Some(s) = &self.model {
            super::model::field(s, 100)?;
            if s.trim().is_empty() || s.chars().any(char::is_control) {
                return Err(error("Invalid nutrition model."));
            }
        }
        if self
            .thinking
            .as_ref()
            .is_some_and(|s| !matches!(s.as_str(), "minimal" | "low" | "medium" | "high"))
        {
            return Err(error("Invalid nutrition effort."));
        }
        if let Some(s) = &self.estimated_at {
            if s.len() > 100 || chrono::DateTime::parse_from_rfc3339(s).is_err() {
                return Err(error("Invalid nutrition timestamp."));
            }
        }
        if serde_json::to_vec(self)
            .map_err(|_| error("Invalid nutrition."))?
            .len()
            > MAX_BYTES
        {
            return Err(error("Nutrition exceeds its byte limit."));
        }
        Ok(())
    }
    pub fn from_json(bytes: &[u8]) -> Result<Self> {
        if bytes.len() > MAX_BYTES {
            return Err(error("Nutrition exceeds its byte limit."));
        }
        // Deserialize directly so duplicate fields are rejected, too.
        let value: Self =
            serde_json::from_slice(bytes).map_err(|_| error("Malformed nutrition."))?;
        value.validate()?;
        Ok(value)
    }
    pub fn is_stale(&self, ingredients: &[Ingredient]) -> bool {
        self.input_digest != input_digest(ingredients)
    }
    /// Exact display fraction in thousandths. The scale affects totals only;
    /// portions are unchanged when total yield scales along with ingredients.
    pub fn amount(
        &self,
        index: usize,
        whole: bool,
        scale: Rational,
    ) -> Result<Option<(u128, u128)>> {
        self.validate()?;
        let values = self.values.array();
        let value = values
            .get(index)
            .ok_or_else(|| error("Unknown nutrient."))?;
        let Some(value) = value else { return Ok(None) };
        let (mut n, mut d) = (*value as u128, 1u128);
        if whole {
            if self.basis == Basis::Portion {
                return Ok(None);
            };
            n = n
                .checked_mul(scale.numerator() as u128)
                .ok_or_else(|| error("Nutrition arithmetic overflow."))?;
            d = scale.denominator() as u128;
        } else if self.basis == Basis::Recipe {
            let Some(s) = &self.servings else {
                return Ok(None);
            };
            let count = serving_count(s)?;
            n = n
                .checked_mul(count.denominator() as u128)
                .ok_or_else(|| error("Nutrition arithmetic overflow."))?;
            d = count.numerator() as u128;
        }
        Ok(Some((n, d)))
    }
    pub fn display(&self, index: usize, whole: bool, scale: Rational) -> Result<String> {
        let Some((n, d)) = self.amount(index, whole, scale)? else {
            return Ok("—".into());
        };
        let d = d
            .checked_mul(1000)
            .ok_or_else(|| error("Nutrition arithmetic overflow."))?;
        if n > 0 && n < d {
            return Ok("<1".into());
        };
        Ok(((n + d / 2) / d).to_string())
    }

    pub fn text_section(&self, ingredients: &[Ingredient]) -> Result<String> {
        self.validate()?;
        let whole = self.basis == Basis::Recipe && self.servings.is_none();
        let heading = if self.basis == Basis::Portion {
            let label = self
                .portion_label
                .as_ref()
                .map(|s| format!(", {s}"))
                .unwrap_or_default();
            format!("Nutrition per serving ({}{label}): ", self.source.label())
        } else if let Some(servings) = &self.servings {
            format!(
                "Nutrition per serving ({}, {servings} servings): ",
                self.source.label()
            )
        } else {
            format!("Nutrition whole recipe ({}): ", self.source.label())
        };
        let mut values = Vec::new();
        for (index, unit) in TEXT_UNITS.iter().enumerate() {
            if let Some((n, d)) = self.amount(index, whole, Rational::new(1, 1)?)? {
                values.push(format!("{} {unit}", text_number(n, d * 1000)));
            }
        }
        let line = format!(
            "{heading}{}{}",
            values.join(", "),
            if self.is_stale(ingredients) {
                "; May be out of date"
            } else {
                ""
            }
        );
        // Even rounded human-readable output must be valid to import again.
        let parsed = parse_text_section(&line, ingredients)?;
        if parsed.as_ref().is_none_or(|n| {
            n.source != self.source
                || n.basis != self.basis
                || n.servings != self.servings
                || (self.basis == Basis::Portion && n.portion_label != self.portion_label)
        }) {
            return Err(error("Nutrition cannot be shared as text."));
        }
        Ok(line)
    }
}

const TEXT_UNITS: [&str; 6] = [
    "kcal",
    "g protein",
    "g carbs",
    "g fat",
    "g fiber",
    "mg sodium",
];
pub(super) fn text_number(n: u128, d: u128) -> String {
    if n == 0 || n >= d {
        return ((n + d / 2) / d).to_string();
    };
    let mut remainder = n;
    let mut digits = String::new();
    let mut significant = 0;
    // The bounded serving ratio needs at most 19 leading decimal places.
    // Retain three significant digits below one; never emit zero for nonzero.
    while remainder != 0 && significant < 3 {
        remainder *= 10;
        let digit = (remainder / d) as u8;
        remainder %= d;
        digits.push((b'0' + digit) as char);
        if digit != 0 || significant > 0 {
            significant += 1;
        }
    }
    while digits.ends_with('0') {
        digits.pop();
    }
    format!("0.{digits}")
}
fn gcd(mut a: u128, mut b: u128) -> u128 {
    while b != 0 {
        (a, b) = (b, a % b)
    }
    a
}
fn text_thousandths(text: &str, count: Option<Rational>) -> Result<Option<u64>> {
    // A string outside this exact grammar remains an ordinary section.
    if text.is_empty() || text.len() > 60 {
        return Ok(None);
    };
    let (whole, fraction) = text.split_once('.').unwrap_or((text, ""));
    if whole.is_empty()
        || (whole.len() > 1 && whole.starts_with('0'))
        || !whole.bytes().all(|b| b.is_ascii_digit())
        || !fraction.bytes().all(|b| b.is_ascii_digit())
        || text.ends_with('.')
        || fraction.len() > 30
        || (!fraction.is_empty() && (whole != "0" || fraction.ends_with('0')))
    {
        return Ok(None);
    };
    let digits = format!("{whole}{fraction}");
    let numerator: u128 = digits
        .parse()
        .map_err(|_| error("Nutrition arithmetic overflow."))?;
    let count = count.unwrap_or(Rational::new(1, 1)?);
    let mut ns = [numerator, 1000, count.numerator() as u128];
    let mut ds = [
        10u128.pow(fraction.len() as u32),
        count.denominator() as u128,
    ];
    for n in &mut ns {
        for d in &mut ds {
            let g = gcd(*n, *d);
            *n /= g;
            *d /= g;
        }
    }
    let n = ns
        .into_iter()
        .try_fold(1u128, |a, b| a.checked_mul(b))
        .ok_or_else(|| error("Nutrition arithmetic overflow."))?;
    let d = ds
        .into_iter()
        .try_fold(1u128, |a, b| a.checked_mul(b))
        .ok_or_else(|| error("Nutrition arithmetic overflow."))?;
    let result = n
        .checked_add(d / 2)
        .ok_or_else(|| error("Nutrition arithmetic overflow."))?
        / d;
    if result > MAX_VALUE as u128 || (numerator > 0 && result == 0) {
        return Err(error("Nutrition text exceeds stored precision or bounds."));
    }
    Ok(Some(result as u64))
}
/// Called only for an empty ingredient section immediately before Source/Steps.
/// A nonmatching heading is ordinary text, never a partially parsed extension.
pub fn parse_text_section(line: &str, ingredients: &[Ingredient]) -> Result<Option<Nutrition>> {
    if line.len() > 2048 {
        return Ok(None);
    };
    let (body, stale) = line
        .strip_suffix("; May be out of date")
        .map_or((line, false), |s| (s, true));
    let (prefix, per_serving) = if let Some(s) = body.strip_prefix("Nutrition per serving (") {
        (s, true)
    } else if let Some(s) = body.strip_prefix("Nutrition whole recipe (") {
        (s, false)
    } else {
        return Ok(None);
    };
    let Some((basis, raw_values)) = prefix.rsplit_once("): ") else {
        return Ok(None);
    };
    let (source, servings, portion_label, nutrition_basis) = if per_serving {
        let (source, wording) = basis
            .split_once(", ")
            .map_or((basis, None), |(s, w)| (s, Some(w)));
        if let Some(count) = wording
            .and_then(|w| w.strip_suffix(" servings"))
            .filter(|count| serving_count(count).is_ok())
        {
            (source, Some(count.to_owned()), None, Basis::Recipe)
        } else if source == "From site" {
            (source, None, wording.map(str::to_owned), Basis::Portion)
        } else {
            return Ok(None);
        }
    } else {
        (basis, None, None, Basis::Recipe)
    };
    let source = match source {
        "From site" => Source::Site,
        "AI estimate" => Source::Ai,
        "Entered manually" => Source::Cook,
        _ => return Ok(None),
    };
    let count = servings.as_deref().map(serving_count).transpose()?;
    let mut values = [None; 6];
    let mut next = 0;
    for value in raw_values.split(", ") {
        let Some((index, number)) = TEXT_UNITS
            .iter()
            .enumerate()
            .skip(next)
            .find_map(|(i, unit)| value.strip_suffix(&format!(" {unit}")).map(|s| (i, s)))
        else {
            return Ok(None);
        };
        let Some(number) = text_thousandths(number, count)? else {
            return Ok(None);
        };
        values[index] = Some(number);
        next = index + 1;
    }
    let nutrition = Nutrition {
        v: 1,
        source,
        basis: nutrition_basis,
        servings,
        values: Values::from_array(values),
        portion_label,
        input_digest: if stale {
            "0".repeat(64)
        } else {
            input_digest(ingredients)
        },
        model: None,
        thinking: None,
        estimated_at: None,
    };
    nutrition.validate()?;
    Ok(Some(nutrition))
}
