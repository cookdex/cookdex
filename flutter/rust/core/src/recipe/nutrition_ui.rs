//! Exact, offline presentation and editing shared by all nutrition screens.
use super::nutrition::{self, Basis, MAX_VALUE, Nutrition, Source, Values};
use super::{Ingredient, Rational, Result, error};

pub struct Presentation {
    pub source: String,
    pub source_label: String,
    pub stale_reason: String,
    pub has_per_serving: bool,
    pub has_whole_recipe: bool,
    pub per_serving: Vec<String>,
    pub whole_recipe: Vec<String>,
    pub per_serving_inputs: Vec<String>,
    pub whole_recipe_inputs: Vec<String>,
    pub servings: Option<String>,
    pub scaled_servings: Option<String>,
    pub portion_label: Option<String>,
    pub summary: String,
    pub kcal: Option<String>,
    pub input_digest: String,
}

pub fn presentation(
    n: &Nutrition,
    ingredients: &[Ingredient],
    scale_half_steps: u8,
) -> Result<Presentation> {
    n.validate()?;
    let scale = Rational::new(scale_half_steps as u128, 2)?;
    let one = Rational::new(1, 1)?;
    let has_per_serving = n.basis == Basis::Portion || n.servings.is_some();
    let has_whole_recipe = n.basis == Basis::Recipe;
    let input_digest = nutrition::input_digest(ingredients);
    let stale_reason = if n.input_digest == "0".repeat(64) {
        "importedText"
    } else if n.input_digest != input_digest {
        "ingredients"
    } else {
        ""
    }
    .to_owned();
    let displays = |whole| {
        (0..6)
            .map(|i| n.display(i, whole, scale).map(|s| grouped(&s)))
            .collect::<Result<Vec<_>>>()
    };
    // Editable fields are always unscaled and use the readable-text rounding:
    // whole numbers except nonzero values below one. This is only a view;
    // untouched fields travel back as null and retain their original integers.
    let inputs = |whole| {
        (0..6)
            .map(|i| {
                Ok(n.amount(i, whole, one)?
                    .map(|(a, b)| nutrition::text_number(a, b * 1000))
                    .unwrap_or_default())
            })
            .collect::<Result<Vec<_>>>()
    };
    let per_serving = displays(false)?;
    let whole_recipe = displays(true)?;
    let shown = if has_per_serving {
        &per_serving
    } else {
        &whole_recipe
    };
    let units = [
        "kcal",
        "g protein",
        "g carbs",
        "g fat",
        "g fiber",
        "mg sodium",
    ];
    let summary = format!(
        "Nutrition ({}, {}): {}{}",
        n.source.label(),
        if has_per_serving {
            "per serving"
        } else {
            "whole recipe"
        },
        shown
            .iter()
            .zip(units)
            .filter(|(v, _)| v.as_str() != "—")
            .map(|(v, u)| format!("{v} {u}"))
            .collect::<Vec<_>>()
            .join(", "),
        if stale_reason.is_empty() {
            ""
        } else {
            "; May be out of date"
        }
    );
    let scaled_servings = n
        .servings
        .as_deref()
        .map(nutrition::serving_count)
        .transpose()?
        .map(|r| {
            Rational::new(
                r.numerator() as u128 * scale.numerator() as u128,
                r.denominator() as u128 * scale.denominator() as u128,
            )
            .map(ratio_text)
        })
        .transpose()?;
    Ok(Presentation {
        source: match n.source {
            Source::Site => "site",
            Source::Ai => "ai",
            Source::Cook => "cook",
        }
        .into(),
        source_label: n.source.label().into(),
        stale_reason,
        has_per_serving,
        has_whole_recipe,
        kcal: if n.values.kcal.is_some() {
            Some(shown[0].clone())
        } else {
            None
        },
        per_serving,
        whole_recipe,
        per_serving_inputs: inputs(false)?,
        whole_recipe_inputs: inputs(true)?,
        servings: n.servings.clone(),
        scaled_servings,
        portion_label: n.portion_label.clone(),
        summary,
        input_digest,
    })
}

fn grouped(s: &str) -> String {
    if !s.bytes().all(|c| c.is_ascii_digit()) {
        return s.into();
    }
    let mut out = String::new();
    for (i, c) in s.chars().enumerate() {
        if i > 0 && (s.len() - i) % 3 == 0 {
            out.push(',');
        }
        out.push(c);
    }
    out
}

fn decimal(n: u128, d: u128) -> String {
    let mut out = (n / d).to_string();
    let mut rest = n % d;
    if rest == 0 {
        return out;
    }
    out.push('.');
    for _ in 0..24 {
        rest *= 10;
        out.push(char::from(b'0' + (rest / d) as u8));
        rest %= d;
        if rest == 0 {
            break;
        }
    }
    while out.ends_with('0') {
        out.pop();
    }
    out
}

fn ratio_text(r: Rational) -> String {
    let mut d = r.denominator();
    for factor in [2, 5] {
        while d % factor == 0 {
            d /= factor;
        }
    }
    if d == 1 {
        decimal(r.numerator() as u128, r.denominator() as u128)
    } else {
        format!("{}/{}", r.numerator(), r.denominator())
    }
}

/// Accept written decimals without ingredient snapping or inferred yield words.
pub fn count_input(s: &str) -> Result<String> {
    let s = s.trim();
    let (n, d) = if let Some((a, b)) = s.split_once('/') {
        if !a.bytes().all(|c| c.is_ascii_digit()) || !b.bytes().all(|c| c.is_ascii_digit()) {
            return Err(error("Enter a positive number of servings."));
        }
        (
            a.parse::<u128>()
                .map_err(|_| error("Enter a positive number of servings."))?,
            b.parse::<u128>()
                .map_err(|_| error("Enter a positive number of servings."))?,
        )
    } else {
        decimal_input(s)?
    };
    let r = Rational::new(n, d).map_err(|_| error("Enter a positive number of servings."))?;
    let text = ratio_text(r);
    // Storage decimals allow twelve places. Exact longer ratios use fractions.
    if nutrition::serving_count(&text).is_ok() {
        Ok(text)
    } else {
        Ok(format!("{}/{}", r.numerator(), r.denominator()))
    }
}

fn decimal_input(s: &str) -> Result<(u128, u128)> {
    let s = s.trim();
    if s.len() > 80 || s.is_empty() {
        return Err(error("Enter a nonnegative decimal number."));
    }
    let (whole, fraction) = s.split_once('.').unwrap_or((s, ""));
    if (whole.is_empty() && fraction.is_empty())
        || !whole.bytes().all(|c| c.is_ascii_digit())
        || !fraction.bytes().all(|c| c.is_ascii_digit())
        || fraction.len() > 24
    {
        return Err(error("Enter a nonnegative decimal number."));
    }
    let n = format!("{whole}{fraction}")
        .parse()
        .map_err(|_| error("Nutrition value is too large."))?;
    Ok((n, 10u128.pow(fraction.len() as u32)))
}

fn gcd(mut a: u128, mut b: u128) -> u128 {
    while b != 0 {
        (a, b) = (b, a % b);
    }
    a
}

pub(crate) fn convert_number(n: u128, d: u128, multiplier: Rational) -> Result<u64> {
    if n == 0 {
        return Ok(0);
    }
    let mut ns = [n, 1000, multiplier.numerator() as u128];
    let mut ds = [d, multiplier.denominator() as u128];
    for a in &mut ns {
        for b in &mut ds {
            let g = gcd(*a, *b);
            *a /= g;
            *b /= g;
        }
    }
    let product = |values: &[u128]| {
        values
            .iter()
            .try_fold(1u128, |a, b| a.checked_mul(*b))
            .ok_or_else(|| error("Nutrition value is too large."))
    };
    let (n, d) = (product(&ns)?, product(&ds)?);
    let value = n
        .checked_add(d / 2)
        .ok_or_else(|| error("Nutrition value is too large."))?
        / d;
    if value > MAX_VALUE as u128 || value == 0 {
        return Err(error("Nutrition value exceeds stored precision or bounds."));
    }
    Ok(value as u64)
}

pub struct Edit<'a> {
    pub original: Option<&'a Nutrition>,
    pub ingredients: &'a [Ingredient],
    pub makes: &'a str,
    pub serving_count: Option<&'a str>,
    pub per_serving: bool,
    pub values: &'a [Option<String>],
    pub remove: bool,
    pub confirm: bool,
}

pub fn apply_edit(edit: Edit<'_>) -> Result<Option<Nutrition>> {
    if edit.remove {
        return Ok(None);
    }
    if edit.values.len() != 6 {
        return Err(error("Expected six nutrition fields."));
    }
    if let Some(n) = edit.original {
        n.validate()?;
    }
    let is_portion = edit.original.is_some_and(|n| n.basis == Basis::Portion);
    let explicit_count = edit
        .serving_count
        .filter(|s| !s.trim().is_empty())
        .map(count_input)
        .transpose()?;
    let servings = match edit.serving_count {
        Some(_) => explicit_count.clone(),
        None if is_portion => None, // Makes alone cannot confirm an unknown portion relation.
        None => count_input(edit.makes)
            .ok()
            .or_else(|| edit.original.and_then(|n| n.servings.clone())),
    };
    let multiplier = servings
        .as_deref()
        .map(nutrition::serving_count)
        .transpose()?;
    let mut n = edit.original.cloned().unwrap_or_else(|| Nutrition {
        v: 1,
        source: Source::Cook,
        basis: Basis::Recipe,
        servings: None,
        values: Values::default(),
        portion_label: None,
        input_digest: nutrition::input_digest(edit.ingredients),
        model: None,
        thinking: None,
        estimated_at: None,
    });
    let confirming_portions = is_portion && explicit_count.is_some();
    if edit.confirm && is_portion && explicit_count.is_none() {
        return Err(error(
            "Enter the number of site portions before confirming servings.",
        ));
    }
    if confirming_portions {
        if !edit.confirm {
            return Err(error(
                "Confirm how many of the site's portions the recipe makes.",
            ));
        }
        let count = multiplier.expect("explicit count");
        let mut total = n.values.array();
        for value in &mut total {
            if let Some(v) = value {
                *v = convert_number(*v as u128, 1000, count)?;
            }
        }
        n.values = Values::from_array(total);
        n.basis = Basis::Recipe;
    }
    n.servings = servings;
    let mut values = n.values.array();
    let mut changed = false;
    for (i, raw) in edit.values.iter().enumerate() {
        let Some(raw) = raw else {
            continue;
        };
        let next = if raw.trim().is_empty() {
            None
        } else {
            if n.basis == Basis::Portion {
                return Err(error(
                    "Set and confirm servings before editing the site's portion numbers.",
                ));
            }
            let count = if edit.per_serving {
                multiplier
                    .ok_or_else(|| error("Set servings before entering per-serving numbers."))?
            } else {
                Rational::new(1, 1)?
            };
            let (a, b) = decimal_input(raw)?;
            Some(convert_number(a, b, count)?)
        };
        changed |= values[i] != next;
        values[i] = next;
    }
    if values.iter().all(Option::is_none) {
        return Ok(None);
    }
    if changed && n.basis == Basis::Portion {
        return Err(error(
            "Set and confirm servings before editing the site's portion numbers.",
        ));
    }
    n.values = Values::from_array(values);
    if changed || (edit.confirm && n.source == Source::Ai) {
        n.source = Source::Cook;
        n.model = None;
        n.thinking = None;
        n.estimated_at = None;
    }
    if changed || (edit.confirm && !confirming_portions) {
        n.input_digest = nutrition::input_digest(edit.ingredients);
    }
    n.validate()?;
    Ok(Some(n))
}
