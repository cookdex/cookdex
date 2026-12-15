//! Generation-bound running sizes. No persisted schema or recipe data changes.
use super::{BookFields, err};
use crate::recipe::{MAX_COLLECTION_BYTES, MAX_ITEMS, Recipe, RecipeId, json_size};
use serde_json::Value;
use std::collections::HashMap;

#[derive(Clone)]
struct RecipeBytes {
    bytes: usize,
    nutrition: bool,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::storage::Book;
    use serde_json::json;

    #[test]
    fn cached_save_rejects_a_one_byte_overrun_before_any_database_write() {
        let fixture: Book =
            serde_json::from_str(include_str!("../../tests/native-fixture.json")).unwrap();
        let mut recipe = Recipe::from_value(&fixture.recipes[0]).unwrap();
        recipe.content.source = "\"".repeat(2000);
        recipe.content.steps = vec!["x".repeat(29_000); 11];
        recipe.content.notes.clear();
        recipe.content.nutrition = Some(crate::recipe::nutrition::Nutrition::from_json(
            &serde_json::to_vec(&json!({"v":1,"source":"cook","basis":"recipe","servings":"4",
                "values":{"kcal":0,"proteinG":null,"carbsG":null,"fatG":null,"fiberG":null,"sodiumMg":null},
                "inputDigest":"a".repeat(64)})).unwrap()).unwrap());
        let mut book = Book::default();
        for i in 0..100 {
            recipe.id = RecipeId(format!("budget-{i:03}"));
            book.recipes.push(serde_json::to_value(&recipe).unwrap());
        }
        let mut remaining = MAX_COLLECTION_BYTES
            - json_size(&BookFields {
                shopping_setup: None,
                ..book.fields()
            })
            .unwrap();
        assert!(remaining <= 100 * 20_000);
        for value in &mut book.recipes {
            let padding = remaining.min(20_000);
            value["notes"] = json!("p".repeat(padding));
            remaining -= padding;
        }
        assert_eq!(remaining, 0);
        let mut db = crate::storage::open(std::path::Path::new(":memory:")).unwrap();
        crate::storage::save(&mut db, 0, &book, "2026-12-03T12:00:00Z").unwrap();
        let old = crate::storage::load(&mut db).unwrap();
        let current_size = CollectionSize::from_validated(&old.book.recipes).unwrap();
        current_size.validate(old.book.fields()).unwrap();
        let index = book
            .recipes
            .iter()
            .position(|r| r["notes"].as_str().unwrap().len() < 20_000)
            .unwrap();
        let mut changed = Recipe::from_value(&book.recipes[index]).unwrap();
        changed.content.notes.push('p');
        book.recipes[index] = serde_json::to_value(&changed).unwrap();
        let updated_size = current_size.changed(&[changed.clone()], &[]).unwrap();
        let token = crate::storage::version(&db).unwrap();
        let writes = db.total_changes();
        assert!(
            crate::storage::save_validated_changes(
                &mut db,
                token,
                &old,
                book.fields(),
                &[changed],
                &[],
                &updated_size,
                "2026-12-03T12:00:00Z"
            )
            .is_err()
        );
        assert_eq!(
            db.total_changes(),
            writes,
            "cached save must fail before touching any table"
        );
        assert_eq!(crate::storage::version(&db).unwrap(), token);
    }

    #[test]
    fn running_sizes_match_a_rebuild_after_replace_add_delete_and_setup_changes() {
        let mut book: Book =
            serde_json::from_str(include_str!("../../tests/native-fixture.json")).unwrap();
        let initial = CollectionSize::from_validated(&book.recipes).unwrap();
        let mut first = Recipe::from_value(&book.recipes[0]).unwrap();
        first.content.nutrition = Some(crate::recipe::nutrition::Nutrition::from_json(
            &serde_json::to_vec(&json!({"v":1,"source":"cook","basis":"recipe","servings":"4",
                "values":{"kcal":0,"proteinG":null,"carbsG":null,"fatG":null,"fiberG":null,"sodiumMg":null},
                "inputDigest":"a".repeat(64)})).unwrap()).unwrap());
        let mut added = first.clone();
        added.id = RecipeId("added-size-fixture".into());
        added.content.source = "🥣 | \"source\"\nline".into();
        let updated = initial
            .changed(&[first.clone(), added.clone()], &[])
            .unwrap();
        book.recipes[0] = serde_json::to_value(&first).unwrap();
        book.recipes.push(serde_json::to_value(&added).unwrap());
        let rebuilt = CollectionSize::from_validated(&book.recipes).unwrap();
        assert_eq!(updated.bytes, rebuilt.bytes);
        assert_eq!(updated.nutrition_count, 2);
        book.shopping_setup
            .remember("synthetic food", "pantry")
            .unwrap();
        updated.validate(book.fields()).unwrap();
        first.content.nutrition = None;
        let removed = updated
            .changed(&[first.clone()], &[added.id.clone()])
            .unwrap();
        book.recipes[0] = serde_json::to_value(&first).unwrap();
        book.recipes.pop();
        assert_eq!(
            removed.bytes,
            CollectionSize::from_validated(&book.recipes).unwrap().bytes
        );
        assert_eq!(removed.nutrition_count, 0);
        removed.validate(book.fields()).unwrap();
        // The count catches an out-of-date ledger instead of accepting a new book.
        assert!(
            initial
                .validate(BookFields {
                    recipes: &[],
                    ..book.fields()
                })
                .is_err()
        );
    }
}

#[derive(Clone, Default)]
pub(crate) struct CollectionSize {
    entries: HashMap<String, RecipeBytes>,
    bytes: usize,
    nutrition_count: usize,
}
impl CollectionSize {
    pub(crate) fn from_validated(recipes: &[Value]) -> Result<Self, String> {
        let mut result = Self::default();
        for value in recipes {
            result.insert(value)?;
        }
        Ok(result)
    }
    fn insert(&mut self, value: &Value) -> Result<(), String> {
        let id = value["id"].as_str().ok_or("Missing recipe ID")?;
        self.remove(id);
        let entry = RecipeBytes {
            bytes: json_size(value).map_err(err)?,
            nutrition: value.get("nutrition").is_some_and(|n| !n.is_null()),
        };
        self.bytes += entry.bytes;
        self.nutrition_count += usize::from(entry.nutrition);
        self.entries.insert(id.to_owned(), entry);
        Ok(())
    }
    fn remove(&mut self, id: &str) {
        if let Some(old) = self.entries.remove(id) {
            self.bytes -= old.bytes;
            self.nutrition_count -= usize::from(old.nutrition);
        }
    }
    pub(crate) fn changed(&self, changed: &[Recipe], deleted: &[RecipeId]) -> Result<Self, String> {
        let mut result = self.clone();
        for id in deleted {
            result.remove(&id.0);
        }
        for recipe in changed {
            result.insert(&serde_json::to_value(recipe).map_err(err)?)?;
        }
        Ok(result)
    }
    pub(crate) fn validate(&self, book: BookFields<'_>) -> Result<(), String> {
        if self.entries.len() != book.recipes.len() || book.recipes.len() > MAX_ITEMS {
            return Err("Collection exceeds limit or has duplicate identities".into());
        }
        let envelope = BookFields {
            recipes: &[],
            shopping_setup: None,
            ..book
        };
        let size =
            json_size(&envelope).map_err(err)? + self.bytes + book.recipes.len().saturating_sub(1);
        if size > MAX_COLLECTION_BYTES {
            return Err("Collection exceeds 32 MB native save limit.".into());
        }
        if self.nutrition_count == 0 {
            return Ok(());
        }
        let setup = book.shopping_setup.ok_or("Missing shopping setup")?;
        let setup_size = json_size(setup).map_err(err)?;
        if setup_size > crate::backup::MAX_SETUP_BYTES {
            return Err("Shopping setup exceeds limit".into());
        }
        // Every required canonical field is present in validated JSON. Moving
        // Source to its comment cannot increase its UTF-8 text bytes; replacing
        // nutrition with the ZIP extra adds at most 56 bytes. The two headers
        // together fit in this conservative 128-byte allowance per recipe.
        // ZIP container headers have their separate existing MAX_ZIP_BYTES cap.
        let upper = self.bytes + self.entries.len() * 128 + setup_size;
        if upper <= MAX_COLLECTION_BYTES * 9 / 10 {
            return Ok(());
        }
        // Only near the limit pay for exact projections, binding and ZIP output.
        let recipes = book
            .recipes
            .iter()
            .map(Recipe::from_value)
            .collect::<crate::recipe::Result<Vec<_>>>()
            .map_err(err)?;
        crate::backup::write_with_setup(&recipes, Some(setup)).map_err(err)?;
        Ok(())
    }
}
