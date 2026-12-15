use rusqlite::{Connection, OptionalExtension, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    path::Path,
    time::Duration,
};
use uuid::Uuid;
mod size;
pub(crate) use size::CollectionSize;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Book {
    pub schema_version: u32,
    pub recipes: Vec<Value>,
    pub shopping: Vec<Value>,
    #[serde(default)]
    pub shopping_setup: crate::shopping_categories::Setup,
    pub deleted_recipes: Vec<Value>,
}
impl Default for Book {
    fn default() -> Self {
        Self {
            schema_version: 1,
            recipes: vec![],
            shopping: vec![],
            shopping_setup: Default::default(),
            deleted_recipes: vec![],
        }
    }
}
// Borrow the unchanged recipe bodies when checking the byte limit and encoding
// previous-save recovery. Keep the same JSON keys and their stored order.
#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct BookFields<'a> {
    deleted_recipes: &'a [Value],
    recipes: &'a [Value],
    schema_version: u32,
    shopping: &'a [Value],
    #[serde(skip_serializing_if = "Option::is_none")]
    shopping_setup: Option<&'a crate::shopping_categories::Setup>,
}

impl<'a> BookFields<'a> {
    pub(crate) fn with_shopping(
        mut self,
        rows: &'a [Value],
        setup: &'a crate::shopping_categories::Setup,
    ) -> Self {
        self.shopping = rows;
        self.shopping_setup = Some(setup);
        self
    }
}

impl Book {
    pub(crate) fn fields(&self) -> BookFields<'_> {
        BookFields {
            deleted_recipes: &self.deleted_recipes,
            recipes: &self.recipes,
            schema_version: self.schema_version,
            shopping: &self.shopping,
            shopping_setup: Some(&self.shopping_setup),
        }
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PreviousSave<'a> {
    book: BookFields<'a>,
    saved_at: &'a str,
}

#[derive(Clone, Serialize)]
pub struct Snapshot {
    pub generation: i64,
    pub book: Book,
    pub set_aside: Vec<String>,
}

// Distinguishes Flutter-owned databases even if an old file is put at our path.
const APPLICATION_ID: i64 = 0x43445846; // CDXF
pub fn open(path: &Path) -> Result<Connection, String> {
    let mut db = Connection::open(path).map_err(err)?;
    db.busy_timeout(Duration::from_secs(5)).map_err(err)?;
    db.execute_batch("PRAGMA foreign_keys=ON; PRAGMA synchronous=FULL;")
        .map_err(err)?;
    let tx = db
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(err)?;
    let version: i64 = tx
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .map_err(err)?;
    let owner: i64 = tx
        .query_row("PRAGMA application_id", [], |r| r.get(0))
        .map_err(err)?;
    let tables: i64 = tx
        .query_row("SELECT count(*) FROM sqlite_master", [], |r| r.get(0))
        .map_err(err)?;
    if version == 0 && owner == 0 && tables == 0 {
        tx.execute_batch("CREATE TABLE state (id INTEGER PRIMARY KEY CHECK(id=1), generation INTEGER NOT NULL, device_id TEXT NOT NULL);
            CREATE TABLE recipes (id TEXT PRIMARY KEY, body TEXT NOT NULL, revision_id TEXT NOT NULL);
            CREATE TABLE local (key TEXT PRIMARY KEY, body TEXT NOT NULL);
            CREATE TABLE heads (recipe_id TEXT PRIMARY KEY, revision_id TEXT NOT NULL);
            CREATE TABLE history (id TEXT PRIMARY KEY, recipe_id TEXT NOT NULL, body TEXT NOT NULL);
            PRAGMA user_version=3;
            PRAGMA application_id=1128552518;").map_err(err)?;
        tx.execute(
            "INSERT INTO state VALUES(1,0,?1)",
            [Uuid::new_v4().to_string()],
        )
        .map_err(err)?;
    } else if owner != APPLICATION_ID || !matches!(version, 2 | 3) {
        return Err("Unsupported or non-Flutter database; data was not changed.".into());
    } else if version == 2 {
        migrate_nutrition(&tx, path)?;
    }
    tx.query_row("SELECT generation FROM state WHERE id=1", [], |r| {
        r.get::<_, i64>(0)
    })
    .map_err(err)?;
    tx.commit().map_err(err)?;
    Ok(db)
}

fn migrate_nutrition(db: &Connection, path: &Path) -> Result<(), String> {
    use std::io::Write;
    let bytes = crate::sync_store::phone_backup::encode_connection(db, true)?;
    // Validate by restoring into a fresh independent layout-3 store, retaining
    // selected conflicts and deletions, before writing the live version fence.
    let mut verification = open(Path::new(":memory:"))?;
    crate::sync_store::phone_backup::restore(&mut verification, &bytes)?;
    verify_migration_backup(db, &verification)?;
    if path != Path::new(":memory:") {
        let parent = path
            .parent()
            .ok_or("Missing migration backup directory")?
            .join("nutrition-migration-backups");
        std::fs::create_dir_all(&parent).map_err(err)?;
        let target = parent.join(format!("cookdex-pre-nutrition-v2-{}.gz", Uuid::new_v4()));
        let mut file = std::fs::OpenOptions::new()
            .create_new(true)
            .write(true)
            .open(&target)
            .map_err(err)?;
        file.write_all(&bytes)
            .and_then(|_| file.sync_all())
            .map_err(err)?;
        drop(file);
        if std::fs::read(&target).map_err(err)? != bytes {
            return Err("Pre-migration backup write did not verify.".into());
        }
    }
    db.execute_batch("PRAGMA user_version=3;").map_err(err)
}

fn verify_migration_backup(db: &Connection, restored: &Connection) -> Result<(), String> {
    const FAILED: &str = "Pre-migration backup verification failed; data was not changed.";
    let heads = |db: &Connection| -> Result<BTreeMap<String, String>, String> {
        let mut query = db
            .prepare("SELECT recipe_id,revision_id FROM heads")
            .map_err(err)?;
        query
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
            .map_err(err)?
            .collect::<rusqlite::Result<_>>()
            .map_err(err)
    };
    let selected = heads(db)?;
    if selected != heads(restored)? {
        return Err("Pre-migration selections did not verify.".into());
    }
    let events = crate::sync_store::export(db)?.events;
    if events != crate::sync_store::export(restored)?.events
        || crate::sync_store::conflicts(db)? != crate::sync_store::conflicts(restored)?
    {
        return Err(FAILED.into());
    }

    // Layout 2 appends local deletes in action order. Recover previous save
    // can also create a deletion revision without adding it to the local list.
    // The archive reconstructs every selected delete in recipe ID order.
    let mut deletions = BTreeMap::new();
    for event in events {
        if event.kind == "delete" && selected.get(&event.recipe_id) == Some(&event.id) {
            let row = json!({"id":event.recipe_id, "deletedAt":event.deleted_at});
            deletions.insert(event.recipe_id, row);
        }
    }
    let mut expected = snapshot(db)?.book;
    let mut seen = HashSet::new();
    for row in &expected.deleted_recipes {
        let id = row["id"].as_str().ok_or(FAILED)?;
        if !seen.insert(id) || deletions.get(id) != Some(row) {
            return Err(FAILED.into());
        }
    }
    // Only the in-memory comparison changes. Check the full restored list.
    expected.deleted_recipes = deletions.into_values().collect();
    if expected != snapshot(restored)?.book {
        return Err(FAILED.into());
    }
    Ok(())
}

fn err(e: impl std::fmt::Display) -> String {
    e.to_string()
}
pub(crate) fn local(db: &Connection, key: &str) -> Result<Option<Value>, String> {
    let value: Option<String> = db
        .query_row("SELECT body FROM local WHERE key=?1", [key], |r| r.get(0))
        .optional()
        .map_err(err)?;
    value
        .map(|s| serde_json::from_str(&s).map_err(err))
        .transpose()
}
pub(crate) fn put_local<T: Serialize + ?Sized>(
    db: &Connection,
    key: &str,
    value: &T,
) -> Result<(), String> {
    db.execute(
        "INSERT INTO local VALUES(?1,?2) ON CONFLICT(key) DO UPDATE SET body=excluded.body",
        params![key, serde_json::to_string(value).map_err(err)?],
    )
    .map_err(err)?;
    Ok(())
}
// Validate a copy only: schema migration in the typed view must never change
// immutable history payloads or their digests.
pub(crate) fn validate_recipe(value: &Value) -> Result<(), String> {
    crate::recipe::Recipe::from_value(value)
        .map(|_| ())
        .map_err(err)
}

/// Read the requested projection and the payloads that can set it aside in a
/// library snapshot. The caller holds a read transaction. Whole-book validation
/// and history maintenance remain on collection reads and writes.
pub(crate) fn recipe(
    db: &Connection,
    id: &crate::recipe::RecipeId,
) -> Result<Option<crate::recipe::Recipe>, String> {
    let body: Option<String> = db
        .query_row("SELECT body FROM recipes WHERE id=?1", [&id.0], |r| {
            r.get(0)
        })
        .optional()
        .map_err(err)?;
    let Some(body) = body else { return Ok(None) };
    // Match collection loading's JSON-value normalization before canonical
    // validation (including the existing last-key handling of stored JSON).
    let value: Value = match serde_json::from_str(&body) {
        Ok(value) => value,
        Err(_) => return Ok(None),
    };
    let recipe = match crate::recipe::Recipe::from_json(&serde_json::to_vec(&value).map_err(err)?) {
        Ok(recipe) if recipe.id == *id => recipe,
        _ => return Ok(None),
    };
    let head: Option<(String, String, String)> = db
        .query_row(
            "SELECT h.id,h.recipe_id,h.body FROM heads p JOIN history h ON h.id=p.revision_id WHERE p.recipe_id=?1",
            [&id.0],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()
        .map_err(err)?;
    let mut head_identity_invalid = false;
    if let Some((revision, stored_id, body)) = head {
        let event: crate::sync_store::Event = serde_json::from_str(&body).map_err(err)?;
        head_identity_invalid =
            event.id != revision || event.recipe_id != stored_id || stored_id != id.0;
        if event
            .recipe
            .as_ref()
            .is_some_and(|r| r["id"] != id.0 || validate_recipe(r).is_err())
        {
            return Ok(None);
        }
    }
    let conflict_type: Option<String> = db
        .query_row(
            "SELECT json_type(body) FROM local WHERE key='syncConflicts'",
            [],
            |r| r.get(0),
        )
        .optional()
        .map_err(err)?;
    if let Some(kind) = conflict_type {
        if kind != "array" {
            return Err("Invalid conflict state".into());
        }
        // SQLite filters identities before Rust materializes any alternative
        // payload; a conflicted library must not turn detail into a book read.
        let mut statement = db.prepare(
            "SELECT c.value FROM local l, json_each(l.body) c WHERE l.key='syncConflicts' AND EXISTS (SELECT 1 FROM json_each(c.value) p WHERE p.key='recipeId' AND p.value=?1)",
        ).map_err(err)?;
        let rows = statement
            .query_map([&id.0], |r| r.get::<_, String>(0))
            .map_err(err)?;
        for row in rows {
            let conflict: Value = serde_json::from_str(&row.map_err(err)?).map_err(err)?;
            if conflict["recipeId"] == id.0
                && conflict["versions"]
                    .as_array()
                    .ok_or("Invalid conflict versions")?
                    .iter()
                    .any(|v| !v["recipe"].is_null() && validate_recipe(&v["recipe"]).is_err())
            {
                return Ok(None);
            }
        }
    }
    if head_identity_invalid {
        return Err("Stored revision identity mismatch; no data changed".into());
    }
    crate::sync_store::validate_recipe_history(db, &id.0)?;
    Ok(Some(recipe))
}
fn readable_recipes(db: &Connection) -> Result<(Vec<Value>, Vec<String>), String> {
    let mut statement = db
        .prepare("SELECT id,body FROM recipes ORDER BY id")
        .map_err(err)?;
    let rows = statement
        .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
        .map_err(err)?;
    let mut recipes = vec![];
    let mut set_aside = vec![];
    for row in rows {
        let (id, body) = row.map_err(err)?;
        match serde_json::from_str::<Value>(&body) {
            Ok(value) if value["id"] == id && validate_recipe(&value).is_ok() => {
                recipes.push(value)
            }
            _ => set_aside.push(id),
        }
    }
    // The projection can still be readable when its current history payload
    // was damaged. Keep compaction from turning that one recipe into a load
    // failure, and retain its ancestry for an explicit restore/discard.
    let mut heads = db
        .prepare("SELECT h.recipe_id,h.body FROM history h JOIN heads p ON p.revision_id=h.id")
        .map_err(err)?;
    let rows = heads
        .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
        .map_err(err)?;
    for row in rows {
        let (id, body) = row.map_err(err)?;
        let event: crate::sync_store::Event = serde_json::from_str(&body).map_err(err)?;
        if event
            .recipe
            .as_ref()
            .is_some_and(|r| r["id"] != id || validate_recipe(r).is_err())
        {
            set_aside.push(id);
        }
    }
    // A corrupt conflict alternative must not break the typed conflict reader.
    if let Some(conflicts) = local(db, "syncConflicts")? {
        for conflict in conflicts.as_array().ok_or("Invalid conflict state")? {
            if conflict["versions"]
                .as_array()
                .ok_or("Invalid conflict versions")?
                .iter()
                .any(|v| !v["recipe"].is_null() && validate_recipe(&v["recipe"]).is_err())
            {
                let id = conflict["recipeId"]
                    .as_str()
                    .ok_or("Invalid conflict identity")?
                    .to_owned();
                recipes.retain(|r| r["id"] != id);
                set_aside.push(id);
            }
        }
    }
    set_aside.sort();
    set_aside.dedup();
    recipes.retain(|r| !set_aside.iter().any(|id| r["id"] == *id));
    Ok((recipes, set_aside))
}
pub(crate) fn set_aside_ids(db: &Connection) -> Result<Vec<String>, String> {
    Ok(readable_recipes(db)?.1)
}
pub(crate) fn snapshot(db: &Connection) -> Result<Snapshot, String> {
    let generation = db
        .query_row("SELECT generation FROM state WHERE id=1", [], |r| r.get(0))
        .map_err(err)?;
    let (recipes, set_aside) = readable_recipes(db)?;
    let book = Book {
        recipes,
        shopping: serde_json::from_value(local(db, "shopping")?.unwrap_or(json!([])))
            .map_err(err)?,
        shopping_setup: local(db, "shoppingSetup")?
            .map(serde_json::from_value)
            .transpose()
            .map_err(err)?
            .unwrap_or_default(),
        deleted_recipes: serde_json::from_value(local(db, "deletedRecipes")?.unwrap_or(json!([])))
            .map_err(err)?,
        ..Book::default()
    };
    validate(&book)?;
    Ok(Snapshot {
        generation,
        book,
        set_aside,
    })
}
pub fn load(db: &mut Connection) -> Result<Snapshot, String> {
    let tx = db
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(err)?;
    let result = snapshot(&tx)?;
    // Compaction never changes current projections/heads. Reuse this validated
    // snapshot instead of reading every current recipe and head twice.
    if result.set_aside.is_empty() {
        crate::sync_store::compact_validated(&tx)?;
    }
    tx.commit().map_err(err)?;
    Ok(result)
}
pub fn previous(db: &Connection) -> Result<Option<Value>, String> {
    local(db, "previous")
}

// Check conflicts and read recipes in one snapshot, so a concurrent sync cannot
// make a successful backup silently omit an unresolved alternative version.
pub fn backup_recipes(db: &mut Connection) -> Result<Vec<Value>, String> {
    let tx = db.transaction().map_err(err)?;
    let conflicts = crate::sync_store::conflicts(&tx)?;
    if !conflicts
        .as_array()
        .ok_or("Invalid conflict state")?
        .is_empty()
    {
        return Err(
            "Resolve sync conflicts in Backups & sync before creating a recipe backup.".into(),
        );
    }
    let recipes = snapshot(&tx)?.book.recipes;
    tx.commit().map_err(err)?;
    Ok(recipes)
}

pub(crate) fn validate(book: &Book) -> Result<(), String> {
    book.shopping_setup.validate().map_err(err)?;
    if book.schema_version != 1 || book.recipes.len() > 10000 {
        return Err("Unsupported or oversized collection.".into());
    }
    let mut ids = HashSet::new();
    for r in &book.recipes {
        validate_recipe(r)?;
        if !ids.insert(r["id"].as_str().ok_or("Missing recipe ID")?) {
            return Err("Duplicate recipe identity.".into());
        }
    }
    CollectionSize::from_validated(&book.recipes)?.validate(book.fields())
}

pub fn save(
    db: &mut Connection,
    expected: i64,
    book: &Book,
    saved_at: &str,
) -> Result<i64, String> {
    save_inner(db, expected, book, saved_at, false)
}

/// A token for a validated collection on this connection. Generation covers
/// normal writers (including sync); data_version also detects external writes.
pub(crate) fn version(db: &Connection) -> Result<(i64, i64), String> {
    let generation = db
        .query_row("SELECT generation FROM state WHERE id=1", [], |r| r.get(0))
        .map_err(err)?;
    let data_version = db
        .query_row("PRAGMA data_version", [], |r| r.get(0))
        .map_err(err)?;
    Ok((generation, data_version))
}

/// Only Service's validated, version-bound cache may use this path. Unchanged
/// bodies retain their validation; canonical validation applies to every input.
pub(crate) fn save_validated_changes(
    db: &mut Connection,
    token: (i64, i64),
    old: &Snapshot,
    book: BookFields<'_>,
    changed: &[crate::recipe::Recipe],
    deleted: &[crate::recipe::RecipeId],
    size: &CollectionSize,
    saved_at: &str,
) -> Result<i64, String> {
    crate::backup::validate_collection(changed).map_err(err)?;
    if book.recipes.len() > crate::recipe::MAX_ITEMS {
        return Err("Collection exceeds limit".into());
    }
    let setup = book.shopping_setup.ok_or("Missing shopping setup")?;
    size.validate(book)?;
    let tx = db
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(err)?;
    if version(&tx)? != token || old.generation != token.0 {
        return Err("STALE_WRITE: collection changed; reload before saving.".into());
    }
    let ids: HashSet<&str> = changed
        .iter()
        .map(|r| r.id.0.as_str())
        .chain(deleted.iter().map(|id| id.0.as_str()))
        .collect();
    let conflicts = local(&tx, "syncConflicts")?.unwrap_or(json!([]));
    if conflicts
        .as_array()
        .ok_or("Invalid conflict state")?
        .iter()
        .any(|c| {
            c["recipeId"].as_str().is_some_and(|id| {
                ids.contains(id) && !old.set_aside.iter().any(|excluded| excluded == id)
            })
        })
    {
        return Err("Resolve this recipe's sync conflict before editing it.".into());
    }
    if old.set_aside.is_empty() {
        put_local(
            &tx,
            "previous",
            &PreviousSave {
                book: old.book.fields(),
                saved_at,
            },
        )?;
    }
    for recipe in changed {
        let value = serde_json::to_value(recipe).map_err(err)?;
        let rev = record(&tx, &recipe.id.0, json!({"kind":"put","recipe":value}))?;
        tx.execute("INSERT INTO recipes VALUES(?1,?2,?3) ON CONFLICT(id) DO UPDATE SET body=excluded.body,revision_id=excluded.revision_id", params![recipe.id.0,value.to_string(),rev]).map_err(err)?;
    }
    for id in deleted {
        record(&tx, &id.0, json!({"kind":"delete","deletedAt":saved_at}))?;
        tx.execute("DELETE FROM recipes WHERE id=?1", [&id.0])
            .map_err(err)?;
    }
    if old.book.shopping != book.shopping {
        put_local(&tx, "shopping", book.shopping)?;
    }
    if &old.book.shopping_setup != setup {
        put_local(&tx, "shoppingSetup", setup)?;
    }
    put_local(&tx, "deletedRecipes", book.deleted_recipes)?;
    let generation = token.0.checked_add(1).ok_or("Generation overflow")?;
    tx.execute("UPDATE state SET generation=?1 WHERE id=1", [generation])
        .map_err(err)?;
    if old.set_aside.is_empty() {
        crate::sync_store::compact_recipes(&tx, &ids)?;
    }
    tx.commit().map_err(err)?;
    Ok(generation)
}
fn save_inner(
    db: &mut Connection,
    expected: i64,
    book: &Book,
    saved_at: &str,
    fail_before_commit: bool,
) -> Result<i64, String> {
    validate(book)?;
    let tx = db
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(err)?;
    let old = snapshot(&tx)?;
    if old.generation != expected {
        return Err("STALE_WRITE: collection changed; reload before saving.".into());
    }
    if old.set_aside.is_empty() {
        put_local(
            &tx,
            "previous",
            &PreviousSave {
                book: old.book.fields(),
                saved_at,
            },
        )?;
    }
    let conflicts = crate::sync_store::conflicts(&tx)?;
    for c in conflicts.as_array().ok_or("Invalid conflict state")? {
        let id = &c["recipeId"];
        if old.book.recipes.iter().find(|r| &r["id"] == id)
            != book.recipes.iter().find(|r| &r["id"] == id)
        {
            return Err(
                "Resolve this recipe’s sync conflict in Backups & sync before editing it.".into(),
            );
        }
    }
    let ids: HashSet<&str> = book
        .recipes
        .iter()
        .map(|r| r["id"].as_str().unwrap())
        .collect();
    let old_recipes: HashMap<&str, &Value> = old
        .book
        .recipes
        .iter()
        .map(|r| (r["id"].as_str().expect("validated identity"), r))
        .collect();
    for recipe in &book.recipes {
        let id = recipe["id"].as_str().unwrap();
        if old_recipes.get(id).is_some_and(|old| *old == recipe) {
            continue;
        }
        let rev = record(&tx, id, json!({"kind":"put","recipe":recipe}))?;
        tx.execute("INSERT INTO recipes VALUES(?1,?2,?3) ON CONFLICT(id) DO UPDATE SET body=excluded.body,revision_id=excluded.revision_id", params![id,recipe.to_string(),rev]).map_err(err)?;
    }
    for recipe in &old.book.recipes {
        let id = recipe["id"].as_str().unwrap();
        if !ids.contains(id) {
            let deleted_at = book
                .deleted_recipes
                .iter()
                .find(|d| d["id"] == id)
                .and_then(|d| d["deletedAt"].as_str())
                .unwrap_or(saved_at);
            record(&tx, id, json!({"kind":"delete","deletedAt":deleted_at}))?;
            tx.execute("DELETE FROM recipes WHERE id=?1", [id])
                .map_err(err)?;
        }
    }
    let mut conflicts = local(&tx, "syncConflicts")?.unwrap_or(json!([]));
    conflicts
        .as_array_mut()
        .ok_or("Invalid conflict state")?
        .retain(|c| {
            !old.set_aside
                .iter()
                .any(|id| c["recipeId"] == *id && ids.contains(id.as_str()))
        });
    put_local(&tx, "syncConflicts", &conflicts)?;
    put_local(&tx, "shopping", &json!(book.shopping))?;
    put_local(&tx, "shoppingSetup", &json!(book.shopping_setup))?;
    put_local(&tx, "deletedRecipes", &json!(book.deleted_recipes))?;
    let generation = expected.checked_add(1).ok_or("Generation overflow")?;
    tx.execute("UPDATE state SET generation=?1 WHERE id=1", [generation])
        .map_err(err)?;
    if old.set_aside.is_empty() {
        // Every old current body and every replacement was already validated.
        crate::sync_store::compact_validated(&tx)?;
    } else {
        crate::sync_store::compact(&tx)?;
    }
    if fail_before_commit {
        return Err("Injected failure before commit".into());
    }
    tx.commit().map_err(err)?;
    Ok(generation)
}
fn record(db: &Connection, recipe_id: &str, mut event: Value) -> Result<String, String> {
    let parent: Option<String> = db
        .query_row(
            "SELECT revision_id FROM heads WHERE recipe_id=?1",
            [recipe_id],
            |r| r.get(0),
        )
        .optional()
        .map_err(err)?;
    let id = Uuid::new_v4().to_string();
    event["id"] = json!(id);
    event["recipeId"] = json!(recipe_id);
    let mut parents: Vec<String> = parent.into_iter().collect();
    if let Some(conflicts) = local(db, "syncConflicts")? {
        for c in conflicts.as_array().ok_or("Invalid conflict state")? {
            if c["recipeId"] == recipe_id {
                for v in c["versions"]
                    .as_array()
                    .ok_or("Invalid conflict versions")?
                {
                    parents.push(v["id"].as_str().ok_or("Invalid conflict revision")?.into());
                }
            }
        }
    }
    parents.sort();
    parents.dedup();
    event["parents"] = json!(parents);
    db.execute(
        "INSERT INTO history VALUES(?1,?2,?3)",
        params![id, recipe_id, event.to_string()],
    )
    .map_err(err)?;
    db.execute("INSERT INTO heads VALUES(?1,?2) ON CONFLICT(recipe_id) DO UPDATE SET revision_id=excluded.revision_id", params![recipe_id,id]).map_err(err)?;
    Ok(id)
}

// Only an explicit, generation-bound confirmation may discard unreadable rows.
pub fn discard_set_aside(db: &mut Connection, expected: i64, saved_at: &str) -> Result<(), String> {
    let tx = db
        .transaction_with_behavior(TransactionBehavior::Immediate)
        .map_err(err)?;
    let old = snapshot(&tx)?;
    if old.generation != expected {
        return Err("STALE_WRITE: collection changed; reload before discarding.".into());
    }
    if old.set_aside.is_empty() {
        return Ok(());
    }
    let mut deletions = old.book.deleted_recipes;
    for id in &old.set_aside {
        record(&tx, id, json!({"kind":"delete","deletedAt":saved_at}))?;
        tx.execute("DELETE FROM recipes WHERE id=?1", [id])
            .map_err(err)?;
        deletions.retain(|d| d["id"] != *id);
        deletions.push(json!({"id":id,"deletedAt":saved_at}));
    }
    let mut conflicts = local(&tx, "syncConflicts")?.unwrap_or(json!([]));
    conflicts
        .as_array_mut()
        .ok_or("Invalid conflict state")?
        .retain(|c| !old.set_aside.iter().any(|id| c["recipeId"] == *id));
    put_local(&tx, "syncConflicts", &conflicts)?;
    put_local(&tx, "deletedRecipes", &json!(deletions))?;
    tx.execute("UPDATE state SET generation=generation+1 WHERE id=1", [])
        .map_err(err)?;
    crate::sync_store::compact(&tx)?;
    tx.commit().map_err(err)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture() -> Book {
        serde_json::from_str(include_str!("../tests/native-fixture.json")).unwrap()
    }
    #[test]
    fn borrowed_book_matches_previous_recovery_and_size_limit_bytes() {
        let mut book = fixture();
        book.shopping
            .push(json!({"name": "Lemon \"zest\"", "checked": false}));
        book.shopping_setup
            .placements
            .insert("zest".into(), "produce".into());
        let saved_at = "2026-01-02T03:04:05Z";
        let previous = PreviousSave {
            book: book.fields(),
            saved_at,
        };
        assert_eq!(
            serde_json::to_vec(&previous).unwrap(),
            serde_json::to_vec(&json!({"savedAt": saved_at, "book": book})).unwrap()
        );
        let mut old_limit = serde_json::to_value(&book).unwrap();
        old_limit.as_object_mut().unwrap().remove("shoppingSetup");
        let bounded = BookFields {
            shopping_setup: None,
            ..book.fields()
        };
        assert_eq!(
            serde_json::to_vec(&bounded).unwrap(),
            serde_json::to_vec(&old_limit).unwrap()
        );
    }
    #[test]
    fn future_version_and_missing_marker_fail_closed() {
        let path = std::env::temp_dir().join(format!("recipe-version-{}.sqlite", Uuid::new_v4()));
        {
            let db = open(&path).unwrap();
            db.execute_batch("PRAGMA user_version=99").unwrap();
        }
        assert!(open(&path).is_err());
        {
            let db = Connection::open(&path).unwrap();
            db.execute_batch("PRAGMA user_version=2; DELETE FROM state")
                .unwrap();
        }
        assert!(open(&path).is_err());
        std::fs::remove_file(path).unwrap();
    }
    #[test]
    fn persistence_rename_conflict_rollback_and_recovery() {
        let path = std::env::temp_dir().join(format!("recipe-test-{}.sqlite", Uuid::new_v4()));
        {
            let mut db = open(&path).unwrap();
            let initial = fixture();
            assert_eq!(save(&mut db, 0, &initial, "first").unwrap(), 1);
            drop(db);
            let mut db = open(&path).unwrap();
            assert_eq!(load(&mut db).unwrap().book, initial);
            let mut other = open(&path).unwrap();
            assert_eq!(load(&mut other).unwrap().generation, 1);
            let mut renamed = initial.clone();
            renamed.recipes[0]["title"] = json!("Renamed");
            save(&mut db, 1, &renamed, "second").unwrap();
            assert!(
                save(&mut other, 1, &initial, "stale")
                    .unwrap_err()
                    .contains("STALE_WRITE")
            );
            assert!(save_inner(&mut db, 2, &initial, "failure", true).is_err());
            let stored = load(&mut db).unwrap();
            assert_eq!(stored.generation, 2);
            assert_eq!(stored.book, renamed);
            assert_eq!(previous(&db).unwrap().unwrap()["book"], json!(initial));
            let count: i64 = db
                .query_row("SELECT count(*) FROM recipes", [], |r| r.get(0))
                .unwrap();
            assert_eq!(count, 1);
            let events: i64 = db
                .query_row("SELECT count(*) FROM history", [], |r| r.get(0))
                .unwrap();
            assert_eq!(events, 2);
            save(&mut db, 2, &Book::default(), "delete").unwrap();
            save(&mut db, 3, &renamed, "recover").unwrap();
            let event: String = db
                .query_row(
                    "SELECT h.body FROM history h JOIN heads ON heads.revision_id=h.id",
                    [],
                    |r| r.get(0),
                )
                .unwrap();
            let parent = serde_json::from_str::<Value>(&event).unwrap()["parents"][0]
                .as_str()
                .unwrap()
                .to_owned();
            let deleted: String = db
                .query_row("SELECT body FROM history WHERE id=?1", [parent], |r| {
                    r.get(0)
                })
                .unwrap();
            assert_eq!(
                serde_json::from_str::<Value>(&deleted).unwrap()["kind"],
                "delete"
            );
        }
        std::fs::remove_file(path).unwrap();
    }
    #[test]
    fn bad_fraction_and_malformed_storage_never_replace_data() {
        let mut db = open(Path::new(":memory:")).unwrap();
        let initial = fixture();
        save(&mut db, 0, &initial, "first").unwrap();
        let mut invalid = initial.clone();
        invalid.recipes[0]["ingredients"][0]["amount"]["denominator"] = json!(0);
        assert!(save(&mut db, 1, &invalid, "bad").is_err());
        assert_eq!(load(&mut db).unwrap().book, initial);
        db.execute("UPDATE recipes SET body='not json'", [])
            .unwrap();
        let unreadable = load(&mut db).unwrap();
        assert!(unreadable.book.recipes.is_empty());
        assert_eq!(unreadable.set_aside.len(), 1);
        save(&mut db, 1, &initial, "restore").unwrap();
        assert_eq!(load(&mut db).unwrap().book, initial);
    }
}

#[cfg(test)]
mod compaction_transaction_tests {
    use super::*;
    use crate::sync_store;
    fn fixture() -> Book {
        serde_json::from_str(include_str!("../tests/native-fixture.json")).unwrap()
    }
    #[test]
    fn failed_save_restores_payloads_previous_projection_and_generation() {
        let mut db = open(Path::new(":memory:")).unwrap();
        let mut book = fixture();
        save(&mut db, 0, &book, "first").unwrap();
        for n in 0..3 {
            book.recipes[0]["notes"] = json!(format!("edit{n}"));
            save(&mut db, n + 1, &book, "next").unwrap();
        }
        let original = sync_store::export(&db).unwrap().events;
        assert_eq!(original.iter().filter(|e| e.recipe.is_some()).count(), 4);
        let previous_value = previous(&db).unwrap();
        book.recipes[0]["notes"] = json!("must not commit");
        assert!(save_inner(&mut db, 4, &book, "fail", true).is_err());
        assert_eq!(sync_store::export(&db).unwrap().events, original);
        assert_eq!(previous(&db).unwrap(), previous_value);
        let restored = load(&mut db).unwrap();
        assert_eq!(restored.generation, 4);
        assert_eq!(restored.book.recipes[0]["notes"], "edit2");
    }
}
