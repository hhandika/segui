use std::collections::HashMap;
use std::fs;
use std::path::{Component, Path, PathBuf};
use std::sync::{OnceLock, RwLock};

use flutter_rust_bridge::frb;
use segul_core::report::batch::{
    collect_step_files, discover_samples, write_batch_summary, SampleLayout, SampleOutcome,
};
use segul_core::report::methods::{render_methods_from_path, MethodsFormat};
use segul_core::report::paths::resolve_base_dir;
use segul_core::report::paths::resolve_portable_path;
use segul_core::report::rerun::{
    find_step_report_path, rerun_report, rerun_workflow, rerun_workflow_step, RerunOptions,
};
use segul_core::report::stats::ReportStatistics;
use segul_core::report::verify::{verify_report, FileVerifyResult, FileVerifyStatus, VerifyScope};
use segul_core::report::workflow::{WorkflowInputSource, WorkflowRecipe, WorkflowStep};
use segul_core::report::{ChecksumMode, FrontendInfo, ReportContext, RunReport};

use crate::api::history::active_history;

const DEFAULT_SEGUI_VERSION: &str = "1.2.1";

static REPORT_CONFIG: OnceLock<RwLock<(Option<ChecksumMode>, String)>> = OnceLock::new();

fn config_lock() -> &'static RwLock<(Option<ChecksumMode>, String)> {
    REPORT_CONFIG.get_or_init(|| RwLock::new((None, DEFAULT_SEGUI_VERSION.to_string())))
}

/// Update active SEGUI checksum mode (`none`, `outputs`, `inputs`, `all`) and app version.
pub fn set_report_config(checksum_mode: String, app_version: String) -> anyhow::Result<()> {
    let parsed: ChecksumMode = checksum_mode.parse().map_err(anyhow::Error::msg)?;
    let mut guard = config_lock()
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    guard.0 = Some(parsed);
    if !app_version.trim().is_empty() {
        guard.1 = app_version.trim().to_string();
    }
    Ok(())
}

/// Build a `ReportContext` using the currently configured GUI checksum mode and version.
#[frb(ignore)]
pub(crate) fn current_report_context() -> ReportContext {
    let guard = config_lock()
        .read()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    let mode = ChecksumMode::resolve(guard.0);
    ReportContext::new(FrontendInfo::gui(guard.1.clone()), mode).with_history(active_history())
}

/// Summary view of a `RunReport` exposed across the Flutter Rust Bridge.
pub struct RunReportSummary {
    pub schema_version: u32,
    pub kind: String,
    pub kind_label: String,
    pub frontend_name: String,
    pub frontend_version: String,
    pub segul_core_version: String,
    pub timestamp_utc: String,
    pub elapsed_ms: u64,
    pub os: String,
    pub arch: String,
    pub threads: usize,
    pub os_version: Option<String>,
    pub target: String,
    pub cpu_model: Option<String>,
    pub cpu_cores: Option<usize>,
    pub memory_bytes: Option<u64>,
    pub gpu_accelerated: bool,
    pub gpu_backend: Option<String>,
    pub gpu_model: Option<String>,
    pub checksum_mode: String,
    pub source_mode: String,
    pub base_dir: String,
    pub output_dir: String,
    pub primary_inputs: Vec<ReportFileDto>,
    pub auxiliary_inputs: Vec<ReportAuxFileDto>,
    pub outputs: Vec<ReportOutputFileDto>,
    pub parent_reports: Vec<ParentReportDto>,
    pub parameters_json: String,
    pub has_statistics: bool,
    /// File and item counts, for tasks that record only counts.
    pub counts: Option<TaskCountsDto>,
}

/// Files and items a transform or utility task handled.
pub struct TaskCountsDto {
    pub files_read: usize,
    pub files_written: usize,
    pub items_processed: Option<usize>,
    pub items_skipped: Option<usize>,
}

/// Input file entry recorded inside `report.json`.
pub struct ReportFileDto {
    pub path: String,
    pub size_bytes: u64,
    pub sha256: Option<String>,
}

/// Auxiliary input file entry recorded inside `report.json`.
pub struct ReportAuxFileDto {
    pub role: String,
    pub path: String,
    pub size_bytes: u64,
    pub sha256: Option<String>,
}

/// Output file entry recorded inside `report.json`.
pub struct ReportOutputFileDto {
    pub role: String,
    pub path: String,
    pub size_bytes: u64,
    pub sha256: Option<String>,
}

/// Parent report lineage reference recorded inside `report.json`.
pub struct ParentReportDto {
    pub path: String,
    pub kind: String,
    pub report_sha256: Option<String>,
    pub matched_files: Vec<String>,
}

/// Result of verifying recorded SHA-256 digests and sizes in `report.json`.
pub struct VerifyReportDto {
    pub report_path: String,
    pub scope: String,
    pub passed: bool,
    pub checked: usize,
    pub ok: usize,
    pub mismatched: usize,
    pub missing: usize,
    pub unchecked: usize,
    pub inputs: Vec<VerifyFileDto>,
    pub auxiliary: Vec<VerifyFileDto>,
    pub outputs: Vec<VerifyFileDto>,
    pub parents: Vec<VerifyFileDto>,
}

/// Verification outcome for a single recorded file.
pub struct VerifyFileDto {
    pub role: Option<String>,
    pub path: String,
    pub resolved_path: String,
    pub expected_size_bytes: u64,
    pub actual_size_bytes: Option<u64>,
    pub status: String,
    pub detail: Option<String>,
}

/// Parsed rerun payload for hydrating a SEGUI tool form from `report.json`.
pub struct RerunSpecDto {
    pub kind: String,
    pub base_dir: String,
    pub primary_paths: Vec<String>,
    pub auxiliary_roles: Vec<String>,
    pub auxiliary_paths: Vec<String>,
    pub parameters_json: String,
    pub output_dir: String,
}

/// A `segul-workflow.json` recipe, with recorded input paths resolved.
pub struct WorkflowDto {
    pub name: String,
    pub created_utc: String,
    pub segul_core_version: String,
    pub steps: Vec<WorkflowStepDto>,
}

/// One step of a workflow.
pub struct WorkflowStepDto {
    pub id: String,
    pub kind: String,
    pub kind_label: String,
    /// Recorded input files, for steps that read files from outside the workflow.
    pub files: Vec<String>,
    /// Step whose outputs this step reads, if any.
    pub from_step: Option<String>,
    /// Output roles read from `from_step`; empty means all outputs.
    pub roles: Vec<String>,
    pub auxiliary: Vec<WorkflowAuxDto>,
    pub parameters_json: String,
    pub output_subdir: String,
}

/// Recorded auxiliary input of a workflow step, such as a partition file.
pub struct WorkflowAuxDto {
    pub role: String,
    pub path: String,
}

/// New inputs for one workflow step.
pub struct WorkflowInputDto {
    pub step_id: String,
    /// Primary files; empty keeps the recorded files.
    pub files: Vec<String>,
    pub aux_roles: Vec<String>,
    pub aux_paths: Vec<String>,
}

/// A sample found in a batch folder.
pub struct WorkflowSampleDto {
    pub name: String,
    pub step_id: String,
    pub files: Vec<String>,
}

/// Changes to save into a workflow. Steps left out are removed.
pub struct WorkflowEditDto {
    pub name: String,
    pub steps: Vec<WorkflowStepEditDto>,
}

/// New output folder and parameters for a workflow step.
pub struct WorkflowStepEditDto {
    pub id: String,
    pub output_subdir: String,
    pub parameters_json: String,
}

/// Operations on unified `report.json` and `segul-workflow.json` files.
pub struct RunReportServices {}

impl RunReportServices {
    /// Inspect a v2 `report.json` file and return its provenance, manifests, and parameters.
    pub fn inspect(report_path: String) -> anyhow::Result<RunReportSummary> {
        let report = RunReport::from_path(Path::new(&report_path))?;
        let counts = match report.typed_statistics() {
            Ok(Some(ReportStatistics::Counts(c))) => Some(TaskCountsDto {
                files_read: c.files_read,
                files_written: c.files_written,
                items_processed: c.items_processed,
                items_skipped: c.items_skipped,
            }),
            _ => None,
        };
        let parameters_json = serde_json::to_string_pretty(&report.parameters)?;
        let source_mode = serde_json::to_value(report.inputs.source_mode)?
            .as_str()
            .unwrap_or("files")
            .to_string();
        Ok(RunReportSummary {
            schema_version: report.schema_version,
            kind: report.kind.to_string(),
            kind_label: report.kind.label().to_string(),
            frontend_name: report.run.frontend.name,
            frontend_version: report.run.frontend.version,
            segul_core_version: report.run.segul_core_version,
            timestamp_utc: report.run.timestamp_utc,
            elapsed_ms: report.run.elapsed_ms,
            os: report.run.platform.os,
            arch: report.run.platform.arch,
            threads: report.run.platform.threads,
            os_version: report.run.platform.os_version,
            target: report.run.platform.target,
            cpu_model: report.run.platform.cpu_model,
            cpu_cores: report.run.platform.cpu_cores,
            memory_bytes: report.run.platform.memory_bytes,
            gpu_accelerated: report.run.platform.gpu_accelerated,
            gpu_backend: report.run.platform.gpu_backend,
            gpu_model: report.run.platform.gpu_model,
            checksum_mode: report.run.checksum_mode.to_string(),
            source_mode,
            base_dir: report.inputs.base_dir,
            output_dir: report.outputs.output_dir,
            primary_inputs: report
                .inputs
                .primary
                .into_iter()
                .map(|f| ReportFileDto {
                    path: f.path,
                    size_bytes: f.size_bytes,
                    sha256: f.sha256,
                })
                .collect(),
            auxiliary_inputs: report
                .inputs
                .auxiliary
                .into_iter()
                .map(|a| ReportAuxFileDto {
                    role: a.role,
                    path: a.path,
                    size_bytes: a.size_bytes,
                    sha256: a.sha256,
                })
                .collect(),
            outputs: report
                .outputs
                .files
                .into_iter()
                .map(|o| ReportOutputFileDto {
                    role: o.role,
                    path: o.path,
                    size_bytes: o.size_bytes,
                    sha256: o.sha256,
                })
                .collect(),
            parent_reports: report
                .run
                .parent_reports
                .into_iter()
                .map(|p| ParentReportDto {
                    path: p.path,
                    kind: p.kind.to_string(),
                    report_sha256: p.sha256,
                    matched_files: p.matched_files,
                })
                .collect(),
            parameters_json,
            has_statistics: report.statistics.is_some(),
            counts,
        })
    }

    /// Verify SHA-256 checksums and file sizes recorded in `report_path`.
    pub fn verify(
        report_path: String,
        scope: String,
        input_dir: Option<String>,
        output_dir: Option<String>,
    ) -> anyhow::Result<VerifyReportDto> {
        let parsed_scope: VerifyScope = scope.parse().map_err(anyhow::Error::msg)?;
        let report_file = Path::new(&report_path);
        let input_base = match input_dir {
            Some(dir) => Some(PathBuf::from(dir)),
            None => relative_input_base(&RunReport::from_path(report_file)?, report_file),
        };
        let res = verify_report(
            report_file,
            input_base.as_deref(),
            output_dir.as_deref().map(Path::new),
            parsed_scope,
        )?;
        Ok(VerifyReportDto {
            report_path: res.report_path,
            scope: res.scope.to_string(),
            passed: res.passed,
            checked: res.checked,
            ok: res.ok,
            mismatched: res.mismatched,
            missing: res.missing,
            unchecked: res.unchecked,
            inputs: res.inputs.into_iter().map(map_verify_entry).collect(),
            auxiliary: res.auxiliary.into_iter().map(map_verify_entry).collect(),
            outputs: res.outputs.into_iter().map(map_verify_entry).collect(),
            parents: res.parents.into_iter().map(map_verify_entry).collect(),
        })
    }

    /// Resolve recorded paths and parameters from `report_path` so SEGUI can pre-fill a tool form.
    pub fn load_rerun_spec(report_path: String) -> anyhow::Result<RerunSpecDto> {
        let report_file = Path::new(&report_path);
        let report = RunReport::from_path(report_file)?;
        let base = relative_input_base(&report, report_file)
            .unwrap_or_else(|| resolve_base_dir(&report.inputs.base_dir, None));
        let recorded_output = resolve_portable_path(Path::new("."), &report.outputs.output_dir);
        // Reports are saved in the output folder.
        let output_dir = match report_file.parent() {
            Some(dir) if recorded_output.is_relative() => dir.to_path_buf(),
            _ => recorded_output,
        };
        let primary_paths = report
            .inputs
            .primary
            .iter()
            .map(|f| {
                resolve_portable_path(&base, &f.path)
                    .to_string_lossy()
                    .into_owned()
            })
            .collect();
        let mut auxiliary_roles = Vec::with_capacity(report.inputs.auxiliary.len());
        let mut auxiliary_paths = Vec::with_capacity(report.inputs.auxiliary.len());
        for aux in &report.inputs.auxiliary {
            auxiliary_roles.push(aux.role.clone());
            auxiliary_paths.push(
                resolve_portable_path(&base, &aux.path)
                    .to_string_lossy()
                    .into_owned(),
            );
        }
        let parameters_json = serde_json::to_string_pretty(&report.parameters)?;
        Ok(RerunSpecDto {
            kind: report.kind.to_string(),
            base_dir: base.to_string_lossy().into_owned(),
            primary_paths,
            auxiliary_roles,
            auxiliary_paths,
            parameters_json,
            output_dir: output_dir.to_string_lossy().into_owned(),
        })
    }

    /// Rerun a `report.json` or `segul-workflow.json` into `output_dir`, returning the new report.
    pub fn rerun(
        report_path: String,
        output_dir: String,
        input_dir: Option<String>,
        checksum_mode: Option<String>,
        verify_inputs: bool,
    ) -> anyhow::Result<String> {
        let ctx = current_report_context();
        let parsed_checksum = checksum_mode
            .as_deref()
            .map(|s| s.parse::<ChecksumMode>().map_err(anyhow::Error::msg))
            .transpose()?;
        let path = Path::new(&report_path);
        let is_report = RunReport::is_run_report_file(path);
        let input_base = match input_dir {
            Some(dir) => Some(PathBuf::from(dir)),
            None if is_report => relative_input_base(&RunReport::from_path(path)?, path),
            None => None,
        };
        let opts = RerunOptions {
            input_base,
            output_dir: Some(PathBuf::from(&output_dir)),
            verify_inputs,
            checksum_mode: Some(parsed_checksum.unwrap_or(ctx.checksum_mode)),
            frontend: ctx.frontend,
            history: ctx.history,
            ..Default::default()
        };
        if is_report {
            let new_report = rerun_report(path, &opts)?;
            let prefix = extract_prefix(new_report.typed_parameters().ok());
            Ok(
                segul_core::report::report_path(Path::new(&output_dir), prefix.as_deref())
                    .to_string_lossy()
                    .into_owned(),
            )
        } else {
            let reports = rerun_workflow(path, &opts)?;
            let last_dir = reports
                .last()
                .map(|r| resolve_portable_path(Path::new("."), &r.outputs.output_dir))
                .unwrap_or_else(|| PathBuf::from(&output_dir));
            let prefix = reports
                .last()
                .and_then(|r| extract_prefix(r.typed_parameters().ok()));
            Ok(
                segul_core::report::report_path(&last_dir, prefix.as_deref())
                    .to_string_lossy()
                    .into_owned(),
            )
        }
    }

    /// Export a multi-step `segul-workflow.json` by walking `parent_reports` from `report_path`.
    pub fn export_workflow(
        report_path: String,
        output_path: String,
        name: Option<String>,
    ) -> anyhow::Result<String> {
        let recipe = WorkflowRecipe::from_report_chain(Path::new(&report_path), name.as_deref())?;
        recipe.write(Path::new(&output_path))?;
        Ok(output_path)
    }

    /// Export a `segul-workflow.json` from an ordered list of `report.json` paths.
    pub fn export_workflow_from_reports(
        report_paths: Vec<String>,
        output_path: String,
        name: Option<String>,
    ) -> anyhow::Result<String> {
        let paths: Vec<PathBuf> = report_paths.into_iter().map(PathBuf::from).collect();
        let recipe = WorkflowRecipe::from_report_paths(&paths, name.as_deref())?;
        recipe.write(Path::new(&output_path))?;
        Ok(output_path)
    }

    /// Read a `segul-workflow.json` recipe.
    pub fn load_workflow(workflow_path: String) -> anyhow::Result<WorkflowDto> {
        let recipe = WorkflowRecipe::from_path(Path::new(&workflow_path))?;
        let steps = recipe
            .steps
            .iter()
            .map(map_workflow_step)
            .collect::<anyhow::Result<Vec<_>>>()?;
        Ok(WorkflowDto {
            name: recipe.name,
            created_utc: recipe.created_utc,
            segul_core_version: recipe.segul_core_version,
            steps,
        })
    }

    /// Apply `edit` to the workflow at `workflow_path` and write it to `output_path`.
    pub fn save_workflow(
        workflow_path: String,
        output_path: String,
        edit: WorkflowEditDto,
    ) -> anyhow::Result<String> {
        let mut recipe = WorkflowRecipe::from_path(Path::new(&workflow_path))?;
        let edits: HashMap<String, WorkflowStepEditDto> = edit
            .steps
            .into_iter()
            .map(|step| (step.id.clone(), step))
            .collect();
        recipe.steps.retain(|step| edits.contains_key(&step.id));
        for step in &mut recipe.steps {
            let Some(change) = edits.get(&step.id) else {
                continue;
            };
            step.output_subdir = change.output_subdir.trim().to_string();
            step.parameters = serde_json::from_str(&change.parameters_json)
                .map_err(|e| anyhow::anyhow!("Invalid parameters for '{}': {e}", step.id))?;
        }
        if !edit.name.trim().is_empty() {
            recipe.name = edit.name.trim().to_string();
        }
        recipe.validate()?;
        recipe.write(Path::new(&output_path))?;
        Ok(output_path)
    }

    /// Run step `index` of a workflow into `output_dir/<step folder>`, returning
    /// the path of the new report. Earlier steps must have run into `output_dir`.
    pub fn run_workflow_step(
        workflow_path: String,
        index: usize,
        output_dir: String,
        inputs: Vec<WorkflowInputDto>,
    ) -> anyhow::Result<String> {
        let recipe = WorkflowRecipe::from_path(Path::new(&workflow_path))?;
        let ctx = current_report_context();
        let mut opts = RerunOptions {
            output_dir: Some(PathBuf::from(&output_dir)),
            checksum_mode: Some(ctx.checksum_mode),
            frontend: ctx.frontend,
            history: ctx.history,
            ..Default::default()
        };
        for input in inputs {
            if !input.files.is_empty() {
                let files = input.files.iter().map(PathBuf::from).collect();
                opts.input_overrides.insert(input.step_id.clone(), files);
            }
            let aux: HashMap<String, PathBuf> = input
                .aux_roles
                .into_iter()
                .zip(input.aux_paths)
                .map(|(role, path)| (role, PathBuf::from(path)))
                .collect();
            if !aux.is_empty() {
                opts.aux_overrides.insert(input.step_id, aux);
            }
        }
        let root = Path::new(&output_dir);
        rerun_workflow_step(&recipe, index, root, &opts)?;
        let step = &recipe.steps[index];
        let path = find_step_report_path(&root.join(&step.output_subdir))?;
        Ok(path.to_string_lossy().into_owned())
    }

    /// Find samples in `dir` for the workflow's first file-reading step.
    /// `layout` is `folder` (each subfolder is a sample) or `file`.
    pub fn discover_workflow_samples(
        workflow_path: String,
        dir: String,
        layout: String,
    ) -> anyhow::Result<Vec<WorkflowSampleDto>> {
        let recipe = WorkflowRecipe::from_path(Path::new(&workflow_path))?;
        let layout: SampleLayout = layout.parse().map_err(anyhow::Error::msg)?;
        let samples = discover_samples(&recipe, Path::new(&dir), layout)?;
        Ok(samples
            .into_iter()
            .flat_map(|sample| {
                sample
                    .input_overrides
                    .into_iter()
                    .map(move |(step_id, files)| WorkflowSampleDto {
                        name: sample.name.clone(),
                        step_id,
                        files: files
                            .iter()
                            .map(|f| f.to_string_lossy().into_owned())
                            .collect(),
                    })
            })
            .collect())
    }

    /// Input files for a workflow step from a file or folder, matched by the
    /// extensions of the files the step recorded.
    pub fn collect_workflow_step_files(
        workflow_path: String,
        step_id: String,
        path: String,
    ) -> anyhow::Result<Vec<String>> {
        let recipe = WorkflowRecipe::from_path(Path::new(&workflow_path))?;
        let step = recipe
            .steps
            .iter()
            .find(|s| s.id == step_id)
            .ok_or_else(|| anyhow::anyhow!("No step '{step_id}' in workflow"))?;
        let files = collect_step_files(step, Path::new(&path))?;
        Ok(files
            .iter()
            .map(|f| f.to_string_lossy().into_owned())
            .collect())
    }

    /// Write `batch-summary.csv` in `output_dir` from the sample folders in it.
    /// `errors` lines up with `sample_names`; an empty string means no error.
    pub fn write_workflow_batch_summary(
        workflow_path: String,
        output_dir: String,
        sample_names: Vec<String>,
        errors: Vec<String>,
    ) -> anyhow::Result<String> {
        let recipe = WorkflowRecipe::from_path(Path::new(&workflow_path))?;
        let root = Path::new(&output_dir);
        let outcomes: Vec<SampleOutcome> = sample_names
            .iter()
            .enumerate()
            .map(|(i, name)| {
                let mut outcome = SampleOutcome::from_dir(&recipe, name, &root.join(name));
                if let Some(error) = errors.get(i).filter(|e| !e.is_empty()) {
                    outcome.error = Some(error.clone());
                }
                outcome
            })
            .collect();
        let path = write_batch_summary(root, &outcomes)?;
        Ok(path.to_string_lossy().into_owned())
    }

    /// Render publication-ready Methods text (Markdown or plain text) from `report_path`.
    pub fn export_methods(
        report_path: String,
        format: String,
        include_chain: bool,
        output_path: Option<String>,
    ) -> anyhow::Result<String> {
        let fmt: MethodsFormat = format.parse().map_err(anyhow::Error::msg)?;
        let text = render_methods_from_path(Path::new(&report_path), include_chain, fmt)?;
        if let Some(out) = output_path {
            let out_file = Path::new(&out);
            if let Some(parent) = out_file.parent() {
                if !parent.as_os_str().is_empty() {
                    fs::create_dir_all(parent)?;
                }
            }
            fs::write(out_file, &text)?;
        }
        Ok(text)
    }
}

fn map_verify_entry(entry: FileVerifyResult) -> VerifyFileDto {
    let (status, detail) = match entry.status {
        FileVerifyStatus::Ok => (String::from("ok"), None),
        FileVerifyStatus::Unchecked => (String::from("unchecked"), None),
        FileVerifyStatus::Missing => (String::from("missing"), Some(String::from("File missing"))),
        FileVerifyStatus::Mismatch { expected, actual } => (
            String::from("mismatch"),
            Some(format!("Expected {expected}, got {actual}")),
        ),
        FileVerifyStatus::SizeMismatch { expected, actual } => (
            String::from("size_mismatch"),
            Some(format!("Expected {expected} bytes, got {actual}")),
        ),
    };
    VerifyFileDto {
        role: entry.role,
        path: entry.path,
        resolved_path: entry.resolved_path,
        expected_size_bytes: entry.expected_size_bytes,
        actual_size_bytes: entry.actual_size_bytes,
        status,
        detail,
    }
}

fn map_workflow_step(step: &WorkflowStep) -> anyhow::Result<WorkflowStepDto> {
    let (files, from_step, roles) = match &step.inputs {
        WorkflowInputSource::Files { base_dir, files } => {
            let base = resolve_base_dir(base_dir, None);
            let files = files
                .iter()
                .map(|f| {
                    resolve_portable_path(&base, f)
                        .to_string_lossy()
                        .into_owned()
                })
                .collect();
            (files, None, Vec::new())
        }
        WorkflowInputSource::FromStep { step_id, roles } => {
            (Vec::new(), Some(step_id.clone()), roles.clone())
        }
    };
    let auxiliary = step
        .auxiliary
        .iter()
        .map(|a| WorkflowAuxDto {
            role: a.role.clone(),
            path: resolve_portable_path(&resolve_base_dir(&a.base_dir, None), &a.path)
                .to_string_lossy()
                .into_owned(),
        })
        .collect();
    Ok(WorkflowStepDto {
        id: step.id.clone(),
        kind: step.kind.to_string(),
        kind_label: step.kind.label().to_string(),
        files,
        from_step,
        roles,
        auxiliary,
        parameters_json: serde_json::to_string_pretty(&step.parameters)?,
        output_subdir: step.output_subdir.clone(),
    })
}

/// Input folder of a report that recorded it relative to where the command ran,
/// as `segul align concat -d loci -o results` does. None when it is absolute or
/// that folder is unknown.
fn relative_input_base(report: &RunReport, report_file: &Path) -> Option<PathBuf> {
    if Path::new(&report.inputs.base_dir).is_absolute() {
        return None;
    }
    let run_dir = command_dir(&report.outputs.output_dir, report_file)?;
    Some(resolve_portable_path(&run_dir, &report.inputs.base_dir))
}

/// Folder a command ran in, found by removing its relative `output_dir` from the
/// end of the report's folder.
fn command_dir(output_dir: &str, report_file: &Path) -> Option<PathBuf> {
    let report_dir = report_file.parent().filter(|dir| dir.is_absolute())?;
    let output_dir = Path::new(output_dir);
    let mut levels = 0;
    let mut suffix = PathBuf::new();
    for part in output_dir.components() {
        match part {
            Component::Normal(name) => {
                suffix.push(name);
                levels += 1;
            }
            Component::CurDir => {}
            _ => return None,
        }
    }
    if levels > 0 && !report_dir.ends_with(&suffix) {
        return None;
    }
    report_dir.ancestors().nth(levels).map(Path::to_path_buf)
}

fn extract_prefix(params: Option<segul_core::report::TaskParameters>) -> Option<String> {
    use segul_core::report::TaskParameters::*;
    match params? {
        AlignSummary(p) => p.prefix,
        AlignDistance(p) => p.prefix,
        AlignConcat(p) => p.prefix,
        AlignFilter(p) => p.prefix,
        AlignSplit(p) => p.prefix,
        ContigSummary(p) => p.prefix,
        ReadSummary(p) => p.prefix,
        MafSummary(p) => p.prefix,
        MafConvert(p) => p.prefix,
        SequenceId(p) => p.prefix,
        TreeInfer(p) => p.prefix,
        TreeSummary(p) => p.prefix,
        TreeDistance(p) => p.prefix,
        _ => None,
    }
}

#[cfg(test)]
mod test {
    use super::*;
    use crate::api::contig::ContigServices;
    use crate::api::progress::RunMonitor;

    #[test]
    fn test_report_inspect_verify_rerun_and_exports() {
        let tmp = std::env::temp_dir().join("segui-test-report-api");
        let _ = fs::remove_dir_all(&tmp);
        let out1 = tmp.join("run1");
        let out2 = tmp.join("run2");
        fs::create_dir_all(&out1).unwrap();

        set_report_config(String::from("all"), String::from("1.2.1")).unwrap();

        let contig_fixture = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests");
        let mut contig_svc = ContigServices::new();
        contig_svc.files = vec![contig_fixture
            .join("alignments")
            .join("gene_1.fas")
            .to_string_lossy()
            .into_owned()];
        contig_svc.file_fmt = String::from("fasta");
        contig_svc.output_dir = out1.to_string_lossy().into_owned();
        let report_path = contig_svc.summarize(None, &RunMonitor::new()).unwrap();

        let summary = RunReportServices::inspect(report_path.clone()).unwrap();
        assert_eq!(summary.schema_version, segul_core::report::SCHEMA_VERSION);
        assert!(!summary.target.is_empty());
        assert!(!summary.gpu_accelerated);
        assert_eq!(summary.frontend_name, "segui");
        assert_eq!(summary.checksum_mode, "all");

        let verified =
            RunReportServices::verify(report_path.clone(), String::from("all"), None, None)
                .unwrap();
        assert!(verified.passed);

        let rerun = RunReportServices::rerun(
            report_path.clone(),
            out2.to_string_lossy().into_owned(),
            None,
            Some(String::from("all")),
            true,
        )
        .unwrap();
        assert!(Path::new(&rerun).is_file());

        let wf_path = tmp.join("segul-workflow.json");
        RunReportServices::export_workflow(
            report_path.clone(),
            wf_path.to_string_lossy().into_owned(),
            Some(String::from("segui-test")),
        )
        .unwrap();
        assert!(wf_path.is_file());

        let md =
            RunReportServices::export_methods(report_path, String::from("markdown"), true, None)
                .unwrap();
        assert!(md.contains("SEGUL"));
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn test_command_dir_from_relative_output() {
        let root = std::env::temp_dir();
        let report = root
            .join("project")
            .join("out")
            .join("a")
            .join("report.json");
        let dir = |output: &str| command_dir(output, &report);
        assert_eq!(dir("out/a"), Some(root.join("project")));
        assert_eq!(dir("./a"), Some(root.join("project").join("out")));
        assert_eq!(dir("."), report.parent().map(Path::to_path_buf));
        assert_eq!(dir("../a"), None);
        assert_eq!(dir("other"), None);
        assert_eq!(dir(&root.to_string_lossy()), None);
        assert_eq!(command_dir("a", Path::new("report.json")), None);
    }

    #[test]
    fn test_report_with_relative_paths() {
        let tmp = std::env::temp_dir().join("segui-test-relative-report");
        let _ = fs::remove_dir_all(&tmp);
        let input = tmp.join("in").join("gene_1.fas");
        let run_dir = tmp.join("results").join("contigs");
        fs::create_dir_all(input.parent().unwrap()).unwrap();
        fs::create_dir_all(&run_dir).unwrap();
        let fixture = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("alignments")
            .join("gene_1.fas");
        fs::copy(fixture, &input).unwrap();
        let mut contig_svc = ContigServices::new();
        contig_svc.files = vec![input.to_string_lossy().into_owned()];
        contig_svc.file_fmt = String::from("fasta");
        contig_svc.output_dir = run_dir.to_string_lossy().into_owned();
        let report_path = contig_svc.summarize(None, &RunMonitor::new()).unwrap();

        // As recorded by a command run in `tmp`.
        let mut report: serde_json::Value =
            serde_json::from_str(&fs::read_to_string(&report_path).unwrap()).unwrap();
        report["inputs"]["base_dir"] = "in".into();
        report["outputs"]["output_dir"] = "results/contigs".into();
        fs::write(&report_path, report.to_string()).unwrap();

        let spec = RunReportServices::load_rerun_spec(report_path.clone()).unwrap();
        assert_eq!(spec.primary_paths, [input.to_string_lossy()]);
        assert_eq!(Path::new(&spec.output_dir), run_dir);
        let verified =
            RunReportServices::verify(report_path.clone(), String::from("all"), None, None)
                .unwrap();
        assert!(verified.passed);
        let rerun = RunReportServices::rerun(
            report_path,
            tmp.join("again").to_string_lossy().into_owned(),
            None,
            None,
            true,
        )
        .unwrap();
        assert!(Path::new(&rerun).is_file());
        fs::remove_dir_all(&tmp).unwrap();
    }

    #[test]
    fn test_workflow_load_edit_step_run_and_batch() {
        let tmp = std::env::temp_dir().join("segui-test-workflow-api");
        let _ = fs::remove_dir_all(&tmp);
        let run_dir = tmp.join("recorded");
        fs::create_dir_all(&run_dir).unwrap();
        let alignments = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("src")
            .join("tests")
            .join("alignments");

        let mut contig_svc = ContigServices::new();
        contig_svc.files = vec![alignments.join("gene_1.fas").to_string_lossy().into_owned()];
        contig_svc.file_fmt = String::from("fasta");
        contig_svc.output_dir = run_dir.to_string_lossy().into_owned();
        let report_path = contig_svc.summarize(None, &RunMonitor::new()).unwrap();
        let wf_path = tmp
            .join("segul-workflow.json")
            .to_string_lossy()
            .into_owned();
        RunReportServices::export_workflow(report_path, wf_path.clone(), None).unwrap();

        let workflow = RunReportServices::load_workflow(wf_path.clone()).unwrap();
        assert_eq!(workflow.steps.len(), 1);
        let step = &workflow.steps[0];
        assert_eq!(step.files.len(), 1);
        assert!(step.from_step.is_none());

        // Rename and save as a new file.
        let edited = tmp.join("edited.json").to_string_lossy().into_owned();
        RunReportServices::save_workflow(
            wf_path.clone(),
            edited.clone(),
            WorkflowEditDto {
                name: String::from("renamed"),
                steps: vec![WorkflowStepEditDto {
                    id: step.id.clone(),
                    output_subdir: String::from("contigs"),
                    parameters_json: step.parameters_json.clone(),
                }],
            },
        )
        .unwrap();
        let reloaded = RunReportServices::load_workflow(edited.clone()).unwrap();
        assert_eq!(reloaded.name, "renamed");
        assert_eq!(reloaded.steps[0].output_subdir, "contigs");

        // Removing every step is refused.
        assert!(RunReportServices::save_workflow(
            wf_path.clone(),
            tmp.join("empty.json").to_string_lossy().into_owned(),
            WorkflowEditDto {
                name: String::new(),
                steps: Vec::new(),
            },
        )
        .is_err());

        // Run the step on a different file.
        let out = tmp.join("new_run").to_string_lossy().into_owned();
        let new_file = alignments.join("gene_2.fas").to_string_lossy().into_owned();
        let new_report = RunReportServices::run_workflow_step(
            edited.clone(),
            0,
            out,
            vec![WorkflowInputDto {
                step_id: step.id.clone(),
                files: vec![new_file],
                aux_roles: Vec::new(),
                aux_paths: Vec::new(),
            }],
        )
        .unwrap();
        let summary = RunReportServices::inspect(new_report).unwrap();
        assert!(summary.primary_inputs[0].path.ends_with("gene_2.fas"));

        // Each file in the fixture folder is a sample.
        let samples = RunReportServices::discover_workflow_samples(
            edited.clone(),
            alignments.to_string_lossy().into_owned(),
            String::from("file"),
        )
        .unwrap();
        assert!(samples.len() > 1);
        assert!(samples.iter().all(|s| s.files.len() == 1));

        let batch_dir = tmp.join("batch");
        let name = samples[0].name.clone();
        RunReportServices::run_workflow_step(
            edited.clone(),
            0,
            batch_dir.join(&name).to_string_lossy().into_owned(),
            vec![WorkflowInputDto {
                step_id: samples[0].step_id.clone(),
                files: samples[0].files.clone(),
                aux_roles: Vec::new(),
                aux_paths: Vec::new(),
            }],
        )
        .unwrap();
        let csv = RunReportServices::write_workflow_batch_summary(
            edited,
            batch_dir.to_string_lossy().into_owned(),
            vec![name, String::from("missing")],
            vec![String::new(), String::from("Stopped")],
        )
        .unwrap();
        let text = fs::read_to_string(csv).unwrap();
        assert!(text.lines().nth(1).unwrap().contains(",done,1/1,"));
        assert!(text.lines().nth(2).unwrap().contains("missing,failed,0/1"));
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn test_extract_prefix_includes_tree_tasks() {
        use segul_core::report::spec::{TreeDistanceParams, TreeInferParams, TreeSummaryParams};
        use segul_core::report::TaskParameters;

        let infer = TaskParameters::TreeInfer(TreeInferParams {
            input_format: String::from("fasta"),
            datatype: String::from("dna"),
            method: String::from("nj"),
            model: Some(String::from("jc69")),
            parsimony_search: None,
            swap: None,
            replicates: None,
            gap_mode: None,
            mp_branch_lengths: None,
            bootstrap: 0,
            seed: 42,
            rooting: String::from("none"),
            outgroup: None,
            output_format: String::from("newick"),
            single_file: false,
            translate: true,
            gzip: false,
            prefix: Some(String::from("infer_run")),
        });
        assert_eq!(extract_prefix(Some(infer)).as_deref(), Some("infer_run"));

        let summary = TaskParameters::TreeSummary(TreeSummaryParams {
            input_format: String::from("auto"),
            method: String::from("mcc"),
            burnin: String::from("0"),
            min_clade_prob: 0.0,
            rooted_mode: String::from("auto"),
            mcc_scoring: String::from("log-product"),
            branch_lengths: String::from("mean"),
            support_format: String::from("proportion"),
            support_placement: String::from("auto"),
            hpd_level: 0.95,
            summarize_annotations: true,
            allow_partial_taxa: false,
            rooting: String::from("none"),
            outgroup: None,
            output_format: String::from("newick"),
            translate: true,
            strip_annotations: false,
            gzip: false,
            prefix: Some(String::from("sum_run")),
        });
        assert_eq!(extract_prefix(Some(summary)).as_deref(), Some("sum_run"));

        let distance = TaskParameters::TreeDistance(TreeDistanceParams {
            input_format: String::from("auto"),
            mode: String::from("all-vs-all"),
            metrics: vec![String::from("rf")],
            burnin: String::from("0"),
            subsample: String::from("none"),
            rooted_mode: String::from("auto"),
            allow_partial_taxa: false,
            triangle: String::from("full"),
            diagonal: String::from("zero"),
            long_format: false,
            prefix: Some(String::from("dist_run")),
        });
        assert_eq!(extract_prefix(Some(distance)).as_deref(), Some("dist_run"));
    }
}
