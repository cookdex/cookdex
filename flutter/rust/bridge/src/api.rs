//! Public Dart contract: generated structs/enums, opaque session/operation ownership.
use cookdex_core::{self as core, recipe, services};
use flutter_rust_bridge::frb;
use std::sync::{Arc, Mutex};

#[derive(Clone, Debug, PartialEq)]
pub enum Amount {
    Rational {
        numerator: u64,
        denominator: u64,
    },
    Range {
        lower_numerator: u64,
        lower_denominator: u64,
        upper_numerator: u64,
        upper_denominator: u64,
    },
    ToTaste,
    Unspecified,
}
#[derive(Clone, Debug, PartialEq)]
pub struct Ingredient {
    pub amount: Amount,
    pub unit: String,
    pub name: String,
    pub prep_note: String,
    pub optional: bool,
    pub section: String,
}
#[derive(Clone, Debug, PartialEq)]
pub struct PastedIngredient {
    pub ingredient: Ingredient,
    pub original: String,
    pub issue: Option<String>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct RecipeFields {
    pub title: String,
    pub description: String,
    pub servings: String,
    pub prep_time: String,
    pub cook_time: String,
    pub total_time: String,
    pub source: String,
    pub tags: Vec<String>,
    pub notes: String,
    pub ingredients: Vec<Ingredient>,
    pub steps: Vec<String>,
    pub nutrition: Option<Nutrition>,
}
/// Detail/editor data only. Library summaries deliberately omit nutrition.
#[derive(Clone, Debug, PartialEq)]
pub struct Nutrition {
    pub version: u32,
    pub source: String,
    pub basis: String,
    pub servings: Option<String>,
    pub kcal: Option<u64>,
    pub protein_g: Option<u64>,
    pub carbs_g: Option<u64>,
    pub fat_g: Option<u64>,
    pub fiber_g: Option<u64>,
    pub sodium_mg: Option<u64>,
    pub portion_label: Option<String>,
    pub input_digest: String,
    pub model: Option<String>,
    pub thinking: Option<String>,
    pub estimated_at: Option<String>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct NutritionPresentation {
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
pub fn nutrition_presentation(
    nutrition: Nutrition,
    ingredients: Vec<Ingredient>,
    makes: String,
    scale_half_steps: u8,
) -> Result<NutritionPresentation, ServiceError> {
    let _ = makes; // The saved confirmed basis is authoritative for presentation.
    let nutrition = nutrition.try_into()?;
    let ingredients = ingredients
        .into_iter()
        .map(TryInto::try_into)
        .collect::<Result<Vec<_>, ServiceError>>()?;
    let p = recipe::nutrition_ui::presentation(&nutrition, &ingredients, scale_half_steps)
        .map_err(nutrition_error)?;
    Ok(NutritionPresentation {
        source: p.source,
        source_label: p.source_label,
        stale_reason: p.stale_reason,
        has_per_serving: p.has_per_serving,
        has_whole_recipe: p.has_whole_recipe,
        per_serving: p.per_serving,
        whole_recipe: p.whole_recipe,
        per_serving_inputs: p.per_serving_inputs,
        whole_recipe_inputs: p.whole_recipe_inputs,
        servings: p.servings,
        scaled_servings: p.scaled_servings,
        portion_label: p.portion_label,
        summary: p.summary,
        kcal: p.kcal,
        input_digest: p.input_digest,
    })
}
pub fn apply_nutrition_edit(
    original: Option<Nutrition>,
    ingredients: Vec<Ingredient>,
    makes: String,
    serving_count: Option<String>,
    per_serving: bool,
    values: Vec<Option<String>>,
    remove: bool,
    confirm: bool,
) -> Result<Option<Nutrition>, ServiceError> {
    let original = original.map(TryInto::try_into).transpose()?;
    let ingredients = ingredients
        .into_iter()
        .map(TryInto::try_into)
        .collect::<Result<Vec<_>, ServiceError>>()?;
    recipe::nutrition_ui::apply_edit(recipe::nutrition_ui::Edit {
        original: original.as_ref(),
        ingredients: &ingredients,
        makes: &makes,
        serving_count: serving_count.as_deref(),
        per_serving,
        values: &values,
        remove,
        confirm,
    })
    .map(|n| n.map(Into::into))
    .map_err(nutrition_error)
}
fn nutrition_error(error: recipe::RuleError) -> ServiceError {
    ServiceError {
        code: ErrorCode::Validation,
        message: error.to_string(),
    }
}
pub fn has_usable_site_nutrition(nutrition: Option<Nutrition>) -> bool {
    let n: Option<recipe::nutrition::Nutrition> = nutrition.and_then(|n| n.try_into().ok());
    recipe::nutrition_site::usable(n.as_ref())
}
/// Nutrition failure never prevents a readable message from being shared.
pub fn nutrition_share_line(nutrition: Nutrition, ingredients: Vec<Ingredient>) -> Option<String> {
    let n: recipe::nutrition::Nutrition = nutrition.try_into().ok()?;
    let ingredients = ingredients
        .into_iter()
        .map(TryInto::try_into)
        .collect::<Result<Vec<_>, ServiceError>>()
        .ok()?;
    n.text_section(&ingredients).ok()
}
#[derive(Clone, Debug, PartialEq)]
pub struct Recipe {
    pub id: String,
    pub fields: RecipeFields,
    pub favorite: bool,
    pub created_at: String,
    pub updated_at: String,
    pub revision: u64,
}
#[derive(Clone, Debug, PartialEq)]
pub struct RecipeSummary {
    pub id: String,
    pub title: String,
    pub description: String,
    pub ingredients: Vec<String>,
    pub tags: Vec<String>,
    pub notes: String,
    pub favorite: bool,
    pub created_at: String,
    pub updated_at: String,
    pub servings: String,
    pub prep_time: String,
    pub cook_time: String,
    pub total_time: String,
    pub revision: u64,
}
#[derive(Clone, Debug, PartialEq)]
pub struct Measure {
    pub amount: Amount,
    pub unit: String,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ShoppingCategory {
    pub id: String,
    pub name: String,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ShoppingItem {
    pub id: String,
    pub name: String,
    pub measures: Vec<Measure>,
    pub contributor_ids: Vec<String>,
    pub contributor_scales: Vec<String>,
    pub checked: bool,
    pub quantity_text: String,
    pub category_id: String,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ShoppingRecipe {
    pub recipe_id: String,
    pub title: String,
    pub item_count: u32,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ShoppingRemovalLine {
    pub id: String,
    pub name: String,
    pub before: String,
    pub after: Option<String>,
    pub action: String,
    pub reason: String,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ShoppingRemovalPreview {
    pub generation: i64,
    pub recipe_id: String,
    pub title: String,
    pub lines: Vec<ShoppingRemovalLine>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ConflictVersion {
    pub id: String,
    pub recipe: Option<Recipe>,
    pub deleted_at: Option<String>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct Conflict {
    pub recipe_id: String,
    pub versions: Vec<ConflictVersion>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct CollectionSnapshot {
    pub generation: i64,
    pub summaries: Vec<RecipeSummary>,
    pub shopping: Vec<ShoppingItem>,
    pub shopping_categories: Vec<ShoppingCategory>,
    pub conflicts: Vec<Conflict>,
    pub has_previous: bool,
    pub set_aside_count: u32,
}
#[derive(Clone, Debug, PartialEq)]
pub struct RecipeBackup {
    pub bytes: Vec<u8>,
    pub omitted: u32,
}
#[derive(Clone, Debug)]
pub struct LocalSnapshotEntry {
    pub id: String,
    pub created_at: String,
    pub recipe_count: u32,
    pub omitted_count: u32,
    pub reason: String,
}
#[derive(Clone, Debug)]
pub struct LocalSnapshotListing {
    pub entries: Vec<LocalSnapshotEntry>,
    pub repeatedly_failing: bool,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ChangeBatch {
    pub generation: i64,
    pub changed: Vec<String>,
    pub deleted: Vec<String>,
    pub shopping_changed: bool,
    pub conflicts_changed: bool,
}
#[derive(Clone, Debug, PartialEq)]
pub enum CollectionEvent {
    Snapshot(CollectionSnapshot),
    Change(ChangeBatch),
}
#[derive(Clone, Debug, PartialEq)]
pub enum DuplicateChoice {
    KeepBoth,
    Replace { id: String },
}
#[derive(Clone, Debug, PartialEq)]
pub enum ShoppingEdit {
    AddManual {
        text: String,
    },
    AddManualItems {
        names: Vec<String>,
    },
    Edit {
        id: String,
        text: String,
    },
    Check {
        ids: Vec<String>,
        checked: bool,
    },
    Remove {
        ids: Vec<String>,
    },
    Move {
        id: String,
        category_id: String,
        before_id: Option<String>,
    },
    ReorderItems {
        category_id: String,
        ids: Vec<String>,
    },
    AddCategory {
        name: String,
    },
    RenameCategory {
        id: String,
        name: String,
    },
    DeleteCategory {
        id: String,
    },
    ReorderCategories {
        ids: Vec<String>,
    },
}
#[derive(Clone, Debug, PartialEq)]
#[frb]
pub struct RestoreReport {
    pub shopping_setup: bool,
    pub added: u32,
    pub updated: u32,
    pub skipped: u32,
    pub conflicts: Vec<String>,
    #[frb(default = [])]
    pub preserved_nutrition: Vec<String>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct BackupNutritionIssue {
    pub recipe_id: String,
    pub title: String,
    pub message: String,
}
pub fn backup_nutrition_issues(bytes: Vec<u8>) -> Result<Vec<BackupNutritionIssue>, ServiceError> {
    let preview = core::backup::read_nutrition_preview(&bytes).map_err(services::Error::from)?;
    Ok(preview
        .issues
        .into_iter()
        .map(|issue| BackupNutritionIssue {
            title: preview
                .recipes
                .iter()
                .find(|r| r.id.0 == issue.recipe_id)
                .map(|r| r.content.title.clone())
                .unwrap_or_default(),
            recipe_id: issue.recipe_id,
            message: issue.message,
        })
        .collect())
}
#[derive(Clone, Debug, PartialEq)]
#[frb]
pub struct SyncPeer {
    #[frb(default = false)]
    pub pairing_pending: bool,
    pub id: String,
    pub name: String,
    pub address: String,
    pub last_sync: Option<u64>,
    pub caught_up: Option<bool>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct SyncReport {
    pub id: String,
    pub name: String,
    pub status: String,
    pub error: Option<String>,
    pub retry_after_seconds: Option<u64>,
}
#[derive(Clone, Debug, PartialEq)]
#[frb]
pub struct SyncStatus {
    #[frb(default = false)]
    pub re_pair_required: bool,
    pub generation: Option<i64>,
    pub enabled: bool,
    pub active: bool,
    pub name: String,
    pub device_id: String,
    pub addresses: Vec<String>,
    pub port: u16,
    pub error: Option<String>,
    pub invitation_id: Option<String>,
    pub peers: Vec<SyncPeer>,
    pub reports: Vec<SyncReport>,
}
#[derive(Clone, Debug, PartialEq)]
pub enum ConflictChoice {
    Version { id: String },
    KeepAll,
}
#[frb(opaque)]
pub struct LibraryUndo {
    inner: services::LibraryUndo,
}
#[frb(non_opaque)]
pub struct LibraryResult {
    pub snapshot: CollectionSnapshot,
    pub undo: LibraryUndo,
    pub count: u32,
}
#[derive(Clone, Debug, PartialEq)]
pub struct Candidate {
    pub recipe: Recipe,
    pub warnings: Vec<String>,
    pub ingredient_sources: Vec<String>,
    pub ai_review: Option<AiReview>,
}
#[derive(Clone, Debug, Default, PartialEq)]
#[frb]
pub struct AiReview {
    /// True only when the app used the recitation rewrite fallback.
    #[frb(default = false)]
    pub rewritten_steps: bool,
    pub guessed_fields: Vec<String>,
    pub guessed_steps: Vec<u32>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ImportCandidates {
    pub candidates: Vec<Candidate>,
    pub warnings: Vec<String>,
    pub ordinary: bool,
}
#[derive(Clone, Debug, PartialEq)]
pub enum ErrorCode {
    Validation,
    StaleWrite,
    ConflictChanged,
    InvalidData,
    InvalidZip,
    Limit,
    Conflict,
    Cancelled,
    NoPrevious,
    Storage,
    Closed,
    Credentials,
    Provider,
    Quota,
    Transport,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ServiceError {
    pub code: ErrorCode,
    pub message: String,
}
impl std::fmt::Display for ServiceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}
impl std::error::Error for ServiceError {}
fn sync_error(message: String) -> ServiceError {
    ServiceError {
        code: ErrorCode::Transport,
        message: message.chars().take(400).collect(),
    }
}

#[frb(opaque)]
pub struct Operation {
    pub(crate) inner: Arc<services::Operation>,
}
impl Operation {
    #[frb(sync)]
    pub fn new() -> Self {
        Self {
            inner: Arc::new(services::Operation::default()),
        }
    }
    #[frb(sync)]
    pub fn cancel(&self) -> bool {
        self.inner.cancel()
    }
}
impl Default for Operation {
    fn default() -> Self {
        Self::new()
    }
}
#[frb(opaque)]
pub struct RestorePreview {
    inner: services::RestorePreview,
}
impl RestorePreview {
    pub fn generation(&self) -> i64 {
        self.inner.generation
    }
    pub fn report(&self) -> RestoreReport {
        self.inner.report.clone().into()
    }
}
#[frb(opaque)]
#[derive(Clone)]
pub struct ShoppingUndo {
    pub(crate) inner: Arc<Mutex<Option<core::shopping::Undo>>>,
}
#[frb(non_opaque)]
pub struct ShoppingResult {
    pub snapshot: CollectionSnapshot,
    pub undo: ShoppingUndo,
}
#[frb(opaque)]
pub struct CoreSession {
    inner: Mutex<Option<Arc<services::Service>>>,
}
impl CoreSession {
    pub fn open(private_root: String) -> Result<Self, ServiceError> {
        Self::open_with_sync_port(private_root, None)
    }
    pub fn open_with_sync_port(
        private_root: String,
        port: Option<u16>,
    ) -> Result<Self, ServiceError> {
        struct Paths(String);
        impl core::adapters::AppPaths for Paths {
            fn private_root(&self) -> Result<std::path::PathBuf, String> {
                Ok(self.0.clone().into())
            }
        }
        Ok(Self {
            inner: Mutex::new(Some(Arc::new(match port {
                Some(port) => services::Service::open_with_port(&Paths(private_root), port)?,
                None => services::Service::open(&Paths(private_root))?,
            }))),
        })
    }
    pub fn close(&self) {
        self.inner.lock().unwrap().take();
    }
    pub fn snapshot(&self) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self.service()?.snapshot()?.into())
    }
    pub fn sync_status(&self) -> Result<SyncStatus, ServiceError> {
        let value = self.service()?.sync_status().map_err(sync_error)?;
        let string = |v: &serde_json::Value| v.as_str().unwrap_or_default().to_string();
        Ok(SyncStatus {
            re_pair_required: value["rePairRequired"].as_bool().unwrap_or(false),
            generation: value["generation"].as_i64(),
            enabled: value["enabled"].as_bool().unwrap_or(false),
            active: value["active"].as_bool().unwrap_or(false),
            name: string(&value["name"]),
            device_id: string(&value["deviceId"]),
            addresses: value["addresses"]
                .as_array()
                .unwrap()
                .iter()
                .map(string)
                .collect(),
            port: value["port"].as_u64().unwrap() as u16,
            error: value["error"].as_str().map(str::to_owned),
            invitation_id: value["invitationId"].as_str().map(str::to_owned),
            peers: value["peers"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| SyncPeer {
                    pairing_pending: p["pairingPending"].as_bool().unwrap_or(false),
                    id: string(&p["id"]),
                    name: string(&p["name"]),
                    address: string(&p["address"]),
                    last_sync: p["lastSync"].as_u64(),
                    caught_up: p["caughtUp"].as_bool(),
                })
                .collect(),
            reports: value["reports"]
                .as_array()
                .unwrap()
                .iter()
                .map(|p| SyncReport {
                    id: string(&p["id"]),
                    name: string(&p["name"]),
                    status: string(&p["status"]),
                    error: p["error"].as_str().map(str::to_owned),
                    retry_after_seconds: p["retryAfterSeconds"].as_u64(),
                })
                .collect(),
        })
    }
    pub fn sync_host_active(&self, active: bool) -> Result<(), ServiceError> {
        self.service()?.sync_host_active(active).map_err(sync_error)
    }
    pub fn sync_dismiss_pairing_notice(&self) -> Result<(), ServiceError> {
        self.service()?
            .sync_dismiss_pairing_notice()
            .map_err(sync_error)
    }
    pub fn sync_configure(&self, enabled: bool, name: String) -> Result<(), ServiceError> {
        self.service()?
            .sync_configure(enabled, name)
            .map_err(sync_error)
    }
    pub fn sync_pairing(&self, pairing: bool) -> Result<(), ServiceError> {
        self.service()?.sync_pairing(pairing);
        Ok(())
    }
    pub fn sync_invitation(&self, address: String) -> Result<String, ServiceError> {
        self.service()?.sync_invitation(address).map_err(sync_error)
    }
    pub fn sync_pair(&self, code: String) -> Result<(), ServiceError> {
        self.service()?.sync_pair(code).map_err(sync_error)
    }
    pub fn sync_forget(&self, id: String) -> Result<(), ServiceError> {
        self.service()?.sync_forget(&id).map_err(sync_error)
    }
    pub fn sync_now(&self) -> Result<(), ServiceError> {
        self.service()?.sync_now().map_err(sync_error)
    }
    pub fn resolve_conflict(
        &self,
        id: String,
        heads: Vec<String>,
        choice: ConflictChoice,
    ) -> Result<CollectionSnapshot, ServiceError> {
        let choice = match choice {
            ConflictChoice::Version { id } => id,
            ConflictChoice::KeepAll => "keep-all".into(),
        };
        Ok(self.service()?.resolve(&id, &heads, &choice)?.into())
    }
    pub fn editor_units(&self) -> Result<Vec<String>, ServiceError> {
        Ok(self.service()?.editor_units()?)
    }
    pub fn add_library_tag(
        &self,
        generation: i64,
        ids: Vec<String>,
        tag: String,
        operation: &Operation,
    ) -> Result<LibraryResult, ServiceError> {
        let ids = ids.into_iter().map(recipe::RecipeId).collect::<Vec<_>>();
        let (snapshot, undo) =
            self.service()?
                .add_library_tag(generation, &ids, &tag, &operation.inner)?;
        let count = undo.count();
        Ok(LibraryResult {
            snapshot: snapshot.into(),
            undo: LibraryUndo { inner: undo },
            count,
        })
    }

    pub fn change_library_names(
        &self,
        generation: i64,
        tags: bool,
        sources: Vec<String>,
        target: Option<String>,
        operation: &Operation,
    ) -> Result<LibraryResult, ServiceError> {
        let (snapshot, undo) = self.service()?.change_library_names(
            generation,
            tags,
            &sources,
            target.as_deref(),
            &operation.inner,
        )?;
        let count = undo.count();
        Ok(LibraryResult {
            snapshot: snapshot.into(),
            undo: LibraryUndo { inner: undo },
            count,
        })
    }
    pub fn undo_library_names(
        &self,
        generation: i64,
        undo: &LibraryUndo,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .undo_library_names(generation, &undo.inner, &operation.inner)?
            .into())
    }
    pub fn detail(&self, id: String) -> Result<Option<Recipe>, ServiceError> {
        Ok(self
            .service()?
            .detail(&recipe::RecipeId(id))?
            .map(Into::into))
    }
    pub fn save(
        &self,
        generation: i64,
        base: Option<Recipe>,
        fields: RecipeFields,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .save(
                generation,
                base.map(TryInto::try_into).transpose()?,
                fields.try_into()?,
                &operation.inner,
            )?
            .into())
    }
    pub fn save_preserving_fields(
        &self,
        generation: i64,
        base: Option<Recipe>,
        fields: RecipeFields,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .save_preserving_fields(
                generation,
                base.map(TryInto::try_into).transpose()?,
                fields.try_into()?,
                &operation.inner,
            )?
            .into())
    }
    pub fn import_one(
        &self,
        generation: i64,
        fields: RecipeFields,
        choice: Option<DuplicateChoice>,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        let choice = choice.map(|c| match c {
            DuplicateChoice::KeepBoth => services::DuplicateChoice::KeepBoth,
            DuplicateChoice::Replace { id } => services::DuplicateChoice::Replace {
                id: recipe::RecipeId(id),
            },
        });
        Ok(self
            .service()?
            .import_one(generation, fields.try_into()?, choice, &operation.inner)?
            .into())
    }
    pub fn favorite(
        &self,
        generation: i64,
        id: String,
        value: bool,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .favorite(generation, &recipe::RecipeId(id), value, &operation.inner)?
            .into())
    }
    pub fn delete(
        &self,
        generation: i64,
        id: String,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .delete(generation, &recipe::RecipeId(id), &operation.inner)?
            .into())
    }
    pub fn delete_many(
        &self,
        generation: i64,
        ids: Vec<String>,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .delete_many(
                generation,
                &ids.into_iter().map(recipe::RecipeId).collect::<Vec<_>>(),
                &operation.inner,
            )?
            .into())
    }
    pub fn rolling_snapshot_maintenance(&self) -> Result<bool, ServiceError> {
        Ok(self.service()?.rolling_snapshot_maintenance())
    }
    pub fn rolling_snapshots(&self) -> Result<LocalSnapshotListing, ServiceError> {
        let (entries, repeatedly_failing) = self.service()?.rolling_snapshots()?;
        Ok(LocalSnapshotListing {
            entries: entries
                .into_iter()
                .rev()
                .map(|e| LocalSnapshotEntry {
                    id: e.id,
                    created_at: e.created_at,
                    recipe_count: e.recipe_count,
                    omitted_count: e.omitted_count,
                    reason: e.reason,
                })
                .collect(),
            repeatedly_failing,
        })
    }
    pub fn rolling_snapshot_bytes(&self, id: String) -> Result<Vec<u8>, ServiceError> {
        Ok(self.service()?.rolling_snapshot_bytes(&id)?)
    }
    pub fn rolling_snapshot_restore_bytes(&self, id: String) -> Result<Vec<u8>, ServiceError> {
        Ok(self.service()?.rolling_snapshot_restore_bytes(&id)?)
    }
    pub fn backup_report(&self, operation: &Operation) -> Result<RecipeBackup, ServiceError> {
        let report = self.service()?.backup_report(&operation.inner)?;
        Ok(RecipeBackup {
            bytes: report.bytes,
            omitted: report.omitted,
        })
    }
    pub fn discard_set_aside(
        &self,
        generation: i64,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .discard_set_aside(generation, &operation.inner)?
            .into())
    }
    pub fn backup(&self, operation: &Operation) -> Result<Vec<u8>, ServiceError> {
        Ok(self.service()?.backup(&operation.inner)?)
    }
    pub fn preview_restore(
        &self,
        bytes: Vec<u8>,
        operation: &Operation,
    ) -> Result<RestorePreview, ServiceError> {
        Ok(RestorePreview {
            inner: self.service()?.preview_restore(&bytes, &operation.inner)?,
        })
    }
    pub fn preview_restore_with_nutrition_choice(
        &self,
        bytes: Vec<u8>,
        without_nutrition: Vec<String>,
        operation: &Operation,
    ) -> Result<RestorePreview, ServiceError> {
        Ok(RestorePreview {
            inner: self.service()?.preview_restore_with_nutrition_choice(
                &bytes,
                &without_nutrition,
                &operation.inner,
            )?,
        })
    }
    pub fn restore(
        &self,
        preview: &RestorePreview,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .restore(&preview.inner, &operation.inner)?
            .into())
    }
    pub fn recover(
        &self,
        generation: i64,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        Ok(self
            .service()?
            .recover(generation, &operation.inner)?
            .into())
    }
    pub fn shopping_recipes(&self, generation: i64) -> Result<Vec<ShoppingRecipe>, ServiceError> {
        Ok(self
            .service()?
            .shopping_recipes(generation)?
            .into_iter()
            .map(|r| ShoppingRecipe {
                recipe_id: r.recipe_id.0,
                title: r.title,
                item_count: r.item_count,
            })
            .collect())
    }
    pub fn preview_shopping_removal(
        &self,
        generation: i64,
        id: String,
    ) -> Result<ShoppingRemovalPreview, ServiceError> {
        let p = self
            .service()?
            .preview_shopping_removal(generation, &core::recipe::RecipeId(id))?;
        Ok(ShoppingRemovalPreview {
            generation: p.generation,
            recipe_id: p.recipe_id.0,
            title: p.title,
            lines: p
                .lines
                .into_iter()
                .map(|l| ShoppingRemovalLine {
                    id: l.id,
                    name: l.name,
                    before: l.before,
                    after: l.after,
                    action: l.action,
                    reason: l.reason,
                })
                .collect(),
        })
    }
    pub fn remove_shopping_recipe(
        &self,
        generation: i64,
        id: String,
        operation: &Operation,
    ) -> Result<ShoppingResult, ServiceError> {
        Ok(self
            .service()?
            .remove_shopping_recipe(generation, &core::recipe::RecipeId(id), &operation.inner)?
            .into())
    }
    pub fn add_shopping(
        &self,
        generation: i64,
        id: String,
        indices: Vec<u32>,
        operation: &Operation,
    ) -> Result<ShoppingResult, ServiceError> {
        Ok(self
            .service()?
            .add_shopping(
                generation,
                &recipe::RecipeId(id),
                &indices,
                &operation.inner,
            )?
            .into())
    }
    pub fn add_shopping_scaled(
        &self,
        generation: i64,
        id: String,
        indices: Vec<u32>,
        scale: u32,
        operation: &Operation,
    ) -> Result<ShoppingResult, ServiceError> {
        Ok(self
            .service()?
            .add_shopping_scaled(
                generation,
                &recipe::RecipeId(id),
                &indices,
                scale,
                &operation.inner,
            )?
            .into())
    }
    pub fn edit_shopping(
        &self,
        generation: i64,
        edit: ShoppingEdit,
        operation: &Operation,
    ) -> Result<ShoppingResult, ServiceError> {
        let edit = match edit {
            ShoppingEdit::AddManual { text } => services::ShoppingEdit::AddManual { text },
            ShoppingEdit::AddManualItems { names } => {
                services::ShoppingEdit::AddManualItems { names }
            }
            ShoppingEdit::Edit { id, text } => services::ShoppingEdit::Edit { id, text },
            ShoppingEdit::Check { ids, checked } => services::ShoppingEdit::Check { ids, checked },
            ShoppingEdit::Remove { ids } => services::ShoppingEdit::Remove { ids },
            ShoppingEdit::Move {
                id,
                category_id,
                before_id,
            } => services::ShoppingEdit::Move {
                id,
                category_id,
                before_id,
            },
            ShoppingEdit::ReorderItems { category_id, ids } => {
                services::ShoppingEdit::ReorderItems { category_id, ids }
            }
            ShoppingEdit::AddCategory { name } => services::ShoppingEdit::AddCategory { name },
            ShoppingEdit::RenameCategory { id, name } => {
                services::ShoppingEdit::RenameCategory { id, name }
            }
            ShoppingEdit::DeleteCategory { id } => services::ShoppingEdit::DeleteCategory { id },
            ShoppingEdit::ReorderCategories { ids } => {
                services::ShoppingEdit::ReorderCategories { ids }
            }
        };
        Ok(self
            .service()?
            .edit_shopping(generation, edit, &operation.inner)?
            .into())
    }
    pub fn undo_shopping(
        &self,
        generation: i64,
        undo: &ShoppingUndo,
        operation: &Operation,
    ) -> Result<CollectionSnapshot, ServiceError> {
        let mut token = undo.inner.lock().unwrap();
        let value = token.as_ref().ok_or(services::Error::StaleWrite)?;
        let result = self
            .service()?
            .undo_shopping(generation, value, &operation.inner)?;
        token.take();
        Ok(result.into())
    }
}
impl CoreSession {
    #[frb(ignore)]
    fn service(&self) -> Result<Arc<services::Service>, ServiceError> {
        self.inner
            .lock()
            .unwrap()
            .clone()
            .ok_or_else(|| services::Error::Closed.into())
    }
}
pub fn parse_amount(written: String) -> Result<Amount, ServiceError> {
    Ok(recipe::Amount::parse_new(&written)
        .map_err(services::Error::from)?
        .into())
}
/// A null amount input retains the corresponding canonical amount exactly.
pub fn parse_editor_fields(
    fields: RecipeFields,
    amount_inputs: Vec<Option<String>>,
) -> Result<RecipeFields, ServiceError> {
    let raw = recipe::RecipeContent {
        nutrition: fields.nutrition.map(TryInto::try_into).transpose()?,
        title: fields.title,
        description: fields.description,
        servings: fields.servings,
        prep_time: fields.prep_time,
        cook_time: fields.cook_time,
        total_time: fields.total_time,
        source: fields.source,
        tags: fields.tags,
        notes: fields.notes,
        steps: fields.steps,
        ingredients: fields
            .ingredients
            .into_iter()
            .map(|row| {
                Ok(recipe::Ingredient {
                    amount: row.amount.try_into()?,
                    unit: row.unit,
                    name: row.name,
                    prep_note: row.prep_note,
                    optional: row.optional,
                    section: row.section,
                })
            })
            .collect::<Result<Vec<_>, ServiceError>>()?,
    };
    raw.parse_editor(&amount_inputs)
        .map(Into::into)
        .map_err(|error| ServiceError {
            code: ErrorCode::Validation,
            message: error.to_string(),
        })
}
pub fn parse_ingredient_paste(
    text: String,
    section: String,
) -> Result<Vec<PastedIngredient>, ServiceError> {
    recipe::paste::parse_ingredients(&text, &section)
        .map(|rows| {
            rows.into_iter()
                .map(|row| PastedIngredient {
                    ingredient: row.ingredient.into(),
                    original: row.original,
                    issue: row.issue,
                })
                .collect()
        })
        .map_err(|error| ServiceError {
            code: ErrorCode::Validation,
            message: error.to_string(),
        })
}
/// Canonical presentation only: never applies new-input snapping.
pub fn format_ingredient_amounts(
    ingredients: Vec<Ingredient>,
) -> Result<Vec<String>, ServiceError> {
    if ingredients.len() > 10_000 {
        return Err(services::Error::Limit.into());
    }
    ingredients
        .into_iter()
        .map(|ingredient| {
            let canonical: recipe::Ingredient = ingredient.try_into()?;
            Ok(canonical.amount.text())
        })
        .collect()
}
#[derive(Clone, Debug, PartialEq)]
pub struct ScaledRecipeView {
    pub quantities: Vec<String>,
    pub servings: String,
}
pub fn scale_recipe_view(
    fields: RecipeFields,
    scale: u32,
) -> Result<ScaledRecipeView, ServiceError> {
    let canonical: recipe::RecipeContent = fields.try_into()?;
    Ok(ScaledRecipeView {
        quantities: canonical
            .ingredients
            .iter()
            .map(|i| {
                recipe::scaling::quantity(i.amount, &i.unit, scale)
                    .map_err(|e| ServiceError::from(services::Error::from(e)))
            })
            .collect::<Result<_, _>>()?,
        servings: recipe::scaling::servings(&canonical.servings, scale)
            .map_err(services::Error::from)?,
    })
}
#[cfg(test)]
mod presentation_tests {
    use super::*;
    #[test]
    fn editor_changes_only_new_amounts_and_preserves_paste_warnings() {
        let pasted =
            parse_ingredient_paste("0.33 cup cream\n2-1 potatoes".into(), "Sauce".into()).unwrap();
        assert_eq!(
            pasted[0].ingredient.amount,
            Amount::Rational {
                numerator: 1,
                denominator: 3
            }
        );
        assert_eq!(pasted[0].ingredient.section, "Sauce");
        assert!(pasted[1].issue.is_some());
        assert_eq!(pasted[1].original, "2-1 potatoes");
        let mut row = pasted[0].ingredient.clone();
        row.amount = Amount::Rational {
            numerator: 33,
            denominator: 100,
        };
        let fields = RecipeFields {
            nutrition: None,
            title: "  Cream  ".into(),
            description: String::new(),
            servings: " 2 large pancakes ".into(),
            prep_time: String::new(),
            cook_time: String::new(),
            total_time: String::new(),
            source: " https://example.com/cream ".into(),
            tags: vec![" Quick ".into(), "Quick".into()],
            notes: String::new(),
            ingredients: vec![row.clone(), row.clone(), row],
            steps: vec![" Mix ".into(), " ".into()],
        };
        let parsed = parse_editor_fields(
            fields.clone(),
            vec![None, Some("0.33".into()), Some("33/100".into())],
        )
        .unwrap();
        assert_eq!(
            parsed.ingredients[0].amount,
            Amount::Rational {
                numerator: 33,
                denominator: 100
            }
        );
        assert_eq!(
            parsed.ingredients[1].amount,
            Amount::Rational {
                numerator: 1,
                denominator: 3
            }
        );
        assert_eq!(
            parsed.ingredients[2].amount,
            Amount::Rational {
                numerator: 33,
                denominator: 100
            }
        );
        assert_eq!(parsed.title, "Cream");
        assert_eq!(parsed.servings, "2 large pancakes");
        assert_eq!(parsed.tags, ["Quick"]);
        assert_eq!(parsed.steps, ["Mix"]);
        assert!(parse_editor_fields(fields.clone(), vec![None]).is_err());
        let error = parse_editor_fields(fields, vec![None, None, Some("2-1".into())]).unwrap_err();
        assert_eq!(error.code, ErrorCode::Validation);
        assert!(error.message.contains("first amount"));
    }
    #[test]
    fn canonical_amount_display_does_not_snap() {
        let row = |amount| Ingredient {
            amount,
            unit: String::new(),
            name: "fixture".into(),
            prep_note: String::new(),
            optional: false,
            section: String::new(),
        };
        let formatted = format_ingredient_amounts(vec![
            row(Amount::Rational {
                numerator: 33,
                denominator: 100,
            }),
            row(Amount::Rational {
                numerator: 7,
                denominator: 3,
            }),
            row(Amount::ToTaste),
            row(Amount::Unspecified),
        ])
        .unwrap();
        assert_eq!(formatted, ["33/100", "2 1/3", "to taste", ""]);
        assert!(
            format_ingredient_amounts(vec![row(Amount::Rational {
                numerator: 1,
                denominator: 0
            })])
            .is_err()
        );
    }
}
pub fn parse_text(text: String) -> Result<ImportCandidates, ServiceError> {
    Ok(recipe::paste::parse_recipe_input(&text, &services::now())
        .map_err(|e| ServiceError {
            code: ErrorCode::Validation,
            message: e.to_string(),
        })?
        .into())
}
/// Apply Smart Import's written-recipe parser and canonical bounds before review.
pub fn smart_create_candidate(written: String) -> Result<Candidate, ServiceError> {
    if written.len() > core::provider::RESPONSE_LIMIT {
        return Err(services::Error::Limit.into());
    }
    let value = serde_json::from_str(&written).map_err(|_| services::Error::InvalidData)?;
    let (recipe, warnings) =
        recipe::repair::written(&value, &services::now()).map_err(services::Error::from)?;
    Ok(Candidate {
        recipe: recipe.into(),
        warnings,
        ingredient_sources: vec![],
        ai_review: None,
    })
}
/// Check canonical fields without changing their text or writing a recipe.
pub fn validate_recipe_fields(fields: RecipeFields) -> Result<(), ServiceError> {
    let content: recipe::RecipeContent = fields.try_into()?;
    content.validate().map_err(services::Error::from)?;
    Ok(())
}
pub fn inspect_page(html: String, url: String) -> Result<ImportCandidates, ServiceError> {
    Ok(recipe::web::inspect_page(&html, &url, &services::now())
        .map_err(services::Error::from)?
        .imports
        .into())
}
pub fn page_readable_text(html: String) -> Result<String, ServiceError> {
    Ok(recipe::web::readable_text(&html).map_err(services::Error::from)?)
}
/// Bounded raw context only: no local recipe mapping or completeness checks.
pub fn page_ai_context(html: String) -> Result<String, ServiceError> {
    Ok(recipe::web::ai_context(&html).map_err(services::Error::from)?)
}
pub fn split_recipe_text(text: String) -> Result<Vec<String>, ServiceError> {
    Ok(recipe::paste::split_recipe_text(&text).map_err(services::Error::from)?)
}
pub fn export_text(recipe: Recipe) -> Result<String, ServiceError> {
    Ok(recipe::text::export_recipe(&recipe.try_into()?).map_err(services::Error::from)?)
}

pub fn ai_copy_prompt(existing_tags: Vec<String>) -> String {
    core::provider::copy_prompt(&prompt_tags(existing_tags))
}

#[cfg(test)]
mod smart_import_tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn invalid_key_array_and_object_keep_existing_message_without_retry() {
        let recorded = include_bytes!("../../../test/fixtures/gemini_invalid_key_400.json");
        let value: serde_json::Value = serde_json::from_slice(recorded).unwrap();
        for bytes in [recorded.to_vec(), serde_json::to_vec(&value[0]).unwrap()] {
            let mut t = task();
            t.model = "gemini-3.5-flash-lite".into();
            t.request().unwrap();
            let error = t.accept(400, bytes).unwrap_err();
            assert_eq!(error.code, ErrorCode::Credentials);
            assert_eq!(error.message, "Check the Gemini key and model.");
            assert!(t.request().is_err());
        }
    }
    fn task() -> ProviderTask {
        ProviderTask::new(
            ProviderInput {
                text: "synthetic recipe".into(),
                source: String::new(),
                target_title: String::new(),
                photos: vec![],
                mode: ProviderMode::Recipe,
                existing_tags: vec![],
            },
            "mock-model".into(),
            &Operation::new(),
        )
        .unwrap()
    }
    fn reply(value: serde_json::Value) -> Vec<u8> {
        serde_json::to_vec(&json!({"status":"completed","steps":[{"type":"model_output","content":[{"type":"text","text":value.to_string()}]}]})).unwrap()
    }
    fn recitation() -> Vec<u8> {
        br#"{"finish_reason":"RECITATION","status":"failed"}"#.to_vec()
    }
    #[test]
    fn recitation_fallback_preserves_selected_effort_and_forces_all_step_markers() {
        for effort in [
            "standard", "thorough", "default", "minimal", "low", "medium", "high",
        ] {
            let task = task();
            task.set_effort(effort.into()).unwrap();
            let first: serde_json::Value =
                serde_json::from_slice(&task.request().unwrap()).unwrap();
            assert!(
                !first["system_instruction"]
                    .as_str()
                    .unwrap()
                    .contains(core::provider::REWRITE_STEPS)
            );
            assert!(matches!(
                task.accept(200, recitation()).unwrap(),
                ProviderOutput::Retry
            ));
            let retry: serde_json::Value =
                serde_json::from_slice(&task.request().unwrap()).unwrap();
            assert_eq!(first["model"], retry["model"]);
            assert_eq!(first["generation_config"], retry["generation_config"]);
            assert_eq!(first["input"], retry["input"]);
            assert!(
                retry["system_instruction"]
                    .as_str()
                    .unwrap()
                    .contains(core::provider::REWRITE_STEPS)
            );
            assert!(matches!(
                task.accept(
                    200,
                    reply(
                        json!({"title":"Synthetic", "steps":["Mix.","Cook."],"aiGuessedSteps":[]})
                    )
                )
                .unwrap(),
                ProviderOutput::Recipe(_)
            ));
            assert_eq!(task.review().guessed_steps, [0, 1]);
            assert!(task.review().rewritten_steps);
            assert!(task.request().is_err());
        }
    }
    #[test]
    fn recitation_exhaustion_transport_errors_and_cancellation_do_not_loop() {
        let t = task();
        t.request().unwrap();
        let block = br#"{"error":{"message":"Request blocked due to copyright/recitation content. Please modify your input and retry."}}"#.to_vec();
        assert!(matches!(
            t.accept(400, block.clone()).unwrap(),
            ProviderOutput::Retry
        ));
        t.request().unwrap();
        assert!(
            t.accept(400, block)
                .unwrap_err()
                .message
                .contains("Google Lens")
        );
        assert!(t.request().is_err());
        for status in [401, 403, 404, 429, 500, 503] {
            let t = task();
            t.request().unwrap();
            let error = t
                .accept(
                    status,
                    br#"{"error":{"message":"Provider unavailable"}}"#.to_vec(),
                )
                .unwrap_err();
            assert!(error.message.contains("Provider unavailable"));
            if [403, 404, 429, 503].contains(&status) {
                assert!(error.message.contains("default model"));
            }
            assert!(t.request().is_err());
        }
        let t = task();
        t.request().unwrap();
        t.operation.cancel();
        assert!(t.accept(200, recitation()).is_err());
        assert!(t.request().is_err());
    }
    #[test]
    fn malformed_retry_and_recitation_share_one_bounded_budget() {
        for recitation_first in [false, true] {
            let t = task();
            t.request().unwrap();
            let empty = reply(json!({}));
            assert!(matches!(
                t.accept(
                    200,
                    if recitation_first {
                        recitation()
                    } else {
                        empty.clone()
                    }
                )
                .unwrap(),
                ProviderOutput::Retry
            ));
            t.request().unwrap();
            assert!(matches!(
                t.accept(
                    200,
                    if recitation_first {
                        empty.clone()
                    } else {
                        recitation()
                    }
                )
                .unwrap(),
                ProviderOutput::Retry
            ));
            t.request().unwrap();
            assert!(
                t.accept(200, empty)
                    .unwrap_err()
                    .message
                    .contains("Google Lens")
            );
            assert!(t.request().is_err());
        }
    }
    #[test]
    fn normal_success_never_rewrites_and_effort_cannot_change_mid_request() {
        let mut t = task();
        t.input.text = "Original step.".into();
        t.request().unwrap();
        assert!(t.set_effort("thorough".into()).is_err());
        t.accept(
            200,
            reply(json!({"title":"Synthetic", "steps":["Original step."], "aiGuessedSteps":[0]})),
        )
        .unwrap();
        assert!(t.review().guessed_steps.is_empty());
        assert!(!t.review().rewritten_steps);
        assert!(t.request().is_err());
        let t = task();
        assert!(t.set_effort("invalid".into()).is_err());
    }
    #[test]
    fn generated_normal_steps_do_not_claim_recitation_rewriting() {
        let t = task();
        t.request().unwrap();
        t.accept(200, reply(json!({"title":"Synthetic fragments", "steps":["Stir until combined."], "aiGuessedSteps":[0], "rewrittenSteps":true}))).unwrap();
        assert_eq!(t.review().guessed_steps, [0]);
        assert!(!t.review().rewritten_steps);
    }
    #[test]
    fn retry_keeps_specific_problem_and_partial_recipe_review() {
        let task = task();
        task.request().unwrap();
        assert!(matches!(
            task.accept(200, reply(json!({}))).unwrap(),
            ProviderOutput::Retry
        ));
        assert!(
            task.validation_problem()
                .unwrap()
                .contains("no title, no ingredients and no steps")
        );
        let request: serde_json::Value = serde_json::from_slice(&task.request().unwrap()).unwrap();
        assert!(
            request["system_instruction"]
                .as_str()
                .unwrap()
                .contains("no title, no ingredients and no steps")
        );
        let result = task.accept(200, reply(json!({"title":"Rolls","ingredients":[{"name":"flour","amount":"4 -5","unit":"cups"}],"aiGuessedFields":null}))).unwrap();
        let ProviderOutput::Recipe(recipe) = result else {
            panic!("recipe expected")
        };
        assert_eq!(recipe.fields.ingredients[0].unit, "cup");
        assert!(matches!(
            recipe.fields.ingredients[0].amount,
            Amount::Range {
                lower_numerator: 4,
                upper_numerator: 5,
                ..
            }
        ));
        assert!(
            !task
                .warnings()
                .iter()
                .any(|w| w.contains("flour") && w.contains("could not be parsed"))
        );
        assert!(task.review().guessed_fields.is_empty());
    }
    #[test]
    fn non_ok_status_and_second_truncation_keep_specific_messages() {
        let task = task();
        task.request().unwrap();
        let error = task
            .accept(
                200,
                reply(json!({"status":"retrieval_failed","reason":"The page denied access."})),
            )
            .unwrap_err();
        assert!(error.message.contains("denied access"));
        assert!(task.request().is_err());
        let task = self::task();
        task.request().unwrap();
        assert!(matches!(
            task.accept(200, br#"{"status":"incomplete"}"#.to_vec())
                .unwrap(),
            ProviderOutput::Retry
        ));
        task.request().unwrap();
        assert!(
            task.accept(200, br#"{"status":"incomplete"}"#.to_vec())
                .unwrap_err()
                .message
                .contains("cut off")
        );
    }
}
pub fn ai_json_prompt(mode: ProviderMode, photos: bool, existing_tags: Vec<String>) -> String {
    core::provider::json_prompt(
        &match mode {
            ProviderMode::Recipe => core::provider::Mode::Recipe,
            ProviderMode::UrlRecipe => core::provider::Mode::UrlRecipe,
        },
        photos,
        &prompt_tags(existing_tags),
    )
}
fn prompt_tags(existing_tags: Vec<String>) -> Vec<String> {
    core::provider::allowed_tags(&core::provider::Input {
        text: String::new(),
        source: String::new(),
        target_title: String::new(),
        photos: vec![],
        mode: core::provider::Mode::Recipe,
        existing_tags,
    })
}

#[derive(Clone, Debug, PartialEq)]
pub enum ProviderMode {
    Recipe,
    UrlRecipe,
}
#[derive(Clone, Debug, PartialEq)]
pub struct PreparedPhoto {
    pub mime_type: String,
    pub bytes: Vec<u8>,
}
#[derive(Clone, Debug, PartialEq)]
pub struct ProviderInput {
    pub text: String,
    pub source: String,
    pub target_title: String,
    pub photos: Vec<PreparedPhoto>,
    pub mode: ProviderMode,
    pub existing_tags: Vec<String>,
}
#[derive(Clone, Debug, PartialEq)]
pub enum ProviderOutput {
    Retry,
    Recipe(Recipe),
}
#[frb(ignore)]
#[derive(Default)]
struct ProviderState {
    attempts: u8,
    inflight: bool,
    finished: bool,
    validation_retried: bool,
    rewritten: bool,
}
/// Secret-free adapter boundary: one initial request, one validation retry,
/// and one recitation rewrite, bounded by four total sends.
#[frb(opaque)]
pub struct ProviderTask {
    effort: Mutex<String>,
    input: core::provider::Input,
    model: String,
    operation: Arc<services::Operation>,
    state: Mutex<ProviderState>,
    review: Mutex<AiReview>,
    warnings: Mutex<Vec<String>>,
    problems: Mutex<Option<String>>,
}
impl ProviderTask {
    pub fn new(
        input: ProviderInput,
        model: String,
        operation: &Operation,
    ) -> Result<Self, ServiceError> {
        let input = core::provider::Input {
            text: input.text,
            source: input.source,
            target_title: input.target_title,
            existing_tags: input.existing_tags,
            photos: input
                .photos
                .into_iter()
                .map(|p| core::provider::Photo {
                    mime_type: p.mime_type,
                    bytes: p.bytes,
                })
                .collect(),
            mode: match input.mode {
                ProviderMode::Recipe => core::provider::Mode::Recipe,
                ProviderMode::UrlRecipe => core::provider::Mode::UrlRecipe,
            },
        };
        operation.inner.check()?;
        core::provider::request(&input, &model, false)?;
        Ok(Self {
            input,
            model,
            operation: operation.inner.clone(),
            effort: Mutex::new("standard".into()),
            state: Mutex::new(ProviderState::default()),
            review: Mutex::new(AiReview::default()),
            warnings: Mutex::new(Vec::new()),
            problems: Mutex::new(None),
        })
    }
    pub fn set_effort(&self, effort: String) -> Result<(), ServiceError> {
        self.operation.check()?;
        let state = self.state.lock().unwrap();
        if state.attempts != 0 || state.inflight || !core::provider::valid_thinking(&effort) {
            return Err(services::Error::Validation.into());
        }
        *self.effort.lock().unwrap() = effort;
        Ok(())
    }
    pub fn request(&self) -> Result<Vec<u8>, ServiceError> {
        self.operation.check()?;
        let mut state = self.state.lock().unwrap();
        if state.finished || state.attempts >= 4 || state.inflight {
            return Err(services::Error::StaleWrite.into());
        }
        let request = core::provider::request_with_options(
            &self.input,
            &self.model,
            self.problems.lock().unwrap().as_deref(),
            &self.effort.lock().unwrap(),
            state.rewritten,
        )?;
        state.inflight = true;
        Ok(request)
    }
    pub fn accept(&self, status: u16, bytes: Vec<u8>) -> Result<ProviderOutput, ServiceError> {
        self.operation.check()?;
        let mut state = self.state.lock().unwrap();
        if state.finished || !state.inflight || state.attempts >= 4 {
            return Err(services::Error::StaleWrite.into());
        }
        state.inflight = false;
        state.attempts += 1;
        // Only a recitation response can enable the experimentally proven rewrite.
        if (status == 400 || (200..300).contains(&status)) && core::provider::is_recitation(&bytes)
        {
            if !state.rewritten && state.attempts < 4 {
                state.rewritten = true;
                *self.problems.lock().unwrap() = None;
                return Ok(ProviderOutput::Retry);
            }
            state.finished = true;
            return Err(ServiceError {
                code: ErrorCode::Provider,
                message: core::provider::RECITATION_MESSAGE.into(),
            });
        }
        if !(200..300).contains(&status) {
            state.finished = true;
            let mut error: ServiceError = core::provider::status_error(status, &bytes).into();
            if !(status == 400 && error.code == ErrorCode::Credentials)
                && let Some(reason) = core::provider::failure_reason(&bytes)
            {
                error.message = reason;
            }
            if self.model != "gemini-3.5-flash-lite" && [400, 403, 404, 429, 503].contains(&status)
            {
                error
                    .message
                    .push_str(" Try switching back to the default model in Smart Import settings.");
            }
            if state.rewritten {
                error.message.push_str(
                    " Try copying the text with Google Lens and pasting it into Smart Import.",
                );
            }
            return Err(error);
        }
        if let Err(error) = core::provider::verify_url_response(&bytes, &self.input) {
            state.finished = true;
            return Err(error.into());
        }
        match core::provider::validated_recipe_response(&bytes, !self.input.target_title.is_empty())
        {
            Err(problem) => {
                *self.problems.lock().unwrap() = Some(problem.message.clone());
                if problem.retryable && !state.validation_retried && state.attempts < 4 {
                    state.validation_retried = true;
                    Ok(ProviderOutput::Retry)
                } else {
                    state.finished = true;
                    Err(ServiceError {
                        code: ErrorCode::Provider,
                        message: if state.rewritten {
                            core::provider::RECITATION_MESSAGE.into()
                        } else {
                            problem.message
                        },
                    })
                }
            }
            Ok((mut recipe, warnings)) => {
                state.finished = true;
                *self.warnings.lock().unwrap() = warnings;
                let mut review = core::provider::review_response(&bytes, &self.input, &mut recipe)
                    .unwrap_or_default();
                if state.rewritten {
                    review.ai_guessed_steps = (0..recipe.content.steps.len() as u32).collect();
                }
                *self.review.lock().unwrap() = AiReview {
                    rewritten_steps: state.rewritten,
                    guessed_fields: review.ai_guessed_fields,
                    guessed_steps: review.ai_guessed_steps,
                };
                Ok(ProviderOutput::Recipe(recipe.into()))
            }
        }
    }
    pub fn warnings(&self) -> Vec<String> {
        self.warnings.lock().unwrap().clone()
    }
    pub fn validation_problem(&self) -> Option<String> {
        self.problems.lock().unwrap().clone()
    }
    pub fn review(&self) -> AiReview {
        self.review.lock().unwrap().clone()
    }
}

/// Holds only a weak service reference between polls; closing the session closes the stream.
pub fn subscribe(
    session: &CoreSession,
    operation: &Operation,
    sink: crate::frb_generated::StreamSink<CollectionEvent>,
) -> Result<(), ServiceError> {
    operation.inner.check()?;
    let cancelled = operation.inner.clone();
    let service = session.service()?;
    let subscription = service.subscribe()?;
    let weak = Arc::downgrade(&service);
    sink.add(CollectionEvent::Snapshot(subscription.snapshot.into()))
        .map_err(|_| services::Error::Closed)?;
    std::thread::spawn(move || {
        while weak.strong_count() > 0 && cancelled.check().is_ok() {
            match subscription
                .receiver
                .recv_timeout(std::time::Duration::from_millis(100))
            {
                Ok(change) => {
                    if sink.add(CollectionEvent::Change(change.into())).is_err() {
                        break;
                    }
                }
                Err(std::sync::mpsc::RecvTimeoutError::Timeout) => (),
                Err(_) => break,
            }
        }
    });
    Ok(())
}
