use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::env;
use std::ffi::{CStr, CString, OsString};
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ApiResponse<T: Serialize> {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    data: Option<T>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<ApiError>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct ApiError {
    key: String,
    arguments: BTreeMap<String, String>,
    details: String,
}

#[derive(Debug)]
struct CoreError {
    key: String,
    arguments: BTreeMap<String, String>,
    details: String,
}

impl CoreError {
    fn new(key: impl Into<String>) -> Self {
        Self {
            key: key.into(),
            arguments: BTreeMap::new(),
            details: String::new(),
        }
    }

    fn argument(mut self, key: impl Into<String>, value: impl Into<String>) -> Self {
        self.arguments.insert(key.into(), value.into());
        self
    }

    fn details(mut self, details: impl Into<String>) -> Self {
        self.details = details.into();
        self
    }
}

impl From<std::io::Error> for CoreError {
    fn from(error: std::io::Error) -> Self {
        CoreError::new("error.io").details(error.to_string())
    }
}

impl From<serde_json::Error> for CoreError {
    fn from(error: serde_json::Error) -> Self {
        CoreError::new("error.invalidJson").details(error.to_string())
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct RepositoryInfo {
    root: String,
    name: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct RepositorySnapshot {
    root: String,
    current_branch: Option<String>,
    head_oid: Option<String>,
    upstream: Option<String>,
    ahead: usize,
    behind: usize,
    is_clean: bool,
    commits: Vec<CommitSummary>,
    references: Vec<ReferenceSummary>,
    worktrees: Vec<WorktreeSummary>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CommitSummary {
    oid: String,
    short_oid: String,
    author: String,
    author_date: String,
    committer_date: String,
    summary: String,
    decorations: String,
    is_head: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ReferenceSummary {
    full_name: String,
    name: String,
    oid: String,
    upstream: Option<String>,
    kind: String,
    is_current: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct WorktreeSummary {
    path: String,
    head_oid: Option<String>,
    branch: Option<String>,
    is_current: bool,
    is_locked: bool,
    is_prunable: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CommitDetail {
    oid: String,
    text: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CommandContext {
    kind: String,
    oid: Option<String>,
    ref_name: Option<String>,
    reference_kind: Option<String>,
    is_current: Option<bool>,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct CommandDescriptor {
    id: String,
    group: String,
    title_key: String,
    description_key: String,
    example_key: String,
    risk: String,
    enabled: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    disabled_reason_key: Option<String>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct CommandRequest {
    command: String,
    oid: Option<String>,
    name: Option<String>,
    path: Option<String>,
    branch: Option<String>,
    upstream: Option<String>,
    message: Option<String>,
    remote: Option<String>,
    start_point: Option<String>,
    create_branch: Option<bool>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct LocalizedMessage {
    key: String,
    arguments: BTreeMap<String, String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CommandPreview {
    title_key: String,
    description_key: String,
    example_key: String,
    risk: String,
    requires_confirmation: bool,
    arguments: BTreeMap<String, String>,
    command_lines: Vec<String>,
    warnings: Vec<LocalizedMessage>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct OperationResult {
    summary_key: String,
    arguments: BTreeMap<String, String>,
    details: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    recovery_ref: Option<String>,
}

struct GitOutput {
    stdout: String,
    stderr: String,
}

fn api_json<T: Serialize>(result: Result<T, CoreError>) -> *mut c_char {
    let response = match result {
        Ok(data) => ApiResponse {
            ok: true,
            data: Some(data),
            error: None,
        },
        Err(error) => ApiResponse::<T> {
            ok: false,
            data: None,
            error: Some(ApiError {
                key: error.key,
                arguments: error.arguments,
                details: error.details,
            }),
        },
    };

    let json = serde_json::to_string(&response).unwrap_or_else(|error| {
        format!(
            r#"{{"ok":false,"error":{{"key":"error.serialization","arguments":{{}},"details":{}}}}}"#,
            serde_json::to_string(&error.to_string()).unwrap_or_else(|_| "\"unknown\"".to_string())
        )
    });
    CString::new(json)
        .expect("serialized JSON must not contain NUL")
        .into_raw()
}

unsafe fn string_argument(pointer: *const c_char, name: &str) -> Result<String, CoreError> {
    if pointer.is_null() {
        return Err(CoreError::new("error.missingArgument").argument("name", name));
    }

    let value = unsafe { CStr::from_ptr(pointer) };
    value
        .to_str()
        .map(str::to_owned)
        .map_err(|error| CoreError::new("error.invalidUtf8").details(error.to_string()))
}

fn git_binary() -> OsString {
    env::var_os("GITDECK_GIT_PATH").unwrap_or_else(|| OsString::from("/usr/bin/git"))
}

fn git_command(root: &Path, args: &[String]) -> Command {
    let mut command = Command::new(git_binary());
    command
        .arg("-C")
        .arg(root)
        .args(args)
        .env("LC_ALL", "C")
        .env("LANG", "C")
        .env("GIT_TERMINAL_PROMPT", "0");
    command
}

fn output_text(output: &Output) -> GitOutput {
    GitOutput {
        stdout: String::from_utf8_lossy(&output.stdout).into_owned(),
        stderr: String::from_utf8_lossy(&output.stderr).into_owned(),
    }
}

fn run_git(root: &Path, args: &[String]) -> Result<GitOutput, CoreError> {
    let output = git_command(root, args).output()?;
    let text = output_text(&output);
    if output.status.success() {
        Ok(text)
    } else {
        let details = if text.stderr.trim().is_empty() {
            text.stdout.clone()
        } else {
            text.stderr.clone()
        };
        Err(CoreError::new("error.gitFailed")
            .argument("command", display_git_command(root, args))
            .details(details.trim().to_string()))
    }
}

fn try_git(root: &Path, args: &[String]) -> Option<String> {
    let output = git_command(root, args).output().ok()?;
    output
        .status
        .success()
        .then(|| String::from_utf8_lossy(&output.stdout).trim().to_string())
}

fn git_succeeds(root: &Path, args: &[String]) -> bool {
    git_command(root, args)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}

fn discover_repository(path: &str) -> Result<RepositoryInfo, CoreError> {
    let requested = PathBuf::from(path);
    let candidate = if requested.is_file() {
        requested
            .parent()
            .map(Path::to_path_buf)
            .ok_or_else(|| CoreError::new("error.notRepository"))?
    } else {
        requested
    };

    if !candidate.exists() {
        return Err(CoreError::new("error.pathNotFound").argument("path", path));
    }

    let root = run_git(
        &candidate,
        &["rev-parse".to_string(), "--show-toplevel".to_string()],
    )
    .map_err(|error| {
        CoreError::new("error.notRepository")
            .argument("path", path)
            .details(error.details)
    })?
    .stdout
    .trim()
    .to_string();

    let root_path = PathBuf::from(&root);
    let name = root_path
        .file_name()
        .and_then(|value| value.to_str())
        .unwrap_or("repository")
        .to_string();

    Ok(RepositoryInfo { root, name })
}

fn repository_root(path: &str) -> Result<PathBuf, CoreError> {
    discover_repository(path).map(|repository| PathBuf::from(repository.root))
}

fn repository_snapshot(path: &str, commit_limit: u32) -> Result<RepositorySnapshot, CoreError> {
    let root = repository_root(path)?;
    let head_oid = try_git(
        &root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "HEAD".to_string(),
        ],
    );
    let current_branch = try_git(
        &root,
        &[
            "symbolic-ref".to_string(),
            "--quiet".to_string(),
            "--short".to_string(),
            "HEAD".to_string(),
        ],
    )
    .filter(|value| !value.is_empty());
    let upstream = try_git(
        &root,
        &[
            "rev-parse".to_string(),
            "--abbrev-ref".to_string(),
            "--symbolic-full-name".to_string(),
            "@{upstream}".to_string(),
        ],
    )
    .filter(|value| !value.is_empty());
    let (ahead, behind) = ahead_behind(&root, upstream.as_deref());

    let commits = if let Some(head) = head_oid.as_deref() {
        load_commits(&root, head, commit_limit.clamp(1, 5_000), head)?
    } else {
        Vec::new()
    };

    Ok(RepositorySnapshot {
        root: root.to_string_lossy().into_owned(),
        current_branch,
        head_oid,
        upstream,
        ahead,
        behind,
        is_clean: is_clean(&root),
        commits,
        references: load_references(&root)?,
        worktrees: load_worktrees(&root)?,
    })
}

fn commit_history(
    path: &str,
    revision: &str,
    commit_limit: u32,
) -> Result<Vec<CommitSummary>, CoreError> {
    let root = repository_root(path)?;
    let object = format!("{revision}^{{commit}}");
    let resolved = run_git(
        &root,
        &["rev-parse".to_string(), "--verify".to_string(), object],
    )
    .map_err(|error| {
        CoreError::new("error.invalidRevision")
            .argument("revision", revision)
            .details(error.details)
    })?
    .stdout
    .trim()
    .to_string();
    let head_oid = try_git(
        &root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "HEAD".to_string(),
        ],
    )
    .unwrap_or_default();
    load_commits(&root, &resolved, commit_limit.clamp(1, 5_000), &head_oid)
}

fn ahead_behind(root: &Path, upstream: Option<&str>) -> (usize, usize) {
    let Some(upstream) = upstream else {
        return (0, 0);
    };
    let range = format!("{upstream}...HEAD");
    let output = try_git(
        root,
        &[
            "rev-list".to_string(),
            "--left-right".to_string(),
            "--count".to_string(),
            range,
        ],
    );
    let Some(output) = output else {
        return (0, 0);
    };
    let mut values = output.split_whitespace();
    let behind = values
        .next()
        .and_then(|value| value.parse().ok())
        .unwrap_or(0);
    let ahead = values
        .next()
        .and_then(|value| value.parse().ok())
        .unwrap_or(0);
    (ahead, behind)
}

fn load_commits(
    root: &Path,
    revision: &str,
    limit: u32,
    head_oid: &str,
) -> Result<Vec<CommitSummary>, CoreError> {
    let format = "%H%x00%h%x00%an%x00%aI%x00%cI%x00%s%x00%D%x1e";
    let output = run_git(
        root,
        &[
            "log".to_string(),
            revision.to_string(),
            "--date-order".to_string(),
            format!("--max-count={limit}"),
            "--decorate=short".to_string(),
            format!("--format={format}"),
        ],
    )?
    .stdout;

    let mut commits = Vec::new();
    for record in output.split('\x1e') {
        let record = record.trim_matches(|character| character == '\n' || character == '\r');
        if record.is_empty() {
            continue;
        }
        let fields: Vec<&str> = record.split('\0').collect();
        if fields.len() < 7 {
            continue;
        }
        commits.push(CommitSummary {
            oid: fields[0].to_string(),
            short_oid: fields[1].to_string(),
            author: fields[2].to_string(),
            author_date: fields[3].to_string(),
            committer_date: fields[4].to_string(),
            summary: fields[5].to_string(),
            decorations: fields[6].trim().to_string(),
            is_head: fields[0] == head_oid,
        });
    }
    Ok(commits)
}

fn load_references(root: &Path) -> Result<Vec<ReferenceSummary>, CoreError> {
    let format = "%(refname)%00%(refname:short)%00%(objectname)%00%(upstream:short)%00%(HEAD)";
    let output = run_git(
        root,
        &[
            "for-each-ref".to_string(),
            "--sort=refname".to_string(),
            format!("--format={format}"),
            "refs/heads".to_string(),
            "refs/remotes".to_string(),
            "refs/tags".to_string(),
        ],
    )?
    .stdout;

    let mut references = Vec::new();
    for line in output.lines() {
        let fields: Vec<&str> = line.split('\0').collect();
        if fields.len() < 5 {
            continue;
        }
        let kind = if fields[0].starts_with("refs/heads/") {
            "local"
        } else if fields[0].starts_with("refs/remotes/") {
            "remote"
        } else {
            "tag"
        };
        references.push(ReferenceSummary {
            full_name: fields[0].to_string(),
            name: fields[1].to_string(),
            oid: fields[2].to_string(),
            upstream: (!fields[3].is_empty()).then(|| fields[3].to_string()),
            kind: kind.to_string(),
            is_current: fields[4].trim() == "*",
        });
    }
    Ok(references)
}

fn load_worktrees(root: &Path) -> Result<Vec<WorktreeSummary>, CoreError> {
    let output = run_git(
        root,
        &[
            "worktree".to_string(),
            "list".to_string(),
            "--porcelain".to_string(),
        ],
    )?
    .stdout;
    let canonical_root = root.canonicalize().unwrap_or_else(|_| root.to_path_buf());
    let mut worktrees = Vec::new();

    for block in output.split("\n\n") {
        let mut path = None;
        let mut head_oid = None;
        let mut branch = None;
        let mut is_locked = false;
        let mut is_prunable = false;

        for line in block.lines() {
            if let Some(value) = line.strip_prefix("worktree ") {
                path = Some(value.to_string());
            } else if let Some(value) = line.strip_prefix("HEAD ") {
                head_oid = Some(value.to_string());
            } else if let Some(value) = line.strip_prefix("branch refs/heads/") {
                branch = Some(value.to_string());
            } else if line.starts_with("locked") {
                is_locked = true;
            } else if line.starts_with("prunable") {
                is_prunable = true;
            }
        }

        if let Some(path) = path {
            let worktree_path = PathBuf::from(&path);
            let canonical = worktree_path
                .canonicalize()
                .unwrap_or_else(|_| worktree_path.clone());
            worktrees.push(WorktreeSummary {
                path,
                head_oid,
                branch,
                is_current: canonical == canonical_root,
                is_locked,
                is_prunable,
            });
        }
    }
    Ok(worktrees)
}

fn commit_detail(path: &str, oid: &str) -> Result<CommitDetail, CoreError> {
    let root = repository_root(path)?;
    validate_oid(&root, oid)?;
    let text = run_git(
        &root,
        &[
            "show".to_string(),
            "--no-color".to_string(),
            "--no-ext-diff".to_string(),
            "--stat".to_string(),
            "--summary".to_string(),
            "--format=fuller".to_string(),
            "--date=iso-strict-local".to_string(),
            oid.to_string(),
        ],
    )?
    .stdout;
    Ok(CommitDetail {
        oid: oid.to_string(),
        text,
    })
}

fn validate_oid(root: &Path, oid: &str) -> Result<(), CoreError> {
    let object = format!("{oid}^{{commit}}");
    if git_succeeds(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "--quiet".to_string(),
            object,
        ],
    ) {
        Ok(())
    } else {
        Err(CoreError::new("error.invalidCommit").argument("oid", oid))
    }
}

fn descriptor(
    id: &str,
    group: &str,
    risk: &str,
    enabled: bool,
    disabled_reason_key: Option<&str>,
) -> CommandDescriptor {
    CommandDescriptor {
        id: id.to_string(),
        group: group.to_string(),
        title_key: format!("command.{id}.title"),
        description_key: format!("command.{id}.description"),
        example_key: format!("command.{id}.example"),
        risk: risk.to_string(),
        enabled,
        disabled_reason_key: disabled_reason_key.map(str::to_string),
    }
}

fn available_commands(
    path: &str,
    context: CommandContext,
) -> Result<Vec<CommandDescriptor>, CoreError> {
    let root = repository_root(path)?;
    let mut commands = Vec::new();

    match context.kind.as_str() {
        "commit" => {
            let oid = context
                .oid
                .as_deref()
                .ok_or_else(|| CoreError::new("error.missingArgument").argument("name", "oid"))?;
            validate_oid(&root, oid)?;
            let head = try_git(
                &root,
                &[
                    "rev-parse".to_string(),
                    "--verify".to_string(),
                    "HEAD".to_string(),
                ],
            );
            let is_head = head.as_deref() == Some(oid);
            let has_parent = parent_oid(&root, oid).is_some();
            let clean = is_clean(&root);
            let rewrite_reason = if !is_head {
                Some("disabled.latestCommitOnly")
            } else if !has_parent {
                Some("disabled.noParent")
            } else if !clean {
                Some("disabled.cleanWorktreeRequired")
            } else {
                None
            };

            commands.push(descriptor("copyHash", "inspect", "normal", true, None));
            commands.push(descriptor(
                "cherryPick",
                "apply",
                "caution",
                !is_head,
                is_head.then_some("disabled.currentHead"),
            ));
            commands.push(descriptor("revert", "apply", "caution", true, None));
            commands.push(descriptor("createBranch", "branch", "normal", true, None));
            commands.push(descriptor("createWorktree", "branch", "normal", true, None));
            commands.push(descriptor(
                "removeLatestKeepChanges",
                "rewrite",
                "destructive",
                rewrite_reason.is_none(),
                rewrite_reason,
            ));
            commands.push(descriptor(
                "squashLatestTwo",
                "rewrite",
                "destructive",
                rewrite_reason.is_none(),
                rewrite_reason,
            ));
        }
        "branch" => {
            let reference_kind = context.reference_kind.as_deref().unwrap_or_default();
            let is_current = context.is_current.unwrap_or(false);
            if reference_kind == "local" {
                commands.push(descriptor(
                    "switchBranch",
                    "branch",
                    "caution",
                    !is_current,
                    is_current.then_some("disabled.currentBranch"),
                ));
                commands.push(descriptor(
                    "createWorktreeForBranch",
                    "branch",
                    "normal",
                    !is_current,
                    is_current.then_some("disabled.branchAlreadyCheckedOut"),
                ));
                commands.push(descriptor("setUpstream", "sync", "normal", true, None));
                commands.push(descriptor(
                    "push",
                    "sync",
                    "caution",
                    is_current,
                    (!is_current).then_some("disabled.currentBranchRequired"),
                ));
                commands.push(descriptor(
                    "forcePushWithLease",
                    "sync",
                    "destructive",
                    is_current,
                    (!is_current).then_some("disabled.currentBranchRequired"),
                ));
            } else if reference_kind == "remote" {
                let is_remote_head = context
                    .ref_name
                    .as_deref()
                    .is_some_and(|name| name.ends_with("/HEAD"));
                commands.push(descriptor(
                    "trackRemoteBranch",
                    "branch",
                    "normal",
                    !is_remote_head,
                    is_remote_head.then_some("disabled.remoteHead"),
                ));
                commands.push(descriptor("fetch", "sync", "normal", true, None));
            }
        }
        "worktree" => {
            commands.push(descriptor("openWorktree", "inspect", "normal", true, None));
        }
        _ => {}
    }

    Ok(commands)
}

fn command_metadata(id: &str) -> Result<CommandDescriptor, CoreError> {
    let (group, risk) = match id {
        "copyHash" | "openWorktree" => ("inspect", "normal"),
        "cherryPick" | "revert" => ("apply", "caution"),
        "createBranch"
        | "createWorktree"
        | "createWorktreeForBranch"
        | "switchBranch"
        | "setUpstream"
        | "trackRemoteBranch"
        | "fetch" => ("branch", "normal"),
        "push" => ("sync", "caution"),
        "forcePushWithLease" | "removeLatestKeepChanges" | "squashLatestTwo" => {
            ("rewrite", "destructive")
        }
        _ => return Err(CoreError::new("error.unsupportedCommand").argument("command", id)),
    };
    Ok(descriptor(id, group, risk, true, None))
}

fn preview_command(path: &str, request: &CommandRequest) -> Result<CommandPreview, CoreError> {
    let root = repository_root(path)?;
    let metadata = command_metadata(&request.command)?;
    let mut arguments = BTreeMap::new();
    let mut command_lines = Vec::new();
    let mut warnings = Vec::new();
    let mut requires_confirmation = false;

    match request.command.as_str() {
        "fetch" => {
            let mut args = vec!["fetch".to_string(), "--prune".to_string()];
            if let Some(remote) = request.remote.as_deref().filter(|value| !value.is_empty()) {
                args.push(remote.to_string());
                arguments.insert("remote".to_string(), remote.to_string());
            }
            command_lines.push(display_git_command(&root, &args));
        }
        "push" | "forcePushWithLease" => {
            let upstream = try_git(
                &root,
                &[
                    "rev-parse".to_string(),
                    "--abbrev-ref".to_string(),
                    "--symbolic-full-name".to_string(),
                    "@{upstream}".to_string(),
                ],
            )
            .filter(|value| !value.is_empty())
            .ok_or_else(|| CoreError::new("error.noUpstream"))?;
            let (ahead, behind) = ahead_behind(&root, Some(&upstream));
            arguments.insert("upstream".to_string(), upstream);
            arguments.insert("ahead".to_string(), ahead.to_string());
            arguments.insert("behind".to_string(), behind.to_string());
            let args = if request.command == "forcePushWithLease" {
                vec!["push".to_string(), "--force-with-lease".to_string()]
            } else {
                vec!["push".to_string()]
            };
            command_lines.push(display_git_command(&root, &args));
            warnings.push(localized_message(
                "warning.pushState",
                [("ahead", ahead.to_string()), ("behind", behind.to_string())],
            ));
            requires_confirmation = true;
        }
        "cherryPick" | "revert" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            validate_oid(&root, oid)?;
            arguments.insert("oid".to_string(), short_oid(oid));
            let args = if request.command == "cherryPick" {
                vec!["cherry-pick".to_string(), oid.to_string()]
            } else {
                vec![
                    "revert".to_string(),
                    "--no-edit".to_string(),
                    oid.to_string(),
                ]
            };
            command_lines.push(display_git_command(&root, &args));
            requires_confirmation = true;
        }
        "createBranch" => {
            let name = required(request.name.as_deref(), "name")?;
            validate_branch_name(&root, name)?;
            let start = request.start_point.as_deref().unwrap_or("HEAD");
            arguments.insert("name".to_string(), name.to_string());
            arguments.insert("start".to_string(), short_oid(start));
            command_lines.push(display_git_command(
                &root,
                &[
                    "branch".to_string(),
                    "--".to_string(),
                    name.to_string(),
                    start.to_string(),
                ],
            ));
        }
        "createWorktree" => {
            let name = required(request.name.as_deref(), "name")?;
            let path = required(request.path.as_deref(), "path")?;
            validate_branch_name(&root, name)?;
            let start = request.start_point.as_deref().unwrap_or("HEAD");
            arguments.insert("name".to_string(), name.to_string());
            arguments.insert("path".to_string(), path.to_string());
            command_lines.push(display_git_command(
                &root,
                &[
                    "worktree".to_string(),
                    "add".to_string(),
                    "-b".to_string(),
                    name.to_string(),
                    "--".to_string(),
                    path.to_string(),
                    start.to_string(),
                ],
            ));
        }
        "createWorktreeForBranch" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            let path = required(request.path.as_deref(), "path")?;
            arguments.insert("branch".to_string(), branch.to_string());
            arguments.insert("path".to_string(), path.to_string());
            command_lines.push(display_git_command(
                &root,
                &[
                    "worktree".to_string(),
                    "add".to_string(),
                    "--".to_string(),
                    path.to_string(),
                    branch.to_string(),
                ],
            ));
        }
        "switchBranch" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            arguments.insert("branch".to_string(), branch.to_string());
            command_lines.push(display_git_command(
                &root,
                &["switch".to_string(), "--".to_string(), branch.to_string()],
            ));
        }
        "setUpstream" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            let upstream = required(request.upstream.as_deref(), "upstream")?;
            arguments.insert("branch".to_string(), branch.to_string());
            arguments.insert("upstream".to_string(), upstream.to_string());
            command_lines.push(display_git_command(
                &root,
                &[
                    "branch".to_string(),
                    format!("--set-upstream-to={upstream}"),
                    branch.to_string(),
                ],
            ));
        }
        "trackRemoteBranch" => {
            let name = required(request.name.as_deref(), "name")?;
            let upstream = required(request.upstream.as_deref(), "upstream")?;
            validate_branch_name(&root, name)?;
            arguments.insert("name".to_string(), name.to_string());
            arguments.insert("upstream".to_string(), upstream.to_string());
            command_lines.push(display_git_command(
                &root,
                &[
                    "branch".to_string(),
                    "--track".to_string(),
                    name.to_string(),
                    upstream.to_string(),
                ],
            ));
        }
        "removeLatestKeepChanges" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            ensure_latest_rewrite(&root, oid)?;
            let parent = parent_oid(&root, oid)
                .ok_or_else(|| CoreError::new("error.parentRequired").argument("oid", oid))?;
            arguments.insert("oid".to_string(), short_oid(oid));
            arguments.insert("parent".to_string(), short_oid(&parent));
            command_lines.push(display_git_command(
                &root,
                &["reset".to_string(), "--mixed".to_string(), parent.clone()],
            ));
            if is_published(&root, oid) {
                warnings.push(localized_message("warning.publishedRewrite", []));
            }
            requires_confirmation = true;
        }
        "squashLatestTwo" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            let message = required(request.message.as_deref(), "message")?;
            ensure_latest_rewrite(&root, oid)?;
            let parent = parent_oid(&root, oid)
                .ok_or_else(|| CoreError::new("error.parentRequired").argument("oid", oid))?;
            arguments.insert("oid".to_string(), short_oid(oid));
            arguments.insert("parent".to_string(), short_oid(&parent));
            arguments.insert("message".to_string(), message.to_string());
            command_lines.push(display_git_command(
                &root,
                &["reset".to_string(), "--soft".to_string(), parent.clone()],
            ));
            command_lines.push(display_git_command(
                &root,
                &[
                    "commit".to_string(),
                    "--amend".to_string(),
                    "--allow-empty".to_string(),
                    "-m".to_string(),
                    message.to_string(),
                ],
            ));
            if is_published(&root, &parent) {
                warnings.push(localized_message("warning.publishedRewrite", []));
            }
            requires_confirmation = true;
        }
        "copyHash" | "openWorktree" => {}
        _ => {
            return Err(
                CoreError::new("error.unsupportedCommand").argument("command", &request.command)
            );
        }
    }

    Ok(CommandPreview {
        title_key: metadata.title_key,
        description_key: metadata.description_key,
        example_key: metadata.example_key,
        risk: metadata.risk,
        requires_confirmation,
        arguments,
        command_lines,
        warnings,
    })
}

fn execute_command(path: &str, request: &CommandRequest) -> Result<OperationResult, CoreError> {
    let root = repository_root(path)?;
    let mut arguments = BTreeMap::new();
    let mut recovery_ref = None;

    let output = match request.command.as_str() {
        "fetch" => {
            let mut args = vec!["fetch".to_string(), "--prune".to_string()];
            if let Some(remote) = request.remote.as_deref().filter(|value| !value.is_empty()) {
                args.push(remote.to_string());
                arguments.insert("remote".to_string(), remote.to_string());
            }
            run_git(&root, &args)?
        }
        "push" => run_git(&root, &["push".to_string()])?,
        "forcePushWithLease" => run_git(
            &root,
            &["push".to_string(), "--force-with-lease".to_string()],
        )?,
        "cherryPick" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            validate_oid(&root, oid)?;
            arguments.insert("oid".to_string(), short_oid(oid));
            run_git(&root, &["cherry-pick".to_string(), oid.to_string()])?
        }
        "revert" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            validate_oid(&root, oid)?;
            arguments.insert("oid".to_string(), short_oid(oid));
            run_git(
                &root,
                &[
                    "revert".to_string(),
                    "--no-edit".to_string(),
                    oid.to_string(),
                ],
            )?
        }
        "createBranch" => {
            let name = required(request.name.as_deref(), "name")?;
            validate_branch_name(&root, name)?;
            let start = request.start_point.as_deref().unwrap_or("HEAD");
            arguments.insert("name".to_string(), name.to_string());
            run_git(
                &root,
                &[
                    "branch".to_string(),
                    "--".to_string(),
                    name.to_string(),
                    start.to_string(),
                ],
            )?
        }
        "createWorktree" => {
            let name = required(request.name.as_deref(), "name")?;
            let path = required(request.path.as_deref(), "path")?;
            validate_branch_name(&root, name)?;
            let start = request.start_point.as_deref().unwrap_or("HEAD");
            arguments.insert("name".to_string(), name.to_string());
            arguments.insert("path".to_string(), path.to_string());
            run_git(
                &root,
                &[
                    "worktree".to_string(),
                    "add".to_string(),
                    "-b".to_string(),
                    name.to_string(),
                    "--".to_string(),
                    path.to_string(),
                    start.to_string(),
                ],
            )?
        }
        "createWorktreeForBranch" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            let path = required(request.path.as_deref(), "path")?;
            arguments.insert("branch".to_string(), branch.to_string());
            arguments.insert("path".to_string(), path.to_string());
            run_git(
                &root,
                &[
                    "worktree".to_string(),
                    "add".to_string(),
                    "--".to_string(),
                    path.to_string(),
                    branch.to_string(),
                ],
            )?
        }
        "switchBranch" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            arguments.insert("branch".to_string(), branch.to_string());
            run_git(
                &root,
                &["switch".to_string(), "--".to_string(), branch.to_string()],
            )?
        }
        "setUpstream" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            let upstream = required(request.upstream.as_deref(), "upstream")?;
            arguments.insert("branch".to_string(), branch.to_string());
            arguments.insert("upstream".to_string(), upstream.to_string());
            run_git(
                &root,
                &[
                    "branch".to_string(),
                    format!("--set-upstream-to={upstream}"),
                    branch.to_string(),
                ],
            )?
        }
        "trackRemoteBranch" => {
            let name = required(request.name.as_deref(), "name")?;
            let upstream = required(request.upstream.as_deref(), "upstream")?;
            validate_branch_name(&root, name)?;
            arguments.insert("name".to_string(), name.to_string());
            arguments.insert("upstream".to_string(), upstream.to_string());
            run_git(
                &root,
                &[
                    "branch".to_string(),
                    "--track".to_string(),
                    name.to_string(),
                    upstream.to_string(),
                ],
            )?
        }
        "removeLatestKeepChanges" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            ensure_latest_rewrite(&root, oid)?;
            let parent = parent_oid(&root, oid)
                .ok_or_else(|| CoreError::new("error.parentRequired").argument("oid", oid))?;
            let backup = create_recovery_ref(&root, oid)?;
            recovery_ref = Some(backup.clone());
            arguments.insert("oid".to_string(), short_oid(oid));
            arguments.insert("recovery".to_string(), backup);
            run_git(&root, &["reset".to_string(), "--mixed".to_string(), parent])?
        }
        "squashLatestTwo" => {
            let oid = required(request.oid.as_deref(), "oid")?;
            let message = required(request.message.as_deref(), "message")?;
            ensure_latest_rewrite(&root, oid)?;
            let parent = parent_oid(&root, oid)
                .ok_or_else(|| CoreError::new("error.parentRequired").argument("oid", oid))?;
            let backup = create_recovery_ref(&root, oid)?;
            recovery_ref = Some(backup.clone());
            arguments.insert("oid".to_string(), short_oid(oid));
            arguments.insert("recovery".to_string(), backup.clone());
            run_git(&root, &["reset".to_string(), "--soft".to_string(), parent])?;
            run_git(
                &root,
                &[
                    "commit".to_string(),
                    "--amend".to_string(),
                    "--allow-empty".to_string(),
                    "-m".to_string(),
                    message.to_string(),
                ],
            )
            .map_err(|mut error| {
                error.details = format!("{}\nRecovery ref: {backup}", error.details);
                error
            })?
        }
        _ => {
            return Err(
                CoreError::new("error.unsupportedCommand").argument("command", &request.command)
            );
        }
    };

    let details = [output.stdout.trim(), output.stderr.trim()]
        .into_iter()
        .filter(|value| !value.is_empty())
        .collect::<Vec<_>>()
        .join("\n");

    Ok(OperationResult {
        summary_key: format!("result.{}", request.command),
        arguments,
        details,
        recovery_ref,
    })
}

fn required<'a>(value: Option<&'a str>, name: &str) -> Result<&'a str, CoreError> {
    value
        .filter(|value| !value.trim().is_empty())
        .ok_or_else(|| CoreError::new("error.missingArgument").argument("name", name))
}

fn is_clean(root: &Path) -> bool {
    try_git(
        root,
        &[
            "status".to_string(),
            "--porcelain=v1".to_string(),
            "-z".to_string(),
        ],
    )
    .is_some_and(|output| output.is_empty())
}

fn parent_oid(root: &Path, oid: &str) -> Option<String> {
    try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            format!("{oid}^"),
        ],
    )
}

fn ensure_latest_rewrite(root: &Path, oid: &str) -> Result<(), CoreError> {
    validate_oid(root, oid)?;
    let head = try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "HEAD".to_string(),
        ],
    )
    .ok_or_else(|| CoreError::new("error.noHead"))?;
    if head != oid {
        return Err(CoreError::new("error.latestCommitOnly"));
    }
    if parent_oid(root, oid).is_none() {
        return Err(CoreError::new("error.parentRequired").argument("oid", oid));
    }
    if !is_clean(root) {
        return Err(CoreError::new("error.cleanWorktreeRequired"));
    }
    Ok(())
}

fn validate_branch_name(root: &Path, name: &str) -> Result<(), CoreError> {
    if git_succeeds(
        root,
        &[
            "check-ref-format".to_string(),
            "--branch".to_string(),
            name.to_string(),
        ],
    ) {
        Ok(())
    } else {
        Err(CoreError::new("error.invalidBranchName").argument("name", name))
    }
}

fn is_published(root: &Path, oid: &str) -> bool {
    let upstream = try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "@{upstream}".to_string(),
        ],
    );
    let Some(upstream) = upstream else {
        return false;
    };
    git_succeeds(
        root,
        &[
            "merge-base".to_string(),
            "--is-ancestor".to_string(),
            oid.to_string(),
            upstream,
        ],
    )
}

fn create_recovery_ref(root: &Path, oid: &str) -> Result<String, CoreError> {
    let timestamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let reference = format!("refs/gitdeck/undo/{timestamp}-{}", short_oid(oid));
    run_git(
        root,
        &["update-ref".to_string(), reference.clone(), oid.to_string()],
    )?;
    Ok(reference)
}

fn localized_message<const N: usize>(
    key: &str,
    arguments: [(&str, String); N],
) -> LocalizedMessage {
    LocalizedMessage {
        key: key.to_string(),
        arguments: arguments
            .into_iter()
            .map(|(key, value)| (key.to_string(), value))
            .collect(),
    }
}

fn short_oid(oid: &str) -> String {
    oid.chars().take(8).collect()
}

fn shell_quote(value: &str) -> String {
    if !value.is_empty()
        && value
            .chars()
            .all(|character| character.is_ascii_alphanumeric() || "-_./:@{}".contains(character))
    {
        value.to_string()
    } else {
        format!("'{}'", value.replace('\'', "'\"'\"'"))
    }
}

fn display_git_command(root: &Path, args: &[String]) -> String {
    let mut parts = vec![
        "git".to_string(),
        "-C".to_string(),
        shell_quote(&root.to_string_lossy()),
    ];
    parts.extend(args.iter().map(|argument| shell_quote(argument)));
    parts.join(" ")
}

#[unsafe(no_mangle)]
/// Discovers the repository containing `path`.
///
/// # Safety
///
/// `path` must point to a valid, NUL-terminated UTF-8 string.
pub unsafe extern "C" fn gr_discover_repository(path: *const c_char) -> *mut c_char {
    let result =
        unsafe { string_argument(path, "path") }.and_then(|path| discover_repository(&path));
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns a JSON snapshot of the repository at `path`.
///
/// # Safety
///
/// `path` must point to a valid, NUL-terminated UTF-8 string.
pub unsafe extern "C" fn gr_repository_snapshot(
    path: *const c_char,
    commit_limit: u32,
) -> *mut c_char {
    let result = unsafe { string_argument(path, "path") }
        .and_then(|path| repository_snapshot(&path, commit_limit));
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns JSON commit history for `revision` in the repository at `path`.
///
/// # Safety
///
/// `path` and `revision` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_commit_history(
    path: *const c_char,
    revision: *const c_char,
    commit_limit: u32,
) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let revision = unsafe { string_argument(revision, "revision") }?;
        commit_history(&path, &revision, commit_limit)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns JSON details for `oid` in the repository at `path`.
///
/// # Safety
///
/// `path` and `oid` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_commit_detail(path: *const c_char, oid: *const c_char) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let oid = unsafe { string_argument(oid, "oid") }?;
        commit_detail(&path, &oid)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns the commands available for the supplied JSON context.
///
/// # Safety
///
/// `path` and `context_json` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_available_commands(
    path: *const c_char,
    context_json: *const c_char,
) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let context_json = unsafe { string_argument(context_json, "context") }?;
        let context: CommandContext = serde_json::from_str(&context_json)?;
        available_commands(&path, context)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns a JSON preview for the supplied command request.
///
/// # Safety
///
/// `path` and `request_json` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_preview_command(
    path: *const c_char,
    request_json: *const c_char,
) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let request_json = unsafe { string_argument(request_json, "request") }?;
        let request: CommandRequest = serde_json::from_str(&request_json)?;
        preview_command(&path, &request)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Executes the supplied JSON command request and returns a JSON result.
///
/// # Safety
///
/// `path` and `request_json` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_execute_command(
    path: *const c_char,
    request_json: *const c_char,
) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let request_json = unsafe { string_argument(request_json, "request") }?;
        let request: CommandRequest = serde_json::from_str(&request_json)?;
        execute_command(&path, &request)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Frees a string returned by another `gr_*` function.
///
/// # Safety
///
/// `value` must be null or a pointer returned by this library that has not
/// already been freed.
pub unsafe extern "C" fn gr_string_free(value: *mut c_char) {
    if !value.is_null() {
        drop(unsafe { CString::from_raw(value) });
    }
}
