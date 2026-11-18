#ifndef GITDECK_CORE_H
#define GITDECK_CORE_H

#include <stdint.h>

char *gr_discover_repository(const char *path);
char *gr_repository_snapshot(const char *path, uint32_t commit_limit);
char *gr_commit_history(const char *path, const char *revision, uint32_t commit_limit);
// Each returned JSON string is owned by the caller and must be freed once with gr_string_free.
char *gr_commit_metadata(const char *path, const char *oid);
char *gr_commit_changes(const char *path, const char *oid);
char *gr_git_identity(const char *query_json);
char *gr_set_git_identity(const char *update_json);
char *gr_available_commands(const char *path, const char *context_json);
char *gr_preview_command(const char *path, const char *request_json);
// Operation results contain a localized summary and optional recovery ref.
// Diagnostics can include the Git subcommand, exit status and recognized cause.
char *gr_execute_approved_command(const char *approval);
void gr_string_free(char *value);

#endif
