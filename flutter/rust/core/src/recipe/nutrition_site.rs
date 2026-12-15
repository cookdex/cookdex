//! Conservative mapping of the selected JSON-LD recipe's own nutrition.
use super::{
    Ingredient, Rational,
    nutrition::{self, Basis, Nutrition, Source, Values},
    nutrition_ui, rx,
};
use serde_json::Value;

pub fn usable(n: Option<&Nutrition>) -> bool {
    n.is_some_and(|n| {
        n.source == Source::Site
            && n.basis == Basis::Recipe
            && n.servings.is_some()
            && n.values.array()[..4].iter().all(Option::is_some)
    })
}

fn text(v: &Value) -> String {
    match v {
        Value::String(s) => super::web::decode_entities(s).trim().to_owned(),
        Value::Number(n) => n.to_string(),
        _ => String::new(),
    }
}

fn quantity(v: &Value, index: usize, count: Rational) -> Option<u64> {
    let written = if v.is_object() {
        format!(
            "{} {}",
            text(&v["value"]),
            v.get("unitText")
                .or_else(|| v.get("unitCode"))
                .map(text)
                .unwrap_or_default()
        )
    } else {
        text(v)
    };
    let c = rx(r"(?i)^\s*([0-9]+(?:\.[0-9]+)?)\s*([a-z]*)\s*$").captures(&written)?;
    let number = &c[1];
    let unit = c[2].to_ascii_lowercase();
    let (whole, fraction) = number.split_once('.').unwrap_or((number, ""));
    if fraction.len() > 12 {
        return None;
    }
    let numerator: u128 = format!("{whole}{fraction}").parse().ok()?;
    let divisor = 10u128.pow(fraction.len() as u32);
    let ratio = match (index, unit.as_str()) {
        (0, "" | "kcal" | "cal" | "calories" | "kca") => (1, 1),
        (0, "kj" | "kjo") => (125, 523),
        (1..=4, "" | "g" | "gram" | "grams" | "grm") => (1, 1),
        (1..=4, "mg" | "milligram" | "milligrams" | "mgm") => (1, 1000),
        (5, "" | "mg" | "milligram" | "milligrams" | "mgm") => (1, 1),
        (5, "g" | "gram" | "grams" | "grm") => (1000, 1),
        // Salt has no unitless interpretation: only an explicit mass converts.
        (6, "g" | "gram" | "grams" | "grm") => (400, 1),
        (6, "mg" | "milligram" | "milligrams" | "mgm") => (2, 5),
        _ => return None,
    };
    let multiplier = Rational::new(ratio.0, ratio.1)
        .ok()?
        .convert(count, Rational::new(1, 1).ok()?)
        .ok()?;
    nutrition_ui::convert_number(numerator, divisor, multiplier).ok()
}

fn count_and_unit(s: &str) -> Option<(Rational, String)> {
    let c = rx(r"(?i)^\s*([0-9]+(?:\.[0-9]+)?(?:/[0-9]+)?)\s*([a-z ]*)\s*$").captures(s)?;
    let canonical = nutrition_ui::count_input(&c[1]).ok()?;
    let unit = c[2].trim().to_ascii_lowercase();
    Some((
        nutrition::serving_count(&canonical).ok()?,
        unit.trim_end_matches('s').to_owned(),
    ))
}

fn count_text(r: Rational) -> String {
    if r.denominator() == 1 {
        r.numerator().to_string()
    } else {
        format!("{}/{}", r.numerator(), r.denominator())
    }
}

fn serving_unit(unit: &str) -> bool {
    matches!(unit, "" | "serving" | "portion" | "person" | "people")
}

// Return both the individual serving count and the number of source portions.
// A source portion can explicitly contain several servings.
fn yield_count(value: &Value, portion: &str) -> Option<(String, Rational)> {
    let entries = if let Value::Array(a) = value {
        a.iter().collect::<Vec<_>>()
    } else {
        vec![value]
    };
    let mut result: Option<(Rational, Rational)> = None;
    for entry in entries {
        let (count, unit) = count_and_unit(&text(entry))?;
        let counts = if serving_unit(&unit) {
            let source_servings = count_and_unit(portion)
                .filter(|(_, unit)| serving_unit(unit))
                .map(|(count, _)| count)
                .unwrap_or(Rational::new(1, 1).ok()?);
            (
                count,
                count
                    .convert(Rational::new(1, 1).ok()?, source_servings)
                    .ok()?,
            )
        } else {
            let (portion_count, portion_unit) = count_and_unit(portion)?;
            if unit != portion_unit || unit.is_empty() {
                return None;
            }
            let portions = count
                .convert(Rational::new(1, 1).ok()?, portion_count)
                .ok()?;
            (portions, portions)
        };
        if result.is_some_and(|old| old != counts) {
            return None;
        }
        result = Some(counts);
    }
    result.map(|(servings, portions)| (count_text(servings), portions))
}

fn grams(s: &str) -> Option<Rational> {
    let (amount, unit) = count_and_unit(s)?;
    let factor = match unit.as_str() {
        "g" | "gram" => 1,
        "kg" | "kilogram" => 1000,
        _ => return None,
    };
    amount
        .convert(Rational::new(factor, 1).ok()?, Rational::new(1, 1).ok()?)
        .ok()
}

pub fn map(
    node: &Value,
    ingredients: &[Ingredient],
    warnings: &mut Vec<String>,
) -> Option<Nutrition> {
    let raw = node.get("nutrition")?;
    if !raw.is_object() {
        warnings.push("The site's nutrition could not be read.".into());
        return None;
    }
    let portion = text(&raw["servingSize"]);
    let portion_lower = portion.to_ascii_lowercase();
    let whole = matches!(
        portion_lower.as_str(),
        "whole recipe" | "entire recipe" | "whole batch" | "per recipe"
    );
    let portion_basis = portion_lower.strip_prefix("per ").unwrap_or(&portion_lower);
    let per_weight = grams(portion_basis);
    let weight_evidence =
        rx(r"(?i)(?:^|[^a-z])(?:mg|g|kg|grams?|kilograms?|oz|ounces?|lb|lbs|pounds?)(?:$|[^a-z])")
            .is_match(portion_basis);
    if weight_evidence && per_weight.is_none() {
        warnings.push("The site's nutrition uses an unsupported or unclear weight portion. Confirm grams per serving or batch weight before using it.".into());
        return None;
    }
    let yield_basis = if per_weight.is_some() {
        None
    } else {
        yield_count(&node["recipeYield"], portion_basis)
    };
    let servings = yield_basis.as_ref().map(|(count, _)| count.clone());
    let normalized_serving_portion = yield_basis.as_ref().is_some_and(|(count, portions)| {
        nutrition::serving_count(count)
            .ok()
            .is_some_and(|count| count != *portions)
    });
    let mut basis = if whole || servings.is_some() {
        Basis::Recipe
    } else {
        Basis::Portion
    };
    let multiplier = if let Some(portion_weight) = per_weight {
        let Some(batch) = grams(&text(&node["recipeYield"])) else {
            warnings.push("The site's nutrition is per weight. Confirm the batch weight or grams per serving before using it.".into());
            return None;
        };
        basis = Basis::Recipe;
        batch
            .convert(Rational::new(1, 1).ok()?, portion_weight)
            .ok()?
    } else if whole {
        Rational::new(1, 1).ok()?
    } else if let Some((_, portions)) = yield_basis {
        portions
    } else {
        Rational::new(1, 1).ok()?
    };
    let keys = [
        "calories",
        "proteinContent",
        "carbohydrateContent",
        "fatContent",
        "fiberContent",
        "sodiumContent",
    ];
    let mut values = [None; 6];
    for (i, key) in keys.iter().enumerate() {
        if let Some(v) = raw.get(key).filter(|v| !v.is_null()) {
            values[i] = quantity(v, i, multiplier);
            if values[i].is_none() {
                warnings.push(format!(
                    "Check the site's {key}; its number or unit is unclear."
                ));
            }
        }
    }
    if let Some(salt) = raw.get("saltContent").or_else(|| raw.get("salt")) {
        if let Some(sodium) = quantity(salt, 6, multiplier) {
            if raw.get("sodiumContent").is_none_or(Value::is_null) {
                values[5] = Some(sodium);
            } else if values[5] != Some(sodium) {
                warnings
                    .push("The site's salt and sodium disagree. Check its sodium number.".into());
            }
        } else {
            warnings.push(
                "The site's salt needs an explicit mass before it can be converted to sodium."
                    .into(),
            );
        }
    }
    if values.iter().all(Option::is_none) {
        return None;
    }
    if basis == Basis::Portion {
        warnings.push("Confirm how many of the site's portions this recipe makes to see whole-recipe nutrition.".into());
    }
    let result = Nutrition {
        v: 1,
        source: Source::Site,
        basis,
        servings,
        values: Values::from_array(values),
        portion_label: if portion.is_empty() || whole || per_weight.is_some() {
            None
        } else if normalized_serving_portion {
            Some("1 serving".into())
        } else {
            Some(portion)
        },
        input_digest: nutrition::input_digest(ingredients),
        model: None,
        thinking: None,
        estimated_at: None,
    };
    if result.validate().is_err() {
        warnings.push("The site's nutrition could not be read.".into());
        None
    } else {
        Some(result)
    }
}
