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

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
enum GitIdentityScope {
    Global,
    Repository,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct GitIdentityQuery {
    scope: GitIdentityScope,
    path: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct GitIdentityUpdate {
    scope: GitIdentityScope,
    path: Option<String>,
    name: Option<String>,
    email: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct GitIdentity {
    name: Option<String>,
    email: Option<String>,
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
    last_fetch_timestamp: Option<u64>,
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
    is_highlighted_author: bool,
    author_date: String,
    committer_date: String,
    summary: String,
    decorations: String,
    is_head: bool,
    upstream_status: CommitUpstreamStatus,
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "camelCase")]
enum CommitUpstreamStatus {
    Shared,
    Ahead,
    Behind,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ReferenceSummary {
    full_name: String,
    name: String,
    oid: String,
    upstream: Option<String>,
    ahead: usize,
    behind: usize,
    kind: String,
    is_current: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct WorktreeSummary {
    path: String,
    head_oid: Option<String>,
    branch: Option<String>,
    upstream: Option<String>,
    ahead: usize,
    behind: usize,
    is_current: bool,
    is_locked: bool,
    is_prunable: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CommitMetadata {
    oid: String,
    short_oid: String,
    subject: String,
    body: String,
    author_name: String,
    author_email: String,
    author_date: String,
    committer_name: String,
    committer_email: String,
    committer_date: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CommitChanges {
    files: Vec<CommitFileChange>,
    additions: u64,
    deletions: u64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CommitFileChange {
    status: String,
    path: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    previous_path: Option<String>,
    additions: Option<u64>,
    deletions: Option<u64>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CommandContext {
    kind: String,
    oid: Option<String>,
    oids: Option<Vec<String>>,
    ref_name: Option<String>,
    reference_kind: Option<String>,
    is_current: Option<bool>,
    path: Option<String>,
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
    oids: Option<Vec<String>>,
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
    confirmation_count: u8,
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

struct DeletionPlan {
    arguments: BTreeMap<String, String>,
    command_args: Vec<String>,
    recovery_oid: String,
}

#[derive(Clone, Copy)]
enum SquashSelectionIssue {
    MultipleRequired,
    MustStartAtHead,
    CleanWorktreeRequired,
    ContiguousRangeRequired,
    MergeCommitUnsupported,
}

struct SquashSelection {
    oids: Vec<String>,
    issue: Option<SquashSelectionIssue>,
}

struct SquashPlan {
    arguments: BTreeMap<String, String>,
    reset_args: Vec<String>,
    commit_args: Vec<String>,
    head_oid: String,
    published: bool,
}

struct RebaseUpstreamState {
    branch: String,
    upstream: Option<String>,
    ahead: usize,
    behind: usize,
    head_oid: String,
    worktree_path: Option<PathBuf>,
    tracked_state_is_clean: bool,
}

struct RebaseUpstreamPlan {
    branch: String,
    full_branch_name: String,
    upstream: String,
    arguments: BTreeMap<String, String>,
    command_args: Vec<String>,
    head_oid: String,
    worktree_path: Option<PathBuf>,
}

struct RebaseExecutionWorktree {
    path: PathBuf,
    temporary: bool,
}

struct RemoteUpstream {
    full_name: String,
    short_name: String,
    remote: String,
    remote_ref: String,
}

struct FetchRebaseUpstreamPlan {
    branch: String,
    upstream: String,
    remote: String,
    remote_ref: String,
    arguments: BTreeMap<String, String>,
    fetch_args: Vec<String>,
    rebase_args: Vec<String>,
    head_oid: String,
    behind: usize,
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

fn git_identity_root(scope: GitIdentityScope, path: Option<&str>) -> Result<PathBuf, CoreError> {
    match scope {
        GitIdentityScope::Global => Ok(PathBuf::from("/")),
        GitIdentityScope::Repository => repository_root(required(path, "path")?),
    }
}

fn git_identity_scope_flag(scope: GitIdentityScope) -> &'static str {
    match scope {
        GitIdentityScope::Global => "--global",
        GitIdentityScope::Repository => "--local",
    }
}

fn read_git_config_value(
    root: &Path,
    scope: Option<GitIdentityScope>,
    key: &str,
) -> Result<Option<String>, CoreError> {
    let mut args = vec!["config".to_string()];
    if let Some(scope) = scope {
        args.push(git_identity_scope_flag(scope).to_string());
    }
    args.extend(["--get".to_string(), "--".to_string(), key.to_string()]);
    let output = git_command(root, &args).output()?;
    let text = output_text(&output);
    if output.status.success() {
        return Ok(Some(text.stdout.trim().to_string()).filter(|value| !value.is_empty()));
    }
    if output.status.code() == Some(1) && text.stderr.trim().is_empty() {
        return Ok(None);
    }

    let details = if text.stderr.trim().is_empty() {
        text.stdout
    } else {
        text.stderr
    };
    Err(CoreError::new("error.gitFailed")
        .argument("command", display_git_command(root, &args))
        .details(details.trim().to_string()))
}

fn git_identity(query: &GitIdentityQuery) -> Result<GitIdentity, CoreError> {
    let root = git_identity_root(query.scope, query.path.as_deref())?;
    Ok(GitIdentity {
        name: read_git_config_value(&root, Some(query.scope), "user.name")?,
        email: read_git_config_value(&root, Some(query.scope), "user.email")?,
    })
}

fn set_git_identity(update: &GitIdentityUpdate) -> Result<GitIdentity, CoreError> {
    let root = git_identity_root(update.scope, update.path.as_deref())?;
    let name = required(update.name.as_deref(), "user.name")?.trim();
    let email = required(update.email.as_deref(), "user.email")?.trim();
    let scope_flag = git_identity_scope_flag(update.scope).to_string();

    run_git(
        &root,
        &[
            "config".to_string(),
            scope_flag.clone(),
            "--replace-all".to_string(),
            "--".to_string(),
            "user.name".to_string(),
            name.to_string(),
        ],
    )?;
    run_git(
        &root,
        &[
            "config".to_string(),
            scope_flag,
            "--replace-all".to_string(),
            "--".to_string(),
            "user.email".to_string(),
            email.to_string(),
        ],
    )?;

    Ok(GitIdentity {
        name: Some(name.to_string()),
        email: Some(email.to_string()),
    })
}

fn file_modified_timestamp(path: &Path) -> Option<u64> {
    path.metadata()
        .ok()?
        .modified()
        .ok()?
        .duration_since(UNIX_EPOCH)
        .ok()
        .map(|duration| duration.as_secs())
}

fn last_fetch_timestamp(root: &Path) -> Option<u64> {
    let common_dir = try_git(
        root,
        &["rev-parse".to_string(), "--git-common-dir".to_string()],
    )?;
    let common_dir = PathBuf::from(common_dir);
    let common_dir = if common_dir.is_absolute() {
        common_dir
    } else {
        root.join(common_dir)
    };
    let mut latest = file_modified_timestamp(&common_dir.join("FETCH_HEAD"));
    if let Ok(entries) = std::fs::read_dir(common_dir.join("worktrees")) {
        for fetch_head in entries
            .filter_map(Result::ok)
            .map(|entry| entry.path().join("FETCH_HEAD"))
        {
            if let Some(timestamp) = file_modified_timestamp(&fetch_head) {
                latest = Some(latest.map_or(timestamp, |current| current.max(timestamp)));
            }
        }
    }
    latest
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

    let commits = if commit_limit > 0
        && let Some(head) = head_oid.as_deref()
    {
        load_commits(
            &root,
            head,
            upstream.as_deref(),
            commit_limit.clamp(1, 5_000),
            head,
        )?
    } else {
        Vec::new()
    };
    let references = load_references(&root)?;
    let mut worktrees = load_worktrees(&root)?;
    for worktree in &mut worktrees {
        let Some(branch) = worktree.branch.as_deref() else {
            continue;
        };
        let Some(reference) = references
            .iter()
            .find(|reference| reference.kind == "local" && reference.name == branch)
        else {
            continue;
        };
        worktree.upstream = reference.upstream.clone();
        worktree.ahead = reference.ahead;
        worktree.behind = reference.behind;
    }

    Ok(RepositorySnapshot {
        root: root.to_string_lossy().into_owned(),
        current_branch,
        head_oid,
        upstream,
        ahead,
        behind,
        is_clean: is_clean(&root),
        last_fetch_timestamp: last_fetch_timestamp(&root),
        commits,
        references,
        worktrees,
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
    let (history_revision, upstream) = history_comparison(&root, revision, &resolved)?;
    load_commits(
        &root,
        &history_revision,
        upstream.as_deref(),
        commit_limit.clamp(1, 5_000),
        &head_oid,
    )
}

fn history_comparison(
    root: &Path,
    revision: &str,
    resolved: &str,
) -> Result<(String, Option<String>), CoreError> {
    if let Some(upstream) = reference_upstream(root, revision) {
        return Ok((resolved.to_string(), Some(upstream)));
    }

    let references = load_references(root)?;
    let Some(remote) = references.iter().find(|reference| {
        reference.kind == "remote"
            && (reference.full_name == revision || reference.name == revision)
    }) else {
        return Ok((resolved.to_string(), None));
    };
    let tracks_remote = |reference: &&ReferenceSummary| {
        reference.kind == "local" && reference.upstream.as_deref() == Some(remote.name.as_str())
    };
    let remote_branch = remote.name.split_once('/').map(|(_, branch)| branch);
    let local = references
        .iter()
        .filter(tracks_remote)
        .find(|reference| reference.is_current)
        .or_else(|| {
            references
                .iter()
                .filter(tracks_remote)
                .find(|reference| Some(reference.name.as_str()) == remote_branch)
        })
        .or_else(|| references.iter().find(tracks_remote));

    Ok(local
        .map(|local| (local.oid.clone(), Some(resolved.to_string())))
        .unwrap_or_else(|| (resolved.to_string(), None)))
}

fn reference_upstream(root: &Path, revision: &str) -> Option<String> {
    let branch = revision.strip_prefix("refs/heads/").unwrap_or(revision);
    let upstream_expression = format!("{branch}@{{upstream}}");
    try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--abbrev-ref".to_string(),
            "--symbolic-full-name".to_string(),
            upstream_expression,
        ],
    )
    .filter(|value| !value.is_empty())
}

fn ahead_behind(root: &Path, upstream: Option<&str>) -> (usize, usize) {
    reference_ahead_behind(root, "HEAD", upstream)
}

fn reference_ahead_behind(root: &Path, reference: &str, upstream: Option<&str>) -> (usize, usize) {
    let Some(upstream) = upstream else {
        return (0, 0);
    };
    let range = format!("{upstream}...{reference}");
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

fn is_highlighted_author(author: &str, email: &str, identity: &GitIdentity) -> bool {
    // Explicit display alias, not evidence that the commit originated on this machine.
    if author == "HaojieHuang" {
        return true;
    }
    if let Some(configured_email) = &identity.email {
        return email.trim().eq_ignore_ascii_case(configured_email);
    }
    identity.name.as_deref() == Some(author)
}

fn load_commits(
    root: &Path,
    revision: &str,
    upstream: Option<&str>,
    limit: u32,
    head_oid: &str,
) -> Result<Vec<CommitSummary>, CoreError> {
    let identity = GitIdentity {
        name: read_git_config_value(root, None, "user.name")?,
        email: read_git_config_value(root, None, "user.email")?,
    };
    let format = "%H%x00%h%x00%an%x00%aI%x00%cI%x00%s%x00%D%x00%ae%x1e";
    let upstream_statuses =
        upstream.and_then(|upstream| load_upstream_statuses(root, revision, upstream, limit));
    let mut arguments = vec!["log".to_string(), revision.to_string()];
    if let (Some(upstream), Some(_)) = (upstream, upstream_statuses.as_ref()) {
        arguments.push(upstream.to_string());
    }
    arguments.extend([
        "--date-order".to_string(),
        format!("--max-count={limit}"),
        "--decorate=short".to_string(),
        format!("--format={format}"),
    ]);
    let output = run_git(root, &arguments)?.stdout;

    let mut commits = Vec::new();
    for record in output.split('\x1e') {
        let record = record.trim_matches(|character| character == '\n' || character == '\r');
        if record.is_empty() {
            continue;
        }
        let fields: Vec<&str> = record.split('\0').collect();
        if fields.len() < 8 {
            continue;
        }
        commits.push(CommitSummary {
            oid: fields[0].to_string(),
            short_oid: fields[1].to_string(),
            author: fields[2].to_string(),
            is_highlighted_author: is_highlighted_author(fields[2], fields[7], &identity),
            author_date: fields[3].to_string(),
            committer_date: fields[4].to_string(),
            summary: fields[5].to_string(),
            decorations: fields[6].trim().to_string(),
            is_head: fields[0] == head_oid,
            upstream_status: upstream_statuses
                .as_ref()
                .and_then(|statuses| statuses.get(fields[0]))
                .copied()
                .unwrap_or(CommitUpstreamStatus::Shared),
        });
    }
    Ok(commits)
}

fn load_upstream_statuses(
    root: &Path,
    revision: &str,
    upstream: &str,
    limit: u32,
) -> Option<BTreeMap<String, CommitUpstreamStatus>> {
    let range = format!("{upstream}...{revision}");
    let output = try_git(
        root,
        &[
            "rev-list".to_string(),
            "--left-right".to_string(),
            "--date-order".to_string(),
            format!("--max-count={limit}"),
            range,
        ],
    )?;
    let mut statuses = BTreeMap::new();
    for line in output.lines() {
        if let Some(oid) = line.strip_prefix('<') {
            statuses.insert(oid.to_string(), CommitUpstreamStatus::Behind);
        } else if let Some(oid) = line.strip_prefix('>') {
            statuses.insert(oid.to_string(), CommitUpstreamStatus::Ahead);
        }
    }
    Some(statuses)
}

fn load_references(root: &Path) -> Result<Vec<ReferenceSummary>, CoreError> {
    let format = "%(refname)%00%(refname:short)%00%(objectname)%00%(upstream:short)%00%(upstream:track)%00%(HEAD)%00%(symref)";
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
        if fields.len() < 7 {
            continue;
        }
        let kind = if fields[0].starts_with("refs/heads/") {
            "local"
        } else if fields[0].starts_with("refs/remotes/") {
            "remote"
        } else {
            "tag"
        };
        if kind == "remote" && !fields[6].is_empty() {
            continue;
        }
        let (ahead, behind) = if kind == "local" {
            parse_tracking_counts(fields[4])
        } else {
            (0, 0)
        };
        references.push(ReferenceSummary {
            full_name: fields[0].to_string(),
            name: fields[1].to_string(),
            oid: fields[2].to_string(),
            upstream: (!fields[3].is_empty()).then(|| fields[3].to_string()),
            ahead,
            behind,
            kind: kind.to_string(),
            is_current: fields[5].trim() == "*",
        });
    }
    Ok(references)
}

fn parse_tracking_counts(value: &str) -> (usize, usize) {
    let mut ahead = 0;
    let mut behind = 0;
    for component in value
        .trim()
        .trim_start_matches('[')
        .trim_end_matches(']')
        .split(',')
        .map(str::trim)
    {
        if let Some(count) = component.strip_prefix("ahead ") {
            ahead = count.parse().unwrap_or(0);
        } else if let Some(count) = component.strip_prefix("behind ") {
            behind = count.parse().unwrap_or(0);
        }
    }
    (ahead, behind)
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
                upstream: None,
                ahead: 0,
                behind: 0,
                is_current: canonical == canonical_root,
                is_locked,
                is_prunable,
            });
        }
    }
    Ok(worktrees)
}

fn commit_diff_output(
    root: &Path,
    oid: &str,
    parent: Option<&str>,
    format: &str,
) -> Result<String, CoreError> {
    let mut args = if let Some(parent) = parent {
        vec![
            "diff".to_string(),
            "--no-color".to_string(),
            "--no-ext-diff".to_string(),
            "--find-renames".to_string(),
            format.to_string(),
            "-z".to_string(),
            parent.to_string(),
            oid.to_string(),
        ]
    } else {
        vec![
            "diff-tree".to_string(),
            "--root".to_string(),
            "--no-commit-id".to_string(),
            "-r".to_string(),
            "--no-color".to_string(),
            "--no-ext-diff".to_string(),
            "--find-renames".to_string(),
            format.to_string(),
            "-z".to_string(),
            oid.to_string(),
        ]
    };
    args.push("--".to_string());
    Ok(run_git(root, &args)?.stdout)
}

fn invalid_commit_detail(oid: &str, details: &str) -> CoreError {
    CoreError::new("error.invalidCommitDetail")
        .argument("oid", short_oid(oid))
        .details(details)
}

fn parse_file_statuses(oid: &str, output: &str) -> Result<Vec<CommitFileChange>, CoreError> {
    let fields = output.split_terminator('\0').collect::<Vec<_>>();
    let mut index = 0;
    let mut files = Vec::new();
    while index < fields.len() {
        let status = fields[index];
        index += 1;
        if status.is_empty() {
            continue;
        }
        let is_rename = status.starts_with('R') || status.starts_with('C');
        let previous_path = if is_rename {
            let value = fields.get(index).ok_or_else(|| {
                invalid_commit_detail(oid, "missing source path in name-status output")
            })?;
            index += 1;
            Some((*value).to_string())
        } else {
            None
        };
        let path = fields
            .get(index)
            .ok_or_else(|| invalid_commit_detail(oid, "missing path in name-status output"))?;
        index += 1;
        files.push(CommitFileChange {
            status: status.to_string(),
            path: (*path).to_string(),
            previous_path,
            additions: None,
            deletions: None,
        });
    }
    Ok(files)
}

fn parse_file_count(value: &str) -> Result<Option<u64>, CoreError> {
    if value == "-" {
        Ok(None)
    } else {
        value
            .parse::<u64>()
            .map(Some)
            .map_err(|error| CoreError::new("error.invalidCommitDetail").details(error.to_string()))
    }
}

type FileCountKey = (String, String);
type FileCounts = (Option<u64>, Option<u64>);

fn parse_file_counts(
    oid: &str,
    output: &str,
) -> Result<BTreeMap<FileCountKey, FileCounts>, CoreError> {
    let fields = output.split_terminator('\0').collect::<Vec<_>>();
    let mut index = 0;
    let mut counts = BTreeMap::new();
    while index < fields.len() {
        let header = fields[index];
        index += 1;
        if header.is_empty() {
            continue;
        }
        let mut values = header.splitn(3, '\t');
        let additions = values
            .next()
            .ok_or_else(|| invalid_commit_detail(oid, "missing additions in numstat output"))?;
        let deletions = values
            .next()
            .ok_or_else(|| invalid_commit_detail(oid, "missing deletions in numstat output"))?;
        let inline_path = values
            .next()
            .ok_or_else(|| invalid_commit_detail(oid, "missing path in numstat output"))?;
        let (previous_path, path) = if inline_path.is_empty() {
            let previous = fields.get(index).ok_or_else(|| {
                invalid_commit_detail(oid, "missing source path in rename numstat output")
            })?;
            let current = fields.get(index + 1).ok_or_else(|| {
                invalid_commit_detail(oid, "missing destination path in rename numstat output")
            })?;
            index += 2;
            ((*previous).to_string(), (*current).to_string())
        } else {
            (String::new(), inline_path.to_string())
        };
        counts.insert(
            (previous_path, path),
            (
                parse_file_count(additions).map_err(|error| {
                    invalid_commit_detail(oid, &format!("invalid additions: {}", error.details))
                })?,
                parse_file_count(deletions).map_err(|error| {
                    invalid_commit_detail(oid, &format!("invalid deletions: {}", error.details))
                })?,
            ),
        );
    }
    Ok(counts)
}

fn commit_metadata(path: &str, oid: &str) -> Result<CommitMetadata, CoreError> {
    let root = repository_root(path)?;
    validate_oid(&root, oid)?;
    let metadata_format = "%H%x00%h%x00%s%x00%b%x00%an%x00%ae%x00%aI%x00%cn%x00%ce%x00%cI";
    let metadata = run_git(
        &root,
        &[
            "show".to_string(),
            "--no-patch".to_string(),
            format!("--format={metadata_format}"),
            oid.to_string(),
            "--".to_string(),
        ],
    )?
    .stdout;
    let fields = metadata.splitn(10, '\0').collect::<Vec<_>>();
    if fields.len() != 10 {
        return Err(invalid_commit_detail(
            oid,
            "unexpected metadata field count",
        ));
    }

    Ok(CommitMetadata {
        oid: fields[0].to_string(),
        short_oid: fields[1].to_string(),
        subject: fields[2].to_string(),
        body: fields[3].trim().to_string(),
        author_name: fields[4].to_string(),
        author_email: fields[5].to_string(),
        author_date: fields[6].to_string(),
        committer_name: fields[7].to_string(),
        committer_email: fields[8].to_string(),
        committer_date: fields[9].trim().to_string(),
    })
}

fn commit_changes(path: &str, oid: &str) -> Result<CommitChanges, CoreError> {
    let root = repository_root(path)?;
    validate_oid(&root, oid)?;
    let parent = parent_oid(&root, oid);
    let status_output = commit_diff_output(&root, oid, parent.as_deref(), "--name-status")?;
    let count_output = commit_diff_output(&root, oid, parent.as_deref(), "--numstat")?;
    let mut files = parse_file_statuses(oid, &status_output)?;
    let mut file_counts = parse_file_counts(oid, &count_output)?;
    for file in &mut files {
        let key = (
            file.previous_path.clone().unwrap_or_default(),
            file.path.clone(),
        );
        let (additions, deletions) = file_counts.remove(&key).ok_or_else(|| {
            invalid_commit_detail(oid, &format!("missing numstat for {}", file.path))
        })?;
        file.additions = additions;
        file.deletions = deletions;
    }
    if !file_counts.is_empty() {
        return Err(invalid_commit_detail(
            oid,
            "numstat contains files missing from name-status output",
        ));
    }
    let additions = files.iter().filter_map(|file| file.additions).sum();
    let deletions = files.iter().filter_map(|file| file.deletions).sum();

    Ok(CommitChanges {
        files,
        additions,
        deletions,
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

impl SquashSelectionIssue {
    fn disabled_key(self) -> &'static str {
        match self {
            Self::MultipleRequired => "disabled.multipleCommitsRequired",
            Self::MustStartAtHead => "disabled.squashMustStartAtHead",
            Self::CleanWorktreeRequired => "disabled.cleanWorktreeRequired",
            Self::ContiguousRangeRequired => "disabled.contiguousCommitRangeRequired",
            Self::MergeCommitUnsupported => "disabled.mergeCommitRangeUnsupported",
        }
    }

    fn error_key(self) -> &'static str {
        match self {
            Self::MultipleRequired => "error.multipleCommitsRequired",
            Self::MustStartAtHead => "error.squashMustStartAtHead",
            Self::CleanWorktreeRequired => "error.cleanWorktreeRequired",
            Self::ContiguousRangeRequired => "error.contiguousCommitRangeRequired",
            Self::MergeCommitUnsupported => "error.mergeCommitRangeUnsupported",
        }
    }
}

impl RebaseUpstreamState {
    fn disabled_reason(&self) -> Option<&'static str> {
        if self.upstream.is_none() {
            Some("disabled.noUpstream")
        } else if self.behind == 0 {
            Some("disabled.branchNotBehind")
        } else if !self.tracked_state_is_clean {
            Some("disabled.cleanWorktreeRequired")
        } else {
            None
        }
    }
}

fn resolve_commit_oid(root: &Path, oid: &str) -> Result<String, CoreError> {
    validate_oid(root, oid)?;
    try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            format!("{oid}^{{commit}}"),
        ],
    )
    .ok_or_else(|| CoreError::new("error.invalidCommit").argument("oid", oid))
}

fn commit_parent_oids(root: &Path, oid: &str) -> Result<Vec<String>, CoreError> {
    let output = run_git(
        root,
        &[
            "rev-list".to_string(),
            "--parents".to_string(),
            "-n".to_string(),
            "1".to_string(),
            oid.to_string(),
        ],
    )?
    .stdout;
    let mut fields = output.split_whitespace();
    fields
        .next()
        .ok_or_else(|| CoreError::new("error.invalidCommit").argument("oid", oid))?;
    Ok(fields.map(str::to_string).collect())
}

fn inspect_squash_selection(root: &Path, oids: &[String]) -> Result<SquashSelection, CoreError> {
    if oids.len() < 2 {
        return Ok(SquashSelection {
            oids: Vec::new(),
            issue: Some(SquashSelectionIssue::MultipleRequired),
        });
    }

    let resolved = oids
        .iter()
        .map(|oid| resolve_commit_oid(root, oid))
        .collect::<Result<Vec<_>, _>>()?;
    let head = try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "HEAD".to_string(),
        ],
    )
    .ok_or_else(|| CoreError::new("error.noHead"))?;

    let issue = if resolved.first() != Some(&head) {
        Some(SquashSelectionIssue::MustStartAtHead)
    } else if !is_clean(root) {
        Some(SquashSelectionIssue::CleanWorktreeRequired)
    } else {
        let mut issue = None;
        for (index, oid) in resolved.iter().enumerate() {
            let parents = commit_parent_oids(root, oid)?;
            if parents.len() > 1 {
                issue = Some(SquashSelectionIssue::MergeCommitUnsupported);
                break;
            }
            if let Some(next_oid) = resolved.get(index + 1)
                && parents.first() != Some(next_oid)
            {
                issue = Some(SquashSelectionIssue::ContiguousRangeRequired);
                break;
            }
        }
        issue
    };

    Ok(SquashSelection {
        oids: resolved,
        issue,
    })
}

fn squash_selection_disabled_reason(
    root: &Path,
    oids: &[String],
) -> Result<Option<&'static str>, CoreError> {
    Ok(inspect_squash_selection(root, oids)?
        .issue
        .map(SquashSelectionIssue::disabled_key))
}

fn squash_plan(root: &Path, request: &CommandRequest) -> Result<SquashPlan, CoreError> {
    let oids = request
        .oids
        .as_deref()
        .ok_or_else(|| CoreError::new("error.missingArgument").argument("name", "oids"))?;
    let message = required(request.message.as_deref(), "message")?;
    let selection = inspect_squash_selection(root, oids)?;
    if let Some(issue) = selection.issue {
        return Err(CoreError::new(issue.error_key()));
    }

    let head_oid = selection.oids[0].clone();
    let oldest_oid = selection.oids[selection.oids.len() - 1].clone();
    let mut arguments = BTreeMap::new();
    arguments.insert("count".to_string(), selection.oids.len().to_string());
    arguments.insert("first".to_string(), short_oid(&head_oid));
    arguments.insert("last".to_string(), short_oid(&oldest_oid));
    arguments.insert("message".to_string(), message.to_string());
    let reset_args = vec!["reset".to_string(), "--soft".to_string(), oldest_oid];
    let commit_args = vec![
        "commit".to_string(),
        "--amend".to_string(),
        "--allow-empty".to_string(),
        "-m".to_string(),
        message.to_string(),
    ];
    let published = selection.oids.iter().any(|oid| is_published(root, oid));

    Ok(SquashPlan {
        arguments,
        reset_args,
        commit_args,
        head_oid,
        published,
    })
}

fn resolve_ref_oid(root: &Path, reference: &str) -> Result<String, CoreError> {
    try_git(
        root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "--quiet".to_string(),
            reference.to_string(),
        ],
    )
    .ok_or_else(|| CoreError::new("error.referenceNotFound").argument("name", reference))
}

fn find_worktree(root: &Path, path: &str) -> Result<WorktreeSummary, CoreError> {
    let requested = PathBuf::from(path);
    let canonical_requested = requested
        .canonicalize()
        .unwrap_or_else(|_| requested.clone());
    load_worktrees(root)?
        .into_iter()
        .find(|worktree| {
            if worktree.path == path {
                return true;
            }
            let candidate = PathBuf::from(&worktree.path);
            candidate
                .canonicalize()
                .unwrap_or(candidate)
                .eq(&canonical_requested)
        })
        .ok_or_else(|| CoreError::new("error.worktreeNotFound").argument("path", path))
}

fn worktree_removal_issue(worktree: &WorktreeSummary) -> Option<&'static str> {
    if worktree.is_current {
        Some("disabled.currentWorktree")
    } else if worktree.is_locked {
        Some("disabled.lockedWorktree")
    } else if worktree.is_prunable {
        Some("disabled.prunableWorktree")
    } else if !is_clean(Path::new(&worktree.path)) {
        Some("disabled.dirtyWorktree")
    } else {
        None
    }
}

fn worktree_delete_disabled_reason(
    root: &Path,
    path: &str,
) -> Result<Option<&'static str>, CoreError> {
    Ok(worktree_removal_issue(&find_worktree(root, path)?))
}

fn worktree_deletion_plan(root: &Path, path: &str) -> Result<DeletionPlan, CoreError> {
    let worktree = find_worktree(root, path)?;
    if let Some(issue) = worktree_removal_issue(&worktree) {
        let error_key = match issue {
            "disabled.currentWorktree" => "error.currentWorktree",
            "disabled.lockedWorktree" => "error.lockedWorktree",
            "disabled.prunableWorktree" => "error.prunableWorktree",
            _ => "error.dirtyWorktree",
        };
        return Err(CoreError::new(error_key).argument("path", &worktree.path));
    }
    let recovery_oid = worktree
        .head_oid
        .ok_or_else(|| CoreError::new("error.worktreeHeadMissing").argument("path", path))?;
    let mut arguments = BTreeMap::new();
    arguments.insert("path".to_string(), worktree.path.clone());
    if let Some(branch) = worktree.branch {
        arguments.insert("branch".to_string(), branch);
    }
    Ok(DeletionPlan {
        arguments,
        command_args: vec![
            "worktree".to_string(),
            "remove".to_string(),
            "--".to_string(),
            worktree.path,
        ],
        recovery_oid,
    })
}

fn normalized_local_branch_name(root: &Path, name: &str) -> Result<(String, String), CoreError> {
    let full_name = if name.starts_with("refs/heads/") {
        name.to_string()
    } else {
        format!("refs/heads/{name}")
    };
    if !git_succeeds(root, &["check-ref-format".to_string(), full_name.clone()]) {
        return Err(CoreError::new("error.invalidBranchName").argument("name", name));
    }
    let short_name = full_name
        .strip_prefix("refs/heads/")
        .unwrap_or(&full_name)
        .to_string();
    Ok((full_name, short_name))
}

fn branch_rebase_worktree(
    root: &Path,
    branch: &str,
    requested_worktree: Option<&Path>,
) -> Result<Option<PathBuf>, CoreError> {
    if let Some(requested_worktree) = requested_worktree {
        let requested_path = requested_worktree.to_string_lossy();
        let worktree = find_worktree(root, &requested_path)?;
        if worktree.branch.as_deref() != Some(branch) {
            return Err(CoreError::new("error.worktreeBranchChanged")
                .argument("branch", branch)
                .argument("path", worktree.path));
        }
        return Ok(Some(PathBuf::from(worktree.path)));
    }

    Ok(load_worktrees(root)?
        .into_iter()
        .find(|worktree| worktree.branch.as_deref() == Some(branch))
        .map(|worktree| PathBuf::from(worktree.path)))
}

fn inspect_rebase_upstream(
    root: &Path,
    name: &str,
    requested_worktree: Option<&Path>,
) -> Result<RebaseUpstreamState, CoreError> {
    let (full_name, branch) = normalized_local_branch_name(root, name)?;
    let head_oid = resolve_ref_oid(root, &full_name)?;
    let upstream = reference_upstream(root, &full_name);
    let (ahead, behind) = reference_ahead_behind(root, &full_name, upstream.as_deref());
    let worktree_path = branch_rebase_worktree(root, &branch, requested_worktree)?;
    let tracked_state_is_clean = worktree_path.as_deref().is_none_or(is_clean_for_rebase);
    Ok(RebaseUpstreamState {
        branch,
        upstream,
        ahead,
        behind,
        head_oid,
        worktree_path,
        tracked_state_is_clean,
    })
}

fn rebase_upstream_plan(
    root: &Path,
    name: &str,
    requested_worktree: Option<&Path>,
) -> Result<RebaseUpstreamPlan, CoreError> {
    let state = inspect_rebase_upstream(root, name, requested_worktree)?;
    let upstream = state
        .upstream
        .ok_or_else(|| CoreError::new("error.noUpstream"))?;
    if state.behind == 0 {
        return Err(CoreError::new("error.branchNotBehind").argument("branch", state.branch));
    }
    if !state.tracked_state_is_clean {
        return Err(CoreError::new("error.cleanWorktreeRequired"));
    }

    let mut arguments = BTreeMap::new();
    arguments.insert("branch".to_string(), state.branch.clone());
    arguments.insert("upstream".to_string(), upstream.clone());
    arguments.insert("ahead".to_string(), state.ahead.to_string());
    arguments.insert("behind".to_string(), state.behind.to_string());
    Ok(RebaseUpstreamPlan {
        branch: state.branch.clone(),
        full_branch_name: format!("refs/heads/{}", state.branch),
        upstream: upstream.clone(),
        arguments,
        command_args: vec![
            "-c".to_string(),
            "rebase.updateRefs=false".to_string(),
            "rebase".to_string(),
            upstream,
        ],
        head_oid: state.head_oid,
        worktree_path: state.worktree_path,
    })
}

fn prepare_rebase_worktree(
    root: &Path,
    plan: &RebaseUpstreamPlan,
) -> Result<RebaseExecutionWorktree, CoreError> {
    if let Some(path) = plan.worktree_path.as_ref() {
        return Ok(RebaseExecutionWorktree {
            path: path.clone(),
            temporary: false,
        });
    }

    let timestamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    for attempt in 0..10 {
        let path = env::temp_dir().join(format!(
            "gitdeck-rebase-{}-{timestamp}-{attempt}",
            std::process::id()
        ));
        if path.exists() {
            continue;
        }
        let worktree = RebaseExecutionWorktree {
            path,
            temporary: true,
        };
        if let Err(error) = run_git(
            root,
            &[
                "worktree".to_string(),
                "add".to_string(),
                "--quiet".to_string(),
                "--".to_string(),
                worktree.path.to_string_lossy().into_owned(),
                plan.branch.clone(),
            ],
        ) {
            if let Err(cleanup_error) = cleanup_rebase_worktree(root, &worktree) {
                return Err(CoreError::new("error.temporaryWorktreeCleanupFailed")
                    .argument("path", worktree.path.to_string_lossy())
                    .details(
                        [error_diagnostic(&error), error_diagnostic(&cleanup_error)]
                            .into_iter()
                            .filter(|details| !details.is_empty())
                            .collect::<Vec<_>>()
                            .join("\n\n"),
                    ));
            }
            return Err(error);
        }
        return Ok(worktree);
    }

    Err(CoreError::new("error.temporaryWorktreeUnavailable"))
}

fn cleanup_rebase_worktree(
    root: &Path,
    worktree: &RebaseExecutionWorktree,
) -> Result<(), CoreError> {
    if !worktree.temporary {
        return Ok(());
    }
    let registered = load_worktrees(root)?.into_iter().any(|candidate| {
        let candidate_path = PathBuf::from(candidate.path);
        candidate_path.canonicalize().unwrap_or(candidate_path)
            == worktree
                .path
                .canonicalize()
                .unwrap_or_else(|_| worktree.path.clone())
    });
    if !registered && !worktree.path.exists() {
        return Ok(());
    }
    if !registered {
        return Err(CoreError::new("error.temporaryWorktreeCleanupFailed")
            .argument("path", worktree.path.to_string_lossy()));
    }
    run_git(
        root,
        &[
            "worktree".to_string(),
            "remove".to_string(),
            "--force".to_string(),
            "--".to_string(),
            worktree.path.to_string_lossy().into_owned(),
        ],
    )?;
    Ok(())
}

fn rebase_in_progress(root: &Path) -> bool {
    ["rebase-merge", "rebase-apply"].into_iter().any(|name| {
        try_git(
            root,
            &[
                "rev-parse".to_string(),
                "--git-path".to_string(),
                name.to_string(),
            ],
        )
        .filter(|path| !path.is_empty())
        .is_some_and(|path| {
            let path = PathBuf::from(path);
            if path.is_absolute() {
                path.exists()
            } else {
                root.join(path).exists()
            }
        })
    })
}

fn rebase_is_restored(
    repository_root: &Path,
    worktree_root: &Path,
    plan: &RebaseUpstreamPlan,
) -> bool {
    let branch_oid = try_git(
        repository_root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            plan.full_branch_name.clone(),
        ],
    );
    let head_oid = try_git(
        worktree_root,
        &[
            "rev-parse".to_string(),
            "--verify".to_string(),
            "HEAD".to_string(),
        ],
    );
    let current_branch = try_git(
        worktree_root,
        &[
            "symbolic-ref".to_string(),
            "--quiet".to_string(),
            "--short".to_string(),
            "HEAD".to_string(),
        ],
    );
    branch_oid.as_deref() == Some(plan.head_oid.as_str())
        && head_oid.as_deref() == Some(plan.head_oid.as_str())
        && current_branch.as_deref() == Some(plan.branch.as_str())
        && !rebase_in_progress(worktree_root)
}

fn error_diagnostic(error: &CoreError) -> String {
    [
        error.arguments.get("command").map(String::as_str),
        Some(error.details.as_str()),
    ]
    .into_iter()
    .flatten()
    .filter(|value| !value.trim().is_empty())
    .collect::<Vec<_>>()
    .join("\n")
}

fn rollback_rebase(
    repository_root: &Path,
    worktree: &RebaseExecutionWorktree,
    plan: &RebaseUpstreamPlan,
) -> Result<(), CoreError> {
    let mut diagnostics = Vec::new();
    if let Err(error) = run_git(
        &worktree.path,
        &["rebase".to_string(), "--abort".to_string()],
    ) {
        diagnostics.push(error_diagnostic(&error));
    }
    if rebase_is_restored(repository_root, &worktree.path, plan) {
        return Ok(());
    }

    if let Err(error) = run_git(
        &worktree.path,
        &["rebase".to_string(), "--quit".to_string()],
    ) {
        diagnostics.push(error_diagnostic(&error));
    }
    if let Err(error) = run_git(
        &worktree.path,
        &[
            "reset".to_string(),
            "--hard".to_string(),
            plan.head_oid.clone(),
        ],
    ) {
        diagnostics.push(error_diagnostic(&error));
    }
    if rebase_is_restored(repository_root, &worktree.path, plan) {
        return Ok(());
    }

    if worktree.temporary {
        let current_oid = resolve_ref_oid(repository_root, &plan.full_branch_name)?;
        if let Err(error) = run_git(
            repository_root,
            &[
                "update-ref".to_string(),
                plan.full_branch_name.clone(),
                plan.head_oid.clone(),
                current_oid,
            ],
        ) {
            diagnostics.push(error_diagnostic(&error));
        }
        if resolve_ref_oid(repository_root, &plan.full_branch_name)? == plan.head_oid {
            return Ok(());
        }
    }

    Err(CoreError::new("error.rebaseRollbackFailed").details(
        diagnostics
            .into_iter()
            .filter(|details| !details.is_empty())
            .collect::<Vec<_>>()
            .join("\n\n"),
    ))
}

fn rebase_transaction_error(
    plan: &RebaseUpstreamPlan,
    recovery_ref: &str,
    operation_error: CoreError,
    rollback_result: Result<(), CoreError>,
    cleanup_result: Result<(), CoreError>,
) -> CoreError {
    let rollback_error = rollback_result.err();
    let cleanup_error = cleanup_result.err();
    let details = [
        Some(&operation_error),
        rollback_error.as_ref(),
        cleanup_error.as_ref(),
    ]
    .into_iter()
    .flatten()
    .map(error_diagnostic)
    .filter(|details| !details.is_empty())
    .collect::<Vec<_>>()
    .join("\n\n");
    let key = if rollback_error.is_none() && cleanup_error.is_none() {
        "error.rebaseRolledBack"
    } else {
        "error.rebaseRollbackFailed"
    };
    CoreError::new(key)
        .argument("branch", &plan.branch)
        .argument("upstream", &plan.upstream)
        .argument("recovery", recovery_ref)
        .details(details)
}

fn execute_rebase_upstream_plan(
    root: &Path,
    plan: &RebaseUpstreamPlan,
) -> Result<(GitOutput, String), CoreError> {
    let worktree = prepare_rebase_worktree(root, plan)?;
    let refreshed = rebase_upstream_plan(root, &plan.branch, Some(&worktree.path));
    let refreshed = match refreshed {
        Ok(refreshed)
            if refreshed.head_oid == plan.head_oid && refreshed.upstream == plan.upstream =>
        {
            refreshed
        }
        Ok(_) => {
            cleanup_rebase_worktree(root, &worktree)?;
            return Err(CoreError::new("error.rebaseStateChanged")
                .argument("branch", &plan.branch)
                .argument("upstream", &plan.upstream));
        }
        Err(error) => {
            let cleanup_result = cleanup_rebase_worktree(root, &worktree);
            if let Err(cleanup_error) = cleanup_result {
                return Err(CoreError::new("error.temporaryWorktreeCleanupFailed")
                    .argument("path", worktree.path.to_string_lossy())
                    .details(
                        [error_diagnostic(&error), error_diagnostic(&cleanup_error)]
                            .into_iter()
                            .filter(|details| !details.is_empty())
                            .collect::<Vec<_>>()
                            .join("\n\n"),
                    ));
            }
            return Err(error);
        }
    };
    let recovery_ref = match create_recovery_ref(root, &refreshed.head_oid) {
        Ok(recovery_ref) => recovery_ref,
        Err(error) => {
            let cleanup_result = cleanup_rebase_worktree(root, &worktree);
            if let Err(cleanup_error) = cleanup_result {
                return Err(CoreError::new("error.temporaryWorktreeCleanupFailed")
                    .argument("path", worktree.path.to_string_lossy())
                    .details(
                        [error_diagnostic(&error), error_diagnostic(&cleanup_error)]
                            .into_iter()
                            .filter(|details| !details.is_empty())
                            .collect::<Vec<_>>()
                            .join("\n\n"),
                    ));
            }
            return Err(error);
        }
    };

    match run_git(&worktree.path, &refreshed.command_args) {
        Ok(output) => match cleanup_rebase_worktree(root, &worktree) {
            Ok(()) => Ok((output, recovery_ref)),
            Err(operation_error) => {
                let rollback_result = rollback_rebase(root, &worktree, &refreshed);
                let cleanup_result = cleanup_rebase_worktree(root, &worktree);
                Err(rebase_transaction_error(
                    &refreshed,
                    &recovery_ref,
                    operation_error,
                    rollback_result,
                    cleanup_result,
                ))
            }
        },
        Err(operation_error) => {
            let rollback_result = rollback_rebase(root, &worktree, &refreshed);
            let cleanup_result = cleanup_rebase_worktree(root, &worktree);
            Err(rebase_transaction_error(
                &refreshed,
                &recovery_ref,
                operation_error,
                rollback_result,
                cleanup_result,
            ))
        }
    }
}

fn remote_upstream(root: &Path, full_branch_name: &str) -> Result<RemoteUpstream, CoreError> {
    let format = "%(upstream)%00%(upstream:short)%00%(upstream:remotename)%00%(upstream:remoteref)";
    let output = run_git(
        root,
        &[
            "for-each-ref".to_string(),
            format!("--format={format}"),
            full_branch_name.to_string(),
        ],
    )?
    .stdout;
    let fields = output
        .lines()
        .next()
        .map(|line| line.split('\0').collect::<Vec<_>>())
        .filter(|fields| fields.len() >= 4 && !fields[0].is_empty())
        .ok_or_else(|| CoreError::new("error.noUpstream"))?;

    let upstream = fields[0];
    let short_name = fields[1];
    let remote = fields[2];
    let remote_ref = fields[3];
    if remote.is_empty()
        || remote == "."
        || !upstream.starts_with("refs/remotes/")
        || !remote_ref.starts_with("refs/heads/")
        || !git_succeeds(
            root,
            &["check-ref-format".to_string(), upstream.to_string()],
        )
        || !git_succeeds(
            root,
            &["check-ref-format".to_string(), remote_ref.to_string()],
        )
    {
        return Err(CoreError::new("error.upstreamNotRemote").argument("upstream", short_name));
    }
    let remotes = run_git(root, &["remote".to_string()])?.stdout;
    if !remotes.lines().any(|candidate| candidate == remote) {
        return Err(CoreError::new("error.remoteNotFound").argument("name", remote));
    }

    Ok(RemoteUpstream {
        full_name: upstream.to_string(),
        short_name: short_name.to_string(),
        remote: remote.to_string(),
        remote_ref: remote_ref.to_string(),
    })
}

fn fetch_rebase_upstream_plan(root: &Path) -> Result<FetchRebaseUpstreamPlan, CoreError> {
    let branch = try_git(
        root,
        &[
            "symbolic-ref".to_string(),
            "--quiet".to_string(),
            "--short".to_string(),
            "HEAD".to_string(),
        ],
    )
    .filter(|value| !value.is_empty())
    .ok_or_else(|| CoreError::new("error.currentBranchRequired"))?;
    let (full_branch_name, _) = normalized_local_branch_name(root, &branch)?;
    let state = inspect_rebase_upstream(root, &full_branch_name, Some(root))?;
    if !state.tracked_state_is_clean {
        return Err(CoreError::new("error.cleanWorktreeRequired"));
    }
    let upstream = remote_upstream(root, &full_branch_name)?;

    let mut arguments = BTreeMap::new();
    arguments.insert("branch".to_string(), state.branch.clone());
    arguments.insert("upstream".to_string(), upstream.short_name.clone());
    arguments.insert("remote".to_string(), upstream.remote.clone());
    arguments.insert("ahead".to_string(), state.ahead.to_string());
    arguments.insert("behind".to_string(), state.behind.to_string());

    Ok(FetchRebaseUpstreamPlan {
        branch: state.branch,
        upstream: upstream.full_name.clone(),
        remote: upstream.remote.clone(),
        remote_ref: upstream.remote_ref.clone(),
        arguments,
        fetch_args: vec![
            "fetch".to_string(),
            "--no-tags".to_string(),
            "--prune".to_string(),
            "--".to_string(),
            upstream.remote,
            format!("+{}:{}", upstream.remote_ref, upstream.full_name),
        ],
        rebase_args: vec!["rebase".to_string(), upstream.full_name],
        head_oid: state.head_oid,
        behind: state.behind,
    })
}

fn local_branch_deletion_issue(root: &Path, name: &str) -> Result<Option<&'static str>, CoreError> {
    let (_, short_name) = normalized_local_branch_name(root, name)?;
    let current_branch = try_git(
        root,
        &[
            "symbolic-ref".to_string(),
            "--quiet".to_string(),
            "--short".to_string(),
            "HEAD".to_string(),
        ],
    );
    if current_branch.as_deref() == Some(short_name.as_str()) {
        return Ok(Some("disabled.currentBranch"));
    }
    if load_worktrees(root)?
        .iter()
        .any(|worktree| worktree.branch.as_deref() == Some(short_name.as_str()))
    {
        return Ok(Some("disabled.branchCheckedOutInWorktree"));
    }
    Ok(None)
}

fn local_branch_deletion_plan(root: &Path, name: &str) -> Result<DeletionPlan, CoreError> {
    let (full_name, short_name) = normalized_local_branch_name(root, name)?;
    let recovery_oid = resolve_ref_oid(root, &full_name)?;
    if let Some(issue) = local_branch_deletion_issue(root, &full_name)? {
        let error_key = if issue == "disabled.currentBranch" {
            "error.currentBranch"
        } else {
            "error.branchCheckedOutInWorktree"
        };
        return Err(CoreError::new(error_key).argument("name", short_name));
    }
    let mut arguments = BTreeMap::new();
    arguments.insert("name".to_string(), short_name.clone());
    Ok(DeletionPlan {
        arguments,
        command_args: vec![
            "branch".to_string(),
            "--delete".to_string(),
            "--".to_string(),
            short_name,
        ],
        recovery_oid,
    })
}

fn tag_deletion_plan(root: &Path, name: &str) -> Result<DeletionPlan, CoreError> {
    let full_name = if name.starts_with("refs/tags/") {
        name.to_string()
    } else {
        format!("refs/tags/{name}")
    };
    if !git_succeeds(root, &["check-ref-format".to_string(), full_name.clone()]) {
        return Err(CoreError::new("error.invalidTagName").argument("name", name));
    }
    let recovery_oid = resolve_ref_oid(root, &full_name)?;
    let short_name = full_name
        .strip_prefix("refs/tags/")
        .unwrap_or(&full_name)
        .to_string();
    let mut arguments = BTreeMap::new();
    arguments.insert("name".to_string(), short_name.clone());
    Ok(DeletionPlan {
        arguments,
        command_args: vec![
            "tag".to_string(),
            "--delete".to_string(),
            "--".to_string(),
            short_name,
        ],
        recovery_oid,
    })
}

fn remote_branch_deletion_plan(root: &Path, name: &str) -> Result<DeletionPlan, CoreError> {
    let full_name = name
        .strip_prefix("refs/remotes/")
        .map(|_| name)
        .ok_or_else(|| CoreError::new("error.invalidRemoteBranch").argument("name", name))?;
    let recovery_oid = resolve_ref_oid(root, full_name)?;
    let short_name = full_name.strip_prefix("refs/remotes/").unwrap_or(full_name);
    let remotes = run_git(root, &["remote".to_string()])?.stdout;
    let remote = remotes
        .lines()
        .filter(|remote| short_name.starts_with(&format!("{remote}/")))
        .max_by_key(|remote| remote.len())
        .ok_or_else(|| CoreError::new("error.remoteNotFound").argument("name", short_name))?;
    let branch = short_name
        .strip_prefix(&format!("{remote}/"))
        .filter(|branch| !branch.is_empty() && *branch != "HEAD")
        .ok_or_else(|| CoreError::new("error.remoteHead"))?;
    let remote_ref = format!("refs/heads/{branch}");
    if !git_succeeds(root, &["check-ref-format".to_string(), remote_ref.clone()]) {
        return Err(CoreError::new("error.invalidRemoteBranch").argument("name", short_name));
    }

    let mut arguments = BTreeMap::new();
    arguments.insert("remote".to_string(), remote.to_string());
    arguments.insert("branch".to_string(), branch.to_string());
    Ok(DeletionPlan {
        arguments,
        command_args: vec![
            "push".to_string(),
            format!("--force-with-lease={remote_ref}:{recovery_oid}"),
            "--delete".to_string(),
            "--".to_string(),
            remote.to_string(),
            branch.to_string(),
        ],
        recovery_oid,
    })
}

fn deletion_plan(root: &Path, request: &CommandRequest) -> Result<DeletionPlan, CoreError> {
    let name = match request.command.as_str() {
        "deleteWorktree" => required(request.path.as_deref(), "path")?,
        "deleteLocalBranch" | "deleteTag" | "deleteRemoteBranch" => {
            required(request.name.as_deref(), "name")?
        }
        _ => {
            return Err(
                CoreError::new("error.unsupportedCommand").argument("command", &request.command)
            );
        }
    };
    match request.command.as_str() {
        "deleteWorktree" => worktree_deletion_plan(root, name),
        "deleteLocalBranch" => local_branch_deletion_plan(root, name),
        "deleteTag" => tag_deletion_plan(root, name),
        "deleteRemoteBranch" => remote_branch_deletion_plan(root, name),
        _ => unreachable!(),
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
            let selected_oids = context
                .oids
                .filter(|oids| !oids.is_empty())
                .or_else(|| context.oid.map(|oid| vec![oid]))
                .ok_or_else(|| CoreError::new("error.missingArgument").argument("name", "oids"))?;
            for oid in &selected_oids {
                validate_oid(&root, oid)?;
            }

            if selected_oids.len() > 1 {
                let disabled_reason = squash_selection_disabled_reason(&root, &selected_oids)?;
                commands.push(descriptor(
                    "squashSelected",
                    "rewrite",
                    "destructive",
                    disabled_reason.is_none(),
                    disabled_reason,
                ));
                return Ok(commands);
            }

            let oid = &selected_oids[0];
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
        }
        "branch" => {
            let reference_kind = context.reference_kind.as_deref().unwrap_or_default();
            let is_current = context.is_current.unwrap_or(false);
            if reference_kind == "local" {
                let ref_name = context.ref_name.as_deref().ok_or_else(|| {
                    CoreError::new("error.missingArgument").argument("name", "refName")
                })?;
                let delete_disabled_reason = local_branch_deletion_issue(&root, ref_name)?;
                let rebase_state = inspect_rebase_upstream(&root, ref_name, None)?;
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
                    "rebaseUpstream",
                    "sync",
                    "destructive",
                    rebase_state.disabled_reason().is_none(),
                    rebase_state.disabled_reason(),
                ));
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
                commands.push(descriptor(
                    "deleteLocalBranch",
                    "delete",
                    "destructive",
                    delete_disabled_reason.is_none(),
                    delete_disabled_reason,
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
                commands.push(descriptor(
                    "deleteRemoteBranch",
                    "delete",
                    "destructive",
                    !is_remote_head,
                    is_remote_head.then_some("disabled.remoteHead"),
                ));
            }
        }
        "tag" => {
            let name = context.ref_name.as_deref().ok_or_else(|| {
                CoreError::new("error.missingArgument").argument("name", "refName")
            })?;
            resolve_ref_oid(&root, name)?;
            commands.push(descriptor("deleteTag", "delete", "destructive", true, None));
        }
        "worktree" => {
            let path = context
                .path
                .as_deref()
                .ok_or_else(|| CoreError::new("error.missingArgument").argument("name", "path"))?;
            let worktree = find_worktree(&root, path)?;
            let disabled_reason = worktree_delete_disabled_reason(&root, path)?;
            commands.push(descriptor("openWorktree", "inspect", "normal", true, None));
            let rebase_disabled_reason = if let Some(branch) = worktree.branch.as_deref() {
                inspect_rebase_upstream(&root, branch, Some(Path::new(path)))?.disabled_reason()
            } else {
                Some("disabled.worktreeBranchRequired")
            };
            commands.push(descriptor(
                "rebaseUpstream",
                "sync",
                "destructive",
                rebase_disabled_reason.is_none(),
                rebase_disabled_reason,
            ));
            commands.push(descriptor(
                "deleteWorktree",
                "delete",
                "destructive",
                disabled_reason.is_none(),
                disabled_reason,
            ));
        }
        _ => {}
    }

    Ok(commands)
}

fn command_metadata(id: &str) -> Result<CommandDescriptor, CoreError> {
    let (group, risk) = match id {
        "openWorktree" => ("inspect", "normal"),
        "cherryPick" | "revert" => ("apply", "caution"),
        "createBranch"
        | "createWorktree"
        | "createWorktreeForBranch"
        | "switchBranch"
        | "setUpstream"
        | "trackRemoteBranch"
        | "fetch" => ("branch", "normal"),
        "push" => ("sync", "caution"),
        "rebaseUpstream"
        | "fetchRebaseUpstream"
        | "forcePushWithLease"
        | "removeLatestKeepChanges"
        | "squashSelected" => ("rewrite", "destructive"),
        "deleteWorktree" | "deleteLocalBranch" | "deleteTag" | "deleteRemoteBranch" => {
            ("delete", "destructive")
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
    let mut confirmation_count = 0;

    match request.command.as_str() {
        "fetch" => {
            let mut args = vec!["fetch".to_string(), "--prune".to_string()];
            if let Some(remote) = request.remote.as_deref().filter(|value| !value.is_empty()) {
                args.push(remote.to_string());
                arguments.insert("remote".to_string(), remote.to_string());
            }
            command_lines.push(display_git_command(&root, &args));
        }
        "fetchRebaseUpstream" => {
            let plan = fetch_rebase_upstream_plan(&root)?;
            command_lines.push(display_git_command(&root, &plan.fetch_args));
            command_lines.push(display_git_command(&root, &plan.rebase_args));
            warnings.push(localized_message(
                "warning.fetchRebaseState",
                [
                    (
                        "ahead",
                        plan.arguments.get("ahead").cloned().unwrap_or_default(),
                    ),
                    (
                        "behind",
                        plan.arguments.get("behind").cloned().unwrap_or_default(),
                    ),
                ],
            ));
            arguments = plan.arguments;
            confirmation_count = 1;
        }
        "rebaseUpstream" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            let plan = rebase_upstream_plan(&root, branch, request.path.as_deref().map(Path::new))?;
            let execution_root = plan
                .worktree_path
                .as_deref()
                .unwrap_or_else(|| Path::new("<temporary-worktree>"));
            if plan.worktree_path.is_none() {
                command_lines.push(display_git_command(
                    &root,
                    &[
                        "worktree".to_string(),
                        "add".to_string(),
                        "--quiet".to_string(),
                        "--".to_string(),
                        execution_root.to_string_lossy().into_owned(),
                        plan.branch.clone(),
                    ],
                ));
            }
            command_lines.push(display_git_command(execution_root, &plan.command_args));
            if plan.worktree_path.is_none() {
                command_lines.push(display_git_command(
                    &root,
                    &[
                        "worktree".to_string(),
                        "remove".to_string(),
                        "--force".to_string(),
                        "--".to_string(),
                        execution_root.to_string_lossy().into_owned(),
                    ],
                ));
            }
            warnings.push(localized_message(
                "warning.rebaseState",
                [
                    (
                        "ahead",
                        plan.arguments.get("ahead").cloned().unwrap_or_default(),
                    ),
                    (
                        "behind",
                        plan.arguments.get("behind").cloned().unwrap_or_default(),
                    ),
                ],
            ));
            arguments = plan.arguments;
            confirmation_count = 1;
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
            confirmation_count = 1;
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
            confirmation_count = 1;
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
            confirmation_count = 1;
        }
        "squashSelected" => {
            let plan = squash_plan(&root, request)?;
            command_lines.push(display_git_command(&root, &plan.reset_args));
            command_lines.push(display_git_command(&root, &plan.commit_args));
            if plan.published {
                warnings.push(localized_message("warning.publishedRewrite", []));
            }
            arguments = plan.arguments;
            confirmation_count = 1;
        }
        "deleteWorktree" | "deleteLocalBranch" | "deleteTag" | "deleteRemoteBranch" => {
            let plan = deletion_plan(&root, request)?;
            command_lines.push(display_git_command(&root, &plan.command_args));
            arguments = plan.arguments;
            confirmation_count = 2;
        }
        "openWorktree" => {}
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
        confirmation_count,
        arguments,
        command_lines,
        warnings,
    })
}

fn execute_command(path: &str, request: &CommandRequest) -> Result<OperationResult, CoreError> {
    let root = repository_root(path)?;
    let mut arguments = BTreeMap::new();
    let mut recovery_ref = None;
    let mut summary_key = format!("result.{}", request.command);

    let output = match request.command.as_str() {
        "fetch" => {
            let mut args = vec!["fetch".to_string(), "--prune".to_string()];
            if let Some(remote) = request.remote.as_deref().filter(|value| !value.is_empty()) {
                args.push(remote.to_string());
                arguments.insert("remote".to_string(), remote.to_string());
            }
            run_git(&root, &args)?
        }
        "fetchRebaseUpstream" => {
            let initial = fetch_rebase_upstream_plan(&root)?;
            let fetch_output = run_git(&root, &initial.fetch_args)?;
            let refreshed = fetch_rebase_upstream_plan(&root)?;
            if refreshed.branch != initial.branch
                || refreshed.upstream != initial.upstream
                || refreshed.remote != initial.remote
                || refreshed.remote_ref != initial.remote_ref
                || refreshed.head_oid != initial.head_oid
            {
                return Err(CoreError::new("error.fetchRebaseStateChanged")
                    .argument("branch", initial.branch)
                    .argument(
                        "upstream",
                        initial
                            .arguments
                            .get("upstream")
                            .cloned()
                            .unwrap_or_default(),
                    ));
            }
            arguments = refreshed.arguments;
            if refreshed.behind == 0 {
                summary_key = "result.fetchRebaseUpstreamUpToDate".to_string();
                fetch_output
            } else {
                let backup = create_recovery_ref(&root, &refreshed.head_oid)?;
                recovery_ref = Some(backup.clone());
                arguments.insert("recovery".to_string(), backup.clone());
                let rebase_output =
                    run_git(&root, &refreshed.rebase_args).map_err(|mut error| {
                        error.details = format!("{}\nRecovery ref: {backup}", error.details);
                        error
                    })?;
                GitOutput {
                    stdout: [fetch_output.stdout.trim(), rebase_output.stdout.trim()]
                        .into_iter()
                        .filter(|value| !value.is_empty())
                        .collect::<Vec<_>>()
                        .join("\n"),
                    stderr: [fetch_output.stderr.trim(), rebase_output.stderr.trim()]
                        .into_iter()
                        .filter(|value| !value.is_empty())
                        .collect::<Vec<_>>()
                        .join("\n"),
                }
            }
        }
        "rebaseUpstream" => {
            let branch = required(request.branch.as_deref(), "branch")?;
            let plan = rebase_upstream_plan(&root, branch, request.path.as_deref().map(Path::new))?;
            let (output, backup) = execute_rebase_upstream_plan(&root, &plan)?;
            recovery_ref = Some(backup.clone());
            arguments = plan.arguments;
            arguments.insert("recovery".to_string(), backup);
            output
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
        "squashSelected" => {
            let plan = squash_plan(&root, request)?;
            let backup = create_recovery_ref(&root, &plan.head_oid)?;
            recovery_ref = Some(backup.clone());
            arguments = plan.arguments;
            arguments.insert("recovery".to_string(), backup.clone());
            run_git(&root, &plan.reset_args)?;
            run_git(&root, &plan.commit_args).map_err(|mut error| {
                error.details = format!("{}\nRecovery ref: {backup}", error.details);
                error
            })?
        }
        "deleteWorktree" | "deleteLocalBranch" | "deleteTag" | "deleteRemoteBranch" => {
            let plan = deletion_plan(&root, request)?;
            let backup = create_recovery_ref(&root, &plan.recovery_oid)?;
            recovery_ref = Some(backup.clone());
            arguments = plan.arguments;
            arguments.insert("recovery".to_string(), backup.clone());
            run_git(&root, &plan.command_args).map_err(|mut error| {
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
        summary_key,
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

fn is_clean_for_rebase(root: &Path) -> bool {
    try_git(
        root,
        &[
            "status".to_string(),
            "--porcelain=v1".to_string(),
            "-z".to_string(),
            "--untracked-files=no".to_string(),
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
/// A `commit_limit` of zero omits commits while retaining repository status data.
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
/// Returns commit metadata for `oid` in the repository at `path`.
///
/// # Safety
///
/// `path` and `oid` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_commit_metadata(
    path: *const c_char,
    oid: *const c_char,
) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let oid = unsafe { string_argument(oid, "oid") }?;
        commit_metadata(&path, &oid)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns changed files and counts for `oid` in the repository at `path`.
///
/// # Safety
///
/// `path` and `oid` must point to valid, NUL-terminated UTF-8 strings.
pub unsafe extern "C" fn gr_commit_changes(path: *const c_char, oid: *const c_char) -> *mut c_char {
    let result = (|| {
        let path = unsafe { string_argument(path, "path") }?;
        let oid = unsafe { string_argument(oid, "oid") }?;
        commit_changes(&path, &oid)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Returns the Git identity stored in the requested configuration scope.
///
/// # Safety
///
/// `query_json` must point to a valid, NUL-terminated UTF-8 JSON string.
pub unsafe extern "C" fn gr_git_identity(query_json: *const c_char) -> *mut c_char {
    let result = (|| {
        let query_json = unsafe { string_argument(query_json, "query") }?;
        let query: GitIdentityQuery = serde_json::from_str(&query_json)?;
        git_identity(&query)
    })();
    api_json(result)
}

#[unsafe(no_mangle)]
/// Updates `user.name` and `user.email` in the requested configuration scope.
///
/// # Safety
///
/// `update_json` must point to a valid, NUL-terminated UTF-8 JSON string.
pub unsafe extern "C" fn gr_set_git_identity(update_json: *const c_char) -> *mut c_char {
    let result = (|| {
        let update_json = unsafe { string_argument(update_json, "update") }?;
        let update: GitIdentityUpdate = serde_json::from_str(&update_json)?;
        set_git_identity(&update)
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
